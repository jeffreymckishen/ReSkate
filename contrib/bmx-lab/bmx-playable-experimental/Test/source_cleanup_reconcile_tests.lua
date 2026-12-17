-- Constructed ten-API fixtures only. newproxy values are test identities, never
-- native handles, source authority, physical controllers or gameplay evidence.
-- Requiring this module performs no API calls. Main owns eventual execution.
local Source = require("./lease_source")
local Identity = require("./lease_identity")
local Tests = {}
local Core = require("./bike_runtime_core")

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for key, child in pairs(value) do out[key] = copy(child) end
    return out
end
local function increment(value)
    local digits, carry = {}, 1
    for at = #value, 1, -1 do
        local digit = string.byte(value, at) - 48 + carry
        if digit == 10 then digit, carry = 0, 1 else carry = 0 end
        table.insert(digits, 1, string.char(48 + digit))
    end
    if carry == 1 then table.insert(digits, 1, "1") end
    return table.concat(digits)
end
local names = {"lease","lease_read","lease_renew","lease_release","lease_state","lease_acknowledge",
    "lease_capture","lease_capture_state","lease_release_capture","lease_acknowledge_capture"}
local function neutral()
    return {left_x=0,left_y=0,right_x=0,right_y=0,left_trigger=0,right_trigger=0,buttons=0}
end
local function terminal(row) return row.status=="released" or row.status=="revoked" or row.status=="expired" end
local function metadata(row, mode)
    row.transport, row.source_identity, row.physical_device_identity = "xinput", "observed_stream", "unobserved"
    row.mode, row.native_consumption = mode or "observe", "unobserved"
    return row
