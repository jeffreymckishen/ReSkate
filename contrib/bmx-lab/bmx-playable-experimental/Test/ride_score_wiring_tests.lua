-- Actual pure Ride/mapper/adapter/ledger over constructed native boundaries.
-- The landing service below is explicitly a fixture, never game evidence.
local Fixtures=require("./ride_runtime_tests")
local Identity=require("./lease_identity")
local Score=require("./score_runtime")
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
        local quality=land and {available=true,qualified=true,scope="measured_mod_landing_v1",
            serial=frame.serial,physics_epoch=frame.physics_epoch,source_observation_serial=frame.source.observation_serial,
            grounded=true,support_known=true,observations_complete=true,owned_bodies_excluded=true,native_landing=false,
            body_up_alignment=1,support_up_alignment=1,heading_cos=1,closing_normal_speed=0,
            settled_seconds=.06666666666666667,settled_samples=4} or nil
        return {serial=frame.serial,phase=land and "landed" or contact.grounded and "grounded" or "airborne",
            landed=land==true,quality=quality,accepting_catches=not contact.grounded}
    end
    function landing:cancel() self.cancelled+=1 end
    local models={tricks=false,score_landing=landing}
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
local function fixture()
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
    f=Fixtures.fixture({actual_contact=true,models={tricks=false,force=stage,score_landing=observer}})
    f.force=stage
    assert(f.category_lane,"this suite must reach the actual named-category lane")
    -- A measured landing needs a real direction of travel. A stationary
    -- fixture correctly refuses heading qualification and cannot bank a catch.
    local original_sample=f.sample
    function f.sample()
        local value=original_sample()
        value.position=vector.create(0,.9,-.05+2*(f.time-1))
        value.velocity=vector.create(0,0,2)
        if f.fixed_epoch then value.epoch=f.fixed_epoch end
        return value
    end
    f.native,f.rows,f.commands={},{},{}
    f.next_sequence="9007199254745001"
    f.tripwire_kind="clear";f.peg_probes,f.ahead_probes=0,0
    local function batch(epoch,rows)
        return {status="available",epoch=epoch,rays=rows,native_casts=#rows,budget_exhausted=false,
            local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true}
    end
    function f.api.probe_batch(epoch,rays,settings)
        table.insert(f.calls,"probe")
        assert(epoch==f.read.epoch and settings.require_contact==true and settings.query_preset=="camera"
            and settings.require_named_actor_categories_absent==true,"actual current contact query")
        local rows={}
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
    f.hud_calls={}
    local entry={}
    function entry:score_view() return f.ride:score_view() end
    function entry:status() return {phase="riding"} end -- Constructed lifecycle only.
    f.line=Line.new({log=function()end,hud={score_line=function(row)
        f.hud_calls[#f.hud_calls+1]=row and copy(row) or "nil";return true
    end}},entry)
    function f.tick(grounded,selection)
        if f.started then f.advance() end
        f.started=true;f.clear=not grounded
        f.pad.right_x=selection=="hand" and -1 or 0
        f.pad.right_y=selection=="bar" and -1 or 0
        f.pad.buttons.lb=selection=="bar" or selection=="hand";f.pad.buttons.rb=false
        f.pad.left_trigger=0;f.pad.right_trigger=0
        local result=f.observe()
        f.line:step(1000/60)
        return result
    end
    return f
end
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
    local function check(v,why) assertions+=1;assert(v,why) end
    local function case(name,fn)
        cases+=1;local ok,why=pcall(fn);if not ok then error(name..": "..tostring(why),0) end
    end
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
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false}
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
    local actor=ActorProofTests.run()
    return {cases=cases+actor.cases,assertions=assertions+actor.assertions,constructed=true,native_authority=false,qualification="SOURCE_FIXTURE_ONLY"}
end
return Tests
