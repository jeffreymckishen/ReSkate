-- Constructed local ledger facts only. The fixture's newproxy handles and
-- manually qualified landing never prove a real owner, receipt or landing.
local Score=require("./score_runtime")
local Tests={}
local H=1/60
local function fixture()
    local f={body=newproxy(),lease=newproxy(),score=Score.new()}
    function f:at(n)
        local epoch=newproxy()
        local source={lease_handle=self.lease,generation=1,user=0,sequence="7",
            source_epoch="8",context_generation="9",observation_serial=tostring(500+n),
            observed_ms=tostring(1000+n),packet=n}
        local sample={epoch=epoch,serial=tostring(100+n),time=1+n*H,seconds=H,mass=106,
            inertia={x=26,y=32,z=10},position={x=0,y=0,z=0},velocity={x=0,y=0,z=0},
            angular_velocity={x=0,y=0,z=0},rotation={0,0,0,1}}
        return {valid=true,fresh=true,body_handle=self.body,physics_epoch=epoch,
            serial=sample.serial,time=sample.time,seconds=sample.seconds,sample=sample,source=source,
            body={mass=106,inertia_body={26,32,10},center_of_mass={0,0,0},
                linear_velocity={0,0,0},angular_velocity={0,0,0},orientation={0,0,0,1}},
            owner={body_handle=self.body,lease_handle=self.lease},gates={focused=true,menu_open=false}}
    end
    function f:presentation(frame,sequence,channels)
        local events={}
        for _,channel in ipairs(channels or {"barspin"}) do
            events[#events+1]={kind="authored_channel_catch",scope="mod_authored_accepted_step",
                catch_phase="regrip_complete",authored_completion=true,channel=channel,direction=1,
                body_serial=frame.serial,accepted_sequence=sequence,
                source_observation_serial=frame.source.observation_serial,
                prediction_only=true,native_application="unobserved",native_application_observed=false,
                native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false}
        end
        return {valid=true,scope="predictive_accepted_ray_barspin_only",serial=frame.serial,
            accepted_sequence=sequence,realized=false,completion_qualified=false,authored_events=events}
    end
    function f:pose(frame,sequence,movement_id,side,channel)
        local p=self:presentation(frame,sequence,{channel or "one_hander"})
        local e=p.authored_events[1]
        e.kind="authored_pose_recovery";e.movement_id=movement_id;e.side=side;e.direction=nil
        return p
    end
    function f:receipt(n,sequence)
        return {sequence=sequence,requested_serial=tostring(100+n),produced_serial=tostring(101+n),
            outcome="applied",force_attempted=true,torque_attempted=true,retained=false,quarantined=false,
            cleanup_disposition="none",successor=self:at(n+2).sample}
    end
    function f:quality(frame)
        return {available=true,qualified=true,scope="measured_mod_landing_v2",serial=frame.serial,
            physics_epoch=frame.physics_epoch,source_observation_serial=frame.source.observation_serial,
            grounded=true,support_known=true,observations_complete=true,owned_bodies_excluded=true,
            native_landing=false,body_up_alignment=1,support_up_alignment=1,
            heading_available=false,heading_source="not_applicable_low_tangent_speed",tangent_speed=0,settled_peak_angular_speed=0,
            closing_normal_speed=1,settled_seconds=.06666666666666667,settled_samples=4}
    end
    return f