end
local function fixture(options)
    local f = {constructed=true,native_authority=false,now=1000,api={},calls={},issued={},renewed={},
        sequence="9007199254740995",source_epoch="9007199254741009",context="9007199254741011",
        serial="9007199254741001",native_ms="9007199254741000",packet=23,user=2,in_flight=false}
    local function call(name, ...)
        table.insert(f.calls, {name=name,args={...}})
        if f.on_call then f.on_call(name, ...) end
    end
    local function owns(handle) return handle ~= nil and handle == f.handle end
    local function sync()
        -- What the SDK does once a game poll of the slot has seen the selected stream end (capture_sync and
        -- Capture::source_ended): no later report can be that stream's handback, so the release closes with none
        -- claimed. It stays quarantined, reads source_changed and counts no neutral release. An original still
        -- out, unknown callbacks or a failed service keep it releasing.
        local ended = f.capture
        if ended and f.stream_lost and ended.phase=="releasing" and not f.in_flight and not ended.callbacks_unknown
            and not f.service_failed then
            ended.phase, ended.debt, ended.quarantined, ended.reason = "complete", false, true, "source_changed"
            ended.generation, ended.revision = increment(ended.generation), increment(ended.revision)
            f.stream_ended = true
        end
        if not f.passive then return end
        local retained = f.capture and (f.capture.phase~="complete" or f.in_flight or f.capture.callbacks_unknown)
        f.passive.capture_reserved = retained == true
        f.passive.polls_in_flight = f.in_flight and 1 or 0
        if terminal(f.passive) then f.passive.source_released = not retained and not f.in_flight end
        if f.capture then f.capture.polls_in_flight = f.in_flight and 1 or 0 end
    end
    -- The public API always supplies its neutral fact beside the raw integer pad.
    function f.publish(pad, equal_ms, rest)
        f.serial = increment(f.serial)
        if not equal_ms then f.native_ms = increment(f.native_ms) end
        f.sample = metadata({sequence=f.sequence,source_epoch=f.source_epoch,context_generation=f.context,
            observation_serial=f.serial,observed_ms=f.native_ms,user=f.user,packet=f.packet,pad=copy(pad or neutral()),
            neutral=rest~=false})
        if f.passive then
            f.passive.status, f.passive.observed_ms, f.passive.last_observation = "active", f.native_ms, f.serial
        end
    end
    function f.activate()
        assert(f.capture, "fixture needs an admitted capture before publication")
        f.capture.phase, f.capture.debt = "capturing", true
        f.capture.publications = "1"
        sync()
    end
    function f.complete_capture()
        assert(f.capture, "fixture needs capture duty")
        f.capture.phase, f.capture.debt = "complete", false
        f.capture.quarantined = false
        f.capture.publications, f.capture.neutral_releases = increment(f.capture.publications), increment(f.capture.neutral_releases)
        f.capture.generation, f.capture.revision = increment(f.capture.generation), increment(f.capture.revision)
        sync()
    end
    -- A game poll of the slot failed: the controller is gone. The SDK gives the slot another stream identity, ends
    -- a live lease as source_unavailable and revokes the capture, which is quarantined because its stream is not
    -- there. This is that poll's own answer; the release closes on the SDK's next sync (above).
    function f.lose_stream()
        f.stream_lost, f.slot_empty = true, true
        if f.passive and not terminal(f.passive) then
            f.passive.status, f.passive.reason = "revoked", "source_unavailable"
        end
        local lost = f.capture
        if lost and lost.phase~="complete" then
            if lost.phase~="releasing" then
                lost.generation, lost.revision = increment(lost.generation), increment(lost.revision)
                lost.reason = "authority_lost"
            end
            lost.phase = lost.debt and "releasing" or "complete"
            lost.quarantined = lost.debt
        end
    end
    -- A controller is in the slot again. To the SDK it is another stream, which it passes through untouched.
    function f.return_pad()
        f.slot_empty = false
        f.source_epoch = increment(f.source_epoch)
    end
    f.api.lease = function(user)
        call("lease", user)
        if f.handle then return nil, "busy" end
        if f.slot_empty then return nil, "source_unavailable" end
        f.user, f.handle, f.sample = user, newproxy(), nil
        f.passive = metadata({sequence=f.sequence,source_epoch=f.source_epoch,context_generation=f.context,
            user=user,status="warming",reason="none",polls_in_flight=0,requested_ms="9007199254740997",
            expires_ms="9007199254741247",observed_ms="0",last_observation="0",renewals="0",
            source_released=false,capture_reserved=false,orphaned=false})
        return f.handle
    end
    f.api.lease_read = function(handle)
        call("lease_read", handle)
        if not owns(handle) or not f.sample or terminal(f.passive) then return nil, "unavailable" end
        local row, epoch = copy(f.sample), newproxy()
        row.epoch = epoch
        f.issued[epoch] = copy(f.sample)
        f.last_issued = epoch
        return row
    end
    f.api.lease_renew = function(handle, issued)
        call("lease_renew", handle, issued)
        local sample = type(issued)=="table" and getmetatable(issued)==nil and
            issued.epoch==f.last_issued and f.issued[issued.epoch] or nil
        if not owns(handle) or not sample or sample.observation_serial ~= f.sample.observation_serial or
            f.renewed[sample.observation_serial] then return false, "stale_epoch" end
        f.renewed[sample.observation_serial] = true
        f.passive.renewals = increment(f.passive.renewals)
        return true
    end
    f.api.lease_state = function(handle)
        call("lease_state", handle)
        if not owns(handle) or not f.passive then return nil, "unavailable" end
        sync()
        return copy(f.passive)
    end
    f.api.lease_release = function(handle)
        call("lease_release", handle)
        if not owns(handle) or not f.passive or terminal(f.passive) then return false, "unavailable" end
        f.passive.status, f.passive.reason = "released", "cancelled"
        if f.capture and f.capture.phase~="complete" then
            if f.capture.phase~="releasing" then
                f.capture.generation,f.capture.revision=increment(f.capture.generation),increment(f.capture.revision)
            end
            f.capture.phase, f.capture.reason = "releasing", "cancelled"
            if not f.capture.debt then f.capture.phase = "complete" end
        end
        sync()
        return true
    end
    f.api.lease_acknowledge = function(handle)
        call("lease_acknowledge", handle)
        sync()
        if not owns(handle) or not f.passive or not terminal(f.passive) or not f.passive.source_released or
            f.passive.capture_reserved then return false, "busy" end
        f.passive, f.handle, f.sample = nil, nil, nil
        return true
    end
    f.api.lease_capture = function(handle, issued)
        call("lease_capture", handle, issued)
        local sample = type(issued)=="table" and getmetatable(issued)==nil and
            issued.epoch==f.last_issued and f.issued[issued.epoch] or nil
        if not owns(handle) or not sample or sample.observation_serial ~= f.sample.observation_serial then return false, "authority_lost" end
        if f.capture_refusal then return false, f.capture_refusal end
        if f.capture then return false, "busy" end
        f.capture = metadata({sequence=f.sequence,source_epoch=f.source_epoch,context_generation=f.context,user=f.user,
            phase="waiting_neutral",reason="none",debt=false,quarantined=false,polls_in_flight=0,callbacks_unknown=false,orphaned=false,generation="9007199254741020",
            revision="9007199254741022",expires_ms="9007199254741247",publications="0",neutral_releases="0"}, "capture")
        sync()
        return true
    end
    f.api.lease_capture_state = function(handle)
        call("lease_capture_state", handle)
        if not owns(handle) or not f.capture then return nil, "unavailable" end
        sync()
        local row=copy(f.capture)
        if f.sync_count_missing then row.polls_in_flight=nil end
        return row
    end
    f.api.lease_release_capture = function(handle)
        call("lease_release_capture", handle)
        if not owns(handle) or not f.capture or f.capture.phase=="complete" then return false, "unavailable" end
        if f.capture.phase~="releasing" then
            f.capture.generation,f.capture.revision=increment(f.capture.generation),increment(f.capture.revision)
        end
        f.capture.reason = "cancelled"
        if f.capture.debt then f.capture.phase = "releasing"
        else f.capture.phase = "complete" end
        sync()
        return true
    end
    f.api.lease_acknowledge_capture = function(handle)
        call("lease_acknowledge_capture", handle)
        -- Only a confirmed same-stream handback, or the end of that stream, with drained callbacks can retire it.
        -- Either ends the slot's packet translator, which the SDK's ACK requires; a quarantined receipt passes
        -- here only when the stream ended. The call does not sync: the Source must have read the receipt first.
        if not owns(handle) or not f.capture or f.capture.phase~="complete" or f.capture.debt or
            f.capture.quarantined and not f.stream_ended or f.capture.callbacks_unknown or f.in_flight then return false, "busy" end
        f.capture, f.stream_lost, f.stream_ended = nil, false, false
        sync()
        return true
    end
    f.source = Source.new(f.api, options)
    function f.step(gates)
        f.now += 1
        return f.source:step(f.now, gates or {allow_acquire=true,allow_drive=true})
    end
    function f.count(name)
        local count = 0
        for _, item in ipairs(f.calls) do if item.name == name then count += 1 end end
        return count
    end
    function f.start()
        assert(f.source:arm(f.user, f.now))
        f.step()
        f.publish(); f.step()
        assert(f.capture, "fixture expected one admitted key")
        f.activate(); f.publish()
        return f.step()
    end
    return f
