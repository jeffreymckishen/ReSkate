-- The whole player lifecycle in one world, for following a fall through to the next ride.
-- REAL here: bmx_playable_entry, ride_r1_record (survey), bike_runtime (facade), bike_runtime_core,
-- bike_admission, equipment_runtime, equipment_transition, lease_source, lease_identity.
-- CONSTRUCTED here: the SDK surface (input lease/capture, pulses, Follow, body reads, storage), plus Spawn, pose and
-- board fakes copied from core_session_renewable_tests.lua. Ride is a fake unless options.real_ride is set, and Spawn
-- is the real bike_spawn when options.create stands in for the SDK's create.
-- Nothing here is the plugin Host, a native pulse, or the game.
local BuildFacade=require("./two_cycle_facade_fixture")
local BuildCore=require("./core_session_renewable_fixture")
local Entry=require("./bmx_playable_entry")
local Survey=require("./ride_r1_record")
local M={}

local function copy(v)
    if type(v)~="table" then return v end
    local out={};for k,c in pairs(v) do out[k]=copy(c) end;return out
end
local function str(n) return string.format("%d",n) end
local button_names={"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"}
local function neutral_pad()
    local pad={left_x=0,left_y=0,right_x=0,right_y=0,left_trigger=0,right_trigger=0,playstation=false,buttons={}}
    for _,name in ipairs(button_names) do pad.buttons[name]=false end
    return pad
end
local function pad_zero(p)
    for _,k in {"left_x","left_y","right_x","right_y","left_trigger","right_trigger"} do if p[k]~=0 then return false end end
    for _,k in ipairs(button_names) do if p.buttons[k] then return false end end
    return true
end
local function terminal(row) return row.status=="released" or row.status=="revoked" or row.status=="expired" end
local function raw_pad(pad)
    local out={buttons=0}
    local button_bits={1,2,4,8,16,32,64,128,256,512,4096,8192,16384,32768}
    for i,name in ipairs(button_names) do
        if pad.buttons[name] then out.buttons=bit32.bor(out.buttons,button_bits[i]) end
    end
    for _,name in {"left_x","left_y","right_x","right_y"} do
        out[name]=math.round(pad[name]*(pad[name]<0 and 32768 or 32767))
    end
    out.left_trigger=math.round(pad.left_trigger*255);out.right_trigger=math.round(pad.right_trigger*255)
    return out
end
-- This fake publishes the SDK's raw rest fact; the plugin does not choose its thresholds.
local function raw_rest(pad)
    return pad.buttons==0 and pad.left_trigger<=30 and pad.right_trigger<=30 and
        pad.left_x*pad.left_x+pad.left_y*pad.left_y<=7849*7849 and
        pad.right_x*pad.right_x+pad.right_y*pad.right_y<=8689*8689
end
local function metadata(row,mode)
    row.transport,row.source_identity,row.physical_device_identity="xinput","observed_stream","unobserved"
    row.mode,row.native_consumption=mode or "observe","unobserved"
    return row
end