end
function Tests.run()
    local cases,assertions=0,0
    local function check(v,why) assertions+=1;assert(v,why) end
    local function case(name,body)
        cases+=1;local ok,why=pcall(body)
        if not ok then error(name..": "..tostring(why),0) end
    end
    local function moving(quality,cosine,speed)
        quality.heading_available=true;quality.heading_source="measured_support_relative_tangent"
        quality.heading_cos=cosine;quality.tangent_speed=speed
    end
    for _,bad in ipairs({
        {"legacy scope",function(q) q.scope="measured_mod_landing_v1" end},
        {"missing scope",function(q) q.scope=nil end},
        {"missing heading availability",function(q) q.heading_available=nil end},
        {"nonboolean heading availability",function(q) q.heading_available="false" end},
        {"missing heading source",function(q) q.heading_source=nil end},
        {"contradictory stationary source",function(q) q.heading_source="measured_support_relative_tangent" end},
        {"fabricated stationary cosine",function(q) q.heading_cos=1 end},
        {"false stationary cosine",function(q) q.heading_cos=false end},
        {"missing tangent speed",function(q) q.tangent_speed=nil end},
        {"negative tangent speed",function(q) q.tangent_speed=-.01 end},
        {"nonfinite tangent speed",function(q) q.tangent_speed=0/0 end},
        {"infinite tangent speed",function(q) q.tangent_speed=math.huge end},
        {"stationary source above speed boundary",function(q) q.tangent_speed=.100001 end},
        {"missing stable angular peak",function(q) q.settled_peak_angular_speed=nil end},
        {"negative stable angular peak",function(q) q.settled_peak_angular_speed=-.01 end},
        {"nonfinite stable angular peak",function(q) q.settled_peak_angular_speed=0/0 end},
        {"infinite stable angular peak",function(q) q.settled_peak_angular_speed=math.huge end},
        {"fast stationary spin",function(q,f)
            f.body.angular_velocity={0,.250001,0};f.sample.angular_velocity={x=0,y=.250001,z=0}
            q.settled_peak_angular_speed=.250001
        end},
        {"peak below final measured spin",function(q,f)
            f.body.angular_velocity={0,.1,0};f.sample.angular_velocity={x=0,y=.1,z=0}
        end},
        {"moving source below speed boundary",function(q) moving(q,1,.1) end},
        {"contradictory moving source",function(q)
            moving(q,1,2);q.heading_source="not_applicable_low_tangent_speed"
        end},
        {"missing moving cosine",function(q) moving(q,nil,2) end},
        {"nonfinite moving cosine",function(q) moving(q,0/0,2) end},
        {"moving cosine outside unit range",function(q) moving(q,1.01,2) end},
        {"moving sideways",function(q) moving(q,0,.100001) end},
    }) do
        case("v2 landing rejects "..bad[1],function()
            local f=fixture();local frame=f:at(0)
            check(f.score:queue(frame,f:presentation(frame,"1"))
                and f.score:observe(f:at(2),f:receipt(0,"1")),"negative schema case starts with a confirmed pending catch")
            local land=f:at(6);local quality=f:quality(land)
            bad[2](quality,land)
            local ok,why=f.score:land(land,quality)
            check(not ok and why=="landing_quality_invalid" and f.score:view().banked_total==0
                and not f.score:view().active,"a missing or contradictory v2 fact loses the pending catch")
        end)
    end
    case("v2 moving alignment keeps forward and backward landings",function()
        for _,cosine in ipairs({-1,1}) do
            local f=fixture();local frame=f:at(0)
            check(f.score:queue(frame,f:presentation(frame,"1"))
                and f.score:observe(f:at(2),f:receipt(0,"1")),"moving branch starts with exact confirmed work")
            local land=f:at(6);local quality=f:quality(land)
            moving(quality,cosine,2)
            -- Moving landings retain their old angular policy, including a
            -- turn above the new quiet threshold used only near rest.
            land.body.angular_velocity={0,.5,0};land.sample.angular_velocity={x=0,y=.5,z=0}
            quality.settled_peak_angular_speed=.5
            check(f.score:land(land,quality) and f.score:view().banked_total==300,
                "the original absolute moving-heading gate and moving turn remain accepted")
        end
    end)
    case("queued catch is pending, not applied, landed or banked",function()
        local f=fixture();local frame=f:at(0);local p=f:presentation(frame,"1")
        local quiet=f:presentation(frame,"1");quiet.authored_events=nil
        check(f.score:queue(frame,quiet) and not f.score:view().active,"ordinary adoption is not a trick")
        check(f.score:queue(frame,p),"one accepted regrip prediction")
        local v=f.score:view()
        check(v.pending_points==200 and v.pending_score==300 and v.eligible_pending_score==0,"pending authored values only")
        check(v.banked_total==0 and v.observed_command_tricks==0 and not v.native_score and v.calibration=="C0_UNRUN","no native/calibrated claim")
        for _=1,4 do f.score:view() end
        check(f.score.advance==nil and f.score:view().banked_total==0,"HUD reads and elapsed time cannot credit")
        local receipt=f:receipt(0,"1");receipt.successor=nil
        check(f.score:observe(f:at(1),receipt),"application without successor remains pending")
        check(f.score:view().observed_command_tricks==0,"no N+1-only eligibility")
        receipt.successor=f:at(2).sample
        check(f.score:observe(f:at(2),receipt),"coherent N+2 application observation")
        check(f.score:view().eligible_pending_score==300 and f.score:view().banked_total==0,"application still does not land")
        local land=f:at(6)
        local ok,why=f.score:land(land,{available=false})
        check(not ok and why=="landing_quality_unavailable" and not f.score:view().active,"unqualified contact discards pending air")
        check(f.score:view().banked_total==0 and not f.score:observe(f:at(7),receipt),"late proof cannot resurrect discarded air")
    end)
    case("one confirmed catch banks once after a qualified measured mod landing",function()
        local f=fixture();local frame=f:at(0);local p=f:presentation(frame,"1")
        check(f.score:queue(frame,p),"queue")
        p.authored_events[1].channel="tailwhip"
        check(f.score:view().rows[1].channel=="barspin","caller mutation cannot alter retained edge")
        check(f.score:observe(f:at(2),f:receipt(0,"1")),"observe")
        local land=f:at(6)
        local ok,closed=f.score:land(land,f:quality(land))
        check(ok and closed.outcome=="landed" and closed.score==300 and closed.authored and not closed.native_score,"authored local landing")
        local v=f.score:view()
        check(v.banked_total==300 and v.best_combo==300 and v.landed_combos==1 and not v.active,"one local credit")
        check(not f.score:land(land,f:quality(land)) and f.score:view().banked_total==300,"landing replay cannot credit")
        check(not f.score:queue(frame,f:presentation(frame,"1")) and f.score:view().banked_total==300,"old catch cannot re-enter after bank")
        check(not pcall(function() v.last_closed.score=99999 end),"returned records immutable")
    end)
    case("bar and tail in the same accepted command share one receipt and combo",function()
        local f=fixture();local frame=f:at(0)
        check(f.score:queue(frame,f:presentation(frame,"1",{"barspin","tailwhip"})),"two distinct channels")
        check(f.score:view().tricks==2 and f.score:view().pending_score==1320,"authored combination and category factors")
        check(f.score:observe(f:at(2),f:receipt(0,"1")) and f.score:view().observed_command_tricks==2,"one exact receipt confirms both edges")
        local land=f:at(6);local ok,closed=f.score:land(land,f:quality(land))
        check(ok and closed.points==550 and closed.combo_factor==1.2 and closed.multiplier==2 and closed.score==1320,"bounded combo bank")
    end)
    case("repeated tricks diminish and repeated accepted sequences cannot duplicate them",function()
        local f=fixture();local a=f:at(0);local p=f:presentation(a,"1")
        check(f.score:queue(a,p),"first")
        local ok,why=f.score:queue(a,p)
        check(not ok and why=="stale_sequence" and f.score:view().tricks==1,"same queue edge deduplicated")
        check(f.score:observe(f:at(2),f:receipt(0,"1")),"first observe")
        local b=f:at(4)
        check(f.score:queue(b,f:presentation(b,"2")) and f.score:observe(f:at(6),f:receipt(4,"2")),"second genuine edge")
        local land=f:at(10);local landed,closed=f.score:land(land,f:quality(land))
        check(landed and closed.points==350 and closed.score==525,"same-family repeat penalty from authored defaults")
    end)
    case("partial, refused, expired and stopped work cannot later earn points",function()
        for _,outcome in ipairs({"partial","rejected","expired"}) do
            local f=fixture();local frame=f:at(0)
            check(f.score:queue(frame,f:presentation(frame,"1")),"queue")
            local r=f:receipt(0,"1");r.outcome=outcome
            check(not f.score:observe(f:at(2),r),"unsuccessful command closes pending air")
            local v=f.score:view()
            check(v.stopped and not v.active and v.banked_total==0 and v.last_closed.score==0,"unbanked line lost")
            check(not f.score:observe(f:at(3),f:receipt(0,"1")),"later success cannot promote terminal line")
        end
        local f=fixture();local frame=f:at(0)
        check(f.score:queue(frame,f:presentation(frame,"1")),"cancel queue")
        f.score:cancel("switch")
        check(not f.score:queue(f:at(4),f:presentation(f:at(4),"2")) and f.score:view().banked_total==0,"switch stops this owner ledger")
    end)
    case("exact IDs above double integer precision remain distinct",function()
        local f=fixture();local frame=f:at(0)
        frame.serial,frame.sample.serial="9007199254740993","9007199254740993"
        check(f.score:queue(frame,f:presentation(frame,"9007199254740997")),"exact high serial and sequence")
        local r=f:receipt(0,"9007199254740997")
        r.requested_serial,r.produced_serial="9007199254740993","9007199254740994"
        r.successor.serial="9007199254740995"
        local seen=f:at(2);seen.serial,seen.sample.serial="9007199254740995","9007199254740995"
        check(f.score:observe(seen,r),"exact high successor correlation")
        local land=f:at(6);land.serial,land.sample.serial="9007199254740999","9007199254740999"
        check(f.score:land(land,f:quality(land)) and f.score:view().banked_total==300,"no rounded alias")
    end)
    case("malformed/onset edges and unsupported landing facts fail closed",function()
        for _,mutate in ipairs({
            function(p) p.authored_events[1].catch_phase="started" end,
            function(p) p.authored_events[1].completion_qualified=true end,
            function(p) p.authored_events[1].source_observation_serial="499" end,
            function(p) p.authored_events[3]=p.authored_events[1] end,
        }) do
            local f=fixture();local frame=f:at(0);local p=f:presentation(frame,"1");mutate(p)
            check(not f.score:queue(frame,p) and f.score:view().stopped and f.score:view().banked_total==0,"malformed catch is not HUD credit")
        end
        local f=fixture();local frame=f:at(0)
        check(f.score:queue(frame,f:presentation(frame,"1")) and f.score:observe(f:at(2),f:receipt(0,"1")),"valid pending")
        local land=f:at(6);local quality=f:quality(land);quality.closing_normal_speed=0/0
        check(not f.score:land(land,quality) and f.score:view().banked_total==0 and not f.score:view().active,"nonfinite measured fact cannot land")
        local g=fixture();local start=g:at(0)
        check(g.score:queue(start,g:presentation(start,"1")),"owner queue")
        local changed=g:at(2);changed.source.source_epoch="10"
        check(not g.score:observe(changed,g:receipt(0,"1")) and g.score:view().stopped,"changed source owner cancels")
    end)
    case("capacity is bounded and overflow loses the whole pending air",function()
        local f=fixture()
        for i=0,7 do
            local frame=f:at(i*4)
            check(f.score:queue(frame,f:presentation(frame,tostring(i+1),{"barspin","tailwhip"})),"bounded edge pair")
        end
        local v=f.score:view()
        check(v.tricks==16 and #v.rows==4,"fixed occurrence capacity and four-row HUD")
        local frame=f:at(32);local ok,why=f.score:queue(frame,f:presentation(frame,"9"))
        check(not ok and why=="event_capacity","no silent row drop or capacity widening")
        v=f.score:view()
        check(v.stopped and not v.active and v.banked_total==0 and v.last_closed.tricks==16,"all unbanked work remains lost")
        local kept=v.last_closed.rows
        check(#kept==4 and kept[1].accepted_sequence=="7" and kept[2].accepted_sequence=="7"
            and kept[3].accepted_sequence=="8" and kept[4].accepted_sequence=="8"
            and kept[1].name=="Barspin" and kept[2].name=="Tailwhip"
            and kept[3].name=="Barspin" and kept[4].name=="Tailwhip"
            and kept[1].state=="prediction_only" and kept[4].state=="prediction_only",
            "loss retains only the last four original rows without changing total16 or promoting unconfirmed commands")
    end)
    case("landed labels keep original order and last four detached command states",function()
        local f=fixture();local live
        local channels={"barspin","tailwhip","barspin","tailwhip","barspin"}
        for i,channel in ipairs(channels) do
            local at=(i-1)*4;local frame=f:at(at);local p=f:presentation(frame,tostring(i),{channel})
            check(f.score:queue(frame,p),"one original authored occurrence")
            if i==5 then live=f.score:view().rows end
            p.authored_events[1].channel=channel=="barspin" and "tailwhip" or "barspin"
            check(f.score:observe(f:at(at+2),f:receipt(at,tostring(i))),"matching actual constructed application")
        end
        local land=f:at(22);local ok,closed=f.score:land(land,f:quality(land))
        check(ok and closed.outcome=="landed" and closed.tricks==5 and #closed.rows==4,"five total tricks retain only four original labels")
        local names={"Tailwhip","Barspin","Tailwhip","Barspin"}
        local channel_names={"tailwhip","barspin","tailwhip","barspin"}
        for i,r in ipairs(closed.rows) do
            check(r.name==names[i] and r.channel==channel_names[i]
                and r.body_serial==tostring(100+i*4) and r.accepted_sequence==tostring(i+1)
                and r.state=="force_applied_observed","kept rows2..5 remain in original occurrence order")
        end
        check(live[4].state=="prediction_only" and closed.rows[4].state=="force_applied_observed",
            "earlier pending snapshot is not mutated by later confirmation")
        check(not rawequal(live,closed.rows) and not rawequal(live[1],closed.rows[1]),"closed array and rows are detached snapshots")
        check(table.isfrozen(closed.rows) and table.isfrozen(closed.rows[1]),"dense closed rows and members are frozen")
        check(not pcall(function() closed.rows[1].name="forged" end),"caller cannot rewrite a retained authored label")
        check(not pcall(function() table.insert(closed.rows,closed.rows[1]) end),"caller cannot grow the closed history")
        local banked=f.score:view().banked_total
        f.score:cancel("later empty owner stop")
        check(f.score:view().last_closed==closed and f.score:view().banked_total==banked,"empty stop preserves the closed names and existing bank")
    end)
    case("lost labels retain confirmed and unconfirmed states without promoting either",function()
        local f=fixture();local first=f:at(0)
        check(f.score:queue(first,f:presentation(first,"1")),"first authored row")
        check(f.score:observe(f:at(2),f:receipt(0,"1")),"only first command confirmed")
        local second=f:at(4);local p=f:presentation(second,"2",{"tailwhip"})
        check(f.score:queue(second,p),"second command remains unconfirmed")
        p.authored_events[1].channel="barspin"
        check(f.score:cancel("bail"),"terminal loss")
        local view=f.score:view();local closed=view.last_closed
        check(closed.outcome=="lost" and closed.score==0 and closed.tricks==2 and #closed.rows==2 and view.banked_total==0,
            "lost labels add no banked points")
        check(closed.rows[1].name=="Barspin" and closed.rows[1].body_serial=="100"
            and closed.rows[1].accepted_sequence=="1" and closed.rows[1].state=="force_applied_observed",
            "first row keeps only its command-observation fact")
        check(closed.rows[2].name=="Tailwhip" and closed.rows[2].channel=="tailwhip"
            and closed.rows[2].body_serial=="104" and closed.rows[2].accepted_sequence=="2"
            and closed.rows[2].state=="prediction_only","unconfirmed original second row never becomes an observed catch")
        check(closed.authored and not closed.native_score and not closed.native_landing,"closed provenance stays local authored")
        check(not pcall(function() closed.rows[2].state="force_applied_observed" end),"caller cannot promote lost command evidence")
        check(not f.score:observe(f:at(6),f:receipt(4,"2")) and f.score:view().last_closed.rows[2].state=="prediction_only",
            "late application cannot alter a frozen terminal loss")
    end)
    case("one hander exact catalog pairs preserve their authored side labels",function()
        for _,side in ipairs({
            {id=36,side="left",name="One Hander"},
            {id=42,side="right",name="One Hander Right"},
        }) do
            local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",side.id,side.side)
            check(f.score:queue(frame,p),"only a validated authored recovery enters the ledger")
            local pending=f.score:view()
            check(pending.rows[1].name==side.name and pending.rows[1].channel=="one_hander"
                and pending.pending_points==100 and pending.banked_total==0,
                "side affects only the original label, not channel, value or bank")
            p.authored_events[1].movement_id=side.id==36 and 42 or 36
            p.authored_events[1].side=side.side=="left" and "right" or "left"
            check(f.score:observe(f:at(2),f:receipt(0,"1")),"exact applied command and successor still required")
            check(f.score:view().banked_total==0,"application observation alone cannot bank a pose")
            local land=f:at(6);local ok,closed=f.score:land(land,f:quality(land))
            check(ok and closed.points==100 and closed.score==150 and closed.tricks==1,
                "both catalog sides retain the same authored value")
            check(closed.rows[1].name==side.name and closed.rows[1].channel=="one_hander"
                and closed.rows[1].body_serial=="100" and closed.rows[1].accepted_sequence=="1"
                and closed.rows[1].state=="force_applied_observed"
                and closed.authored and not closed.native_score and not closed.native_landing,
                "original validated label survives mutation and qualified local closure without native claims")
        end
    end)
    case("one hander catalog side mismatches and nonpose shapes are refused",function()
        for _,bad in ipairs({
            {id=36,side="right"},{id=42,side="left"},{id=36},{id=42},
            {id=37,side="left"},{id=43,side="right"},{id=42,side="RIGHT"},
            {id=42,side="right",direction=1},{id=42,side="right",kind="authored_channel_catch"},
            {id=42,side="right",sequence="2"},
        }) do
            local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",bad.id,bad.side)
            local e=p.authored_events[1]
            e.direction=bad.direction
            if bad.kind then e.kind=bad.kind end
            if bad.sequence then e.accepted_sequence=bad.sequence end
            local ok,why=f.score:queue(frame,p);local view=f.score:view()
            check(not ok and why=="invalid_catch_event" and view.stopped and not view.active
                and view.banked_total==0 and view.last_closed==nil,
                "invalid side/catalog/shape/identity pair cannot enter or bank the ledger")
        end
        local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",36,"left")
        p.authored_events[2]=f:pose(frame,"1",42,"right").authored_events[1]
        local ok,why=f.score:queue(frame,p)
        check(not ok and why=="invalid_catch_event" and f.score:view().banked_total==0,
            "two side variants remain one channel and cannot duplicate the same accepted edge")
    end)
    case("switching one hander sides shares the same repeat and category bucket",function()
        for _,pattern in ipairs({
            {{id=36,side="left",name="One Hander"},{id=36,side="left",name="One Hander"}},
            {{id=36,side="left",name="One Hander"},{id=42,side="right",name="One Hander Right"}},
            {{id=42,side="right",name="One Hander Right"},{id=36,side="left",name="One Hander"}},
        }) do
            local f=fixture()
            for i,side in ipairs(pattern) do
                local at=(i-1)*4;local frame=f:at(at)
                check(f.score:queue(frame,f:pose(frame,tostring(i),side.id,side.side)),"distinct advancing pose edge")
                check(f.score:observe(f:at(at+2),f:receipt(at,tostring(i))),"each pose needs its own full application successor")
            end
            local pending=f.score:view()
            check(pending.pending_points==175 and pending.pending_score==262 and pending.multiplier==1.5
                and pending.combo_factor==1 and pending.banked_total==0,
                "same-side and alternating-side pending values use one repeat/category family")
            local land=f:at(10);local ok,closed=f.score:land(land,f:quality(land))
            check(ok and closed.points==175 and closed.score==262 and closed.multiplier==1.5
                and closed.combo_factor==1 and closed.tricks==2,
                "switching sides adds no separate-category or repeat-reset bonus")
            check(#closed.rows==2 and closed.rows[1].name==pattern[1].name and closed.rows[2].name==pattern[2].name
                and closed.rows[1].channel=="one_hander" and closed.rows[2].channel=="one_hander"
                and closed.rows[1].accepted_sequence=="1" and closed.rows[2].accepted_sequence=="2",
                "side-specific original names remain ordered while scoring stays in the shared channel")
        end
    end)
    case("unconfirmed right one hander remains honestly named and lost",function()
        local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",42,"right")
        check(f.score:queue(frame,p),"right authored edge queued")
        check(f.score:cancel("bail"),"unconfirmed pose loses rather than banks")
        local view=f.score:view();local closed=view.last_closed
        check(closed.outcome=="lost" and closed.score==0 and closed.points==100 and view.banked_total==0
            and #closed.rows==1 and closed.rows[1].name=="One Hander Right"
            and closed.rows[1].channel=="one_hander" and closed.rows[1].state=="prediction_only",
            "lost right label retains only the actual unconfirmed state")
        check(table.isfrozen(closed.rows) and table.isfrozen(closed.rows[1])
            and not pcall(function() closed.rows[1].name="One Hander" end),
            "closed right label is a detached immutable authored row")
        check(not f.score:observe(f:at(2),f:receipt(0,"1"))
            and f.score:view().last_closed.rows[1].state=="prediction_only",
            "late application cannot promote a cancelled right recovery")
    end)
    case("one footer exact pairs retain original labels and catalog difficulty1 points",function()
        for _,side in ipairs({
            {id=66,side="left",name="One Footer Left"},
            {id=72,side="right",name="One Footer Right"},
        }) do
            local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",side.id,side.side,"one_footer")
            if side.id==72 then p.authored_events[1].name=side.name end
            check(f.score:queue(frame,p),"exact catalog pair and optional matching name only")
            local pending=f.score:view()
            check(pending.rows[1].name==side.name and pending.rows[1].channel=="one_footer"
                and pending.pending_points==100 and pending.banked_total==0,
                "catalog difficulty1 is authored100, pending and not native score")
            p.authored_events[1].movement_id=side.id==66 and 72 or 66
            p.authored_events[1].side=side.side=="left" and "right" or "left"
            p.authored_events[1].name="forged"
            check(f.score:observe(f:at(2),f:receipt(0,"1")),"exact applied force command and coherent successor")
            check(f.score:view().banked_total==0,"completed authored pose and application do not replace landing")
            local land=f:at(6);local ok,closed=f.score:land(land,f:quality(land))
            check(ok and closed.points==100 and closed.score==150 and closed.tricks==1
                and closed.authored and not closed.native_score and not closed.native_landing,
                "qualified measured mod landing alone closes the local authored award")
            check(closed.rows[1].name==side.name and closed.rows[1].channel=="one_footer"
                and closed.rows[1].body_serial=="100" and closed.rows[1].accepted_sequence=="1"
                and closed.rows[1].state=="force_applied_observed",
                "original validated label and command identity survive caller mutation")
        end
    end)
    case("one footer mismatched identity side label and event shape refuse credit",function()
        for _,bad in ipairs({
            {id=66,side="right"},{id=72,side="left"},{id=66},{id=72},
            {id=36,side="left"},{id=42,side="right"},{id=65,side="left"},{id=73,side="right"},
            {id=66,side="left",name="One Footer Right"},{id=72,side="right",name="One Footer Left"},
            {id=72,side="right",name="One Footer"},{id=72,side="right",name=72},
            {id=72,side="right",direction=1},{id=72,side="right",kind="authored_channel_catch"},
            {id=72,side="right",sequence="2"},
        }) do
            local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",bad.id,bad.side,"one_footer")
            local e=p.authored_events[1];e.name=bad.name;e.direction=bad.direction
            if bad.kind then e.kind=bad.kind end
            if bad.sequence then e.accepted_sequence=bad.sequence end
            local ok,why=f.score:queue(frame,p);local view=f.score:view()
            check(not ok and why=="invalid_catch_event" and view.stopped and not view.active
                and view.banked_total==0 and view.last_closed==nil,
                "mismatched catalog/side/name/shape/identity cannot enter the ledger")
        end
        local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",66,"left","one_footer")
        p.authored_events[2]=f:pose(frame,"1",72,"right","one_footer").authored_events[1]
        local ok,why=f.score:queue(frame,p)
        check(not ok and why=="invalid_catch_event" and f.score:view().banked_total==0,
            "different foot sides remain one channel within one accepted edge")
    end)
    case("one footer side switches never reset repeats or add a category bonus",function()
        for _,pattern in ipairs({
            {{id=66,side="left",name="One Footer Left"},{id=66,side="left",name="One Footer Left"}},
            {{id=66,side="left",name="One Footer Left"},{id=72,side="right",name="One Footer Right"}},
            {{id=72,side="right",name="One Footer Right"},{id=66,side="left",name="One Footer Left"}},
        }) do
            local f=fixture()
            for i,side in ipairs(pattern) do
                local at=(i-1)*4;local frame=f:at(at)
                check(f.score:queue(frame,f:pose(frame,tostring(i),side.id,side.side,"one_footer")),
                    "advancing authored one-footer completion")
                check(f.score:observe(f:at(at+2),f:receipt(at,tostring(i))),
                    "each occurrence independently matches its applied successor")
            end
            local pending=f.score:view()
            check(pending.pending_points==175 and pending.pending_score==262 and pending.multiplier==1.5
                and pending.combo_factor==1 and pending.banked_total==0,
                "all foot-side patterns share one repeat and category family")
            local land=f:at(10);local ok,closed=f.score:land(land,f:quality(land))
            check(ok and closed.points==175 and closed.score==262 and closed.multiplier==1.5
                and closed.combo_factor==1 and closed.tricks==2,
                "switching foot side gives exactly the same local total as repeating left")
            check(#closed.rows==2 and closed.rows[1].name==pattern[1].name and closed.rows[2].name==pattern[2].name
                and closed.rows[1].channel=="one_footer" and closed.rows[2].channel=="one_footer",
                "original side labels remain ordered without splitting the score family")
        end
        local f=fixture();local first=f:at(0);local second=f:at(4)
        check(f.score:queue(first,f:pose(first,"1",42,"right"))
            and f.score:observe(f:at(2),f:receipt(0,"1")),"existing right one-hander stays accepted")
        check(f.score:queue(second,f:pose(second,"2",66,"left","one_footer"))
            and f.score:observe(f:at(6),f:receipt(4,"2")),"distinct one-footer family stays accepted")
        local land=f:at(10);local ok,closed=f.score:land(land,f:quality(land))
        check(ok and closed.points==200 and closed.combo_factor==1.2 and closed.multiplier==2
            and closed.score==480 and closed.rows[1].name=="One Hander Right"
            and closed.rows[2].name=="One Footer Left",
            "genuinely distinct hand/foot families use the unchanged combination formula")
    end)
    case("unconfirmed one footer loss retains its label without promoting recovery",function()
        local f=fixture();local frame=f:at(0);local p=f:pose(frame,"1",72,"right","one_footer")
        check(f.score:queue(frame,p),"right one-footer authored edge queued")
        check(f.score:cancel("bail"),"bail discards rather than banks pending footer")
        local view=f.score:view();local closed=view.last_closed
        check(closed.outcome=="lost" and closed.points==100 and closed.score==0 and view.banked_total==0
            and closed.rows[1].name=="One Footer Right" and closed.rows[1].channel=="one_footer"
            and closed.rows[1].state=="prediction_only","loss retains only actual pending authored facts")
        check(table.isfrozen(closed.rows) and table.isfrozen(closed.rows[1])
            and not pcall(function() closed.rows[1].name="One Footer Left" end),
            "closed footer label remains detached and immutable")
        check(not f.score:observe(f:at(2),f:receipt(0,"1"))
            and f.score:view().last_closed.rows[1].state=="prediction_only",
            "late application cannot invent an observed completion after bail")
    end)
    -- Round 17: the Crankflip (a turn channel caught by itself, the cranks once backward) and the Suicide No Hander
    -- (a both-hands pose), each at 200, as the round's contract names them.
    local function crankflip(f,frame,sequence)
        local p=f:presentation(frame,sequence,{"crankflip"})
        p.authored_events[1].direction=-1;p.authored_events[1].movement_id=54
        return p
    end
    case("the crankflip and the no hander each bank once under their own names",function()
        for _,row in ipairs({{"crankflip","Crankflip",function(f,frame) return crankflip(f,frame,"1") end},
            {"no_hander","Suicide No Hander",function(f,frame) return f:pose(frame,"1",24,"both","no_hander") end}}) do
            local f=fixture();local frame=f:at(0)
            check(f.score:queue(frame,row[3](f,frame)),row[1].." enters the ledger")
            local pending=f.score:view()
            check(pending.rows[1].name==row[2] and pending.rows[1].channel==row[1] and pending.pending_points==200
                and pending.banked_total==0,row[1].." pends at 200 under its name: "..tostring(pending.rows[1].name))
            check(f.score:observe(f:at(2),f:receipt(0,"1")),row[1].."'s command is applied")
            local land=f:at(6);local ok,closed=f.score:land(land,f:quality(land))
            check(ok and closed.points==200 and closed.score==300 and closed.tricks==1 and #closed.rows==1
                and closed.rows[1].name==row[2] and closed.rows[1].channel==row[1]
                and closed.rows[1].state=="force_applied_observed",row[1].." banks once: "..tostring(closed.score))
            check(f.score:view().banked_total==300 and f.score:view().landed_combos==1,row[1].." is banked once")
        end
        -- With a barspin in one combo: two distinct channels, the unchanged combination formula.
        local f=fixture();local first=f:at(0);local second=f:at(4)
        check(f.score:queue(first,f:presentation(first,"1",{"barspin"})) and f.score:observe(f:at(2),f:receipt(0,"1")),
            "a barspin first")
        check(f.score:queue(second,crankflip(f,second,"2")) and f.score:observe(f:at(6),f:receipt(4,"2")),"then a crankflip")
        local land=f:at(10);local ok,closed=f.score:land(land,f:quality(land))
        check(ok and closed.points==400 and closed.combo_factor==1.2 and closed.multiplier==2 and closed.score==960,
            "a barspin and a crankflip: "..tostring(closed.score))
    end)
    case("the crankflip and the no hander refuse any other shape, and an unknown channel still stops the ledger",function()
        local bad={
            {"crankflip turning forward",function(f,frame) local p=crankflip(f,frame,"1");p.authored_events[1].direction=1;return p end},
            {"crankflip with another catalog id",function(f,frame) local p=crankflip(f,frame,"1");p.authored_events[1].movement_id=52;return p end},
            {"crankflip without its catalog id",function(f,frame) local p=crankflip(f,frame,"1");p.authored_events[1].movement_id=nil;return p end},
            {"crankflip as a pose",function(f,frame) return f:pose(frame,"1",54,"both","crankflip") end},
            {"no hander on one side",function(f,frame) return f:pose(frame,"1",24,"left","no_hander") end},
            {"no hander with another catalog id",function(f,frame) return f:pose(frame,"1",36,"both","no_hander") end},
            {"no hander as a turn catch",function(f,frame) local p=f:presentation(frame,"1",{"no_hander"});p.authored_events[1].movement_id=24;p.authored_events[1].side="both";return p end},
            {"no hander with a direction",function(f,frame) local p=f:pose(frame,"1",24,"both","no_hander");p.authored_events[1].direction=-1;return p end},
            {"an unknown channel",function(f,frame) return f:presentation(frame,"1",{"whopper"}) end},
            {"an unknown pose channel",function(f,frame) return f:pose(frame,"1",24,"both","suicide") end},
        }
        for _,row in ipairs(bad) do
            local f=fixture();local frame=f:at(0)
            local ok,why=f.score:queue(frame,row[2](f,frame));local view=f.score:view()
            check(not ok and why=="invalid_catch_event" and view.stopped and not view.active and view.banked_total==0,
                row[1].." is refused: "..tostring(why))
        end
    end)
    -- Part I: the Invert (catalog 22), a pose that rolls bike and rider together with nothing let go, at 200 under
    -- channel 'invert', side 'both', as part I's contract names it.
    case("the invert banks once under its own name, after a pose of another channel too",function()
        local f=fixture();local frame=f:at(0)
        check(f.score:queue(frame,f:pose(frame,"1",22,"both","invert")),"the invert enters the ledger")
        local pending=f.score:view()
        check(pending.rows[1].name=="Invert" and pending.rows[1].channel=="invert" and pending.pending_points==200
            and pending.banked_total==0,"the invert pends at 200 under its name: "..tostring(pending.rows[1].name))
        check(f.score:observe(f:at(2),f:receipt(0,"1")),"its command is applied")
        local land=f:at(6);local ok,closed=f.score:land(land,f:quality(land))
        check(ok and closed.points==200 and closed.score==300 and closed.tricks==1 and #closed.rows==1
            and closed.rows[1].name=="Invert" and closed.rows[1].channel=="invert"
            and closed.rows[1].state=="force_applied_observed","the invert banks once: "..tostring(closed.score))
        local view=f.score:view()
        check(view.banked_total==300 and view.landed_combos==1 and not view.active,"banked once, nothing left pending")
        -- The landing that banked it banks nothing more.
        local again=f:at(8)
        check(not f.score:land(again,f:quality(again)) and f.score:view().banked_total==300,"a second landing banks nothing")
        -- With a no hander in one combo: two distinct channels, the unchanged combination formula.
        f=fixture();local first=f:at(0);local second=f:at(4)
        check(f.score:queue(first,f:pose(first,"1",24,"both","no_hander")) and f.score:observe(f:at(2),f:receipt(0,"1")),
            "a no hander first")
        check(f.score:queue(second,f:pose(second,"2",22,"both","invert")) and f.score:observe(f:at(6),f:receipt(4,"2")),
            "then an invert")
        land=f:at(10);ok,closed=f.score:land(land,f:quality(land))
        check(ok and closed.points==400 and closed.combo_factor==1.2 and closed.multiplier==2 and closed.score==960
            and closed.rows[2].name=="Invert","a no hander and an invert: "..tostring(closed.score))
    end)
    case("the invert refuses any other shape, and an unknown channel still stops the ledger",function()
        local bad={
            {"invert on the left",function(f,frame) return f:pose(frame,"1",22,"left","invert") end},
            {"invert on the right",function(f,frame) return f:pose(frame,"1",22,"right","invert") end},
            {"invert with no side",function(f,frame) return f:pose(frame,"1",22,nil,"invert") end},
            {"invert with the no hander's id",function(f,frame) return f:pose(frame,"1",24,"both","invert") end},
            {"invert without its catalog id",function(f,frame) return f:pose(frame,"1",nil,"both","invert") end},
            {"invert as a turn catch",function(f,frame) local p=f:presentation(frame,"1",{"invert"});p.authored_events[1].movement_id=22;p.authored_events[1].side="both";return p end},
            {"invert with a direction",function(f,frame) local p=f:pose(frame,"1",22,"both","invert");p.authored_events[1].direction=1;return p end},
            {"invert's id on the no hander's channel",function(f,frame) return f:pose(frame,"1",22,"both","no_hander") end},
            {"invert's id on the one hander's channel",function(f,frame) return f:pose(frame,"1",22,"both","one_hander") end},
            {"invert's id as a crankflip",function(f,frame) local p=crankflip(f,frame,"1");p.authored_events[1].movement_id=22;return p end},
            {"an unknown channel",function(f,frame) return f:presentation(frame,"1",{"lay_out"}) end},
            {"an unknown pose channel with the invert's shape",function(f,frame) return f:pose(frame,"1",22,"both","Invert") end},
        }
        for _,row in ipairs(bad) do
            local f=fixture();local frame=f:at(0)
            local ok,why=f.score:queue(frame,row[2](f,frame));local view=f.score:view()
            check(not ok and why=="invalid_catch_event" and view.stopped and not view.active and view.banked_total==0,
                row[1].." is refused: "..tostring(why))
        end
        -- Two invert events on one accepted edge are one too many.
        local f=fixture();local frame=f:at(0)
        local p=f:pose(frame,"1",22,"both","invert")
        p.authored_events[2]=table.clone(p.authored_events[1])
        local ok,why=f.score:queue(frame,p)
        check(not ok and why=="invalid_catch_event" and f.score:view().banked_total==0,"a second invert on one edge: "..tostring(why))
    end)
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false,qualification="SOURCE_FIXTURE_ONLY"}
end
return Tests