end

-- Regression input is constructed. No service below is a native capability.
local function core_fixture(check)
    local f=fixture()
    local R={input=f.api,time={},menu={},skater={},level={},storage={},json={},entities={},world={physics={}}}
    f.clock_calls=0
    function R.time.now()
        f.clock_calls+=1
        if f.clock_hook then return f.clock_hook(f.clock_calls) end
        return f.now
    end
    function R.input.focus() return {focused=true,interface_open=false,gameplay=true} end
    function R.input.allowed() return true end
    function R.menu.game() return {open=false} end
    function R.skater.get() return {airborne=false,position=vector.create(0,0,0),heading=0} end
    function R.skater.telemetry() return {skater=true,airborne=false,vertical=0,teleport_pending=false,
        watch={valid=true,state=504,ragdoll_known=true,ragdoll=false,wipeouts=0}} end
    function R.level.current() return {name="constructed"} end
    function R.storage.get() return nil end
    function R.storage.set() end
    function R.json.encode() return "constructed bounded diagnostic" end
    local function forbidden() error("constructed cleanup must never acquire a body or publish input",0) end
    for _,name in {"bounds","set","status","remove"} do R.entities[name]=forbidden end
    for _,name in {"create","read","release","reserve_follow","publish_follow","read_follow","stop_follow",
        "acknowledge_follow","probe_batch","submit","receipt","acknowledge"} do R.world.physics[name]=forbidden end
    for _,name in {"pulse","pulse_state","pulse_cancel","pulse_acknowledge"} do R.input[name]=forbidden end
    -- Existing Core.new shared-state fixture seam. This seeded owner has never
    -- mounted a body or run request_mount; no once-per-VM guard is reset.
    local T={phase="armed",used=true,active=true,slot=f.user,generation=1,cancel_version=0,
        calls={},counts={},receipts={},omitted_calls=0,omitted_receipts=0,remove_attempted={},remove_accepted={},
        arm_at=f.now,ready_since=f.now-199,ready_last=f.now-1,ready_ticks=9,level="constructed",wipeouts=0}
    f.owner=Core.new(R,{qualification_only=true},T)
    f.T=T
    check(f.owner:prepare_backend()==true,"existing backend construction binds the real Core/Source path")
    f.owner:step(16)
    check(T.source_armed~=true and f.count("lease")==0,"199 ms and ten ready ticks cannot arm Core")
    T.ready_ticks=8;f.now+=1;f.owner:step(16)
    check(T.source_armed~=true and f.count("lease")==0,"200 ms without ten ready ticks cannot arm Core")
    f.now+=1;f.owner:step(16)
    check(T.source_armed==true and f.count("lease")==1,"constructed Core arms exactly one selected lease")
    f.publish();f.now+=16;f.owner:step(16)
    check(f.capture and f.capture.phase=="waiting_neutral","real Core reaches admitted waiting capture without a body")
    f.activate()
    check(f.owner:request_stop("constructed owner stop")==true,"Core Stop revokes its constructed owner")
    f.stop_at=T.stop_at
    check(type(f.stop_at)=="number" and f.count("lease_release")==1 and f.count("lease_release_capture")==1,
        "both original releases occur exactly once")
    f.now=f.stop_at+4001;f.owner:step(16)
    check(f.owner:status().source.cleanup_unknown==true,"the original Source4s watchdog still latches UNKNOWN")
    f.clock_calls=0
    return f
