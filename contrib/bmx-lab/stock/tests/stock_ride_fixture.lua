-- Synthetic SDK boundary for the shipped mod. Input receipt logic adapted from
-- remount_chain_fixture.lua. No private controller, follow or force extensions.
-- The host advances serials on a stationary bike. It does not simulate physics.
local Entry=require("./bmx_playable_entry")
local Runtime=require("./bike_runtime")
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
        context="13",source_epoch=15,serial=100,lease_n=0,events={},renewed={},issued={},
        release_ms=options.release_ms or 50,tick_n=0}
    local function log(s) w.events[#w.events+1]=string.format("%8d %s",w.now-(w.stop_seen_at or w.now),s) end
    w.log=log
    local R={time={},input={},menu={},skater={},level={},json={},storage={},entities={},world={physics={}}}
    R.log=options.log
    -- The game's clock is fractional; clock_offset lets a case read it so without changing the whole-ms logs.
    function R.time.now() return w.now+(w.clock_offset or 0) end
    function R.input.focus() return {focused=w.focused,interface_open=w.interface_open,gameplay=w.gameplay} end
    function R.input.allowed() return true end
    function R.input.gamepad() return copy(w.pad) end
    function R.menu.game() return {open=w.game_menu,known=true} end
    function R.skater.get() return {airborne=w.airborne,position=vector.create(0,.5,0),heading=0} end
    function R.skater.telemetry()
        return {skater=true,airborne=w.airborne,vertical=w.vertical or 0,teleport_pending=false,
            watch={valid=true,state=w.stock,ragdoll_known=w.ragdoll_known,ragdoll=w.ragdoll,wipeouts=w.wipeouts},speed=w.speed or 0}
    end
    function R.skater.teleport() return true end
    function R.level.current() return {name=w.level} end
    function R.json.encode() return "constructed bounded diagnostic" end
    function R.storage.get(k) return w.records[k] end
    function R.storage.set(k,v) w.saves+=1;w.records[k]=copy(v) end
    function R.storage.keys()
        local out={};for k in pairs(w.records) do out[#out+1]=k end;return out
    end

    w.active_parts,w.parked_parts={},{}
    function R.entities.set(id,asset,transform,hidden,attach,options)
        local valid=type(options)=="table" and options.solid==false
            and asset:sub(1,12)=="reskate/bmx/" and attach==nil and hidden==false
        if not valid then w.bad_mesh_request=asset end
        local seen=id>8 and w.parked_parts or w.active_parts
        seen[id]=asset
        return valid
    end

    function R.entities.remove() end
    -- Survey ground: flat at y=0, nothing in the way.
    function R.world.probe(from,to)
        if from.y>0 and to.y<=0 then local k=from.y/(from.y-to.y);return {status="hit",position=from+k*(to-from),fraction=k} end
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
    w.lease_requests=0
    function api.lease(user)
        w.lease_requests+=1
        if w.lease_refusal then return nil,w.lease_refusal end
        if options.warmup and not w.waited_for_input then
            w.waited_for_input=true
            return nil,"source_unavailable"
        end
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


    w.R=R
    w.created,w.followed,w.stopped,w.released,w.tx_acked,w.submitted,w.posed=0,0,0,0,0,0,0
    w.tx={}
    w.violations={}
    -- The plugin isolates callback failures inside pcall, so record every violation here too.
    local function must(yes,why)
        if not yes then table.insert(w.violations,why); error(why,0) end
    end
    local P=R.world.physics
    local G=require("./bike_geometry")
    local r=G.wheel_radius
    local v=vector.create
    R.board={}
    function R.board.bones() return {} end
    function R.board.hide() return true end
    function R.board.toss() return true end
    function R.board.clear() end
    function R.skater.pose(pose,weight)
        if weight==2 then error("a place has a position, a rotation or both",0) end
        if pose then w.posed+=1 end
        return true
    end
    function R.entities.bounds() return v(-.02,-r,-r),v(.02,r,r) end
    function R.entities.status() return "ready" end
    function R.world.raycast(from) return v(from.x,0,from.z) end
    function P.prepare() return true end
    function P.limits() return {pending_commands=2,collision_presets={"world","camera"}} end
    function P.create(def,opts)
        must(def.collision_preset=="camera","collision preset missing")
        must(opts.reuse,"reuse missing")
        must(not w.body,"previous body still active")
        w.created+=1
        w.def=def
        w.body=newproxy()
        if w.created==1 then return w.body,nil,"allocated","none_parked" end
        return w.body,nil,"reused"
    end
    function P.follow(body,attachment)
        must(body and body==w.body,"wrong body followed")
        for key in pairs(attachment) do
            must(key=="offset_from_com" or key=="root_in_body","private follow argument: "..key)
        end
        must(typeof(attachment.offset_from_com)=="vector","missing attachment offset")
        if w.refuse_follow then w.refused=true;return false,"body_unavailable" end
        must(not w.deadline or w.now<w.deadline,"missed 500ms follow deadline")
        w.deadline=w.now+500;w.followed+=1
        return true
    end
    function P.stop_follow(body)
        must(body==w.body and body~=nil,"stop_follow needs the actual body")
        w.stopped+=1;w.deadline=nil
        return true
    end
    function P.release(body)
        must(body==w.body and body~=nil,"release needs the actual body")
        must(w.deadline==nil,"release before stop")
        must(next(w.tx)==nil,"release before force acknowledgments")
        w.body=nil;w.released+=1
        return true
    end
    local function sample(serial)
        return {epoch=newproxy(),serial=str(serial),time=1+serial/60,seconds=1/60,
            position=w.def.position,rotation=w.def.rotation,velocity=v(0,0,0),angular_velocity=v(0,0,0),
            mass=w.def.mass,inertia=w.def.inertia}
    end
    function P.read(body)
        must(body==w.body and body~=nil,"read invalid body")
        local s=sample(w.tick_n)
        w.epoch=s.epoch
        return s
    end
    function P.probe_batch(body,epoch,rays,opts)
        must(body==w.body and body~=nil,"probe invalid body")
        opts=opts or {}
        must(not opts.include_shape_categories and not opts.include_hit_owner and opts.query_preset~="all","undeclared observe access")
        local batch={status="available",epoch=epoch,native_casts=#rays,budget_exhausted=false,
            local_actor_excluded=opts.exclude_local_actor==true,owned_bodies_excluded=true,rays={}}
        if opts.query_preset then batch.requested_query_preset=opts.query_preset end
        if opts.require_named_actor_categories_absent then batch.named_actor_categories_absent=true end
        for i,ray in ipairs(rays) do
            local from,to=ray.from,ray.to
            if from.y>0 and to.y<=0 then
                local f=from.y/(from.y-to.y)
                batch.rays[i]={status="hit",fraction=f,position=from+f*(to-from),normal_available=true,
                    normal=v(0,1,0),motion="measured",surface_velocity_available=true,surface_velocity=v(0,0,0)}
            else batch.rays[i]={status="clear"} end
        end
        return batch
    end
    function P.submit(body,epoch,command)
        must(body==w.body and body~=nil,"submit invalid body")
        must(epoch==w.epoch,"submit stale epoch")
        must(w.deadline and w.now<w.deadline,"submit without live follow")
        for k in pairs(command) do
            must(k=="force" or k=="torque" or k=="impulse" or k=="impulse_id","private command field: "..k)
        end
        w.submitted+=1
        local id=str(7000+w.submitted)
        w.tx[id]=w.tick_n
        return true,nil,id
    end
    function P.receipt(body,id)
        must(body==w.body and body~=nil and w.tx[id],"receipt invalid command")
        local n=w.tx[id]
        local produced=w.tick_n>n
        local row={sequence=id,requested_serial=str(n),produced_serial=produced and str(n+1) or "0",
            outcome=produced and "applied" or "queued",force_attempted=produced,torque_attempted=produced,
            retained=false,quarantined=false}
        if w.tick_n>=n+2 then row.successor=sample(n+2) end
        return row
    end
    function P.acknowledge(body,id)
        must(body==w.body and body~=nil and w.tx[id] and w.tick_n>=w.tx[id]+2,"premature/invalid acknowledgment")
        w.tx[id]=nil;w.tx_acked+=1;return true
    end
    w.callbacks={}
    function R.on(event,fn) must(not w.callbacks[event],"duplicate callback");w.callbacks[event]=fn end
    w.bindings={}
    function R.input.bind(name,key) w.bindings[key]=name;return true end
    function R.menu.page(_,fn) w.menu=fn end
    R.hud={}
    function R.hud.score_line() return true end
    function R.input.game_buttons(mask) w.mask=mask end
    R.log=function(msg) log(tostring(msg)) end
    -- Read status through the same object the installed main.lua holds.
    local modules={
        ["./bike_runtime"]={new=Runtime.new,new_experimental_two_cycle=function(...)
            w.manager=Runtime.new_experimental_two_cycle(...);return w.manager
        end},
        ["./bmx_playable_entry"]={new=function(...)
            w.entry=Entry.new(...);return w.entry
        end},
    }
    require("./stock_app")(R,function(name) return modules[name] or require(name) end)
    assert(w.entry and w.callbacks.tick,"main failed to register its entry")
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
    end

    function w.tick(n)
        for _=1,n or 1 do
            w.now+=16;w.tick_n+=1
            w.world_tick()
            w.callbacks.tick(16)
            local entry=w.entry:status()
            local core=w.manager and w.manager:status()
            if entry.phase~=last_entry then log("entry "..tostring(entry.phase).." "..tostring(entry.detail));last_entry=entry.phase end
            if core and core.phase~=last_core then log("core "..tostring(core.phase).." "..tostring(core.detail));last_core=core.phase end
            if #w.violations>0 then error(table.concat(w.violations,", "),0) end
        end
    end
    function w.dump()
        for i=math.max(1,#w.events-20),#w.events do print(string.sub(w.events[i],1,100)) end
        for k,t in pairs({entry=w.entry:status(),core=w.manager and w.manager:status()}) do
            for key,val in pairs(t) do if type(val)=="string" then print(k,key,val) end end
        end
        for key,val in pairs(w.manager:status().ride or {}) do if type(val)=="string" or type(val)=="number" then print("ride",key,val) end end
        for key,val in pairs(w.manager:status().pose or {}) do print("pose",key,val) end
        print("Counts:",w.created,w.followed,w.submitted,w.tx_acked,w.stopped,w.released,w.posed)
    end
    return w
end
return M