function M.new(options)
    options=options or {}
    local w={now=1000,stock=504,ragdoll=false,ragdoll_known=true,wipeouts=0,airborne=false,level="constructed",
        focused=true,gameplay=true,interface_open=false,game_menu=false,pad=neutral_pad(),records={},saves=0,
        context="13",source_epoch=15,serial=100,body_serial=0,lease_n=0,pulse_n=0,pulses={},events={},renewed={},issued={},
        pulse_mode=options.pulse_mode or "neutral",press_ms=options.press_ms or 330,flip_ms=options.flip_ms or 30,
        release_ms=options.release_ms or 50,park=options.park~=false,tick_n=0}
    local function log(s) w.events[#w.events+1]=string.format("%8d %s",w.now-(w.stop_seen_at or w.now),s) end
    w.log=log
    local R={time={},input={},menu={},skater={},level={},json={},storage={},entities={},world={physics={}}}
    R.log=options.log
    -- The game's clock is fractional; clock_offset lets a case read it so without changing the whole-ms logs.
    function R.time.now() return w.now+(w.clock_offset or 0) end
    function R.input.focus() return {focused=w.focused,interface_open=w.interface_open,gameplay=w.gameplay} end
    function R.input.allowed() return true end
    function R.input.gamepad() return copy(w.pad) end
    function R.menu.game() return {open=w.game_menu} end
    function R.skater.get() return {airborne=w.airborne,position=vector.create(0,.5,0),heading=0} end
    function R.skater.telemetry()
        return {skater=true,airborne=w.airborne,vertical=w.vertical or 0,teleport_pending=false,
            watch={valid=true,state=w.stock,ragdoll_known=w.ragdoll_known,ragdoll=w.ragdoll,wipeouts=w.wipeouts},speed=w.speed or 0}
    end
    function R.skater.pose() return true end
    function R.skater.teleport() return true end
    function R.level.current() return {name=w.level} end
    function R.json.encode() return "constructed bounded diagnostic" end
    function R.storage.get(k) return w.records[k] end
    function R.storage.set(k,v) w.saves+=1;w.records[k]=copy(v) end
    function R.storage.keys()
        local out={};for k in pairs(w.records) do out[#out+1]=k end;return out
    end
    function R.entities.bounds() return {} end
    function R.entities.set() return true end
    function R.entities.status() return {} end
    function R.entities.remove() end
    -- Survey ground: flat at y=0, nothing in the way.
    function R.world.probe(from,to)
        if from.y-to.y>1 then return {status="hit",position=vector.create(from.x,0,from.z)} end
        return {status="clear"}
    end

    ---------------- Input lease and capture (ported from Test/two_cycle_fixture.lua, with a renewing expiry) ----------------
    local api=R.input
    local function owns(h) return h~=nil and h==w.handle end
    local function sync()
        -- What the SDK does once a game poll of the slot has seen the captured stream end (capture_sync and
        -- Capture::source_ended): no later report can be that stream's handback, so the release closes with none
        -- claimed. It stays quarantined, reads source_changed and counts no neutral release.
        local ended=w.capture
        if ended and w.stream_lost and ended.phase=="releasing" and not w.source_in_flight and not ended.callbacks_unknown then
            ended.phase,ended.debt,ended.quarantined,ended.reason="complete",false,true,"source_changed"
            ended.generation=str(tonumber(ended.generation)+1);ended.revision=str(tonumber(ended.revision)+1)
            w.stream_ended=true
        end
        if not w.passive then return end
        local retained=w.capture and (w.capture.phase~="complete" or w.source_in_flight or w.capture.callbacks_unknown)
        w.passive.capture_reserved=retained==true
        w.passive.polls_in_flight=w.source_in_flight and 1 or 0
        if terminal(w.passive) then w.passive.source_released=not retained and not w.source_in_flight end
        if w.capture then w.capture.polls_in_flight=w.source_in_flight and 1 or 0 end
    end
    function w.publish()
        w.serial+=1
        local raw=raw_pad(w.pad)
        w.sample=metadata({sequence=w.seq,source_epoch=str(w.source_epoch),context_generation=w.context,observation_serial=str(w.serial),
            observed_ms=str(w.now),user=0,packet=23,pad=raw,neutral=raw_rest(raw)})
        if w.passive then w.passive.status,w.passive.observed_ms,w.passive.last_observation="active",str(w.now),str(w.serial) end
    end
    local function complete_capture()
        local c=w.capture
        w.capture_handbacks=w.capture_handbacks or {}
        w.capture_handbacks[#w.capture_handbacks+1]={sequence=c.sequence,at=w.now,
            controls_rest=raw_rest(raw_pad(w.pad)),polls_in_flight=w.source_in_flight and 1 or 0}
        c.phase,c.debt="complete",false
        c.quarantined=false
        c.publications=str(tonumber(c.publications)+1);c.neutral_releases=str(tonumber(c.neutral_releases)+1)
        c.generation=str(tonumber(c.generation)+1);c.revision=str(tonumber(c.revision)+1)
        sync()
    end
    -- The controller is pulled out, with nothing held. seen (the default): a game poll of the emptied slot fails, so
    -- the SDK sees the stream end. It gives the slot another stream identity, ends a live lease as
    -- source_unavailable and revokes the capture, whose release then closes without a handback (sync above). With
    -- seen false the game does not poll the slot while it is empty: the reports only stop, the lease goes stale and
    -- the capture keeps its debt for the same stream's handback, which the pad can give once it is back.
    -- Until w.replug() the slot refuses every lease and pulse as source_unavailable.
    function w.unplug(seen)
        w.unplugged=true;w.pad=neutral_pad()
        local lost=seen~=false
        w.loss_seen=lost
        if lost then w.source_epoch+=1 end
        if w.passive and not terminal(w.passive) then
            w.passive.status,w.passive.reason=lost and "revoked" or "expired",lost and "source_unavailable" or "source_stale"
        end
        local c=w.capture
        if c and c.phase~="complete" then
            if c.phase~="releasing" then
                c.generation=str(tonumber(c.generation)+1);c.revision=str(tonumber(c.revision)+1)
                c.reason="authority_lost";w.capture_release_at=w.now
            end
            c.phase=c.debt and "releasing" or "complete"
            c.quarantined=c.debt
            w.stream_lost=lost and c.debt
        end
        log(lost and "controller unplugged; the SDK saw the stream end" or "controller unplugged; the slot is not polled")
    end
    -- A controller is in the slot again: another stream if the SDK saw the old one end, the same one if it did not.
    function w.replug()
        if w.unplugged and w.loss_seen then w.source_epoch+=1 end
        w.unplugged=false;log("controller plugged back in")
    end
    function api.lease(user)
        if w.game_menu or w.interface_open or not w.focused then return nil,"menu_open" end
        if w.handle then return nil,"busy" end
        if w.unplugged then return nil,"source_unavailable" end
        w.lease_n+=1;w.seq=str(10+w.lease_n)
        w.handle,w.sample=newproxy(),nil
        w.passive=metadata({sequence=w.seq,source_epoch=str(w.source_epoch),context_generation=w.context,user=user,status="warming",
            reason="none",polls_in_flight=0,requested_ms=str(w.now),expires_ms=str(w.now+250),observed_ms="0",last_observation="0",
            renewals="0",source_released=false,capture_reserved=false,orphaned=false})
        return w.handle
    end
    function api.lease_read(h)
        -- As the SDK's Broker::read answers a lease it has ended (input_lease_policy.h read): with the receipt's reason.
        if owns(h) and w.passive and terminal(w.passive) then return nil,w.passive.reason end
        if not owns(h) or not w.sample or terminal(w.passive) then return nil,"unavailable" end
        local row,epoch=copy(w.sample),newproxy()
        row.epoch=epoch;w.issued[epoch]=row.observation_serial;w.last_issued=epoch
        return row
    end
    function api.lease_renew(h,issued)
        if w.game_menu or w.interface_open or not w.focused then return false,"menu_open" end
        local serial=type(issued)=="table" and getmetatable(issued)==nil and
            issued.epoch==w.last_issued and w.issued[issued.epoch] or nil
        if not owns(h) or serial~=w.sample.observation_serial or w.renewed[serial] then return false,"stale_epoch" end
        w.renewed[serial]=true
        w.passive.renewals=str(tonumber(w.passive.renewals)+1);w.passive.expires_ms=str(w.now+250)
        if w.capture and (w.capture.phase=="waiting_neutral" or w.capture.phase=="capturing") then
            w.capture.expires_ms=w.passive.expires_ms
        end
        return true
    end
    function api.lease_state(h)
        if not owns(h) or not w.passive then return nil,"unavailable" end
        sync();return copy(w.passive)
    end
    function api.lease_release(h)
        if not owns(h) or not w.passive or terminal(w.passive) then return false,"unavailable" end
        w.passive.status,w.passive.reason="released","cancelled"
        if w.capture and w.capture.phase~="complete" then
            if w.capture.phase~="releasing" then
                w.capture.generation=str(tonumber(w.capture.generation)+1);w.capture.revision=str(tonumber(w.capture.revision)+1)
                w.capture_release_at=w.now
            end
            w.capture.phase,w.capture.reason="releasing","cancelled"
            if not w.capture.debt then w.capture.phase="complete" end
        end
        sync();return true
    end
    function api.lease_acknowledge(h)
        sync()
        if not owns(h) or not w.passive or not terminal(w.passive) or not w.passive.source_released
            or w.passive.capture_reserved then return false,"busy" end
        w.passive,w.handle,w.sample=nil,nil,nil
        return true
    end
    local function admit(h,issued)
        if w.game_menu or w.interface_open or not w.focused then return false,"menu_open" end
        if not owns(h) or type(issued)~="table" or getmetatable(issued)~=nil or
            issued.epoch~=w.last_issued or w.issued[issued.epoch]~=w.sample.observation_serial then return false,"authority_lost" end
        if w.capture then return false,"busy" end
        w.captures_admitted+=1
        w.capture=metadata({sequence=w.seq,source_epoch=str(w.source_epoch),context_generation=w.context,user=0,phase="waiting_neutral",
            reason="none",debt=false,quarantined=false,polls_in_flight=0,callbacks_unknown=false,orphaned=false,generation="20",revision="22",expires_ms=w.passive.expires_ms,
            publications="0",neutral_releases="0"},"capture")
        sync();return true
    end
    -- w.on_capture(n,h,issued) answers the n-th capture request in place of the SDK when it returns a packed result.
    -- It may also raise, admit first (w.admit_capture) and then answer, or call Core's input proxy (w.source_api)
    -- again, as an SDK callback could.
    w.capture_calls,w.captures_admitted,w.admit_capture=0,0,admit
    function api.lease_capture(h,issued)
        w.capture_calls+=1
        if w.on_capture then
            local out=w.on_capture(w.capture_calls,h,issued)
            if out then return table.unpack(out,1,out.n) end
        end
        return admit(h,issued)
    end
    function api.lease_capture_state(h)
        if not owns(h) or not w.capture then return nil,"unavailable" end
        sync();return copy(w.capture)
    end
    function api.lease_release_capture(h)
        if not owns(h) or not w.capture or w.capture.phase=="complete" then return false,"unavailable" end
        if w.capture.phase~="releasing" then
            w.capture.generation=str(tonumber(w.capture.generation)+1);w.capture.revision=str(tonumber(w.capture.revision)+1)
            w.capture_release_at=w.now
            w.capture.reason="cancelled"
        end
        if w.capture.debt then w.capture.phase="releasing" else w.capture.phase="complete" end
        -- The SDK's capture_release (native_input_pulse.cpp) also ends a live lease, through the broker's
        -- invalidate(cancelled), which finishes it as revoked. The Source releases the capture before the lease, so
        -- a lease still live then ends revoked/cancelled, not released, and its own lease_release is refused. t24
        -- logged exactly that after its stopped capture (23:58:24.152: capture=complete/cancelled lease=revoked/cancelled).
        if w.passive and not terminal(w.passive) then w.passive.status,w.passive.reason="revoked","cancelled" end
        sync();return true
    end
    -- The SDK ends a waiting or capturing capture on its own while the lease stays live, as Capture::plan does for
    -- another filter's report (interference) or a stale report (input_lease_capture_policy.h revoke). The Source then
    -- stops, its lease_release_capture is refused for a complete capture, and its lease_release ends the lease as
    -- released/cancelled. Constructed: not seen in the game.
    function w.revoke_capture(reason)
        local c=w.capture
        if not c or (c.phase~="waiting_neutral" and c.phase~="capturing") then return false end
        c.generation=str(tonumber(c.generation)+1);c.revision=str(tonumber(c.revision)+1)
        c.phase,c.reason=c.debt and "releasing" or "complete",reason or "interference"
        w.capture_release_at=w.now
        sync();log("the SDK ended the capture: "..c.reason)
        return true
    end
    function api.lease_acknowledge_capture(h)
        -- A quarantined receipt passes only when its stream ended: that, like a handback, ends the slot's packet
        -- translator, which the SDK's ACK requires.
        if not owns(h) or not w.capture or w.capture.phase~="complete" or w.capture.debt
            or w.capture.quarantined and not w.stream_ended or w.capture.callbacks_unknown or w.source_in_flight then
            return false,"busy"
        end
        w.capture,w.stream_lost,w.stream_ended=nil,false,false;sync();return true
    end

    ---------------- Pulses: a receipt timeline taken from the measured ledgers ----------------
    -- neutral: warming, press about 330 ms after the request (c19/c23/c25/c28), then released.
    -- held: a non-neutral pad keeps warming to the 1000 ms expiry with no press (c22 shape).
    -- refuse: the SDK refuses the pulse outright, the shape of a disconnected virtual pad.
    -- never: the receipt stays warming for ever (constructed worst case, no real pulse does this).
    -- revoked: warms, then the SDK revokes it before any press for its clock (t905 22:38:22.170: revoked,
    -- clock_unavailable, press 0, mask 256), w.revoke_ms (120) after the request. revoked_touch: the same, but for the
    -- pad touched in the warmup (interference, mask 131072). revoked_after: presses, then is revoked with press 37,
    -- neutral 0 and mask 1280 (unavailable), as 19 of 21 revokes in t611 to t917 came after a press; constructed with
    -- no state change, so only the receipt tells it apart; w.revoke_reason, when set, is its reason instead.
    -- w.pulse_modes[n], when set, is pulse n's mode.
    local function receipt(p)
        local age=w.now-p.at
        local status,reason,terminal,press,neutral,debt,claim="warming","none",false,"0","0",false,false
        local mask,stage=0,"none"
        if p.cancelled_at and not p.pressed then
            status,reason,terminal,claim="cancelled","cancelled",true,true
        elseif p.mode=="held" then
            if age>=1000 then status,reason,terminal,claim,mask="expired","deadline",true,true,65536 end
        elseif p.mode=="revoked" or p.mode=="revoked_touch" then
            if age>=(w.revoke_ms or 120) then
                status,terminal,claim,stage="revoked",true,true,"tick_ready"
                if p.mode=="revoked" then reason,mask="clock_unavailable",256 else reason,mask="interference",131072 end
            end
        elseif p.mode=="revoked_after" then
            if p.pressed then status,reason,terminal,press,claim,mask,stage="revoked",w.revoke_reason or "unavailable",true,"37",true,1280,"tick_ready" end
        elseif p.mode=="never" then
            status="warming"
        elseif p.pressed then
            if p.mode=="stuck_release" then
                status,press,debt="releasing","50",true
            else
                status,terminal,press,neutral,claim="released",true,"50","1",true
            end
        end
        return {sequence=str(p.n),status=status,reason=reason,user=0,button=0x8000,requested_ms=str(p.at),
            expires_ms=str(p.at+1000),observed_ms=str(w.now),source_epoch="19",transport="xinput",
            source_identity="observed_stream",publication_scope="process_outer_xinput_buffer",consumption="unobserved",
            semantic_completion="unobserved",terminal=terminal,report_debt=debt,claim_released=claim,actor_retired=p.retired==true,
            orphaned=false,quarantined=false,original_result_known=true,original_result=0,first_rejection_mask=mask,
            first_rejection_stage=stage,press_candidates=press,press_publications=press,neutral_publications=neutral,
            original_failures="0",contentions="0",warmup_deferrals="0"}
    end
    function api.pulse(slot,button)
        assert(slot==0 and button=="y","same selected pulse")
        if w.pulse_mode=="refuse" or w.unplugged then
            w.pulses_refused=(w.pulses_refused or 0)+1
            log("pulse refused by constructed SDK");return nil,"source_unavailable"
        end
        w.pulse_n+=1
        local p={h=newproxy(),n=w.pulse_n,at=w.now,mode=w.pulse_modes and w.pulse_modes[w.pulse_n] or w.pulse_mode,reads=0}
        w.pulses[w.pulse_n]=p;w.pulse=p
        log("pulse "..p.n.." requested mode="..p.mode)
        if w.on_pulse then w.on_pulse(p) end
        return p.h
    end
    function api.pulse_state(h)
        assert(w.pulse and h==w.pulse.h,"pulse read keeps its exact handle")
        w.pulse.reads+=1;w.pulse.last=receipt(w.pulse)
        return copy(w.pulse.last)
    end
    function api.pulse_cancel(h)
        if not w.pulse or h~=w.pulse.h then return false end
        w.pulse.cancelled_at=w.pulse.cancelled_at or w.now;log("pulse cancelled");return true
    end
    function api.pulse_acknowledge(h)
        assert(w.pulse and h==w.pulse.h,"pulse ACK keeps its exact handle")
        w.pulse.acked=true;log("pulse acknowledged");w.pulse=nil
        return true
    end

    ---------------- Follow and body (ported from Test/core_session_renewable_tests.lua) ----------------
    local P=R.world.physics
    function P.prepare() return true end
    -- options.create stands in for the SDK's create and puts the real Spawn in the chain in place of the fake one
    -- below. It is called as create(w,...) with what Spawn passes and returns what the SDK would; a body it hands out
    -- becomes w.body. Each call is kept in w.creates. Without it nothing in the chain creates a body.
    if options.create then
        w.creates={}
        function P.create(...)
            local args=table.pack(...)
            local out=table.pack(options.create(w,...))
            w.creates[#w.creates+1]={args=args,result=out}
            if out[1]~=nil then w.body=out[1];w.body_serial=0 end
            return table.unpack(out,1,out.n)
        end
        -- What the real Spawn reads before it creates: every part loaded at the wheels' size, ready, over flat ground.
        local r=require("./bike_geometry").wheel_radius
        function R.entities.bounds() return vector.create(-.02,-r,-r),vector.create(.02,r,r) end
        function R.entities.status() return "ready" end
        function R.world.raycast(from) return vector.create(from.x,0,from.z) end
    else
        function P.create() error("constructed chain has no native body creation",0) end
    end
    function P.reserve_follow(body,attachment)
        assert(body==w.body,"same handed-off body")
        w.follow=newproxy();w.follow_stops=0;w.follow_acks=0;w.published=false
        w.is_session=attachment.lifetime=="session_renewable";w.renewable=attachment.lifetime=="renewable" or w.is_session
        w.deadline=w.now+3000;w.ceiling=w.now+120000;w.accepted=0
        return w.follow,nil
    end
    function P.publish_follow(h) assert(h==w.follow);w.published=true;return true end
    function P.read_follow(h)
        assert(h==w.follow)
        local terminal=w.follow_stops>0 and w.park
        local active=w.published
        local serial=str(math.max(1,w.body_serial))
        return {phase=terminal and "completed" or w.follow_stops>0 and "retained" or active and "following" or "reserved",
            reason=terminal and "cancelled" or "none",park_reason="none",sequence="7",final_revision=active and serial or "0",
            final_native_epoch=active and serial or "0",returned_revision=active and serial or "0",pending={},in_flight=0,
            claim_known=not terminal,orphaned=false,park_observed=terminal,native_retirement_known=false,terminal=terminal}
    end
    function P.read_follow_lease(h)
        assert(h==w.follow)
        local remaining=math.max(0,w.deadline-w.now)
        return {sequence="7",renewable=w.renewable,active=remaining>0,renewals=str(w.accepted),
            last_serial=w.accepted==0 and "0" or w.last_renew_serial,remaining_ms=remaining,base_ms=3000,renewal_ms=500,
            revocation="none",dispatch_busy="0",session_renewable=true,lifetime_ms=0,lifetime_remaining_ms=0}
    end
    function P.renew_follow(...)
        if select("#",...)~=2 then error("renew_follow takes one opaque follow handle and one measured body epoch",0) end
        local h,epoch=...
        assert(h==w.follow and epoch==w.epoch,"renewal uses the latest body epoch")
        if w.now>=w.deadline then return false,"expired" end
        w.deadline=math.max(w.deadline,w.now+500);w.accepted+=1;w.last_renew_serial=str(w.body_serial+1)
        return true,w.deadline-w.now
    end
    function P.read(body)
        assert(body==w.body)
        w.body_serial+=1;w.epoch=newproxy()
        if options.on_body_read then return options.on_body_read(w) end
        return {serial=str(w.body_serial+1),epoch=w.epoch,time=w.body_serial/60,seconds=1/60,position=vector.create(0,1,0),
            rotation={0,0,0,1},velocity=vector.create(0,0,0),angular_velocity=vector.create(0,0,0),mass=106,inertia=vector.create(26,32,10)}
    end
    function P.probe_batch() return {} end
    function P.submit() error("constructed fake Ride never submits",0) end
    function P.receipt() error("constructed fake Ride never reads a receipt",0) end
    function P.acknowledge() error("constructed fake Ride never acknowledges",0) end
    if options.real_ride then
        -- A static body on flat ground, and a native force pipeline with the shapes ride_runtime_tests validates:
        -- applied one serial after the request, successor one serial later, and after Follow stops an applied record
        -- with no successor is sealed parked_without_successor while a queued one is rejected. Nothing integrates: the
        -- body does not move, so this proves the bookkeeping, not the riding.
        local Forces=require("./forces")
        local Contact=require("./contact_runtime")
        local lane=Contact.CATEGORY_WHEEL_LANE_QUALIFIED==true
        local seconds=Forces.native_seconds
        w.tx,w.tx_seq,w.tx_acked={},7000,0
        local function body_row(serial)
            local rotation={0,0,0,1}
            if w.tilt_deg then local a=math.rad(w.tilt_deg)/2;rotation={0,0,math.sin(a),math.cos(a)} end
            local t=1+serial*seconds
            -- A native step whose clock copy was dropped: the serial advanced, the time did not.
            if w.time_skew_from and serial>=w.time_skew_from then t-=seconds end
            return {epoch=newproxy(),serial=str(serial),time=t,seconds=seconds,position=vector.create(0,.9,-.05),
                rotation=rotation,velocity=vector.create(.75,0,-.4),angular_velocity=vector.create(0,0,0),mass=83,inertia=vector.create(26,32,10)}
        end
        function P.read(body)
            assert(body==w.body)
            w.body_serial+=1
            local row=body_row(w.body_serial+1)
            w.epoch=row.epoch
            return row
        end
        function P.probe_batch(_,epoch,rays,settings)
            local batch={status="available",epoch=epoch,native_casts=#rays,budget_exhausted=false,
                local_actor_excluded=not lane,owned_bodies_excluded=true,rays={}}
            if lane then batch.requested_query_preset="camera";batch.named_actor_categories_absent=true end
            if #rays==3 then
                batch.rays={{status="clear"},{status="clear"},{status="clear"}}
                return batch
            end
            for i=1,#rays do
                local from,to=rays[i].from,rays[i].to
                batch.rays[i]={status="hit",fraction=Forces.wheel_radius/(from.y-to.y),
                    position=vector.create(from.x,from.y-Forces.wheel_radius,from.z),normal_available=true,
                    normal=vector.create(0,1,0),motion="measured",surface_velocity_available=true,
                    surface_velocity=vector.create(.75,0,-.4)}
            end
            return batch
        end
        function P.submit(_,_,command)
            w.tx_seq+=1
            local key=str(w.tx_seq)
            local requested=w.body_serial+1
            w.tx[key]={requested=requested}
            if command and command.impulse then w.impulses=(w.impulses or 0)+1;w.log("force command carries an impulse (the hop)") end
            return true,nil,key
        end
        function P.receipt(_,sequence)
            local t=assert(w.tx[sequence],"exact sequence")
            local current=w.body_serial+1
            local produced=t.requested+1
            local base={sequence=sequence,requested_serial=str(t.requested),retained=false,quarantined=false,cleanup_disposition="none"}
            if current<produced then
                if w.follow_stops and w.follow_stops>0 then
                    base.produced_serial,base.outcome,base.force_attempted,base.torque_attempted="0","rejected",false,false
                    return base
                end
                base.produced_serial,base.outcome,base.force_attempted,base.torque_attempted="0","queued",false,false
                return base
            end
            base.produced_serial,base.outcome,base.force_attempted,base.torque_attempted=str(produced),"applied",true,true
            if current>=produced+1 then base.successor=body_row(produced+1)
            elseif w.follow_stops and w.follow_stops>0 then
                base.cleanup_disposition="parked_without_successor";base.retained=true
            end
            return base
        end
        function P.acknowledge(_,sequence)
            assert(w.tx[sequence],"exact sequence");w.tx[sequence]=nil;w.tx_acked+=1
            return true
        end
    end
    function P.stop_follow(h) assert(h==w.follow);w.follow_stops+=1;return true end
    function P.acknowledge_follow(h) assert(h==w.follow);w.follow_acks+=1;return true end
    function P.release(body) assert(body==w.body);return true end

    ---------------- Fakes for what the session's ledger shows finished cleanly ----------------
    local FakeSpawn={}
    function FakeSpawn.new(spawn_api)
        local spawn={phase="armed",removed=false}
        function spawn:request() return true end
        function spawn:update() self.phase="spawned" end
        function spawn:status() return {phase=self.phase,cleanup_unknown=false,creation_unknown=false,body=false,
            visual_remove_requested=self.removed} end
        function spawn:handoff_follow()
            self.phase="follow_owned";w.body=newproxy();w.body_serial=0
            return w.body,{serial="1"},nil
        end
        function spawn:follow_visual() return true end
        function spawn:floor_height() return 0 end
        function spawn:actor_floor_clearance() return .8 end
        function spawn:set_playable_grade() return true end
        function spawn:stop()
            self.phase="closed"
            if not self.removed then
                self.removed=true
                for id=1,8 do spawn_api.entities.remove(id) end
            end
            return true
        end
        return spawn
    end
    FakeSpawn.floor_spawn_qualified=function() return false end
    local FakeRide={}
    function FakeRide.new()
        local ride={stopped=false,issue=nil}
        w.ride=ride
        function ride:status()
            return {phase=self.stopped and "stopped" or "running",force_pending=w.ride_force_pending==true,
                unknown=w.ride_unknown==true,stop_requested=self.stopped,issue=self.issue,submitted=0,acknowledged=0}
        end
        function ride:observe()
            if w.ride_issue and not self.stopped then self.stopped=true;self.issue=w.ride_issue;w.ride_issue=nil end
            return self:status()
        end
        function ride:stop(why)
            if not self.stopped then self.stopped=true;self.issue=self.issue or why end
            return self:status()
        end
        function ride:drain()
            if w.on_ride_drain then w.on_ride_drain() end
            return self:status()
        end
        return ride
    end
    local FakePose={}
    function FakePose.new(pose_api)
        local poser={state="unmounted"}
        function poser:mount() self.state="mounted";return {ok=true} end
        function poser:tick() return {ok=true,sent=false,state=self.state} end
        function poser:stop() self.state="off";pose_api.skater.pose(nil) end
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
    local overrides={["./bike_spawn"]=not options.create and FakeSpawn or nil,["./mounted_pose"]=FakePose,["./board_drop"]=FakeBoard}
    if options.real_ride then overrides["./ride_runtime"]=require("./ride_runtime_qualified_fixture")
    else overrides["./ride_runtime"]=FakeRide end
    -- The real Source, keeping the input API Core builds it with (Core's input proxy) so a case can call it as the
    -- Source does.
    local LeaseSource=require("./lease_source")
    overrides["./lease_source"]={new=function(input_api,...) w.source_api=input_api;return LeaseSource.new(input_api,...) end}
    if options.overrides then for k,v in pairs(options.overrides) do overrides[k]=v end end

    ---------------- The real chain ----------------
    local core_module
    local function hook(name)
        if overrides[name] then return overrides[name] end
        if name=="./bike_runtime_core" then
            if not core_module then
                local C=BuildCore(hook)
                core_module=setmetatable({experimental_two_cycle_owner=function()
                    local real,why=C.experimental_two_cycle_owner()
                    if not real then return real,why end
                    w.session_owner=real
                    local owner={}
                    function owner:abort_preparation() return real:abort_preparation() end
                    function owner:first(s,o,t) w.T=t;return real:first(s,o,t) end
                    function owner:can_archive_return() return real:can_archive_return() end
                    function owner:archive_return() return real:archive_return() end
                    function owner:can_archive_onfoot() return real:can_archive_onfoot() end
                    function owner:archive_onfoot() return real:archive_onfoot() end
                    function owner:ready() return real:ready() end
                    function owner:successor(s,o,t)
                        local object,why2=real:successor(s,o,t)
                        if object then w.T=t;w.old_T=w.old_T or {};table.insert(w.old_T,w.T) end
                        return object,why2
                    end
                    return table.freeze(owner)
                end},{__index=C})
            end
            return core_module
        end
        return require(name)
    end
    local Facade=BuildFacade(hook)
    local Runtime={new=Facade.new}
    function Runtime.new_experimental_two_cycle(s,o)
        local m,why=Facade.new_experimental_two_cycle(s,o)
        w.manager=m
        -- Older Entry callers see no direct-on-foot capability. Keep those
        -- guarded board/ACK paths available to the compatibility suites.
        if m and options.observed_onfoot==false then
            m=setmetatable({observed_onfoot_policy=false},{__index=m})
        end
        -- options.wrap_owner(m,w) may hand the Entry a wrapper over the facade, so a case can change one answer.
        if m and options.wrap_owner then m=options.wrap_owner(m,w) end
        if m then return m end -- Entry requires exactly one return value here.
        return nil,why
    end
    w.R=R
    w.make_entry=function()
        local o={admitted=true,slot=0,experimental_two_cycle=true,session_renewable=true,auto_return=true}
        -- A case may add Entry options, as main.lua adds its settings_key.
        for k,v in pairs(options.entry or {}) do o[k]=v end
        -- options.survey: the survey main.lua passes (mount_surface.lua) in place of the older one this chain was built on.
        return Entry.new(R,Runtime,options.survey or Survey,o)
    end
    if options.storage then w.records=options.storage end
    if options.main then
        -- options.main: the real main.lua (Test/playable_main_fixture.lua wraps it) is loaded on this SDK and makes the
        -- Entry, the parked bike, the tick cost, the Y button and the score line itself, as the game loads the plugin.
        -- The Entry it makes is given admitted and session_renewable true: the two lines of main.lua the beta's copy
        -- ships changed (claude-chop/beta/20261118-c10/BMX/plugin/main.lua). w.tick then runs main's tick in place of
        -- the Entry's step and w.after_entry; w.callbacks holds the events main subscribed to, w.parked its parked bike.
        w.callbacks={}
        function R.on(event,fn) assert(w.callbacks[event]==nil,"one callback per event");w.callbacks[event]=fn end
        function R.input.bind() return true end
        function R.menu.page(_,fn) w.menu=fn end
        R.hud=R.hud or {}
        function R.hud.score_line() return true end
        if R.input.game_buttons==nil then function R.input.game_buttons() end end
        if R.log==nil then R.log=function() end end
        local BetaEntry={new=function(r,run,survey,o)
            local beta=table.clone(o);beta.admitted=true;beta.session_renewable=true
            w.parked=o.parked_bike
            local made=table.pack(Entry.new(r,run,survey,beta))
            w.entry=made[1]
            return table.unpack(made,1,made.n)
        end}
        local modules={["./bike_runtime"]=Runtime,["./bmx_playable_entry"]=BetaEntry}
        require("./playable_main_fixture")(R,function(name) return modules[name] or require(name) end)
        assert(w.entry and w.parked and type(w.callbacks.tick)=="function","main made the Entry and the parked bike")
    else
        w.entry=w.make_entry()
    end

    ---------------- One game tick ----------------
    local last_entry,last_core,last_eq
    function w.world_tick()
        if w.on_tick then w.on_tick() end
        if w.handle and w.passive and not terminal(w.passive) then
            if w.game_menu or w.interface_open or not w.focused then
                w.passive.status,w.passive.reason="revoked",w.focused and "menu_open" or "focus_lost"
                local current=w.capture
                if current and current.phase~="complete" and current.phase~="releasing" then
                    current.phase,current.reason=current.debt and "releasing" or "complete",w.passive.reason
                    current.generation=str(tonumber(current.generation)+1);current.revision=str(tonumber(current.revision)+1)
                    w.capture_release_at=w.now
                end
                sync()
            else w.publish() end
        end
        sync()
        local c=w.capture
        -- w.capture_waits keeps an admitted capture waiting although the pad reads at rest: constructed, for a stop
        -- by the capture watchdog with the controls at rest, which no game trial has shown.
        if c and c.phase=="waiting_neutral" and w.sample and w.sample.neutral and not w.capture_waits then
            c.phase,c.debt="capturing",true
            c.publications="1"
        elseif c and c.phase=="releasing" and w.now-(w.capture_release_at or w.now)>=w.release_ms
            and not w.capture_hold and not w.game_menu and not w.interface_open and w.focused and not w.unplugged
            and raw_rest(raw_pad(w.pad)) and not w.source_in_flight and not c.callbacks_unknown then
            complete_capture()
        end
        local p=w.pulse
        if p and p.mode~="held" and p.mode~="never" and p.mode~="revoked" and p.mode~="revoked_touch" and not p.pressed
            and not p.cancelled_at and w.now-p.at>=w.press_ms then
            p.pressed=true;log("pulse "..p.n.." pressed")
            if p.mode~="revoked_after" then p.flip_at=w.now+w.flip_ms end
        end
        if p and p.flip_at and w.now>=p.flip_at then
            p.flip_at=nil
            w.stock=w.stock==100 and 504 or 100
            log("stock state now "..w.stock)
        end
    end
    function w.tick(n)
        for _=1,n or 1 do
            w.now+=16;w.tick_n+=1
            w.world_tick()
            if w.callbacks then w.callbacks.tick(16)
            else
                w.entry:step(16)
                -- What main.lua's tick runs after the Entry's step (y_button.lua), in the same order.
                if w.after_entry then w.after_entry() end
            end
            local s=w.entry:status()
            local core=w.manager and w.manager:status()
            local e=core and core.equipment
            if s.phase~=last_entry then log("entry phase "..tostring(last_entry).." -> "..s.phase);last_entry=s.phase end
            if core and core.phase~=last_core then log("core phase "..tostring(last_core).." -> "..tostring(core.phase));last_core=core.phase end
            if e then
                local key=tostring(e.phase).."/"..tostring(e.outcome).."/"..tostring(e.reason)
                if key~=last_eq then log("equipment "..key);last_eq=key end
            end
            if core and core.stop_latched and not w.stop_seen_at then
                w.stop_seen_at=w.now;log("stop latched: "..tostring(core.stop_reason))
            end
        end
    end
    function w.until_phase(name,limit)
        for _=1,limit or 4000 do
            w.tick()
            local s=w.entry:status()
            if s.phase==name then return true end
            if s.phase=="blocked" then return false,"blocked: "..tostring(s.detail) end
        end
        return false,"timed out in phase "..w.entry:status().phase.." core "..tostring(w.entry:status().core_phase)
    end
    function w.mount_and_ride()
        local ok,why=w.entry:mount()
        assert(ok,"first Mount accepted: "..tostring(why))
        local reached,detail=w.until_phase("riding")
        if not reached then w.show("mount did not reach riding");w.timeline(40) end
        assert(reached,"reached riding: "..tostring(detail))
    end
    function w.ride_ms(ms) w.tick(math.ceil(ms/16)) end
    function w.tilt_stop(deg) w.ride_issue=string.format("measured tilt %.1f deg over the 55 deg Ride stop",deg or 59.7) end
    function w.snapshot()
        local s=w.entry:status();local c=w.manager:status();local e=c.equipment or {}
        local T=w.T or {}
        local r=e.receipt
        return {entry_phase=s.phase,entry_detail=s.detail,help=w.entry.help_line and w.entry:help_line() or nil,
            return_requested=s.return_requested,stock_attempted=s.stock_attempted,recovery_pending=s.recovery_pending,
            recovery_available=s.recovery_available,fall_reason=s.fall_reason,attempts_used=s.attempts_used,
            core_phase=c.phase,core_detail=c.detail,cleanup_unknown=c.cleanup_unknown,cleanup_pending=c.cleanup_pending,
            stock_toggle_blocked=c.stock_toggle_blocked,bike_cleanup_complete=c.bike_cleanup_complete,bike_authority=c.bike_authority,
            stop_reason=c.stop_reason,ride_issue=c.ride and c.ride.issue,ride_unknown=c.force_cleanup_unknown,
            force_clear=c.force_cleanup_clear,stock_requested=c.stock_requested,equipment_purpose=c.equipment_purpose,
            eq_phase=e.phase,eq_outcome=e.outcome,eq_reason=e.reason,eq_retained=e.retained,eq_acknowledged=e.acknowledged,
            eq_attempt=e.attempt,eq_unloaded=e.unloaded,
            calls=e.calls and string.format("request=%d read=%d cancel=%d store=%d ack=%d",e.calls.request,e.calls.read,
                e.calls.cancel,e.calls.store,e.calls.acknowledge) or nil,
            receipt=r and string.format("status=%s terminal=%s press_publications=%s claim_released=%s",r.status,tostring(r.terminal),
                r.press_publications,tostring(r.claim_released)) or nil,
            T_gear_unknown=T.gear_unknown,T_gear_cancelled=T.gear_cancelled,T_gear_requested=T.gear_requested,
            T_cleanup_expired=T.cleanup_expired,T_startup_closed=T.startup_closed,T_ride_unknown=T.ride_unknown}
    end
    local order={"entry_phase","entry_detail","help","return_requested","stock_attempted","recovery_pending","recovery_available",
        "fall_reason","attempts_used","core_phase","core_detail","cleanup_unknown","cleanup_pending","stock_toggle_blocked",
        "bike_cleanup_complete","bike_authority","stop_reason","ride_issue","ride_unknown","force_clear","stock_requested",
        "equipment_purpose","eq_phase","eq_outcome","eq_reason","eq_retained","eq_acknowledged","eq_attempt","eq_unloaded","calls",
        "receipt","T_gear_unknown","T_gear_cancelled","T_gear_requested","T_cleanup_expired","T_startup_closed","T_ride_unknown"}
    function w.show(label,fields)
        local s=w.snapshot()
        print("-- "..label.." (now="..str(w.now-(w.stop_seen_at or w.now)).." ms after stop, stock="..w.stock..")")
        local parts={}
        for _,k in ipairs(fields or order) do
            local v=s[k]
            if v~=nil then parts[#parts+1]=k.."="..tostring(v) end
        end
        print("   "..table.concat(parts," | "))
        return s
    end
    function w.timeline(limit)
        local from=math.max(1,#w.events-(limit or 400)+1)
        for i=from,#w.events do print("   "..w.events[i]) end
    end
    return w
end
M.wedged=function(s)
    return s.entry_phase=="returning" and s.core_phase=="stock_stopping" and s.cleanup_unknown==true and s.stock_toggle_blocked==true
end
M.neutral_pad=neutral_pad
return M