end

function Tests.run()
    local cases,assertions=0,0
    local function check(v,why) assertions+=1;assert(v,why) end
    local function denied(row,why) check(type(row)=="table" and row.input_ok==false,why) end
    local gate={allow_acquire=true,allow_drive=true,allow_cleanup_reconcile=true}
    local function unknown(f)
        local active=f.start()
        check(active.input_ok==true,"constructed active Source before Stop")
        f.source:stop("constructed stop")
        local stop=f.now
        f.now=stop+4001
        local row=f.source:step(f.now)
        check(row.cleanup_unknown and row.cleanup_pending and row.input_ok==false,"original4s UNKNOWN remains visible")
        return active,stop,f.handle
    end
    local function no_resurrection(f,active,handle)
        check(f.source:authorize(active)==false and f.source:authorize(active,true)==false,
            "old publication is not authorized during or after cleanup")
        check(f.count("lease")==1 and f.count("lease_capture")==1,"cleanup never reacquires or recaptures")
        check(f.count("lease_release")==1 and f.count("lease_release_capture")==1,"cleanup never resends either release")
        for _,row in f.calls do
            if row.name~="lease" then check(row.args[1]==handle,"every cleanup API retains the exact original handle") end
        end
    end
    do
        cases+=1
        local f=fixture();unknown(f);f.complete_capture()
        local before=#f.calls
        for _,g in {false,{allow_cleanup_reconcile=false},{allow_cleanup_reconcile=1}} do
            f.now+=16;local row=f.source:step(f.now,g)
            check(row.cleanup_unknown and row.cleanup_pending,"default/false/nonboolean gate retains UNKNOWN")
        end
        check(#f.calls==before,"legacy callers never resume native polling after4s")
    end
    do
        cases+=1
        local f=fixture();local active,stop,handle=unknown(f)
        f.now=stop+5000;f.complete_capture()
        local row=f.source:step(f.now,gate)
        denied(row,"late cleanup never drives input")
        check(row.phase=="complete" and not row.cleanup_pending and not row.cleanup_unknown and row.lease_handle==nil,
            "strict late native capture+lease ACK resolves UNKNOWN")
        check(f.count("lease_acknowledge_capture")==1 and f.count("lease_acknowledge")==1,"both ACKs are actually accepted")
        no_resurrection(f,active,handle)
        local before=#f.calls;f.now+=16;f.source:step(f.now,gate)
        check(#f.calls==before,"completed key is never queried again")
    end
    do
        cases+=1
        local f=fixture();local active,stop,handle=unknown(f)
        f.capture.reason="interference"
        for _,offset in {5000,10000,19999} do
            f.now=stop+offset;local row=f.source:step(f.now,gate)
            check(row.phase=="cleanup_unknown" and row.cleanup_pending and row.cleanup_unknown,
                "known interfering/releasing debt remains UNKNOWN without a transient draining state")
            check(not f.source:arm(f.user,f.now),"retained debt cannot rearm")
        end
        check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,"debt is never ACKed")
        no_resurrection(f,active,handle)
    end
    do
        cases+=1
        local f=fixture();unknown(f);f.complete_capture();f.in_flight=true
        denied(f.source:step(f.now+16,gate),"in-flight ACK refusal cannot restore input")
        check(f.source:status().cleanup_unknown and f.count("lease_acknowledge")==0,"published callback debt prevents both ACKs")
        f.in_flight=false;local row=f.source:step(f.now+32,gate)
        check(row.phase=="complete","same handle can finish once native ACK is actually accepted")
    end
    do
        cases+=1
        local f=fixture();unknown(f);f.complete_capture()
        local real=f.api.lease_acknowledge_capture
        f.api.lease_acknowledge_capture=function() error("constructed ACK error") end
        local row=f.source:step(f.now+16,gate)
        check(row.cleanup_unknown and f.count("lease_acknowledge")==0,"capture ACK throw remains retained")
        f.api.lease_acknowledge_capture=real
        check(f.source:step(f.now+32,gate).phase=="complete","a later actual ACK can resolve the same stopped handle")
    end
    -- A native menu passes input through without proving the old stream's handback, and so does a controller whose
    -- loss the SDK has not seen: while the game does not poll the emptied slot, the reports only stop, the lease
    -- goes stale and the stream keeps its identity. Neither elapsed time nor a new source may erase that debt. It
    -- ends with the same stream's handback, which a pad polled in that slot again can still give.
    do
        cases+=1
        local f=fixture();local active,stop,handle=unknown(f)
        local renewals=f.count("lease_renew")
        f.passive.status,f.passive.reason="expired","source_stale"
        f.capture.reason,f.capture.quarantined="authority_lost",true
        for _,offset in {5000,10000,30000} do
            f.now=stop+offset
            local row=f.source:step(f.now,gate)
            check(row.cleanup_unknown and row.cleanup_pending and not row.input_ok and
                row.lease_handle==handle and f.capture.phase=="releasing" and f.capture.debt,
                "an unseen loss remains releasing after the SDK and caller time bounds")
            check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,
                "a stream that only went quiet cannot reach either ACK")
        end
        -- A new stream's complete DTO is not the old stream's handback.
        f.complete_capture();f.capture.source_epoch="16"
        f.now+=16;local row=f.source:step(f.now,gate)
        check(row.cleanup_unknown and f.count("lease_acknowledge_capture")==0,
            "a replacement stream cannot discharge the old key")
        f.capture.source_epoch=f.source_epoch
        f.in_flight=true
        f.now+=16;row=f.source:step(f.now,gate)
        check(row.cleanup_unknown and row.capture_state.polls_in_flight==1 and
            f.count("lease_acknowledge_capture")==0,"a complete handback still waits for exact callback drain")
        f.in_flight=false
        f.now+=16;row=f.source:step(f.now,gate)
        check(row.phase=="complete" and row.lease_handle==nil and not row.cleanup_pending and not row.input_ok,
            "only confirmed same-key handback and actual ACKs resolve retained cleanup")
        check(f.count("lease_acknowledge_capture")==1 and f.count("lease_acknowledge")==1,
            "passive ACK follows the debt-free drained capture ACK")
        check(f.count("lease_renew")==renewals,"disconnect cleanup never renews authority")
        no_resurrection(f,active,handle)
    end
    -- A loss the SDK has seen: a game poll of the slot failed, so the stream is over and its identity is never
    -- issued again. No report can be its handback, and the SDK closes the release once the capture's own callbacks
    -- have drained, saying that no handback was seen. That receipt resolves the retained cleanup, at any time
    -- after the stop, and the Source can then be armed for the controller that comes back.
    do
        cases+=1
        local f=fixture();local active,stop,handle=unknown(f)
        local renewals=f.count("lease_renew")
        f.lose_stream();f.in_flight=true
        for _,offset in {5000,10000,30000} do
            f.now=stop+offset
            local row=f.source:step(f.now,gate)
            check(row.cleanup_unknown and row.cleanup_pending and not row.input_ok and row.lease_handle==handle and
                row.capture_state.phase=="releasing" and row.capture_state.debt and row.capture_state.quarantined and
                row.capture_state.polls_in_flight==1,
                "an ended stream stays releasing while one of its originals is still out")
            check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,
                "and reaches neither ACK meanwhile")
            check(not f.source:arm(f.user,f.now),"nor a new session")
        end
        f.in_flight=false
        f.now+=16;local row=f.source:step(f.now,gate)
        check(row.phase=="complete" and row.lease_handle==nil and not row.cleanup_pending and not row.cleanup_unknown and
            not row.input_ok,"the ended stream's receipt resolves retained cleanup once its callbacks have drained")
        check(row.capture_state.phase=="complete" and not row.capture_state.debt and row.capture_state.quarantined and
            row.capture_state.reason=="source_changed" and row.capture_state.publications=="1" and
            row.capture_state.neutral_releases=="0","and the receipt kept claims no neutral handback")
        check(f.count("lease_acknowledge_capture")==1 and f.count("lease_acknowledge")==1,
            "passive ACK follows the ended capture's ACK")
        check(f.count("lease_renew")==renewals,"an ended stream is never renewed")
        no_resurrection(f,active,handle)
        local before=#f.calls;f.now+=16;f.source:step(f.now,gate)
        check(#f.calls==before,"the finished key is never queried again")
        -- The slot is still empty: the next session asks once and owes nothing. With a controller back it leases.
        check(f.source:arm(f.user,f.now),"a finished source can be armed again")
        f.now+=16;row=f.source:step(f.now,{allow_acquire=true,allow_drive=true})
        check(row.phase=="complete" and row.lease_handle==nil and not row.cleanup_pending and f.count("lease")==2,
            "an empty slot refuses the lease and leaves nothing behind")
        f.return_pad()
        check(f.source:arm(f.user,f.now),"and again after that refusal")
        f.now+=16;row=f.source:step(f.now,{allow_acquire=true,allow_drive=true})
        check(row.lease_handle~=nil and row.lease_handle~=handle and f.count("lease")==3,
            "the returned controller gets a new lease")
    end
    -- Unknown callbacks and a failed service are sticky: the SDK keeps the release even when its stream has ended,
    -- and so does the Source.
    for _,spec in {
        {"unknown callbacks",function(f) f.capture.callbacks_unknown,f.capture.reason=true,"exhausted" end},
        {"a failed service",function(f) f.service_failed=true end},
    } do
        cases+=1
        local f=fixture();local active,stop,handle=unknown(f)
        f.lose_stream();spec[2](f)
        for _,offset in {5000,30000,60000} do
            f.now=stop+offset
            local row=f.source:step(f.now,gate)
            check(row.cleanup_unknown and row.cleanup_pending and not row.input_ok and row.lease_handle==handle and
                row.capture_state.phase=="releasing" and row.capture_state.debt and row.capture_state.quarantined,
                "an ended stream stays retained with "..spec[1])
            check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,
                "and reaches neither ACK with "..spec[1])
            check(not f.source:arm(f.user,f.now),"nor a new session with "..spec[1])
        end
        no_resurrection(f,active,handle)
    end
    -- The stream-ended receipt with one fact changed. The constructed ACK would still accept each of these, so
    -- only the Source's own reading keeps them retained.
    local bad_ended={
        {"a reason other than the stream's end",function(f) f.capture.reason="authority_lost" end},
        {"no quarantine and no neutral release",function(f) f.capture.quarantined=false end},
        {"another stream's identity",function(f) f.capture.source_epoch="16" end},
        {"a missing callback count",function(f) f.sync_count_missing=true end},
        {"terminal debt",function(f) f.capture.debt=true end},
    }
    for _,spec in bad_ended do
        cases+=1
        local f=fixture();unknown(f);f.lose_stream()
        check(f.api.lease_capture_state(f.handle).phase=="complete" and f.stream_ended==true,"constructed stream-ended receipt")
        spec[2](f)
        local row=f.source:step(f.now+16,gate)
        check(row.cleanup_unknown and row.cleanup_pending and row.input_ok==false,
            "a completion with "..spec[1].." cannot resolve UNKNOWN")
        check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,
            "a completion with "..spec[1].." cannot reach either ACK")
    end
    -- Unknown callback duty is irrevocable. Unlike known callbacks, time and
    -- later samples cannot establish its total drain or complete its key.
    do
        cases+=1
        local f=fixture();local active,stop,handle=unknown(f)
        f.capture.callbacks_unknown,f.capture.quarantined,f.capture.reason=true,true,"exhausted"
        for _,offset in {5000,10000,30000,60000} do
            f.now=stop+offset
            local row=f.source:step(f.now,gate)
            check(row.cleanup_unknown and row.cleanup_pending and not row.input_ok and row.lease_handle==handle,
                "unknown callbacks permanently retain the original stopped handle")
            check(row.capture_state.phase=="releasing" and row.capture_state.callbacks_unknown and
                row.capture_state.debt and row.capture_state.quarantined,
                "unknown duty is never recast as a complete handback")
            check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,
                "neither elapsed time nor reconciliation can ACK unknown callback duty")
            check(not f.source:arm(f.user,f.now),"unknown callbacks never permit a replacement lease")
        end
        no_resurrection(f,active,handle)
    end
    local bad_capture={
        {"terminal debt",function(f) f.capture.debt=true end},
        {"wrong identity",function(f) f.capture.sequence="7" end},
        {"stale generation",function(f) f.capture.generation="1" end},
        {"missing neutral release",function(f) f.capture.neutral_releases="0" end},
        {"unknown callback duty",function(f) f.capture.callbacks_unknown=true end},
        {"missing callback count",function(f) f.sync_count_missing=true end},
    }
    for _,spec in bad_capture do
        cases+=1
        local f=fixture();unknown(f);f.complete_capture();spec[2](f)
        local row=f.source:step(f.now+16,gate)
        check(row.cleanup_unknown and row.cleanup_pending and row.input_ok==false,spec[1].." cannot resolve UNKNOWN")
        check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,spec[1].." cannot reach either ACK")
    end
    do
        cases+=1
        local f=fixture();unknown(f);f.complete_capture()
        local real=f.api.lease_acknowledge
        f.api.lease_acknowledge=function(h) check(h==f.handle,"lease ACK uses original handle");return false,"busy" end
        local row=f.source:step(f.now+16,gate)
        check(row.cleanup_unknown and row.lease_handle~=nil,"lease ACK false retains handle/UNKNOWN")
        f.api.lease_acknowledge=real
        check(f.source:step(f.now+32,gate).phase=="complete","later lease ACK success completes without re-ACKing erased capture")
        check(f.count("lease_acknowledge_capture")==1,"accepted capture ACK is not replayed")
    end
    do
        cases+=1
        local f=fixture();unknown(f);f.complete_capture();f.passive.status="active"
        local row=f.source:step(f.now+16,gate)
        check(row.cleanup_unknown and f.count("lease_acknowledge")==0,"contradictory passive terminal metadata is blocked")
    end
    do
        cases+=1
        local f=fixture();unknown(f);f.complete_capture()
        local before=#f.calls
        denied(f.source:step(f.now-1,gate),"regressed reconciliation clock denies input")
        check(#f.calls==before and f.source:status().cleanup_unknown,"clock refusal performs no native reconciliation")
    end
    do
        cases+=1
        local f=fixture()
        f.api.lease=function() error("unknown admission without a handle") end
        check(f.source:arm(f.user,f.now),"fixture arms before unknown admission")
        f.step();local before=#f.calls
        local row=f.source:step(f.now+5000,gate)
        check(row.cleanup_unknown and row.lease_handle==nil and #f.calls==before,"opt-in cannot invent/adopt a lost handle")
    end
    do
        cases+=1
        local f=core_fixture(check);f.now=f.stop_at+5000;f.complete_capture()
        local out=f.owner:step(16)
        check(out.source.phase=="complete" and out.source.cleanup_unknown==false,"real Core proxy accepts same-key late cleanup inside20s")
        check(out.phase=="done" and out.bike_cleanup_complete and not out.bike_authority and not out.cleanup_pending,
            "Core resolves only the original full cleanup conjunction")
        check(f.count("lease")==1 and f.count("lease_release")==1 and f.count("lease_release_capture")==1,"no new authority or release attempts")
        check(f.T.stop_at==f.stop_at and not f.T.cleanup_expired,"original watchdog anchor is not reset")
    end
    do
        cases+=1
        local f=core_fixture(check);f.complete_capture();f.now=f.stop_at+25000
        local out=f.owner:step(16)
        check(out.source.phase=="complete" and out.phase=="done" and out.stock_toggle_blocked==false,"a release that ends after the watchdog still completes")
        check(f.T.stop_at==f.stop_at and f.count("lease")==1 and f.count("lease_release")==1,"no watchdog reset, reacquire or second release")
    end
    do
        cases+=1
        local f=core_fixture(check);f.now=f.stop_at+25000;f.capture.reason="interference"
        local out=f.owner:step(16)
        check(out.source.cleanup_unknown and out.stock_toggle_blocked and f.count("lease_acknowledge_capture")==0,"an unfinished release past the watchdog stays unknown")
        f.now+=5000;f.complete_capture();out=f.owner:step(16)
        check(out.source.phase=="complete" and out.phase=="done","and finishes when the SDK does")
    end
    do
        cases+=1
        local f=core_fixture(check);f.complete_capture();f.now=f.stop_at+5000
        f.on_call=function(name) if name=="lease_capture_state" then f.owner:unload() end end
        local start=#f.calls;local out=f.owner:step(16)
        check(#f.calls==start+1 and out.unloaded and out.source.cleanup_unknown,"reentrant unload blocks subsequent ACK without losing UNKNOWN")
        check(f.count("lease_release")==1 and f.count("lease_release_capture")==1,"unload sends no duplicate release")
    end
    for _,bad in {"regressed","unavailable"} do
        cases+=1
        local f=core_fixture(check);f.complete_capture();f.now=f.stop_at+5000;f.clock_calls=0
        f.clock_hook=function(n) if n>=2 then if bad=="regressed" then return f.now-1 end;return nil end;return f.now end
        local before=#f.calls;local out=f.owner:step(16)
        check(#f.calls==before and f.T.clock_unknown,"bad fresh proxy clock blocks read/ACK: "..bad)
        check(out.source.cleanup_unknown and out.stock_toggle_blocked,"bad clock never grants stock authority: "..bad)
    end
    do
        cases+=1
        local f=core_fixture(check);f.complete_capture();f.in_flight=true;f.now=f.stop_at+5000
        local out=f.owner:step(16)
        check(out.source.cleanup_unknown and out.stock_toggle_blocked and f.count("lease_acknowledge")==0,"Core cannot treat failed capture ACK as source release")
    end
    do
        cases+=1
        local f=core_fixture(check);f.now=f.stop_at+5000;f.capture.reason="interference"
        local out=f.owner:step(16)
        check(out.source.cleanup_unknown and out.stock_toggle_blocked and f.count("lease_acknowledge_capture")==0,
            "real Core preserves SDK interference/debt UNKNOWN")
        f.now=f.stop_at+19999;f.complete_capture();out=f.owner:step(16)
        check(out.source.phase=="complete" and out.phase=="done" and not f.T.cleanup_expired,
            "actual terminal evidence immediately before original deadline can still resolve")
    end
    -- The same through the real Core: an ended stream finishes the whole cleanup, before or after the watchdog,
    -- and stays unknown for as long as the SDK keeps the release.
    do
        cases+=1
        local f=core_fixture(check);f.lose_stream();f.now=f.stop_at+5000
        local out=f.owner:step(16)
        check(out.source.phase=="complete" and out.source.cleanup_unknown==false and
            out.source.lease_handle_present==false,"real Core proxy accepts the ended stream's receipt")
        check(out.source.capture_state.phase=="complete" and out.source.capture_state.quarantined==true and
            out.source.capture_state.debt==false and out.source.capture_state.reason=="source_changed" and
            out.source.capture_state.neutral_releases=="0","and its status keeps what the SDK said")
        check(out.phase=="done" and out.bike_cleanup_complete and not out.bike_authority and not out.cleanup_pending and
            out.cleanup_unknown==false and out.stock_toggle_blocked==false,
            "Core reaches done through its original full cleanup conjunction")
        check(f.count("lease")==1 and f.count("lease_release")==1 and f.count("lease_release_capture")==1 and
            f.count("lease_acknowledge_capture")==1 and f.count("lease_acknowledge")==1,
            "no new authority or release attempts, and one ACK each")
        check(f.T.stop_at==f.stop_at and not f.T.cleanup_expired,"original watchdog anchor is not reset")
    end
    do
        cases+=1
        local f=core_fixture(check);f.lose_stream();f.in_flight=true;f.now=f.stop_at+25000
        local out=f.owner:step(16)
        check(out.source.cleanup_unknown and out.stock_toggle_blocked and out.cleanup_expired and
            out.source.capture_state.phase=="releasing" and f.count("lease_acknowledge_capture")==0,
            "an ended stream with an original still out stays unknown past the watchdog")
        f.in_flight=false;f.now+=5000;out=f.owner:step(16)
        check(out.source.phase=="complete" and out.phase=="done" and out.stock_toggle_blocked==false and
            out.cleanup_unknown==false,"and finishes when the SDK closes it")
        check(f.T.stop_at==f.stop_at and f.count("lease")==1 and f.count("lease_release")==1,
            "no watchdog reset, reacquire or second release")
    end
    do
        cases+=1
        local f=core_fixture(check);f.lose_stream()
        f.capture.callbacks_unknown,f.capture.reason=true,"exhausted"
        for _,offset in {5000,25000,120000} do
            f.now=f.stop_at+offset
            local out=f.owner:step(16)
            check(out.source.cleanup_unknown and out.stock_toggle_blocked and out.phase~="done" and
                out.bike_cleanup_complete==false,"real Core keeps an ended stream with unknown callbacks unknown")
        end
        check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,"and never asks for either ACK")
    end
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false,gameplay=false}
end
return Tests
