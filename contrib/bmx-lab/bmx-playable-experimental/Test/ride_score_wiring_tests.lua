-- Actual pure Ride/mapper/adapter/ledger over constructed native boundaries.
-- The landing service below is explicitly a fixture, never game evidence.
local Fixtures=require("./ride_runtime_tests")
local Identity=require("./lease_identity")
local Score=require("./score_runtime")
local Held=require("./held_score")
local Line=require("./score_line")
local Tests={}
local function copy(v)
    if type(v)~="table" then return v end
    local out={} for k,c in pairs(v) do out[k]=copy(c) end return out
end
local function inc(v)
    local out,carry={},1
    for i=#v,1,-1 do
        local n=string.byte(v,i)-48+carry;out[i]=string.char(48+n%10);carry=n>=10 and 1 or 0
    end
    return (carry==1 and "1" or "")..table.concat(out)
end
local function fixture(options)
    options=options or {}
    local f
    local landing={cancelled=0,steps=0}
    function landing:step(frame,contact,proof)
        self.steps+=1
        assert(#proof.applied_successors<=3,"same native pending bound")
        assert(type(proof.authored_steer)=="number" and proof.authored_steer==proof.authored_steer and math.abs(proof.authored_steer)<=1,"captured accepted steering fact")
        for _,p in ipairs(proof.applied_successors) do
            assert(p.request.sequence==p.receipt.sequence and p.request.serial==p.receipt.requested_serial
                and p.receipt.outcome=="applied" and p.receipt.successor,"actual full validated receipt projection")
        end
        local land=f.want_land and contact.grounded
        local quality=land and {available=true,qualified=true,scope="measured_mod_landing_v2",
            serial=frame.serial,physics_epoch=frame.physics_epoch,source_observation_serial=frame.source.observation_serial,
            grounded=true,support_known=true,observations_complete=true,owned_bodies_excluded=true,native_landing=false,
            body_up_alignment=1,support_up_alignment=1,closing_normal_speed=0,
            heading_available=false,heading_source="not_applicable_low_tangent_speed",tangent_speed=0,settled_peak_angular_speed=0,
            settled_seconds=.06666666666666667,settled_samples=4} or nil
        return {serial=frame.serial,phase=land and "landed" or contact.grounded and "grounded" or "airborne",
            landed=land==true,quality=quality,accepting_catches=not contact.grounded}
    end
    function landing:cancel() self.cancelled+=1 end
    local models={tricks=false,score_landing=landing,held_score=options.held}
    if options.no_landing then models.score_landing=false end
    if options.disabled then models.scoring=false end
    if options.throw_score then
        local real=Score.new()
        models.scoring={
            queue=function() error("constructed scoring fault") end,
            observe=function(_,...) return real:observe(...) end,
            land=function(_,...) return real:land(...) end,
            cancel=function(_,...) return real:cancel(...) end,
            view=function() return real:view() end,
        }
    end
    if options.closed_view~=nil or options.pending_rows~=nil then
        local real=Score.new()
        models.scoring={
            queue=function(_,...) return real:queue(...) end,
            observe=function(_,...) return real:observe(...) end,
            land=function(_,...) return real:land(...) end,
            cancel=function(_,...) return real:cancel(...) end,
            view=function()
                local view=copy(real:view())
                view.last_closed=options.closed_view
                if options.pending_rows~=nil then
                    -- Constructed metadata only: leave the real point totals unchanged.
                    view.rows=options.pending_rows;view.tricks=#options.pending_rows;view.active=true
                end
                return view
            end,
        }
    end
    f=Fixtures.fixture({models=models});f.landing=landing
    local decode=f.contact.decode
    function f.contact.decode(...)
        local out=decode(...);out.status="available"
        out.query.accounting_known=true;out.query.measurements_complete=true
        return out
    end
    f.native={};f.rows={};f.commands={};f.next_sequence="9007199254745001"
    local function refresh()
        for _,r in ipairs(f.native) do
            if r.outcome=="queued" and Identity.compare(f.serial,r.produced)>=0 then r.outcome="applied" end
            if r.outcome=="applied" and not r.successor and Identity.compare(f.serial,r.produced)>0 then r.successor=copy(f.sample()) end
        end
    end
    function f.api.submit(epoch,command)
        refresh();assert(epoch==f.read.epoch,"same actual constructed admission")
        f.next_sequence=inc(f.next_sequence)
        local r={sequence=f.next_sequence,requested=f.serial,produced=inc(f.serial),outcome="queued"}
        f.rows[r.sequence]=r;f.native[#f.native+1]=r;f.commands[#f.commands+1]=copy(command)
        return true,nil,r.sequence
    end
    function f.api.receipt(sequence)
        refresh();local r=f.rows[sequence];assert(r,"same retained constructed sequence")
        local applied=r.outcome=="applied"
        return {sequence=r.sequence,requested_serial=r.requested,produced_serial=applied and r.produced or "0",
            outcome=r.outcome,force_attempted=applied,torque_attempted=applied,retained=false,quarantined=false,
            cleanup_disposition="none",successor=r.successor}
    end
    function f.api.acknowledge(sequence)
        refresh();assert(f.native[1] and f.native[1].sequence==sequence,"unchanged oldest-first ACK")
        table.remove(f.native,1);return true
    end
    function f.tick(grounded,selection)
        if f.started then f.advance() end
        f.started=true;f.clear=not grounded
        f.pad.right_x=0;f.pad.right_y=selection=="bar_left" and -1 or 0
        f.pad.buttons.lb=selection=="bar_left";f.pad.buttons.rb=false
        f.pad.left_trigger=0;f.pad.right_trigger=0
        return f.observe()
    end
    return f
end
local function catch(f,check)
    f.tick(true);f.tick(false);f.tick(false,"bar_left")
    for _=1,48 do
        local row=f.tick(false)
        check(not row.stop_requested,"constructed ordinary drive remains active")
        if row.presentation_trick and row.presentation_trick.authored_events then return row end
    end
    error("bounded authored catch did not complete")
end
-- Keep the support-proof regressions in the existing registered matrix.
local ActorProofTests=(function()
-- Actual Ride, Contact, Mapping, authored adapter, landing producer and score
-- ledger over constructed read/ray/receipt boundaries. No native/game evidence.
local Fixtures=require("./ride_runtime_tests")
local Identity=require("./lease_identity")
local Forces=require("./forces")
local Stage=require("./force_stage")
local Landing=require("./measured_landing")
local Line=require("./score_line")
local World=require("./sim_world")
local Tests={}
local function copy(v)
    if type(v)~="table" then return v end
    local out={} for k,c in pairs(v) do out[k]=copy(c) end return out
end
local function inc(v)
    local out,carry={},1
    for i=#v,1,-1 do local n=string.byte(v,i)-48+carry;out[i]=string.char(48+n%10);carry=n>=10 and 1 or 0 end
    return (carry==1 and "1" or "")..table.concat(out)
end
-- Test-only model of the SDK row-list rule, including the optional parallel catch identities.
-- The setter stores latest; a separate drain at the test tick boundary updates rows. Neither is native HUD evidence.
local function sdk_rows()
    local s={rows={},open=false,made=0,additions={}}
    function s:step(row,frame)
        if row==nil then self.open=false;return end
        if not self.open and not row.closed then self.rows={} end
        self.open=not row.closed
        local wanted={}
        for i=#row.tricks,1,-1 do
            wanted[#wanted+1]={name=row.tricks[i],catch_id=row.trick_ids and row.trick_ids[i] or nil}
        end
        local fresh=#wanted
        for n=0,#wanted-1 do
            local kept,matching=#wanted-n,true
            if kept<=#self.rows then
                for i=1,kept do
                    if wanted[n+i].name~=self.rows[i].name
                        or wanted[n+i].catch_id~=self.rows[i].catch_id then matching=false;break end
                end
                if matching then fresh=n;break end
            end
        end
        local rows={}
        for i=1,fresh do
            self.made+=1
            rows[i]={name=wanted[i].name,catch_id=wanted[i].catch_id,id=self.made}
            self.additions[#self.additions+1]={name=wanted[i].name,catch_id=wanted[i].catch_id,id=self.made,frame=frame}
        end
        for i=1,#wanted-fresh do rows[fresh+i]=self.rows[i] end
        self.rows=rows
    end
    return s
end
local function fixture(options)
    options=options or {}
    local f
    local actual_landing=Landing.new()
    local observer={}
    function observer:step(frame,contact,proofs)
        f.last_frame,f.last_contact=frame,contact
        local result=actual_landing:step(frame,contact,proofs)
        f.last_landing=result
        return result
    end
    function observer:cancel(...) return actual_landing:cancel(...) end
    local stage=Stage.new()
    f=Fixtures.fixture({actual_contact=true,models={tricks=false,force=stage,score_landing=observer,held_score=options.held,
        accepted_barspin=options.accepted_barspin}})
    f.force=stage
    assert(f.category_lane,"this suite must reach the actual named-category lane")
    if options.integrated_body then
        -- Start at exact rest so the real producer must exercise its quiet
        -- low-tangent-speed policy. Nothing here supplies forward power.
        -- Round eighteen's walker (time_to_touch_walk_tests) gives its own terrain and speed, and with them the
        -- seam below: where a ray meets that terrain and its normal there. Without them it is the flat ground at rest.
        f.body_model=World.place(options.terrain or World.terrain.flat(),{speed=options.speed or 0})
        f.integrating={force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
        f.integrated_impulses={};f.frames=0
    end
    -- Preserve the original moving fixture for existing actor-proof cases.
    -- Only the opt-in integrated case starts at exact rest.
    local original_sample=f.sample
    function f.sample()
        local value=original_sample()
        if f.body_model then
            local b=f.body_model
            value.position=vector.create(b.center_of_mass[1],b.center_of_mass[2],b.center_of_mass[3])
            value.velocity=vector.create(b.linear_velocity[1],b.linear_velocity[2],b.linear_velocity[3])
            value.angular_velocity=vector.create(b.angular_velocity[1],b.angular_velocity[2],b.angular_velocity[3])
            value.rotation=copy(b.orientation)
        else
            value.position=vector.create(0,.9,-.05+2*(f.time-1))
            value.velocity=vector.create(0,0,2)
        end
        if f.fixed_epoch then value.epoch=f.fixed_epoch end
        return value
    end
    f.native,f.rows,f.commands={},{},{}
    f.next_sequence="9007199254745001"
    f.tripwire_kind="clear";f.peg_probes,f.ahead_probes,f.landing_probes=0,0,0
    local function batch(epoch,rows)
        return {status="available",epoch=epoch,rays=rows,native_casts=#rows,budget_exhausted=false,
            local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true}
    end
    function f.api.probe_batch(epoch,rays,settings)
        table.insert(f.calls,"probe")
        assert(epoch==f.read.epoch and settings.require_contact==true and settings.query_preset=="camera"
            and settings.require_named_actor_categories_absent==true,"actual current contact query")
        local rows={}
        if f.body_model then
            -- Exact segment/plane intersections, for every requested lane.
            -- No caller chooses ground/air or inserts a contact/support row.
            for i,ray in ipairs(rays) do
                local dy=ray.to.y-ray.from.y
                local fraction=options.cross and options.cross(ray) or (math.abs(dy)>1e-9 and -ray.from.y/dy or -1)
                if fraction>=0 and fraction<=1 then
                    rows[i]={status="hit",fraction=fraction,position=ray.from+(ray.to-ray.from)*fraction,
                        normal_available=true,normal=options.normal_at and options.normal_at(ray,fraction) or vector.create(0,1,0),
                        surface_velocity_available=true,surface_velocity=vector.create(0,0,0),motion="measured"}
                else rows[i]={status="clear"} end
            end
            -- Round eighteen: the landing rays are the only 16-ray batch (ride_runtime.lua landing_plan, amendment 2),
            -- answered as every lane is. f.batches_at counts the batches of each measured epoch (Core allows four).
            f.batches_at=f.batches_at or {}
            f.batches_at[epoch]=(f.batches_at[epoch] or 0)+1
            if options.landing_refused and #rays==16 then
                local refused={}
                for i=1,16 do refused[i]={status="unavailable"} end
                f.landing_probes+=1
                return {status="unavailable",reason="hit_named_actor_category",epoch=epoch,rays=refused,native_casts=16,
                    budget_exhausted=false,local_actor_excluded=false,owned_bodies_excluded=false,requested_query_preset="camera"}
            end
            if #rays==2 then f.wheel_probes+=1 elseif #rays==3 then f.tripwire_probes+=1
            elseif #rays==20 then f.peg_probes+=1 elseif #rays==4 then f.ahead_probes+=1
            elseif #rays==16 then f.landing_probes+=1
            else error("unexpected query count "..tostring(#rays)) end
            return batch(epoch,rows)
        end
        if #rays==2 then
            f.wheel_probes+=1
            for i,ray in ipairs(rays) do
                if f.clear then rows[i]={status="clear"}
                else
                    local distance=ray.from.y-ray.to.y
                    local fraction=Forces.wheel_radius/distance
                    rows[i]={status="hit",fraction=fraction,position=ray.from+(ray.to-ray.from)*fraction,
                        normal_available=true,normal=vector.create(0,1,0),surface_velocity_available=true,
                        surface_velocity=vector.create(0,0,0),motion="measured"}
                end
            end
        elseif #rays==3 then
            f.tripwire_probes+=1
            local kind=f.tripwire_kind
            if kind=="throws" then error("constructed tripwire callback failure") end
            if kind=="unread" then
                for i=1,3 do rows[i]={status="unavailable"} end
                return {status="unavailable",reason="contact_measurement_unavailable",epoch=epoch,rays=rows,
                    native_casts=0,budget_exhausted=false,local_actor_excluded=false,owned_bodies_excluded=false,
                    requested_query_preset="camera"}
            end
            for i=1,3 do rows[i]={status="clear"} end
            if kind=="hit" then
                local ray=rays[1]
                rows[1]={status="hit",fraction=.5,position=ray.from+(ray.to-ray.from)*.5,
                    normal_available=true,normal=vector.create(-1,0,0),surface_velocity_available=true,
                    surface_velocity=vector.create(0,0,0),motion="measured"}
            end
            return batch(kind=="binding_bad" and newproxy() or epoch,rows)
        elseif #rays==20 then
            f.peg_probes+=1
            for i=1,20 do rows[i]={status="clear"} end
        elseif #rays==4 then
            f.ahead_probes+=1
            for i=1,4 do rows[i]={status="clear"} end
        elseif #rays==16 then
            -- Round eighteen's landing rays (16 since amendment 2), clear as the pegs' and the faces' ahead are here.
            f.landing_probes+=1
            for i=1,16 do rows[i]={status="clear"} end
        else error("unexpected query count "..tostring(#rays)) end
        return batch(epoch,rows)
    end
    local function refresh()
        for _,r in ipairs(f.native) do
            if r.outcome=="queued" and Identity.compare(f.serial,r.produced)>=0 then r.outcome="applied" end
            if r.outcome=="applied" and not r.successor and Identity.compare(f.serial,r.produced)>0 then r.successor=copy(f.sample()) end
        end
    end
    function f.api.submit(epoch,command)
        refresh();assert(epoch==f.read.epoch,"current constructed admission")
        if f.refusal then return false,f.refusal end
        f.next_sequence=inc(f.next_sequence)
        local row={sequence=f.next_sequence,requested=f.serial,produced=inc(f.serial),outcome="queued"}
        f.rows[row.sequence]=row;f.native[#f.native+1]=row;f.commands[#f.commands+1]=copy(command)
        if f.body_model then
            f.next_packet={force={command.force.x,command.force.y,command.force.z},
                torque={command.torque.x,command.torque.y,command.torque.z},hop_impulse={0,0,0},
                impulse_id=command.impulse_id,sequence=row.sequence,requested=row.requested}
            if command.impulse then
                f.next_packet.hop_impulse={command.impulse.x,command.impulse.y,command.impulse.z}
            end
        end
        return true,nil,row.sequence
    end
    function f.api.receipt(sequence)
        refresh();local r=f.rows[sequence];assert(r,"exact retained receipt")
        local applied=r.outcome=="applied"
        return {sequence=r.sequence,requested_serial=r.requested,produced_serial=applied and r.produced or "0",
            outcome=r.outcome,force_attempted=applied,torque_attempted=applied,retained=false,quarantined=false,
            cleanup_disposition="none",successor=r.successor}
    end
    function f.api.acknowledge(sequence)
        refresh();assert(f.native[1] and f.native[1].sequence==sequence,"oldest-first acknowledgement")
        table.remove(f.native,1);return true
    end
    f.hud_calls={};f.hud_frames={};f.sdk=options.integrated_body and sdk_rows() or nil
    local entry={}
    -- As Entry does, the held view is the latest Ride status's (nil before the first, or with no held ledger).
    function entry:score_view()
        local view,issue,phase=f.ride:score_view()
        return view,issue,phase,f.latest and f.latest.held_score
    end
    function entry:status() return {phase="riding"} end -- Constructed lifecycle only.
    f.line=Line.new({log=function()end,hud={score_line=function(row)
        f.hud_calls[#f.hud_calls+1]=row and copy(row) or "nil"
        f.hud_latest=row and copy(row) or nil
        if f.sdk then f.hud_frames[#f.hud_frames+1]=f.frames end
        return true
    end}},entry)
    function f.drain_hud(available)
        -- A frame unable to enter the HUD update leaves the cached rows unchanged.
        if f.sdk and available~=false then f.sdk:step(f.hud_latest,f.frames) end
    end
    function f.tick(grounded,selection,quick)
        if f.body_model then
            f.frames+=1
            if f.started then
                -- The N request acts between N+1 and N+2, matching the
                -- existing delayed integrator in grind_ride_tests.lua.
                local packet=f.integrating
                f.body_model=World.integrate(f.body_model,packet,Forces.tuning().gravity,Forces.native_seconds)
                if packet.impulse_id then
                    f.integrated_impulses[#f.integrated_impulses+1]={id=packet.impulse_id,
                        requested=packet.requested,sequence=packet.sequence,successor=inc(f.serial)}
                end
                f.integrating=f.next_packet or {force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
                f.next_packet=nil
            end
            f.pad.buttons.right_stick=quick==true
        end
        if f.started then f.advance() end
        f.started=true;f.clear=not grounded
        f.pad.right_x=selection=="hand" and -1 or 0
        -- "back" and "forward" move the right stick alone, for a flick hop; "manual" holds it part way back.
        -- Slice 3: "crank" is both triggers with the stick straight back (the Crankflip), "no_hand" LB and RB with it
        -- back (the Suicide No Hander).
        local crank,no_hand=selection=="crank",selection=="no_hand"
        -- Part I: "invert" is LB and RB with the stick to the right (the Invert, set 2 slot 2), and a table is a pad
        -- given whole: the stick at deg degrees (0 forward, 90 right) and the shoulders and triggers it names.
        local invert=selection=="invert"
        if invert then f.pad.right_x=1 end
        f.pad.right_y=(selection=="bar" or selection=="back" or crank or no_hand) and -1 or selection=="forward" and 1
            or selection=="manual" and -.53 or 0
        f.pad.buttons.lb=selection=="bar" or selection=="hand" or no_hand or invert;f.pad.buttons.rb=no_hand or invert
        f.pad.left_trigger=crank and 1 or 0;f.pad.right_trigger=crank and 1 or 0
        if type(selection)=="table" then
            local deg=selection.deg
            f.pad.right_x=deg and math.sin(math.rad(deg)) or 0;f.pad.right_y=deg and math.cos(math.rad(deg)) or 0
            f.pad.buttons.lb,f.pad.buttons.rb=selection.lb==true,selection.rb==true
            f.pad.left_trigger,f.pad.right_trigger=selection.lt and 1 or 0,selection.rt and 1 or 0
        end
        local result=f.observe()
        f.latest=result
        f.line:step(1000/60)
        f.drain_hud()
        return result
    end
    return f
end
-- For round eighteen's walker (time_to_touch_walk_tests), as round seventeen's study took it.
Tests.fixture=fixture
local function bad_step(f,kind,grounded,selection)
    local before=f.tripwire_probes
    f.tripwire_kind=kind
    local row=f.tick(grounded,selection)
    if f.tripwire_probes==before then row=f.tick(grounded,selection) end
    assert(f.tripwire_probes==before+1,"one current tripwire attempt in bounded two-frame window")
    return row
end
local function caught(f,check)
    for _=1,4 do check(not f.tick(true).stop_requested,"known neutral ground primes actual models") end
    f.tick(false);f.tick(false,"bar")
    for _=1,50 do
        local row=f.tick(false)
        check(not row.stop_requested,"actual force/receipt path remains running")
        if row.presentation_trick and row.presentation_trick.authored_events then return row end
    end
    error("constructed authored catch did not complete")
end
local function no_release(row)
    if row.presentation_pose.barspin~=0 or row.presentation_pose.tailwhip~=0 then return false end
    for _,name in ipairs({"barspin_release","tailwhip_release","release_left_hand","release_right_hand","release_left_foot","release_right_foot"}) do
        if row.presentation_pose[name]~=nil and row.presentation_pose[name]~=0 then return false end
    end
    return true
end
function Tests.run()
    local cases,assertions=0,0
    local pipeline
    local function check(v,why) assertions+=1;assert(v,why) end
    local function case(name,fn)
        cases+=1;local ok,why=pcall(fn);if not ok then error(name..": "..tostring(why),0) end
    end
    -- The seven-Barspin ride, run with the default held ledger (held nil) or another (false: none). Each run keeps its
    -- fixture and every step's mod_score and held view for held_off_differential.
    local seven_runs={}
    local function seven(held)
        local f=fixture({integrated_body=true,held=held})
        local run={f=f,views={},held={}}
        seven_runs[#seven_runs+1]=run
        local catches,banks,phases={},{},{}
        local catch_sequences={}
        local visible_counts={1,2,3,4,5,4,5}
        local function same_ids(a,b)
            if type(a)~="table" or type(b)~="table" or #a~=#b then return false end
            for i=1,#a do if a[i]~=b[i] then return false end end
            return true
        end
        local previous_phase
        local FRAME_CEILING=900
        local function tick(selection,quick)
            check(f.frames<FRAME_CEILING,"integrated pipeline remains inside its fixed 900-frame ceiling")
            local row=f.tick(nil,selection,quick)
            run.views[#run.views+1]=copy(row.mod_score);run.held[#run.held+1]=row.held_score or false
            check(not row.stop_requested,"ordinary integrated Ride continues: "..tostring(row.issue))
            check(f.pad.buttons.a==false and f.pad.left_x==0 and f.pad.left_y==0,
                "the raw pad supplies no forward power or steering")
            local landing=f.last_landing
            local key=tostring(f.last_contact.grounded)..":"..landing.phase
            if key~=previous_phase then
                phases[#phases+1]={frame=f.frames,serial=f.last_frame.serial,
                    grounded=f.last_contact.grounded,landing_phase=landing.phase}
                previous_phase=key
            end
            for _,event in ipairs(row.presentation_trick and row.presentation_trick.authored_events or {}) do
                check(event.channel=="barspin" and event.catch_phase=="regrip_complete"
                    and event.authored_completion==true,"only the adapter's actual barspin completion is counted")
                check(not catch_sequences[event.accepted_sequence],"one completion per exact accepted command")
                catch_sequences[event.accepted_sequence]=true
                check(event.accepted_sequence==row.model_history.sequence and event.body_serial==f.last_frame.serial,
                    "completion names this actual accepted command and measured frame")
                check(not f.last_contact.grounded and landing.accepting_catches,
                    "the accepted authored completion precedes measured recontact")
                check(event.prediction_only==true and event.native_catch==false and event.native_landing==false,
                    "the completion remains authored model evidence")
                catches[#catches+1]=copy(event)
            end
            return row
        end
        for _=1,8 do tick() end
        check(f.last_contact.grounded and f.last_landing.phase=="grounded",
            "integrated body and current measured rays prime neutral ground")
        for hop=1,7 do
            local before_calls=#f.hud_calls
            local before_visible=#f.sdk.rows
            local before_request=f.hud_latest and copy(f.hud_latest) or nil
            local row=tick(nil,true)
            local command=f.commands[#f.commands]
            check(command.impulse_id==hop and command.impulse and command.impulse.y>0,
                "fresh raw R3 owns one actual admitted quick-hop impulse")
            check(f.mapping:status().hop_counter==hop,"each fresh raw R3 mints exactly its next hop identity")
            local neutral_air=0
            for _=1,120 do
                row=tick()
                if not f.last_contact.grounded and f.last_landing.accepting_catches then neutral_air+=1
                else neutral_air=0 end
                if neutral_air==2 then break end
            end
            check(neutral_air==2,"two neutral measured airborne frames precede the trick selection")
            local turned=false
            for _=1,12 do
                row=tick("bar") -- 12 fresh native-step observations, approximately .2 s held.
                check(f.pad.buttons.lb and f.pad.right_y==-1,"the real mapper receives held LB and right_y=-1")
                if row.presentation_pose.barspin<0 then turned=true end
            end
            check(turned and #catches==hop-1,"the mapped left barspin turns while the raw selection is held")
            local banked,pending=false,false
            for _=1,120 do
                row=tick()
                if row.mod_score.active and row.mod_score.tricks==1 then pending=true end
                if row.mod_score.landed_combos==hop then banked=true;break end
            end
            check(banked and pending and #catches==hop,"one real authored catch becomes pending and then banks before the next R3")
            local q=f.last_landing.quality
            check(f.last_landing.landed and q and q.available and q.qualified
                and q.settled_samples>=4 and q.settled_seconds>=.06,
                "the actual measured landing producer supplies its original settle qualification")
            check(q.scope=="measured_mod_landing_v2" and q.heading_available==false
                and q.heading_source=="not_applicable_low_tangent_speed" and q.heading_cos==nil
                and q.tangent_speed<=.1 and q.settled_peak_angular_speed<=.25,
                "all seven stationary banks use explicit unavailable heading and a measured quiet stable window")
            check(row.mod_score.banked_total==300*hop and row.mod_score.native_score==false,
                "each separate one-barspin hop banks exactly the real local 200 x1.5")
            local closed=row.mod_score.last_closed
            check(closed.outcome=="landed" and closed.points==200 and closed.score==300 and closed.tricks==1
                and closed.rows[1].accepted_sequence==catches[hop].accepted_sequence
                and closed.rows[1].state=="force_applied_observed",
                "the bank retains the exact caught command's applied-successor confirmation")
            check(f.mapping:status().pending_hop==nil and row.hop_disposition
                and row.hop_disposition.id==hop and row.hop_disposition.confirmed==true,
                "the real receipt path retires each impulse before the next fresh press")
            local hud=f.line:status()
            check(f.sdk.made==hop and #f.sdk.rows==visible_counts[hop],"each catch makes exactly one fresh SDK-model row")
            check(hud.shown and not hud.closed and not hud.hop_open and hud.points==20
                and hud.line==20*hop and math.abs(hud.multiplier-1.5)<1e-9 and hud.timer==1,
                "real ledger banks preserve the HUD base sum, ratio and timer")
            check(#hud.rows==math.min(5,hop),"visible count changes retain the logical five-catch history")
            local phase_valid,catch_ids=true,nil
            for i=before_calls+1,#f.hud_calls do
                local request=f.hud_calls[i]
                if type(request)~="table" or type(request.tricks)~="table" or type(request.trick_ids)~="table"
                    or #request.tricks~=#request.trick_ids then phase_valid=false
                else
                    local count=#request.trick_ids
                    local newest=request.trick_ids[count]
                    if newest==hop then
                        if count~=visible_counts[hop] then phase_valid=false end
                        if catch_ids==nil then catch_ids=copy(request.trick_ids)
                        elseif not same_ids(request.trick_ids,catch_ids) then phase_valid=false end
                    elseif newest==hop-1 and catch_ids==nil and before_request then
                        if count~=visible_counts[hop-1] or not same_ids(request.trick_ids,before_request.trick_ids) then phase_valid=false end
                    elseif hop==1 and count==0 and catch_ids==nil then
                        -- Before the first catch there is no previous visible identity.
                    else phase_valid=false end
                end
            end
            check(phase_valid and catch_ids~=nil and #f.sdk.rows~=before_visible,
                "each new catch changes visible count once; pending requests retain the preceding catch's count and IDs")
            -- Refresh only the real display reader. The integrated Ride/receipt/body
            -- schedule stays unchanged, and banking cannot restore a dropped tail.
            local bank_request=copy(f.hud_latest)
            f.line:step(0);f.drain_hud()
            local refreshed=f.hud_latest
            check(type(refreshed)=="table" and #refreshed.tricks==visible_counts[hop]
                and same_ids(refreshed.trick_ids,bank_request.trick_ids)
                and same_ids(refreshed.trick_ids,catch_ids) and #f.sdk.rows==visible_counts[hop] and f.sdk.made==hop,
                "bank and refresh preserve this catch's complete visible ID list and count without an extra row")
            banks[#banks+1]={frame=f.frames,serial=f.last_frame.serial,total=row.mod_score.banked_total,
                command=closed.rows[1].accepted_sequence,quality=copy(q),hud=copy(hud),fresh_rows=f.sdk.made}
        end
        for _=1,2 do tick() end
        local accepted={}
        for _,command in ipairs(f.commands) do
            if command.impulse then accepted[#accepted+1]=command.impulse_id end
        end
        check(#accepted==7 and #f.integrated_impulses==7 and #catches==7 and #banks==7 and f.sdk.made==7,
            "exactly seven admitted, delayed-integrated, caught, banked and newly displayed events")
        for i=1,7 do
            check(accepted[i]==i and f.integrated_impulses[i].id==i
                and Identity.bounded_delta(f.integrated_impulses[i].successor,f.integrated_impulses[i].requested,2)==2,
                "each exact quick-hop impulse acts once and appears only in its N+2 measured successor")
            check(f.sdk.additions[i].name=="Barspin" and f.sdk.additions[i].id==i and f.sdk.additions[i].catch_id==i,
                "all seven repeated names own distinct SDK-model row identities")
        end
        pipeline={scope="constructed_delayed_body_model_only",native_authority=false,game_evidence=false,
            initial_coast_speed=0,frames=f.frames,accepted_impulses=accepted,
            integrated_impulses=copy(f.integrated_impulses),measured_phases=phases,
            authored_catches=catches,measured_banks=banks,hud_rows=copy(f.sdk.additions)}
    end
    case("seven raw R3 barspins each reach the real ledger and a fresh HUD row",function() seven(nil) end)
    -- Case 22 of slice 1 (fails on bd2fdf1f, where the turn waited at its end for the stick to come back to the middle
    -- and failed after .12 s): LB and the stick back held for .6 s in a full R3 hop, through the real Mapping, trick
    -- adapter, measured landing and score ledger, are caught by themselves and bank.
    case("a barspin held through a full R3 hop is caught and banks",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local hop=f.tick(nil,nil,true)
        check(not hop.stop_requested and f.commands[#f.commands].impulse~=nil,"R3 pops")
        local air=0
        for _=1,20 do
            f.tick()
            air=f.last_contact.grounded and 0 or air+1
            if air==2 then break end
        end
        check(air==2,"two steps in the air")
        local quiet=f.ride:status().air_tricks
        local row
        for _=1,36 do
            row=f.tick(nil,"bar")
            check(not row.stop_requested and not f.last_contact.grounded,"held in the air")
        end
        check(rawequal(f.ride:status().air_tricks,quiet),"nothing about the flight is made before it ends")
        local banked
        for _=1,120 do
            row=f.tick()
            if row.mod_score.landed_combos==1 then banked=row;break end
        end
        check(banked~=nil and banked.mod_score.banked_total==300 and banked.mod_score.last_closed.tricks==1,
            "the held barspin banks 200 x1.5")
        local flight=banked.air_tricks.last_flight
        check(flight~=nil and flight.hop=="quick" and #flight.tricks==1 and flight.tricks[1].name=="Barspin Left"
            and flight.tricks[1].outcome=="caught" and flight.too_late==0 and flight.busy==0 and flight.mid_turn==0
            and flight.not_started==0,"the flight's record: R3, Barspin Left caught, nothing refused")
        -- The rise is from the last grounded sample, as bike_physics_tests' full_hop measures a full hop's 0.61 m;
        -- from the first air sample it read 0.56 m.
        check(flight.rise>.59 and flight.rise<.64 and flight.up>3 and flight.up<3.6 and flight.air>.65 and flight.air<.8,
            string.format("a full hop's flight: rise %.3f m, up %.3f m/s, %.3f s",flight.rise,flight.up,flight.air))
        local counts=banked.model.accepted_barspin.counts
        check(counts.started_barspin==1 and counts.caught_barspin==1 and counts.scored_barspin==1,"the adapter's counts")
        check(banked.air_tricks.input.committed==1 and banked.air_tricks.input.fired==1,"Input's counts, from Mapping")
        f.ride:stop("constructed held barspin cleanup")
    end)
    -- The fix pass of slice 1: a flick hop's kind and strength reach the flight's record, through the real Mapping
    -- and Ride. Only R3 was covered, so a record that dropped the flick's strength passed every case.
    case("a quick flick hop's record names the flick and its strength",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        f.tick(nil,"back");f.tick(nil,"back")
        f.tick(nil,"forward")
        check(f.commands[#f.commands].impulse~=nil,"the flick pops")
        local flight
        for _=1,120 do
            local row=f.tick()
            check(not row.stop_requested,"the ride goes on")
            flight=row.air_tricks and row.air_tricks.last_flight
            if flight then break end
        end
        check(flight~=nil and flight.hop=="flick" and type(flight.hop_strength)=="number"
            and math.abs(flight.hop_strength-.6)<1e-6 and #flight.tricks==0,
            "the record: a flick at the least strength, 0.6, and no trick: "..tostring(flight and flight.hop_strength))
        check(flight.rise>.15 and flight.rise<.3,string.format("the least flick rises about 0.21 m: %.3f",flight.rise))
        f.ride:stop("constructed flick record cleanup")
    end)
    -- Slice 2: the record's new fields through the real Mapping and Ride. A trick put on with the pop (input.lua
    -- trick_early_seconds), a manual pulled into in the air (live on the touchdown), and R3 pressed five steps before
    -- a touch (hop_early_seconds), each its own flight; the adapter's released reads 0 where it has no such count.
    case("slice 2's flight record: an early trick, a landing manual and an early hop",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local last
        -- Ticks pad(i) from the pop (i=1) until 60 ticks after the first touch; returns that touch's tick and the new
        -- flight records in order.
        local function fly(pad)
            local air,touch,records=false,nil,{}
            for i=1,200 do
                local selection,quick=pad(i)
                local row=f.tick(nil,selection,quick)
                check(not row.stop_requested,"the ride goes on at tick "..i)
                if not f.last_contact.grounded then air=true elseif air and not touch then touch=i end
                local flight=row.air_tricks and row.air_tricks.last_flight
                if flight and not rawequal(flight,last) then last=flight;records[#records+1]=flight end
                if touch and i>=touch+60 and #records>0 and f.last_contact.grounded then break end
            end
            return touch,records
        end
        local _,a=fly(function(i) if i==1 then return "bar",true end return i<=6 and "bar" or nil end)
        check(#a==1 and a[1].hop=="quick" and a[1].early==1 and #a[1].tricks==1 and a[1].tricks[1].name=="Barspin Left"
            and a[1].hop_early==0 and a[1].land_manual==0 and a[1].released==0,
            "LB and the stick with R3: a Barspin Left counted early: "..#a.." "..tostring(a[1] and a[1].early).." "
            ..tostring(a[1] and a[1].hop_early).." "..tostring(a[1] and a[1].land_manual).." "..tostring(a[1] and a[1].released))
        local touch,b=fly(function(i)
            if i==1 then return nil,true end
            return i>=20 and i<=60 and "manual" or nil
        end)
        check(touch and #b==1 and b[1].land_manual==1 and b[1].early==0 and b[1].hop_early==0 and #b[1].tricks==0,
            "the stick part way back in the air lands into the manual: "..tostring(b[1] and b[1].land_manual))
        local _,c=fly(function(i) return nil,i==1 or i==touch-5 end)
        check(#c==2 and c[1].hop_early==0 and c[2].hop=="quick" and type(c[2].hop_early)=="number"
            and c[2].hop_early>.07 and c[2].hop_early<.1 and c[2].land_manual==0 and c[2].early==0,
            "R3 five steps before the touch: a second flight from an early hop: "..#c.." "..tostring(c[2] and c[2].hop_early))
        check(c[2].rise>.5 and c[2].up>3,string.format("the early hop is a full one: rise %.3f m, up %.3f m/s",c[2].rise,c[2].up))
        f.ride:stop("constructed slice 2 record cleanup")
    end)
    -- Slice 2's integration: the adapter's released count and its "late" outcome (trick_adapter.lua NEED.let_go and
    -- the touch's re-grip mark) through the real Mapping, Ride and integrated body. Flies one R3 hop with pad(air)
    -- on each tick, air counting the steps in the air so far; push, if given, takes push[2] m/s off the upward speed
    -- before air step push[1], a test stand-in for touching down on something higher than the take-off predicts.
    -- Returns the touch's air step count, the flight's record and the last Ride row.
    -- each, if given (slice 3), is called with every row and the air count after it.
    local function slice2_fly(f,pad,push,each)
        local air,steps,record,row=0,nil,nil,nil
        local before=f.ride:status().air_tricks
        local last=before and before.last_flight
        for i=1,200 do
            if push and air==push[1] then
                local v=f.body_model.linear_velocity
                f.body_model.linear_velocity={v[1],v[2]-push[2],v[3]}
            end
            row=f.tick(nil,pad(air),i==1)
            if not f.last_contact.grounded then air+=1 elseif air>0 and not steps then steps=air end
            if each then each(row,air) end
            local flight=row.air_tricks and row.air_tricks.last_flight
            if flight and not rawequal(flight,last) then last=flight;record=flight end
            if steps and air>0 and i>=steps+60 then break end
        end
        return steps,record,row
    end
    case("a one hander held into the touch on a real hop lets go by itself, is done and counted released",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        -- Held from 18 steps up, as the game's 3 of 3 cut launches, and on past the touch.
        local steps,r,row=slice2_fly(f,function(air) return air>=18 and air<70 and "hand" or nil end)
        check(steps and steps>=44 and steps<=45 and not row.stop_requested,"a full R3 hop: "..tostring(steps))
        check(r~=nil and r.released==1 and #r.tricks==1 and r.tricks[1].name=="One Hander Left" and r.tricks[1].outcome=="done",
            "the record: One Hander Left done, released 1: "..tostring(r and r.released).." "
            ..tostring(r and r.tricks[1] and r.tricks[1].outcome))
        local c=row.model.accepted_barspin.counts
        check(c.started_one_hander==1 and c.scored_one_hander==1 and c.released==1,"the adapter's counts")
        f.ride:stop("constructed released pose cleanup")
    end)
    case("a barspin whose re-grip the touch cut reaches the record as late",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local function bar(air) return air>=20 and air<22 and "bar" or nil end
        local steps,r=slice2_fly(f,bar)
        check(steps==45 and r~=nil and #r.tricks==1 and r.tricks[1].outcome=="caught",
            "unpushed, the bar picked 20 steps up is caught in the air: "..tostring(steps).." "
            ..tostring(r and r.tricks[1] and r.tricks[1].outcome))
        -- Round eighteen: half a metre a second off at step 24 lands it on step 43. Until round seventeen that was
        -- inside the 4-step re-grip the flat rule gave, and the record said late; the landing rays now follow the
        -- pushed path on the steps after the push, the re-grip is cut to fit, and the turn is caught and scores.
        local early,seen,row=slice2_fly(f,bar,{24,.5})
        check(early==43 and seen~=nil and not rawequal(seen,r) and #seen.tricks==1 and seen.tricks[1].name=="Barspin Left"
            and seen.tricks[1].outcome=="caught","the push the rays see is caught: "..tostring(early).." "
            ..tostring(seen and seen.tricks[1] and seen.tricks[1].outcome))
        local c=row.model.accepted_barspin.counts
        check(c.caught_barspin==2 and c.scored_barspin==2 and not row.stop_requested,"caught twice, scored twice")
        -- Two metres a second off at step 41, after the turn came round and its re-grip was set, lands it on step 42:
        -- no ray can see that in time, the touch cuts the re-grip, and the late path still reaches the record.
        local cut,late
        cut,late,row=slice2_fly(f,bar,{41,2})
        check(cut==42 and late~=nil and not rawequal(late,seen) and #late.tricks==1 and late.tricks[1].name=="Barspin Left"
            and late.tricks[1].outcome=="late","the touch cut the re-grip: the record says late, the Core's \"caught late\": "
            ..tostring(cut).." "..tostring(late and late.tricks[1] and late.tricks[1].outcome))
        c=row.model.accepted_barspin.counts
        check(c.caught_barspin==3 and c.scored_barspin==2 and not row.stop_requested,"caught three times, scored twice")
        f.ride:stop("constructed late barspin cleanup")
    end)
    -- Slice 3 (round 17): the Crankflip and the Suicide No Hander from the pad's chord to the Core's flight line, through
    -- the real Input, Mapping, trick adapter, Ride, integrated body, measured landing and score ledger, and the unchanged
    -- Core's pose step (onto the real mounted_pose) and flight line (one_hander_integration_tests' constructed Core).
    local Core=require("./one_hander_integration_tests").core_fixture
    -- Round eighteen: the Core writes the landing line after each flight line of a record that carries the landing
    -- rays' counts. These cases read the flight lines, whose text is unchanged.
    local function flight_lines(k)
        local out={}
        for _,line in ipairs(k.logs) do if line:sub(1,20)~="[BMX] Landing rays: " then out[#out+1]=line end end
        return out
    end
    local MP=require("./mounted_pose")
    local TARGET_NAMES={"left_hand_target","right_hand_target","left_foot_target","right_foot_target"}
    local function at_rest(pose)
        if pose.crankflip~=nil then return false end
        for _,name in ipairs(TARGET_NAMES) do if pose[name]~=nil then return false end end
        for _,name in ipairs({"barspin_release","tailwhip_release","release_left_hand","release_right_hand","release_left_foot","release_right_foot"}) do
            if pose[name]~=nil then return false end
        end
        return pose.barspin==0 and pose.tailwhip==0
    end
    local REFUSED="; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; "
        .."mid-turn touch 0"
    -- crank: the Crankflip's feet go to 'hover' and its cranks turn; otherwise the No Hander's hands go 'behind'.
    local TRICKS={crank={channel="crankflip",id=54,record="Crankflip",outcome="caught",score="Crankflip",
            started="started_crankflip",scored="scored_crankflip",kind="authored_channel_catch"},
        no_hand={channel="no_hander",id=24,record="Suicide",outcome="done",score="Suicide No Hander",
            started="started_no_hander",scored="scored_no_hander",kind="authored_pose_recovery"}}
    -- The pose's fields on a row while a trick may run: the limbs are named exactly while they are let go, by the
    -- trick's own name, and nothing else is let go or turned. Returns whether the trick showed on this row.
    local function trick_pose(selection,p)
        local feet=selection=="crank"
        local own,other=feet and "foot" or "hand",feet and "hand" or "foot"
        local name=feet and "hover" or "behind"
        local left,right=p["release_left_"..own],p["release_right_"..own]
        check(p.barspin==0 and p.tailwhip==0 and p.barspin_release==nil and p.tailwhip_release==nil
            and p["release_left_"..other]==nil and p["release_right_"..other]==nil
            and p["left_"..other.."_target"]==nil and p["right_"..other.."_target"]==nil,
            selection..": only the trick's own limbs are let go")
        check(left==right and (p["left_"..own.."_target"]==(left and name or nil))
            and (p["right_"..own.."_target"]==(right and name or nil)),
            selection..": both limbs together, named '"..name.."' exactly while let go: "..tostring(left).." "
            ..tostring(p["left_"..own.."_target"]))
        check(p.crankflip==nil or feet and type(p.crankflip)=="number" and p.crankflip~=0 and math.abs(p.crankflip)<=math.pi,
            selection..": the cranks turn only in a Crankflip, within -pi..pi: "..tostring(p.crankflip))
        return left~=nil or p.crankflip~=nil
    end
    local function new_trick(selection)
        local t=TRICKS[selection]
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local events,sequences,shown,mid,turned={},{},0,nil,false
        local steps,r,row=slice2_fly(f,function(air) return air>=18 and air<20 and selection or nil end,nil,function(row)
            check(not row.stop_requested,"the ride goes on: "..tostring(row.issue))
            local p=row.presentation_pose
            if trick_pose(selection,p) then
                shown+=1
                if p.crankflip then turned=true end
                if not mid and (selection=="no_hand" and p.release_left_hand==1 or p.crankflip and p.left_foot_target) then mid=p end
            end
            for _,e in ipairs(row.presentation_trick and row.presentation_trick.authored_events or {}) do
                if not sequences[e.accepted_sequence] then sequences[e.accepted_sequence]=true;events[#events+1]=e end
            end
        end)
        check(steps and steps>=44 and steps<=45,selection..": a full R3 hop: "..tostring(steps))
        check(#events==1 and events[1].channel==t.channel and events[1].kind==t.kind and events[1].movement_id==t.id
            and (selection=="crank" and events[1].direction==-1 or selection=="no_hand" and events[1].side=="both"
                and events[1].direction==nil),selection..": one authored event on its own channel: "..#events)
        check(shown>=18 and mid~=nil and (selection=="no_hand" or turned),selection..": the trick shows on "..shown.." rows")
        check(at_rest(row.presentation_pose),selection..": at rest after it: no crankflip, no name, no release")
        check(r~=nil and r.hop=="quick" and #r.tricks==1 and r.tricks[1].id==t.id and r.tricks[1].name==t.record
            and r.tricks[1].outcome==t.outcome and r.not_started==0 and r.too_late==0 and r.busy==0 and r.unbuilt==0
            and r.mid_turn==0,selection..": the record: "..tostring(r and r.tricks[1] and r.tricks[1].name).." "
            ..tostring(r and r.tricks[1] and r.tricks[1].outcome).." not started "..tostring(r and r.not_started))
        check(r.hop_give_back==0 and math.abs(r.takeoff_pitch)<1,
            string.format("%s: a first hop on the flat gets nothing back and takes off level: %s, %s",selection,
                tostring(r.hop_give_back),tostring(r.takeoff_pitch)))
        local banked
        for _=1,120 do
            if row.mod_score.landed_combos==1 then banked=row;break end
            row=f.tick()
        end
        check(banked~=nil and banked.mod_score.banked_total==300 and banked.mod_score.last_closed.tricks==1
            and banked.mod_score.last_closed.rows[1].channel==t.channel and banked.mod_score.last_closed.rows[1].name==t.score,
            selection..": scored once, 200 x1.5, as '"..t.score.."'")
        local c=banked.model.accepted_barspin.counts
        check(c[t.started]==1 and c[t.scored]==1 and (selection=="no_hand" or c.caught_crankflip==1),selection..": the adapter's counts")
        -- The unchanged Core: the line, and the pose step onto the real mounted_pose during and after the trick.
        local k=Core(true,{log=true});k.start()
        k.air_tricks=table.freeze({last_flight=r});k.tick(17)
        local want=string.format("[BMX] Air %.2f s, rise %.2f m, up %.2f m/s, hop R3: %s at %.2f s %s",r.air,r.rise,r.up,
            t.record,r.tricks[1].at,t.outcome)..REFUSED
        local logs=flight_lines(k)
        check(#logs==1 and logs[1]==want,selection..": the flight line: "..tostring(logs[1]))
        k.presented_pose=mid;k.pose_input=nil;k.tick(17)
        local a=k.pose_input.articulation
        check(a.crankflip==(mid.crankflip or 0) and a.left_foot_target==mid.left_foot_target
            and a.right_foot_target==mid.right_foot_target and a.left_hand_target==mid.left_hand_target
            and a.right_hand_target==mid.right_hand_target,selection..": Core passes the turn and the names on")
        local posed,why=MP.compose(k.pose_input)
        check(posed~=nil,selection..": the real pose takes them: "..tostring(why))
        k.presented_pose=row.presentation_pose;k.pose_input=nil;k.tick(17)
        a=k.pose_input.articulation
        check(a.crankflip==0 and a.left_foot_target==nil and a.right_foot_target==nil and a.left_hand_target==nil
            and a.right_hand_target==nil and MP.compose(k.pose_input)~=nil,selection..": and at rest after it")
        k.core:request_stop("constructed slice 3 Core cleanup")
        f.ride:stop("constructed slice 3 trick cleanup")
    end
    case("a crankflip on a full R3 hop: the chord to the flight line, one score, the pose during and after",function()
        new_trick("crank")
    end)
    case("a no hander on a full R3 hop: the chord to the flight line, one score, the pose during and after",function()
        new_trick("no_hand")
    end)
    -- A stop in the middle of either trick (Ride's stop clears), and support lost in the middle (the adapter's
    -- invalidate_support and Ride's clear beside it), leave crankflip 0, no target name and no release, and score nothing.
    case("a stop or lost support in the middle of a crankflip or a no hander leaves the pose at rest",function()
        for _,selection in ipairs({"crank","no_hand"}) do
            local f=fixture({integrated_body=true})
            for _=1,8 do f.tick() end
            local row,air=nil,0
            for i=1,60 do
                row=f.tick(nil,air>=18 and air<20 and selection or nil,i==1)
                if not f.last_contact.grounded then air+=1 end
                if air==27 then break end
            end
            local p=row.presentation_pose
            check(air==27 and trick_pose(selection,p) and (selection=="no_hand" and p.left_hand_target=="behind"
                or p.crankflip~=nil and p.left_foot_target=="hover"),selection..": in the middle of the trick at air step 27")
            local commands=#f.commands
            local stopped=f.ride:stop("constructed mid-trick stop")
            check(stopped.stop_requested and stopped.presentation_trick==nil and at_rest(stopped.presentation_pose)
                and #f.commands==commands and stopped.mod_score.banked_total==0,
                selection..": the stop leaves crankflip 0, no target name, no release and no score")
            local k=Core(true);k.start();k.presented_pose=stopped.presentation_pose;k.tick(17)
            local a=k.pose_input.articulation
            check(a.crankflip==0 and a.left_foot_target==nil and a.right_foot_target==nil and a.left_hand_target==nil
                and a.right_hand_target==nil and a.release_left_foot==0 and a.release_left_hand==0,
                selection..": the Core draws the stopped rider at rest")
            k.core:request_stop("constructed mid-trick Core cleanup")
            -- Lost support: the constructed actor tripwire hits in the middle of the trick, with no command admitted.
            local g=fixture();g.tick(true);g.tick(false);g.tick(false,selection);g.tick(false,selection)
            local turning
            for _=1,8 do turning=g.tick(false) end
            check(not turning.stop_requested and trick_pose(selection,turning.presentation_pose)
                and (turning.presentation_pose.crankflip~=nil or turning.presentation_pose.left_hand_target~=nil),
                selection..": the trick runs in the constructed air")
            g.refusal="force_pipeline_full"
            local lost=bad_step(g,"hit",false)
            check(not lost.stop_requested and lost.presentation_trick==nil and at_rest(lost.presentation_pose)
                and lost.model.accepted_barspin.counts.invalidated>=1,
                selection..": lost support leaves crankflip 0, no target name and no release")
            g.refusal=nil;g.tripwire_kind="clear"
            for _=1,30 do
                local later=g.tick(false)
                check(not later.stop_requested and at_rest(later.presentation_pose) and not later.mod_score.active
                    and later.mod_score.banked_total==0,selection..": nothing comes back in the same air")
            end
            g.ride:stop("constructed lost support cleanup")
        end
    end)
    -- Part I (round 17): the Invert from the pad's chord to the Core's flight line, through the real Input, Mapping,
    -- trick adapter, Ride, integrated body, measured landing and score ledger, and the Core's pose step and parked bike.
    -- The user allowed the drawn roll in the air only ("Yes, in the air"): on every grounded row the pose has none.
    local Visual=require("./bike_visual")
    local BG=require("./bike_geometry")
    local function apply(m,p)
        return {m[1]*p[1]+m[5]*p[2]+m[9]*p[3]+m[13],m[2]*p[1]+m[6]*p[2]+m[10]*p[3]+m[14],m[3]*p[1]+m[7]*p[2]+m[11]*p[3]+m[15]}
    end
    local function apart(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
    local function qmul(a,b)
        return {a[4]*b[1]+a[1]*b[4]+a[2]*b[3]-a[3]*b[2],a[4]*b[2]-a[1]*b[3]+a[2]*b[4]+a[3]*b[1],
            a[4]*b[3]+a[1]*b[2]-a[2]*b[1]+a[3]*b[4],a[4]*b[4]-a[1]*b[1]-a[2]*b[2]-a[3]*b[3]}
    end
    -- The Invert's phase n steps after its pick on a tap, as trick_adapter.lua's INVERT gives it: the entry's smoothstep
    -- over .19 s, full on the 12th step and held one more (the least hold), then the recovery's over .14 s, upright on
    -- the 22nd.
    local function smooth(x) x=math.clamp(x,0,1);return x*x*(3-2*x) end
    local function invert_phase(n)
        local h=Forces.native_seconds
        if n<=13 then return smooth(n*h/.19) end
        return 1-smooth((n-13)*h/.14)
    end
    case("an invert on a full R3 hop: the chord to the flight line, one score, the drawn roll step by step",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local events,sequences,rolled,grounded,mid={},{},{},0,nil
        local steps,r,row=slice2_fly(f,function(air) return air>=18 and air<20 and "invert" or nil end,nil,function(row,air)
            check(not row.stop_requested,"the ride goes on: "..tostring(row.issue))
            local p=row.presentation_pose
            check(at_rest(p),"the Invert lets nothing go and turns nothing")
            if f.last_contact.grounded then
                grounded+=1
                check(p.trick_roll==nil,"on the ground the drawing is the physics: "..tostring(p.trick_roll))
            end
            if p.trick_roll~=nil then
                local t=row.presentation_trick
                check(t and t.accepted_sequence==row.model_history.sequence and t.visual_targets.trick_roll==p.trick_roll,
                    "the pose's roll is the adapter's target of this accepted step")
                rolled[#rolled+1]={roll=p.trick_roll,air=air}
                if p.trick_roll==math.pi/2 and not mid then mid=p end
            end
            for _,e in ipairs(row.presentation_trick and row.presentation_trick.authored_events or {}) do
                if not sequences[e.accepted_sequence] then sequences[e.accepted_sequence]=true;events[#events+1]=e end
            end
        end)
        check(steps and steps>=44 and steps<=45,"a full R3 hop: "..tostring(steps))
        check(grounded>=60,"rows on the ground after the landing: "..grounded)
        -- Rolled on 21 rows in a row: the entry's 12, one held at full and 8 of recovery, the pick's step and the 22nd
        -- upright. On each, pi/2 times the adapter's phase.
        check(#rolled==21,"rolled on 21 rows: "..#rolled)
        for n,at in ipairs(rolled) do
            check(at.air==rolled[1].air+n-1,"on consecutive air steps")
            check(math.abs(at.roll-math.pi/2*invert_phase(n))<1e-12,
                string.format("step %d after the pick: %.15f, pi/2 times %.15f",n,at.roll,invert_phase(n)))
        end
        check(rolled[12].roll==math.pi/2 and rolled[13].roll==math.pi/2 and rolled[14].roll<math.pi/2,
            "full on the 12th and held on the 13th")
        check(rolled[#rolled].air<steps,"upright before the touch")
        check(#events==1 and events[1].channel=="invert" and events[1].kind=="authored_pose_recovery"
            and events[1].movement_id==22 and events[1].side=="both" and events[1].direction==nil,
            "one authored event on its own channel: "..#events)
        check(r~=nil and r.hop=="quick" and #r.tricks==1 and r.tricks[1].id==22 and r.tricks[1].name=="Invert"
            and r.tricks[1].outcome=="done" and r.not_started==0 and r.too_late==0 and r.busy==0 and r.unbuilt==0
            and r.mid_turn==0 and r.invalidated==0,"the record: "..tostring(r and r.tricks[1] and r.tricks[1].name).." "
            ..tostring(r and r.tricks[1] and r.tricks[1].outcome).." not started "..tostring(r and r.not_started))
        local banked
        for _=1,120 do
            if row.mod_score.landed_combos==1 then banked=row;break end
            row=f.tick()
        end
        check(banked~=nil and banked.mod_score.banked_total==300 and banked.mod_score.last_closed.tricks==1
            and banked.mod_score.last_closed.rows[1].channel=="invert" and banked.mod_score.last_closed.rows[1].name=="Invert",
            "scored once, 200 x1.5, as 'Invert'")
        local c=banked.model.accepted_barspin.counts
        check(c.started_invert==1 and c.scored_invert==1,"the adapter's counts")
        local k=Core(true,{log=true});k.start()
        k.air_tricks=table.freeze({last_flight=r});k.tick(17)
        local want=string.format("[BMX] Air %.2f s, rise %.2f m, up %.2f m/s, hop R3: Invert at %.2f s done",r.air,r.rise,r.up,
            r.tricks[1].at)..REFUSED
        local logs=flight_lines(k)
        check(#logs==1 and logs[1]==want,"the flight line: "..tostring(logs[1]))
        -- The Core's pose step on a body far from the origin, turned: the rider is posed on the rolled frame, a table
        -- of doubles from bike_visual's trick_frame on the same body numbers, and the grips and pedals are where the
        -- follow visual draws the bars and pedals.
        check(mid~=nil,"a row at full roll")
        local yaw,pitch=math.rad(37)/2,math.rad(-8)/2
        k.body_position=vector.create(412.25,3.5,-903.75)
        k.body_rotation=qmul({0,math.sin(yaw),0,math.cos(yaw)},{math.sin(pitch),0,0,math.cos(pitch)})
        k.presented_pose=mid;k.pose_input=nil;k.tick(17)
        local bike,sample=k.pose_input.bike,k.body_sample
        check(type(bike.center_of_mass)=="table" and type(bike.rotation)=="table" and not rawequal(bike.rotation,sample.rotation),
            "rolled, the poser's frame is a fresh table of doubles")
        local q=sample.rotation
        local n=math.sqrt(q[1]^2+q[2]^2+q[3]^2+q[4]^2)
        local com,rot=Visual.trick_frame({sample.position.x,sample.position.y,sample.position.z},{q[1]/n,q[2]/n,q[3]/n,q[4]/n},mid)
        for i=1,3 do check(bike.center_of_mass[i]==com[i],"trick_frame's centre of mass, "..i) end
        for i=1,4 do check(bike.rotation[i]==rot[i],"trick_frame's rotation, "..i) end
        local plan,why=MP.compose(k.pose_input)
        check(plan~=nil,"the real pose takes the rolled frame: "..tostring(why))
        local drawn=assert(Visual.from_sample(sample,mid))
        local upright_pose=table.clone(mid);upright_pose.trick_roll=nil
        local upright=assert(Visual.from_sample(sample,upright_pose))
        local worst=0
        for i,grip in ipairs({BG.left_grip,BG.right_grip}) do
            worst=math.max(worst,apart(plan.targets.grips[i],apply(drawn[6],grip)),
                apart(plan.targets.spindles[i],apply(drawn[6+i],BG.pedals[i])))
            check(apart(apply(drawn[6],grip),apply(upright[6],grip))>.3,"the drawn bars are laid over")
        end
        check(worst<=1e-9,string.format("the grips and pedals are on the drawn bars and pedals: %.3g m",worst))
        -- Why doubles: the same frame put in a vector (single floats) misses the bars at 900 m from the origin.
        local single=MP.compose({bike={center_of_mass=vector.create(com[1],com[2],com[3]),rotation=rot},
            articulation=k.pose_input.articulation})
        check(apart(single.targets.grips[1],apply(drawn[6],BG.left_grip))>1e-9,"a vector frame would miss by more")
        -- With no roll the Core passes the body's very position and rotation, as it always has.
        k.presented_pose=row.presentation_pose;k.pose_input=nil;k.tick(17)
        check(k.pose_input.bike.center_of_mass==k.body_sample.position and rawequal(k.pose_input.bike.rotation,k.body_sample.rotation),
            "upright, the body's own objects")
        k.core:request_stop("constructed Invert Core cleanup")
        f.ride:stop("constructed Invert cleanup")
    end)
    -- A stop in the middle of the Invert (Ride's stop clear) and support lost in the middle (the adapter's
    -- invalidate_support and Ride's clear beside it) leave no roll and score nothing; the parked bike's first frame,
    -- drawn from the last pose the follow visual drew, is upright (bike_runtime_core.lua, the parked leave).
    case("a stop or lost support in the middle of an invert leaves no roll, and the parked bike is drawn upright",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local row,air=nil,0
        for i=1,60 do
            row=f.tick(nil,air>=18 and air<20 and "invert" or nil,i==1)
            if not f.last_contact.grounded then air+=1 end
            if air==27 then break end
        end
        local p=row.presentation_pose
        check(air==27 and (p.trick_roll or 0)>.5 and at_rest(p),"rolled in the middle of the Invert at air step 27: "
            ..tostring(p.trick_roll))
        local commands=#f.commands
        local stopped=f.ride:stop("constructed mid-trick stop")
        check(stopped.stop_requested and stopped.presentation_trick==nil and stopped.presentation_pose.trick_roll==nil
            and at_rest(stopped.presentation_pose) and #f.commands==commands and stopped.mod_score.banked_total==0,
            "the stop leaves no roll and no score")
        local left
        local parked={leave=function(_,sample,pose) left={sample=sample,pose=pose};return true end}
        local k=Core(true,{parked_bike=parked});k.start()
        k.presented_pose=p;k.tick(17)
        k.core:request_stop("constructed mid-Invert Core stop")
        local ticks=0
        while not left and ticks<10 do k.tick(17);ticks+=1 end
        check(left~=nil,"the parked bike is left: "..ticks.." "..tostring(k.T.phase).." "..tostring(k.T.completed_ack).." "..tostring(k.T.published_seen))
        check(left.pose~=nil and left.pose.trick_roll==nil,"the parked bike's first frame has no roll: "..tostring(left.pose and left.pose.trick_roll))
        local kept=table.clone(p);kept.trick_roll=nil
        for key,value in pairs(kept) do check(left.pose[key]==value,"and is the last drawn pose otherwise: "..key) end
        local a,b=assert(Visual.from_sample(left.sample,left.pose)),assert(Visual.from_sample(left.sample,kept))
        for part=1,8 do for i=1,16 do check(a[part][i]==b[part][i],"drawn upright") end end
        check(p.trick_roll~=nil,"the drawn pose itself is not changed")
        -- Lost support: the constructed actor tripwire hits in the middle of the Invert, with no command admitted.
        local g=fixture();g.tick(true);g.tick(false);g.tick(false,"invert");g.tick(false,"invert")
        local turning
        for _=1,8 do turning=g.tick(false) end
        check(not turning.stop_requested and (turning.presentation_pose.trick_roll or 0)>.5,"the Invert runs in the constructed air")
        g.refusal="force_pipeline_full"
        local lost=bad_step(g,"hit",false)
        check(not lost.stop_requested and lost.presentation_trick==nil and lost.presentation_pose.trick_roll==nil
            and at_rest(lost.presentation_pose) and lost.model.accepted_barspin.counts.invalidated>=1,
            "lost support leaves no roll: "..tostring(lost.presentation_pose.trick_roll))
        g.refusal=nil;g.tripwire_kind="clear"
        for _=1,30 do
            local later=g.tick(false)
            check(not later.stop_requested and later.presentation_pose.trick_roll==nil and not later.mod_score.active
                and later.mod_score.banked_total==0,"nothing comes back in the same air")
        end
        g.ride:stop("constructed lost support cleanup")
    end)
    -- F1 (part I): the landing's give-back window is 8 updates (input.lua LANDING_GIVE_BACK_UPDATES). R3 on the
    -- sixth grounded update after a landing still gets back the little the landing has not taken out, and the line
    -- says so; on the ninth it gets nothing. On 1ab6e55d's window of 4 the sixth got nothing.
    case("an R3 on the sixth grounded update after a landing still gets speed back, and the ninth none",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local last
        local function fly(quick)
            local air,touch,records=false,nil,{}
            for i=1,200 do
                local row=f.tick(nil,nil,quick(i))
                check(not row.stop_requested,"the ride goes on at tick "..i)
                if not f.last_contact.grounded then air=true elseif air and not touch then touch=i end
                local flight=row.air_tricks and row.air_tricks.last_flight
                if flight and not rawequal(flight,last) then last=flight;records[#records+1]=flight end
                if touch and i>=touch+60 and #records>0 and f.last_contact.grounded then break end
            end
            return touch,records
        end
        -- The touch's tick is the landing's first grounded update (the second, touch + 1, got 0.0844 back in the case
        -- above, coder P's update 2).
        local touch=fly(function(i) return i==1 end)
        local k=Core(true,{log=true});k.start()
        for _,update in ipairs({6,9}) do
            local _,b=fly(function(i) return i==1 or i==touch+update-1 end)
            local second=b[2]
            check(#b==2 and second.hop=="quick" and (second.hop_early or 0)==0,update..": a second flight from the second R3")
            local back=second.hop_give_back
            k.air_tricks=table.freeze({last_flight=second});k.tick(17)
            local logs=flight_lines(k)
            local line=logs[#logs]
            if update==6 then
                check(type(back)=="number" and back>.005 and back<.05 and second.up>=3.37 and second.up<=3.40,
                    string.format("update 6: %.4f m/s back, up %.4f m/s",back or -1,second.up or -1))
                check(line:find(string.format("hop R3, back %.2f m/s: no trick",back),1,true)~=nil,"update 6: the line: "..line)
            else
                check(back==0 and second.up>=3.35,string.format("update 9: nothing back, up %.4f m/s",second.up or -1))
                check(line:find("hop R3: no trick",1,true)~=nil,"update 9: the line: "..line)
            end
        end
        k.core:request_stop("constructed window Core cleanup")
        f.ride:stop("constructed window cleanup")
    end)
    -- F2 (part I): LT+RT with the stick read in the back cell for a step or two on its way to a back diagonal picks
    -- the Tailwhip, as it did at 7d6fb151, because the Crankflip waits two steps; held straight back it is the
    -- Crankflip. Through the real pipeline to the Core's flight line.
    case("LT+RT with the stick through the back cell to a back diagonal is a Tailwhip, and held back a Crankflip",function()
        local Catalog=require("./catalog")
        local k=Core(true,{log=true});k.start()
        local runs={{135,1,52},{135,2,52},{225,1,56},{225,2,56},{180,6,54}}
        for _,run in ipairs(runs) do
            local to,k_steps,id=run[1],run[2],run[3]
            local f=fixture({integrated_body=true})
            for _=1,8 do f.tick() end
            local steps,r=slice2_fly(f,function(air)
                if air>=18 and air<18+k_steps then return {deg=180,lt=true,rt=true} end
                if air>=18+k_steps and air<21+k_steps then return {deg=to,lt=true,rt=true} end
                return nil
            end)
            local what=string.format("180 for %d then %d",k_steps,to)
            check(steps and steps>=44 and steps<=45,what..": a full R3 hop")
            check(r~=nil and #r.tricks==1 and r.tricks[1].id==id and r.tricks[1].name==Catalog.name(id)
                and r.tricks[1].outcome=="caught" and r.not_started==0,
                what..": "..tostring(r and r.tricks[1] and r.tricks[1].name).." "..tostring(r and r.tricks[1] and r.tricks[1].outcome))
            k.air_tricks=table.freeze({last_flight=r});k.tick(17)
            local logs=flight_lines(k)
            check(logs[#logs]:find(string.format("hop R3: %s at %.2f s caught;",Catalog.name(id),r.tricks[1].at),1,true)~=nil,
                what..": the line: "..tostring(logs[#logs]))
            f.ride:stop("constructed curved flick cleanup")
        end
        k.core:request_stop("constructed curved flick Core cleanup")
    end)
    -- Part P through Ride: an early R3 hop, and one on the second grounded update after the landing, get back the speed
    -- the landing had not yet taken out (forces.lua hop_give_back), and the flight record and the Core's line say so.
    case("an early and a landing R3 hop get speed back, and the line says how much",function()
        local f=fixture({integrated_body=true})
        for _=1,8 do f.tick() end
        local last
        local function fly(quick)
            local air,touch,records=false,nil,{}
            for i=1,200 do
                local row=f.tick(nil,nil,quick(i))
                check(not row.stop_requested,"the ride goes on at tick "..i)
                if not f.last_contact.grounded then air=true elseif air and not touch then touch=i end
                local flight=row.air_tricks and row.air_tricks.last_flight
                if flight and not rawequal(flight,last) then last=flight;records[#records+1]=flight end
                if touch and i>=touch+60 and #records>0 and f.last_contact.grounded then break end
            end
            return touch,records
        end
        local touch,a=fly(function(i) return i==1 end)
        check(touch and #a==1 and a[1].hop_give_back==0,"the first hop from rest gets nothing back")
        local k=Core(true,{log=true});k.start()
        for _,row in ipairs({{-5,"early"},{1,"landing"}}) do
            local _,b=fly(function(i) return i==1 or i==touch+row[1] end)
            local second=b[2]
            check(#b==2 and second.hop=="quick" and (row[2]=="early")==((second.hop_early or 0)>0),
                row[2]..": a second flight from the second R3")
            local back=second.hop_give_back
            -- Measured here 2026-11-28: early 0.2644 back, the second update 0.0844, both taking off at 3.3867 m/s,
            -- as coder P's delayed pipeline in two_hop_landing_tests; a hop from rest takes off at 3.39.
            check(type(back)=="number" and back>(row[2]=="early" and .2 or .05) and back<.35
                and second.up>=3.37 and second.up<=3.40,
                string.format("%s: %.4f m/s back, up %.4f m/s",row[2],back or -1,second.up or -1))
            k.air_tricks=table.freeze({last_flight=second});k.tick(17)
            local want=string.format("[BMX] Air %.2f s, rise %.2f m, up %.2f m/s, hop R3%s, back %.2f m/s: no trick",
                second.air,second.rise,second.up,row[2]=="early" and " early" or "",back)..REFUSED
            local logs=flight_lines(k)
            check(logs[#logs]==want,row[2]..": the line: "..tostring(logs[#logs]))
        end
        k.core:request_stop("constructed give-back Core cleanup")
        f.ride:stop("constructed give-back cleanup")
    end)
    -- Slice 3: the pegs' paths through the real Ride, Mapping, Contact and ForceStage over grind_ride_tests' constructed
    -- rail (ride_runtime_tests' run is not in the plan, so these Ride cases live here). No native grind evidence.
    local Qualified=require("./ride_runtime_qualified_fixture")
    local Mapping=require("./ride_input_mapping")
    local Contact=require("./contact_runtime")
    local G=require("./bike_geometry")
    local Pegs=require("./peg_geometry")
    local h=Forces.native_seconds
    local function clear() return {status="clear"} end
    local function plane(from,to,y)
        if math.abs(to.y-from.y)<1e-9 then return clear() end
        local at=(y-from.y)/(to.y-from.y)
        if at<0 or at>1 then return clear() end
        return {status="hit",position=from+(to-from)*at,fraction=at,normal=vector.create(0,1,0),
            surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
    end
    -- The left pegs' rail, as grind_ride_tests' rail("left"): the wheels' rays at x 0 miss it.
    local function rail(from,to)
        if math.abs(from.x-(Pegs.inner+Pegs.outer)*.5)>.021 then return clear() end
        return plane(from,to,G.front_axle[2]-Pegs.radius)
    end
    local function ground(from,to) return plane(from,to,0) end
    -- adapter (part I), if given, is the trick adapter Ride is handed (models.accepted_barspin).
    local function pegs(surface,adapter)
        local owner,incarnation,lease=newproxy(),newproxy(),newproxy()
        local w={serial=1000,time=1,submits={},requested={},samples={},by_serial={},surface=surface,given=0}
        local api={}
        function api.probe_batch(epoch,plan)
            local batch={status="available",epoch=epoch,native_casts=2*#plan,budget_exhausted=false,local_actor_excluded=false,
                owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true,rays={}}
            for i,r in ipairs(plan) do batch.rays[i]=w.surface(r.from,r.to) end
            return batch
        end
        local sequence=5000
        function api.submit(epoch,command)
            assert(epoch==w.raw.epoch,"the command belongs to the observed body")
            sequence+=1;w.submits[#w.submits+1]=command;w.by_serial[w.serial]=command
            w.requested[tostring(sequence)]=w.serial
            return true,nil,tostring(sequence)
        end
        function api.receipt(got)
            local at=assert(w.requested[got],"only exact accepted commands have receipts")
            if w.serial<=at then
                return {sequence=got,requested_serial=tostring(at),produced_serial="0",outcome="queued",force_attempted=false,
                    torque_attempted=false,retained=false,quarantined=false,cleanup_disposition="none"}
            end
            return {sequence=got,requested_serial=tostring(at),produced_serial=tostring(at+1),outcome="applied",
                force_attempted=true,torque_attempted=true,retained=false,quarantined=false,cleanup_disposition="none",
                successor=w.samples[at+2]}
        end
        function api.acknowledge() return true end
        local stage=Stage.new()
        local force={hop_policy=stage.hop_policy,tuning=stage.tuning}
        function force.preview(_,...)
            w.controls=select(5,...)
            local model,candidate=stage:preview(...)
            w.model=model
            return model,candidate
        end
        function force._adopt(_,...) return stage:_adopt(...) end
        function force.invalidate_continuity() return stage:invalidate_continuity() end
        function force.admit_measured(_,...) return stage:admit_measured(...) end
        function force.reset() return stage:reset() end
        w.mapping=Mapping.new()
        w.ride=Qualified.new(api,{mapping=w.mapping,force=force,contact=Contact,accepted_barspin=adapter},
            {body_handle=owner,incarnation=incarnation})
        -- pad: "crank" (both triggers, the stick back), "invert" (LB and RB, the stick to the right) or nil; quick: R3.
        function w.step(body,quick,pad)
            w.serial+=1;w.time+=h
            local p,v=body.position,body.velocity or {0,0,2}
            w.raw={epoch=newproxy(),serial=tostring(w.serial),time=w.time,seconds=h,mass=G.mass,
                position=vector.create(p[1],p[2],p[3]),velocity=vector.create(v[1],v[2],v[3]),
                angular_velocity=vector.create(0,0,0),inertia=vector.create(26,32,10),rotation=body.rotation or {0,0,0,1}}
            w.samples[w.serial]=w.raw
            local input_serial=w.serial-920
            local crank,invert=pad=="crank",pad=="invert"
            w.source={input_ok=true,phase="capturing",generation=1,lease_handle=lease,
                sample={user=0,sequence="77",source_epoch="78",context_generation="79",observation_serial=tostring(input_serial),
                    observed_ms=tostring(1000+math.floor((input_serial-80)*h*1000+.5)),packet=input_serial,
                    pad={left_x=0,left_y=0,right_x=invert and 1 or 0,right_y=crank and -1 or 0,left_trigger=crank and 1 or 0,
                        right_trigger=crank and 1 or 0,buttons={a=false,b=false,right_stick=quick==true,lb=invert,rb=invert}}}}
            return w.ride:observe(w.source,w.raw,{now_ms=1000,focused=true,menu_open=false,loaded=true})
        end
        return w
    end
    local function riding(out) check(not out.stop_requested,"Ride continues: "..tostring(out.issue)) end
    case("an early or landing hop's give-back pending while the pegs respond reaches Stage as false",function()
        -- Input sends neither on the pegs alone (input.lua hop_landing, the early hop's chance), so the hop's flag is set
        -- here as if Input had read the touch as a wheel's: Ride takes the hop away for the pegs' own pop, and with it
        -- the give-back, or Stage refuses the step (invalid_hop_give_back) and the peg hop never goes.
        local w=pegs(rail)
        local controls=w.mapping.controls
        function w.mapping.controls(self,...)
            local out=controls(self,...)
            if type(out)=="table" and type(out.force_controls)=="table" and out.force_controls.hop_event_id~=0 then
                out.force_controls.hop_give_back=true;w.given+=1
            end
            return out
        end
        local primed=w.step({position={0,G.com[2],0}});riding(primed)
        check(primed.grind.active,"the pegs hold the bike on the rail")
        -- The next body has fallen under gravity while the first packet is pending, as grind_ride_tests' peg hop.
        local popped=w.step({position={0,G.com[2]-9.8*h*h,0},velocity={0,-9.8*h,2}},true);riding(popped)
        check(w.given>=1 and w.controls.hop_event_id==0 and w.controls.hop_give_back==false,
            "the pegs' path sends Stage no hop and no give-back: "..w.given.." "..tostring(w.controls.hop_give_back))
        check(popped.grind.hop_applied==true and w.model.valid==true and w.submits[#w.submits].impulse~=nil,
            "the pegs' own pop goes: "..tostring(w.model and w.model.issue))
    end)
    -- Part P's diagnostic: the bike's pitch on the take-off sample reaches the record nose down negative, and the Core's
    -- line ends with it. The constructed take-off sample is turned 12 degrees nose down about the bike's x axis, as a
    -- hop astride a 0.2 m step measured -12.06 (modes\pkg's probe).
    case("a hop taken off pitched nose down says so in its record and line",function()
        local w=pegs(ground)
        local level={position={0,G.wheel_radius+G.com[2]-G.rear_axle[2],0}}
        for _=1,4 do riding(w.step(level)) end
        riding(w.step(level,true))
        local a=math.rad(12)/2
        w.surface=clear
        local record
        for i=1,8 do
            local row=w.step({position={0,level.position[2]+.05*i,0},velocity={0,3,2},
                rotation=i==1 and {math.sin(a),0,0,math.cos(a)} or {0,0,0,1}})
            riding(row)
        end
        w.surface=ground
        for _=1,4 do
            local row=w.step(level);riding(row)
            record=record or row.air_tricks and row.air_tricks.last_flight
        end
        check(record~=nil and record.hop=="quick" and math.abs(record.takeoff_pitch+12)<1e-6 and record.hop_give_back==0,
            "the record: R3, nothing back, taken off at -12 degrees: "..tostring(record and record.takeoff_pitch))
        local k=Core(true,{log=true});k.start()
        k.air_tricks=table.freeze({last_flight=record});k.tick(17)
        local logs=flight_lines(k)
        check(#logs==1 and logs[1]:sub(-26)=="; took off pitched -12 deg" and logs[1]:find("hop R3: ",1,true)~=nil,
            "the line ends with the pitch: "..tostring(logs[1]))
        -- The next flight leaves with no hop (rolled off, the Crankflip picked in the air) and the take-off clears the
        -- last hop's give-back and pitch (ride_runtime.lua flight_step): without that its record kept -12 and its line
        -- said 'took off pitched' for a flight with no hop (round 17's physics review).
        local high={position={0,G.com[2]+.05,0}}
        w.surface=clear
        riding(w.step(high));riding(w.step(high,false,"crank"));riding(w.step(high,false,"crank"))
        for _=1,6 do riding(w.step(high)) end
        w.surface=ground
        local rolled
        for _=1,4 do
            local row=w.step(level);riding(row)
            local flight=row.air_tricks and row.air_tricks.last_flight
            if flight and not rawequal(flight,record) then rolled=rolled or flight end
        end
        check(rolled~=nil and rolled.hop=="none" and #rolled.tricks==1 and rolled.tricks[1].id==54
            and rolled.takeoff_pitch==nil and rolled.hop_give_back==nil,
            "the roll-off's record: no hop, the Crankflip, no pitch and nothing back: "..tostring(rolled and rolled.takeoff_pitch)
            .." "..tostring(rolled and rolled.hop).." "..tostring(rolled and #rolled.tricks).." "
            ..tostring(rolled and rolled.tricks[1] and rolled.tricks[1].id))
        k.air_tricks=table.freeze({last_flight=rolled});k.tick(17)
        logs=flight_lines(k)
        check(#logs==2 and logs[2]:find("pitched",1,true)==nil and logs[2]:find(", back",1,true)==nil,
            "its line has no pitch and no give-back: "..tostring(logs[2]))
        k.core:request_stop("constructed pitch Core cleanup")
        w.ride:stop("constructed pitch cleanup")
    end)
    -- Ride's adoption guard on the adapter's crankflip (ride_runtime.lua, the accepted adoption check). The adapter
    -- always wraps the angle, so here an adapter handed in (models.accepted_barspin) passes the real one's results on
    -- and, on its sixth adoption, a target whose crankflip is beyond pi, not a number or missing: Ride stops rather
    -- than draw it. A turn within -pi .. pi is drawn, which shows the injected target is the one Ride read.
    case("an accepted target's crankflip out of range, not a number or missing stops the ride",function()
        local Adapter=require("./trick_adapter")
        for _,want in ipairs({{4,true},{0/0,true},{"missing",true},{-3,false}}) do
            local real,adopts=Adapter.new(),0
            local proxy=setmetatable({},{__index=function(_,key)
                local v=real[key]
                if type(v)=="function" then return function(_,...) return v(real,...) end end
                return v
            end})
            function proxy.adopt(_,token,sequence)
                local ok,value=real:adopt(token,sequence)
                adopts+=1
                if ok==true and adopts==6 then
                    local changed,target=table.clone(value),table.clone(value.visual_targets)
                    target.crankflip=want[1]~="missing" and want[1] or nil
                    changed.visual_targets=target;value=changed
                end
                return ok,value
            end
            local f=fixture({accepted_barspin=proxy})
            local row
            for _=1,12 do
                row=f.tick(true)
                if row.stop_requested then break end
            end
            local what=tostring(want[1])
            check(adopts>=6,what..": six adoptions: "..adopts)
            if want[2] then
                check(row.stop_requested and adopts==6 and row.issue=="accepted barspin adoption unavailable",
                    what..": Ride stops: "..tostring(row.issue))
            else
                check(not row.stop_requested,what..": a turn within -pi .. pi is drawn: "..tostring(row.issue))
            end
            f.ride:stop("constructed adoption guard cleanup")
        end
    end)
    -- Part I: Ride's adoption guard on the adapter's trick_roll (ride_runtime.lua INVERT_ROLL_LIMIT, pi/2 + 1e-9):
    -- beyond it, not a number or missing, Ride stops rather than draw it. Within it the roll is drawn as given in the
    -- air and never on the ground: an adapter handed in that reports a roll on a grounded step still has its pose
    -- drawn on the physics there.
    case("an accepted target's roll out of range, not a number or missing stops the ride, and none is drawn on the ground",function()
        local Adapter=require("./trick_adapter")
        local function handed(roll,from)
            local real,adopts=Adapter.new(),0
            local proxy=setmetatable({},{__index=function(_,key)
                local v=real[key]
                if type(v)=="function" then return function(_,...) return v(real,...) end end
                return v
            end})
            function proxy.adopt(_,token,sequence)
                local ok,value=real:adopt(token,sequence)
                adopts+=1
                if ok==true and adopts>=from then
                    local changed,target=table.clone(value),table.clone(value.visual_targets)
                    target.trick_roll=roll~="missing" and roll or nil
                    changed.visual_targets=target;value=changed
                end
                return ok,value
            end
            return proxy,function() return adopts end
        end
        for _,want in ipairs({{2,true},{math.pi/2+1e-6,true},{0/0,true},{"missing",true},{-math.pi/2,false},{math.pi/2,false}}) do
            local proxy,adopts=handed(want[1],6)
            local f=fixture({accepted_barspin=proxy})
            local row
            for _=1,12 do
                row=f.tick(true)
                if row.stop_requested then break end
            end
            local what=tostring(want[1])
            if want[2] then
                check(row.stop_requested and adopts()==6 and row.issue=="accepted barspin adoption unavailable",
                    what..": Ride stops: "..tostring(row.issue))
            else
                check(not row.stop_requested and adopts()>=12 and row.presentation_pose.trick_roll==nil,
                    what..": within range, and on the ground not drawn: "..tostring(row.presentation_pose.trick_roll))
            end
            f.ride:stop("constructed roll guard cleanup")
        end
        local proxy=handed(-.75,1)
        local f=fixture({accepted_barspin=proxy})
        for _=1,4 do check(f.tick(true).presentation_pose.trick_roll==nil,"grounded: no roll") end
        local up=f.tick(false)
        check(not up.stop_requested and up.presentation_pose.trick_roll==-.75,"in the air the roll is drawn as given: "
            ..tostring(up.presentation_pose.trick_roll))
        local down=f.tick(true)
        check(not down.stop_requested and down.presentation_pose.trick_roll==nil,"and on the touch it is not")
        f.ride:stop("constructed roll guard air cleanup")
    end)
    case("a crankflip keeps its turn, names and releases on a step the adapter refuses, and the pegs clear them",function()
        -- On an admitted step with no trick candidate the pose is Ride's presentation, which keeps the last accepted
        -- turn, names and releases (as it keeps the barspin) rather than dropping the cranks for a step. Such a step is
        -- made here by a Crankflip packet that also asks for a bar turn, which the adapter refuses
        -- (invalid_mapped_barspin_actions) without ending the trick.
        local w=pegs(ground)
        local controls=w.mapping.controls
        function w.mapping.controls(self,...)
            local out=controls(self,...)
            if w.corrupt and type(out)=="table" and type(out.actions)=="table" then
                out.actions.movement,out.actions.handlebar=54,"left"
            end
            return out
        end
        local level={position={0,G.wheel_radius+G.com[2]-G.rear_axle[2],0}}
        for _=1,4 do riding(w.step(level)) end
        w.surface=clear
        local high={position={0,G.com[2]+.05,0}}
        riding(w.step(high));riding(w.step(high,false,"crank"));riding(w.step(high,false,"crank"))
        local turning
        for _=1,6 do turning=w.step(high);riding(turning) end
        local before=turning.presentation_pose
        check(before.crankflip~=nil and before.left_foot_target=="hover" and before.right_foot_target=="hover"
            and (before.release_left_foot or 0)>0,"the Crankflip turns the cranks with the feet off: "..tostring(before.crankflip))
        w.corrupt=true
        local commands=#w.submits
        local refused=w.step(high);riding(refused)
        w.corrupt=false
        local kept=refused.presentation_pose
        check(#w.submits==commands+1 and refused.model.barspin_issue~="candidate"
            and refused.model.barspin_issue~="predictive_accepted",
            "the step is admitted with no trick candidate: "..tostring(refused.model.barspin_issue))
        check(kept.crankflip==before.crankflip and kept.left_foot_target=="hover" and kept.right_foot_target=="hover"
            and kept.release_left_foot==before.release_left_foot,
            "the refused step keeps the accepted turn, names and releases: "..tostring(kept.crankflip).." "
            ..tostring(kept.release_left_foot))
        w.surface=rail
        -- Support on the pegs interrupts the air trick (Ride's invalidate_authored_tricks): its clear leaves the pose
        -- at rest.
        local on=w.step({position={0,G.com[2],0}});riding(on)
        check(on.grind.active and on.model.barspin_issue=="peg_support_interrupts_air_tricks" and at_rest(on.presentation_pose),
            "the pegs' support clears the turn, the names and the releases: "..tostring(on.model.barspin_issue))
        w.ride:stop("constructed peg cleanup")
    end)
    -- Part I: a rail under a bike drawn rolled over is not taken. GrindProbe.plan answers trick_active while the
    -- pose's trick_roll is beyond 0.001 either way, so no peg rays are cast and the Invert goes on; without it the
    -- peg candidate cut the trick and stood the drawing up in mid air. The bike then lands on whatever its wheels
    -- find, as for a barspin or tailwhip.
    case("a rail under a bike drawn rolled over is not taken, and a step on the pegs draws no roll",function()
        local function rolled_over(adapter)
            local w=pegs(ground,adapter)
            local level={position={0,G.wheel_radius+G.com[2]-G.rear_axle[2],0}}
            for _=1,4 do riding(w.step(level)) end
            w.surface=clear
            local high={position={0,G.com[2]+.05,0}}
            riding(w.step(high));riding(w.step(high,false,"invert"));riding(w.step(high,false,"invert"))
            local turning
            for _=1,6 do turning=w.step(high);riding(turning) end
            return w,turning
        end
        local w,turning=rolled_over()
        local before=turning.presentation_pose.trick_roll
        check(type(before)=="number" and before>.5,"the Invert rolls the drawing: "..tostring(before))
        w.surface=rail
        local over=w.step({position={0,G.com[2],0}});riding(over)
        check(not over.grind.active and over.model.barspin_issue~="peg_support_interrupts_air_tricks"
            and (over.presentation_pose.trick_roll or 0)>before,
            "the rolled bike over the rail takes no pegs and its Invert goes on: "..tostring(over.model.barspin_issue).." "
            ..tostring(over.presentation_pose.trick_roll))
        w.ride:stop("constructed rolled rail cleanup")
        -- A roll the probe does not count (0.0005 rad, from an adapter handed in that passes the real one's results on
        -- with that roll) lets the pegs take the rail. That step's pose has no roll: the peg candidate's invalidation
        -- clears it, and the pegs' copy of the drawn fields never carries one.
        local Adapter=require("./trick_adapter")
        local real=Adapter.new()
        local proxy=setmetatable({},{__index=function(_,key)
            local v=real[key]
            if type(v)=="function" then return function(_,...) return v(real,...) end end
            return v
        end})
        function proxy.adopt(_,token,sequence)
            local ok,value=real:adopt(token,sequence)
            if ok==true and type(value)=="table" and value.visual_targets.trick_roll~=0 then
                local changed,target=table.clone(value),table.clone(value.visual_targets)
                target.trick_roll=.0005;changed.visual_targets=target;value=changed
            end
            return ok,value
        end
        local v,tiny=rolled_over(proxy)
        check(tiny.presentation_pose.trick_roll==.0005,"the handed-in roll is drawn: "..tostring(tiny.presentation_pose.trick_roll))
        v.surface=rail
        local on=v.step({position={0,G.com[2],0}});riding(on)
        check(on.grind.active and on.model.barspin_issue=="peg_support_interrupts_air_tricks"
            and on.presentation_pose.trick_roll==nil and at_rest(on.presentation_pose),
            "on the pegs the pose has no roll: "..tostring(on.model.barspin_issue).." "..tostring(on.presentation_pose.trick_roll))
        v.ride:stop("constructed tiny roll rail cleanup")
    end)
    case("held_off_differential",function()
        -- With the held ledger off (models.held_score=false) the same ride gives the same air points every step, the
        -- same force packets and the same score line calls. With it on, a ride with no manual and no grind holds
        -- nothing, so the score line is the same as well.
        local function same(a,b)
            if type(a)~=type(b) then return false end
            if type(a)~="table" then return a==b end
            for k,x in pairs(a) do if not same(x,b[k]) then return false end end
            for k in pairs(b) do if a[k]==nil then return false end end
            return true
        end
        seven(false)
        local on,off=seven_runs[1],seven_runs[2]
        check(on and off and #on.views==#off.views and #on.views>300,"both rides ran every step: "..#on.views)
        check(same(on.views,off.views),"the same mod_score view every step")
        check(#on.f.commands==#off.f.commands and same(on.f.commands,off.f.commands),"the same submitted force packets")
        check(#on.f.hud_calls==#off.f.hud_calls and same(on.f.hud_calls,off.f.hud_calls),"the same score line calls")
        local held_steps=0
        for i,view in ipairs(on.held) do
            check(off.held[i]==false,"no held view with the ledger off")
            if view then
                held_steps+=1
                check(view.started==0 and view.banked_count==0 and view.lost_count==0 and view.pending_points==0
                    and view.scope=="authored_mod_held_score_only","a ride of hops alone holds nothing")
            end
        end
        check(held_steps==#on.held,"the default ride has a held view every step")
    end)
    case("only measured clear is cached exactly one epoch",function()
        local f=fixture()
        for i=1,8 do
            local row=f.tick(true)
            check(not row.stop_requested and row.submitted==i,"ordinary wheel force submissions continue")
            check(f.last_contact.support.actor_tripwire==(i%2==1 and "authored_rider_crossings_clear_v1" or "authored_rider_crossings_clear_previous_epoch_v1"),"truthful current/one-epoch clear marker")
            check(f.tripwire_probes==math.ceil(i/2),"original query cadence is retained")
        end
    end)
    for _,kind in ipairs({"hit","unread","binding_bad","throws"}) do
        case(kind.." cannot create a clear or next-epoch clear",function()
            local f=fixture();f.tripwire_kind=kind
            local row=f.tick(true)
            check(not row.stop_requested and row.submitted==1,"nonclear scenery query does not stop wheel forces")
            check(f.last_contact.support.actor_tripwire==(kind=="hit" and "authored_rider_crossings_hit_v1" or "authored_rider_crossings_unavailable_v1"),"current marker reports actual query outcome")
            check(f.last_landing.quality and not f.last_landing.quality.available and not f.last_landing.accepting_catches,"unknown actor proof cannot qualify landing/catches")
            f.tripwire_kind="clear"
            row=f.tick(true)
            check(not row.stop_requested and row.submitted==2 and f.tripwire_probes==1,"cached unknown preserves force path and cadence")
            check(f.last_contact.support.actor_tripwire=="authored_rider_crossings_not_clear_previous_epoch_v1","unknown query cannot become next-epoch clear")
            check(no_release(row) and not f.last_landing.accepting_catches,"cached unknown carries no authored release or catch proof")
            row=f.tick(true)
            check(not row.stop_requested and row.submitted==3 and f.tripwire_probes==2,"fresh clear can recover without remount")
            check(f.last_contact.support.actor_tripwire=="authored_rider_crossings_clear_v1" and not row.model.accepted_barspin.stopped,"recovery is current clear and nonterminal")
            check(row.mod_score.banked_total==0 and row.mod_score.landed_combos==0,"recovery invents no prior landing")
        end)
    end
    case("interrupted hand release clears through admission refusal and cannot resume midair",function()
        local f=fixture();f.tick(true);f.tick(false);f.tick(false,"hand")
        local posing
        for _=1,14 do posing=f.tick(false,"hand") end
        check((posing.presentation_pose.release_left_hand or 0)>0,"real mapped authored hand is released before invalidation")
        local commands=#f.commands;f.refusal="force_pipeline_full"
        local bad=bad_step(f,"hit",false,"hand")
        check(not bad.stop_requested and #f.commands==commands,"known capacity refusal leaves transport live")
        check(no_release(bad) and bad.presentation_trick==nil,"unknown actor support revokes released hands without a new force admission")
        check(not bad.model.accepted_barspin.stopped,"support invalidation does not terminally cancel the adapter")
        f.refusal=nil;f.tripwire_kind="clear"
        for _=1,35 do
            local row=f.tick(false,"hand")
            check(not row.stop_requested and no_release(row) and row.presentation_trick==nil,"clear returning midair cannot resume interrupted authored state")
            check(not row.mod_score.active and row.mod_score.banked_total==0,"interrupted interval cannot mint a catch or bank")
        end
        local completed=caught(f,check)
        check(completed.presentation_trick.authored_events~=nil,"new known-ground prime permits a fresh authored catch")
    end)
    case("strict authored chronology refusal fences presentation without stopping force duties",function()
        local f=fixture();f.tick(true);f.tick(false);f.tick(false,"hand")
        local posed
        for _=1,14 do posed=f.tick(false,"hand") end
        check((posed.presentation_pose.release_left_hand or 0)>0,"an accepted hand release exists before the proof refusal")
        -- The existing fall harness poses bodies under one reused read token.
        -- Authored Frame validation must still refuse it; forces keep their
        -- own existing boundary rather than gaining that optional gate.
        f.fixed_epoch=f.read.epoch
        local before=#f.commands
        local lost=bad_step(f,"hit",false,"hand")
        check(not lost.stop_requested and #f.commands>before,"private proof refusal does not stop or cancel force admission")
        check(no_release(lost) and lost.presentation_trick==nil,"a refused support reset cannot freeze accepted releases")
        check(lost.model.barspin_issue=="actor_support_history_unavailable"
            and lost.model.accepted_barspin and lost.model.accepted_barspin.stopped==true,
            "authored channels report a terminal local fence")
        f.fixed_epoch=nil;f.tripwire_kind="clear"
        for _=1,4 do
            local row=f.tick(true)
            check(not row.stop_requested and no_release(row) and row.presentation_trick==nil,"known ground cannot silently resurrect a fenced authored owner")
        end
        for _=1,18 do
            local row=f.tick(false,"hand")
            check(not row.stop_requested and no_release(row) and row.presentation_trick==nil,"later clear air cannot rearm a terminally fenced channel")
        end
        check(f.ride:status().acknowledged>0,"native receipt acknowledgements still drain under the local fence")
    end)
    case("unknown actor proof preserves the existing pending hop disposition",function()
        local f,g=fixture(),fixture();f.tripwire_kind="hit"
        f.tick(true);g.tick(true)
        f.pad.buttons.right_stick=true;g.pad.buttons.right_stick=true
        local row,control=f.tick(true),g.tick(true)
        for _=1,6 do row,control=f.tick(true),g.tick(true) end
        local impulses,control_impulses=0,0
        check(#f.commands==#g.commands and row.submitted==control.submitted,"unknown actor proof preserves physical admission count")
        for i,command in ipairs(f.commands) do
            local other=g.commands[i]
            check(command.force==other.force and command.torque==other.torque
                and command.impulse==other.impulse and command.impulse_id==other.impulse_id,
                "actor proof changes no matched physical packet")
            if command.impulse~=nil then impulses+=1;check(command.impulse_id==1,"only the original physical hop ID can appear") end
            if other.impulse~=nil then control_impulses+=1 end
        end
        -- These injected body reads may suppress a hop in the forecast. Compare
        -- the real owner with its clear-query control instead of inventing one.
        check(impulses==control_impulses and impulses<=1 and not row.stop_requested,"a held R3 cannot remint or replay an impulse")
        check(row.acknowledged==control.acknowledged and row.pending_count==control.pending_count,"receipt acknowledgement duties are unchanged")
        check(row.hop_disposition and row.hop_disposition.id==1 and row.hop_disposition.confirmed==true
            and control.hop_disposition and control.hop_disposition.id==1
            and row.hop_disposition.disposition==control.hop_disposition.disposition,
            "the existing owner retires the same hop outcome independently of authored actor proof")
    end)
    case("pending catch loses local points while an earlier bank survives",function()
        local f=fixture();local first=caught(f,check)
        check(first.mod_score.active and first.mod_score.tricks==1,"actual adapter catch opens real local ledger")
        local banked
        for _=1,9 do banked=f.tick(true) end
        check(banked.mod_score.banked_total>0 and banked.mod_score.landed_combos==1,"actual measured landing producer banks the first constructed hop")
        local total=banked.mod_score.banked_total
        local second=caught(f,check)
        check(second.mod_score.active and second.mod_score.tricks==1,"second actual catch remains pending")
        local bad=bad_step(f,"binding_bad",false)
        check(not bad.stop_requested and not bad.mod_score.active and bad.mod_score.pending_points==0,"bad binding removes pending local score without stopping ride")
        check(bad.mod_score.last_closed and bad.mod_score.last_closed.outcome=="lost","loss follows real unavailable landing quality")
        check(bad.mod_score.banked_total==total and bad.mod_score.landed_combos==1,"previous bank remains unchanged")
        check(f.last_landing.quality and not f.last_landing.quality.qualified and not f.last_landing.accepting_catches,"no forged landing/catch quality accompanies the loss")
        local hud=f.line:status()
        check(hud.closed and not hud.hop_open,"real display-only score line closes the interrupted hop")
        f.tripwire_kind="clear"
        for _=1,10 do
            local row=f.tick(true)
            check(row.mod_score.banked_total==total and row.mod_score.landed_combos==1,"later clear ground cannot bank the discarded catch")
        end
    end)
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false,pipeline=pipeline}
end
return table.freeze(Tests)
end)()
function Tests.run()
    local cases,assertions=0,0
    local function check(v,why) assertions+=1;assert(v,why) end
    local function case(name,body)
        cases+=1;local ok,why=pcall(body);if not ok then error(name..": "..tostring(why),0) end
    end
    case("scoring changes no force command and waits for applied successor plus local landing",function()
        local f,g=fixture(),fixture({disabled=true})
        local function tick(grounded,selection)
            local a,b=f.tick(grounded,selection),g.tick(grounded,selection)
            check(not a.stop_requested and not b.stop_requested,"both drive owners active")
            check(#f.commands==#g.commands,"same command count")
            local x,y=f.commands[#f.commands],g.commands[#g.commands]
            check(x.force==y.force and x.torque==y.torque and x.impulse==y.impulse,"same physical command")
            return a,b
        end
        tick(true);tick(false);tick(false,"bar_left")
        local caught
        for _=1,48 do
            local a=tick(false)
            if a.presentation_trick and a.presentation_trick.authored_events then caught=a;break end
        end
        check(caught and caught.mod_score and caught.mod_score.tricks==1,"completed regrip queues pending local entry")
        check(caught.mod_score.banked_total==0 and caught.mod_score.observed_command_tricks==0,"queue is not application or landed points")
        tick(false);local observed=tick(false)
        check(observed.mod_score.observed_command_tricks==1 and observed.mod_score.eligible_pending_score==300
            and observed.mod_score.banked_total==0,"matching appliedN+1 and fullN+2 establish only eligibility")
        f.want_land=true;local landed=tick(true)
        check(landed.mod_score.banked_total==300 and landed.mod_score.last_closed.outcome=="landed"
            and landed.mod_score.calibration=="C0_UNRUN" and not landed.mod_score.native_score,"fixture-qualified local bank only")
        local view,why,phase=f.ride:score_view()
        check(view.banked_total==300 and why=="none" and phase=="landed" and table.isfrozen(view),"small immutable score view")
        local stopped=f.ride:stop("constructed switch")
        check(stopped.mod_score.stopped and stopped.mod_score.banked_total==300 and f.landing.cancelled==1,"stop cancels pending service, retains local landed total")
        g.ride:stop("constructed disabled cleanup")
    end)
    case("missing landing producer clears pending air without guessing credit",function()
        local f=fixture({no_landing=true});local row=catch(f,check)
        check(row.mod_score.active and row.mod_score.banked_total==0,"pending HUD remains useful")
        f.tick(false);f.tick(false)
        local landed=f.tick(true)
        check(not landed.stop_requested and not landed.mod_score.active and landed.mod_score.banked_total==0,"known recontact without quality discards pending")
        check(landed.mod_score.last_closed.reason=="landing_quality_unavailable","truthful unavailable landing")
        f.ride:stop("constructed missing producer cleanup")
    end)
    case("a scoring fault never replaces drive or native cleanup",function()
        local f=fixture({throw_score=true});local row=catch(f,check)
        check(not row.stop_requested and row.mod_score.stopped and row.mod_score.banked_total==0,"point service disabled only")
        local before=#f.commands;local ack=row.acknowledged
        for _=1,5 do row=f.tick(false) end
        check(not row.stop_requested and #f.commands>before and row.acknowledged>ack,"existing command and ACK pipeline continues")
        check(string.find(row.mod_score.issue,"mod score queue unavailable",1,true)~=nil,"score fault retained in bounded view")
        f.ride:stop("constructed scoring fault cleanup")
    end)
    local function closed_row(name,channel,state)
        return {name=name,channel=channel,body_serial="9007199254747001",
            accepted_sequence="9007199254748001",state=state or "force_applied_observed"}
    end
    local function closed_view(rows,tricks)
        return {outcome="lost",reason="constructed_closed_projection",score=0,points=0,tricks=tricks or 1,
            authored=true,native_score=false,native_landing=false,rows=rows}
    end
    case("closed labels preserve only supplied authored metadata in immutable copies",function()
        local rows={closed_row("Barspin","barspin","prediction_only"),closed_row("Tailwhip","tailwhip"),
            closed_row("One Hander","one_hander"),closed_row("Barspin","barspin")}
        for i=2,4 do
            rows[i].body_serial=inc(rows[i-1].body_serial)
            rows[i].accepted_sequence=inc(rows[i-1].accepted_sequence)
        end
        local closed=closed_view(rows,6)
        local f=fixture({closed_view=closed})
        local view=f.ride:score_view()
        check(view and not view.stopped and #view.last_closed.rows==4 and view.last_closed.tricks==6,
            "bounded last four labels do not replace the full closed trick count")
        check(view.last_closed.outcome==closed.outcome and view.last_closed.score==0 and view.last_closed.points==0
            and view.last_closed.authored and not view.last_closed.native_score and not view.last_closed.native_landing
            and view.calibration=="C0_UNRUN","closed labels do not manufacture landed credit or native catch metadata")
        check(not rawequal(view.last_closed.rows,rows) and table.isfrozen(view.last_closed.rows),
            "closed row array is copied and frozen")
        for i=1,4 do
            local projected=view.last_closed.rows[i]
            check(not rawequal(projected,rows[i]) and table.isfrozen(projected)
                and projected.name==rows[i].name and projected.channel==rows[i].channel
                and projected.body_serial==rows[i].body_serial and projected.accepted_sequence==rows[i].accepted_sequence
                and projected.state==rows[i].state,"exact five scalar fields are independently copied for row"..i)
        end
        rows[1].name="Changed after view";rows[1].state="force_applied_observed"
        check(view.last_closed.rows[1].name=="Barspin" and view.last_closed.rows[1].state=="prediction_only",
            "later source mutations cannot rewrite a published closed label")
        f.ride:stop("constructed closed projection cleanup")
    end)
    case("closed labels remain optional and an empty list invents no names",function()
        local f=fixture({closed_view=closed_view(nil,0)})
        local view=f.ride:score_view()
        check(view and not view.stopped and view.last_closed and view.last_closed.rows==nil,
            "legacy closed views without rows retain their original shape")
        local g=fixture({closed_view=closed_view({},0)})
        local empty=g.ride:score_view()
        check(empty and not empty.stopped and #empty.last_closed.rows==0 and table.isfrozen(empty.last_closed.rows),
            "an explicitly empty closed list stays empty and immutable")
        f.ride:stop("constructed nil labels cleanup");g.ride:stop("constructed empty labels cleanup")
    end)
    case("bad closed labels refuse only the point view while the drive remains usable",function()
        local mutations={
            {"sparse",function(c)c.rows={[2]=closed_row("Barspin","barspin")}end},
            {"container cycle",function(c)c.rows[1]=c.rows end},
            {"row cycle",function(c)c.rows[1].self=c.rows[1]end},
            {"oversized",function(c)c.tricks=5;c.rows={};for i=1,5 do c.rows[i]=closed_row("Barspin","barspin")end end},
            {"more labels than tricks",function(c)c.tricks=0 end},
            {"empty name",function(c)c.rows[1].name=""end},
            {"zero identity",function(c)c.rows[1].body_serial="0"end},
            {"native state",function(c)c.rows[1].state="native_caught"end},
        }
        for _,mutation in ipairs(mutations) do
            local closed=closed_view({closed_row("Barspin","barspin")},1)
            mutation[2](closed)
            local f=fixture({closed_view=closed})
            local view=f.ride:score_view()
            check(view and view.stopped and view.issue=="mod score view unavailable" and view.banked_total==0,
                mutation[1].." is refused without fabricating a closed record")
            local drive=f.tick(true)
            check(not drive.stop_requested and #f.commands==1 and f.landing.cancelled==1,
                mutation[1].." disables only scoring, not the original force path")
            f.ride:stop("constructed malformed closed projection cleanup")
        end
    end)
    case("one footer metadata survives pending and closed consumers without broadening channels",function()
        local rows={closed_row("One Footer Left","one_footer","prediction_only"),
            closed_row("One Footer Right","one_footer","prediction_only")}
        rows[2].body_serial=inc(rows[1].body_serial)
        rows[2].accepted_sequence=inc(rows[1].accepted_sequence)
        local f=fixture({pending_rows=rows})
        local pending=f.ride:score_view()
        check(pending and not pending.stopped and pending.active and #pending.rows==2,"both catalog labels pass the pending metadata projection")
        check(not rawequal(pending.rows,rows) and table.isfrozen(pending.rows),"pending row array remains an independent immutable snapshot")
        for i=1,2 do
            local r=pending.rows[i]
            check(table.isfrozen(r) and r.name==rows[i].name and r.channel=="one_footer"
                and r.body_serial==rows[i].body_serial and r.accepted_sequence==rows[i].accepted_sequence
                and r.state=="prediction_only","pending One Footer row preserves the exact five original fields")
        end
        check(pending.banked_total==0 and pending.calibration=="C0_UNRUN" and not pending.native_score,
            "metadata acceptance invents neither banked points nor native qualification")
        local g=fixture({closed_view=closed_view(rows,2)})
        local closed=g.ride:score_view()
        check(closed and not closed.stopped and closed.last_closed.outcome=="lost"
            and #closed.last_closed.rows==2 and closed.last_closed.tricks==2,"closed One Footer labels preserve the original loss and count")
        for i=1,2 do
            local r=closed.last_closed.rows[i]
            check(table.isfrozen(r) and r.name==rows[i].name and r.channel=="one_footer"
                and r.body_serial==rows[i].body_serial and r.accepted_sequence==rows[i].accepted_sequence
                and r.state=="prediction_only","closed One Footer metadata is copied without a catch-state upgrade")
        end
        rows[1].name="Changed after projection"
        check(pending.rows[1].name=="One Footer Left" and closed.last_closed.rows[1].name=="One Footer Left",
            "later source mutations cannot rewrite either metadata snapshot")
        f.ride:stop("constructed pending One Footer cleanup");g.ride:stop("constructed closed One Footer cleanup")
        for _,mode in ipairs({"pending","closed"}) do
            local bad_rows={closed_row("One Footer Left","future_footer","prediction_only")}
            local bad=fixture(mode=="pending" and {pending_rows=bad_rows} or {closed_view=closed_view(bad_rows,1)})
            local refused=bad.ride:score_view()
            check(refused and refused.stopped and refused.issue=="mod score view unavailable" and refused.banked_total==0,
                mode.." still refuses an unrecognized channel")
            local drive=bad.tick(true)
            check(not drive.stop_requested and #bad.commands==1 and bad.landing.cancelled==1,
                mode.." channel refusal disables scoring only, not the existing drive/cleanup owner")
            bad.ride:stop("constructed unknown One Footer consumer cleanup")
        end
    end)
    case("held_stop_loses",function()
        -- A real held ledger with a manual shown on it (primed here with constructed frames, not by this ride):
        -- Ride's stop loses it and ends the ledger, as it ends the air points.
        local held=Held.new()
        for i=0,40 do held:step(i/60,1/60,true,false,true,4,true,false,false,0,false,false,0) end
        check(held:view().active and held:view().started==1,"a shown manual")
        local f=fixture({held=held})
        check(f.ride:status().held_score.active,"Ride's status carries the held view")
        local stopped=f.ride:stop("constructed stop during a manual")
        check(stopped.held_score and stopped.held_score.lost_count==1 and stopped.held_score.stopped
            and stopped.held_score.pending_points==0,"stop loses the shown manual and stops the held ledger")
        check(stopped.mod_score.stopped,"as it stops the air points")
    end)
    case("held_fault_isolated",function()
        local steps=0
        local idle=Held.new():view()
        local raising={step=function() steps+=1;error("constructed held fault") end,lose=function() end,
            view=function() return idle end}
        local f=fixture({held=raising})
        local row=catch(f,check)
        check(steps==1 and row.held_score==nil,"a held step that raises turns the held ledger off, once")
        check(not row.stop_requested and row.mod_score.active and row.mod_score.tricks==1,"and the air points go on")
        f.tick(false);f.tick(false);f.want_land=true
        local landed=f.tick(true)
        check(landed.mod_score.banked_total==300 and steps==1,"the air hop still banks")
        f.ride:stop("constructed held fault cleanup")
        local blind={step=function() return true end,lose=function() end,view=function() error("constructed view fault") end}
        local g=fixture({held=blind})
        local first=g.tick(true)
        check(not first.stop_requested and first.held_score==nil and first.mod_score~=nil,"a view that raises shows no held view and stops nothing")
        g.ride:stop("constructed view fault cleanup")
        local h=fixture({held=false})
        check(h.ride:status().held_score==nil and h.tick(true).held_score==nil,"held_score=false: no held ledger")
        h.ride:stop("constructed held off cleanup")
        -- At the HUD: a held ledger showing a manual faults mid-line. Ride drops it, the status has no held view, and
        -- the score line lets the manual's points and its hold on the timer go, so the line drains and goes.
        local faults=false
        local shown=table.freeze({scope="authored_mod_held_score_only",native_score=false,active=true,holding=true,
            stopped=false,started=1,rows=table.freeze({table.freeze({name="Manual"})}),pending_points=105,
            banked_count=0,banked_points=0,banked_total=0,lost_count=0})
        local baseline=table.freeze({scope="authored_mod_held_score_only",native_score=false,active=false,holding=false,
            stopped=false,started=0,rows=table.freeze({}),pending_points=0,banked_count=0,banked_points=0,banked_total=0,
            lost_count=0})
        local held_steps=0
        local failing={step=function() held_steps+=1;if faults then error("constructed held fault") end;return true end,
            lose=function() end,view=function() return held_steps>1 and shown or baseline end}
        local k=fixture({held=failing})
        local latest
        local entry={}
        function entry:score_view()
            local view,issue,phase=k.ride:score_view()
            return view,issue,phase,latest and latest.held_score
        end
        function entry:status() return {phase="riding"} end
        local hud={}
        local line=Line.new({log=function() end,hud={score_line=function(row) hud[#hud+1]=row or "nil";return true end}},entry)
        local function ride_tick()
            latest=k.tick(true)
            line:step(1000/60)
            return latest
        end
        for _=1,5 do ride_tick() end
        local s=line:status()
        check(s.shown and s.holding and s.held==10 and s.points==10 and hud[#hud]~="nil","the shown manual holds the line at 10")
        faults=true
        local row=ride_tick()
        check(row.held_score==nil and not row.stop_requested,"the fault drops the held ledger and the ride goes on")
        s=line:status()
        check(s.shown and not s.holding and s.held==0 and s.points==0,"the HUD lets the held points go: "..s.points)
        for _=1,60*10+10 do line:step(1000/60) end
        check(not line:status().shown and hud[#hud]=="nil","with nothing banked the line drains and goes")
        k.ride:stop("constructed held fault HUD cleanup")
    end)
    local actor=ActorProofTests.run()
    return {cases=cases+actor.cases,assertions=assertions+actor.assertions,constructed=true,native_authority=false,
        qualification="SOURCE_FIXTURE_ONLY",pipeline=actor.pipeline}
end
-- The integrated-body fixture, for round eighteen's walker (time_to_touch_walk_tests).
Tests.fixture=ActorProofTests.fixture
return Tests
