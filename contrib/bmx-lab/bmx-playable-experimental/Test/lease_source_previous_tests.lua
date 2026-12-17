-- Constructed ten-API fixtures only. newproxy values are test identities, never
-- native handles, source authority, physical controllers or gameplay evidence.
-- Requiring this module performs no API calls. Main owns eventual execution.
local Source = require("./lease_source")
local Identity = require("./lease_identity")
local Record = require("./ride_r1_record")
local Tests = {}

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
local button_names = {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"}
local button_bits = {1,2,4,8,16,32,64,128,256,512,4096,8192,16384,32768}
local function neutral()
    return {left_x=0,left_y=0,right_x=0,right_y=0,left_trigger=0,right_trigger=0,buttons=0}
end
local function terminal(status) return status=="released" or status=="revoked" or status=="expired" end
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
        if terminal(f.passive.status) then f.passive.source_released = not retained and not f.in_flight end
    end
    function f.publish(pad, equal_ms, rest)
        f.serial = increment(f.serial)
        if not equal_ms then f.native_ms = increment(f.native_ms) end
        f.sample = metadata({sequence=f.sequence,source_epoch=f.source_epoch,context_generation=f.context,
            observation_serial=f.serial,observed_ms=f.native_ms,user=f.user,packet=f.packet,pad=copy(pad or neutral()),
            neutral=rest==nil and true or rest})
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
    -- This explicit fixture action stands for a confirmed same-source physical
    -- rest AND complete raw handback, never elapsed time or a menu bypass.
    function f.complete_capture()
        assert(f.capture, "fixture needs capture duty")
        f.capture.phase, f.capture.debt = "complete", false
        f.capture.quarantined, f.capture.callbacks_unknown = false, false
        f.capture.publications, f.capture.neutral_releases = increment(f.capture.publications), increment(f.capture.neutral_releases)
        f.capture.generation, f.capture.revision = increment(f.capture.generation), increment(f.capture.revision)
        sync()
    end
    -- A game poll of the slot failed: the controller is gone. The SDK gives the slot another stream identity, ends
    -- the lease as source_unavailable and revokes the capture, which is quarantined because its stream is not
    -- there. This is that poll's own answer; the release closes on the SDK's next sync (above).
    function f.lose_stream()
        f.stream_lost, f.slot_empty = true, true
        if f.passive and not terminal(f.passive.status) then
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
            user=user,status="warming",reason="none",requested_ms="9007199254740997",
            expires_ms="9007199254741247",observed_ms="0",last_observation="0",renewals="0",
            source_released=false,capture_reserved=false,orphaned=false,polls_in_flight=0})
        return f.handle
    end
    f.api.lease_read = function(handle)
        call("lease_read", handle)
        if not owns(handle) or not f.sample or terminal(f.passive.status) then return nil, "unavailable" end
        local row, epoch = copy(f.sample), newproxy()
        row.epoch = epoch
        f.issued[epoch] = copy(f.sample)
        table.freeze(row.pad)
        f.last_issued = table.freeze(row)
        return f.last_issued
    end
    local function proof(value)
        if type(value)~="table" or getmetatable(value)~=nil or not f.last_issued or value.epoch~=f.last_issued.epoch then return nil end
        return f.issued[value.epoch]
    end
    f.api.lease_renew = function(handle, issued)
        call("lease_renew", handle, issued)
        local sample = proof(issued)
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
        local row=copy(f.passive)
        if f.in_flight then row.polls_in_flight=1 end
        return row
    end
    f.api.lease_release = function(handle)
        call("lease_release", handle)
        if not owns(handle) or not f.passive or terminal(f.passive.status) then return false, "unavailable" end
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
        if not owns(handle) or not f.passive or not terminal(f.passive.status) or not f.passive.source_released or
            f.passive.capture_reserved or f.in_flight then return false, "busy" end
        f.passive, f.handle, f.sample = nil, nil, nil
        return true
    end
    f.api.lease_capture = function(handle, issued)
        call("lease_capture", handle, issued)
        local sample = proof(issued)
        if not owns(handle) or not sample or sample.observation_serial ~= f.sample.observation_serial then return false, "authority_lost" end
        if f.capture_refusal then return false, f.capture_refusal end
        if f.capture then return false, "busy" end
        f.capture = metadata({sequence=f.sequence,source_epoch=f.source_epoch,context_generation=f.context,user=f.user,
            phase="waiting_neutral",reason="none",quarantined=false,generation="9007199254741020",
            revision="9007199254741022",expires_ms="9007199254741247",publications="0",neutral_releases="0",
            debt=false,polls_in_flight=0,callbacks_unknown=false,orphaned=false}, "capture")
        sync()
        return true
    end
    f.api.lease_capture_state = function(handle)
        call("lease_capture_state", handle)
        if not owns(handle) or not f.capture then return nil, "unavailable" end
        sync()
        local row=copy(f.capture)
        if f.in_flight then row.polls_in_flight=1 end
        return row
    end
    f.api.lease_release_capture = function(handle)
        call("lease_release_capture", handle)
        if not owns(handle) or not f.capture or f.capture.phase=="complete" then return false, "unavailable" end
        if f.capture.phase~="releasing" then
            f.capture.generation,f.capture.revision=increment(f.capture.generation),increment(f.capture.revision)
        end
        f.capture.reason = "cancelled"
        f.capture.phase = f.capture.debt and "releasing" or "complete"
        sync()
        return true
    end
    f.api.lease_acknowledge_capture = function(handle)
        call("lease_acknowledge_capture", handle)
        -- The SDK's own rule is complete, out of debt, callbacks known and drained, and the slot's packet translator
        -- ended. Only a handback or the end of the stream ends the translator, so a quarantined receipt passes
        -- here only when the stream ended. The call does not sync: the Source must have read the receipt first.
        if not owns(handle) or not f.capture or f.capture.phase~="complete" or f.capture.debt or
            f.capture.quarantined and not f.stream_ended or f.capture.callbacks_unknown or
            f.capture.polls_in_flight~=0 or f.in_flight then return false, "busy" end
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

function Tests.run()
    local cases, assertions = 0, 0
    local function check(value, why) assertions += 1 assert(value, why) end
    local function denied(frame, why) check(type(frame)=="table" and frame.input_ok==false, why) end
    do
        cases += 1
        check(Identity.is_u64("18446744073709551615") and Identity.is_u64("0"),"canonical uint64 endpoints accepted")
        for _,bad in ipairs({"18446744073709551616","00","01","+1","1.0","1e3","",false,1})do
            check(not Identity.is_u64(bad),"overflow, leading zero and noncanonical/native-number input refused")
        end
        check(Identity.compare("9007199254740993","9007199254740992")==1,"identities above 2^53 differ by one exactly")
        check(Identity.compare("18446744073709551615","18446744073709551615")==0,"MAX_U64 remains exact")
        check(Identity.bounded_delta("10000000000000000000","9999999999999999999",1)==1,"decimal subtraction borrows across all digits")
        check(Identity.bounded_delta("18446744073709551615","18446744073709551600",15)==15,"exact bounded difference accepted at limit")
        check(Identity.bounded_delta("18446744073709551615","18446744073709551599",15)==nil,"difference limit plus one refuses")
        check(Identity.bounded_delta("9007199254740992","9007199254740993",100)==nil,"native publication clock regression refuses")
        check(Identity.bounded_delta("9007199254740993","9007199254740993",0)==0,"genuine equal-ms difference remains zero")
    end
    do
        cases += 1
        local f = fixture()
        local independent = fixture()
        check(f.source~=independent.source,"successive constructors create independent source instances")
        for _,object in ipairs({f.source,independent.source})do
            check(table.isfrozen(object),"source instances are frozen after construction")
            check(getmetatable(object)=="locked","source instance metatable remains protected")
            check(not pcall(function()rawset(object,"fixture_mutation",true)end),"rawset cannot mutate a constructed source")
            check(not pcall(function()setmetatable(object,{})end),"source instance metatable cannot be replaced")
        end
        check(#f.calls==0 and #independent.calls==0,"both independent constructions must not acquire input")
        check(f.source:arm(2,f.now),"explicit fixture arm")
        check(#f.calls==0,"arm records intent without a native request")
        denied(f.step({}),"missing caller gates grant no input")
        check(f.count("lease")==0,"false acquire gate never calls lease")
        f.step({allow_acquire=true,allow_drive=false})
        check(f.count("lease")==1,"one explicit selected slot acquisition")
        for _=1,3 do denied(f.step(),"warming has no sample authority") end
        check(f.count("lease")==1 and f.count("lease_capture")==0,"warming does not retry/fabricate sample")
    end
    do
        cases += 1
        local f = fixture(); local frame = f.start()
        check(frame.input_ok==true and frame.phase=="capturing","only native-shaped capturing facts admit input")
        check(frame.sample.source_epoch=="9007199254741009" and frame.sample.user==2,"exact64 identity and actual slot retained")
        check(frame.lease_handle==f.handle and frame.sample.epoch==nil,"real opaque handle returned but input epoch stays private")
        local renewals = f.count("lease_renew")
        local duplicate = f.step()
        check(duplicate.input_ok and not duplicate.new_observation,"new epoch userdata does not turn a duplicate ordinal into a sample")
        check(f.count("lease_renew")==renewals,"duplicate source ordinal never renews")
        f.publish(nil,true)
        check(f.step().new_observation,"fresh ordered observation may have zero native-ms elapsed")
        local status=f.source:status(); local original=status.sample.source_epoch
        pcall(function()status.sample.source_epoch="1"end)
        check(f.source:status().sample.source_epoch==original,"status snapshots cannot mutate retained identity")
        check(f.count("lease_capture")==1,"one successful capture per lease")
    end
    do
        cases += 1
        local f=fixture();assert(f.source:arm(2,f.now));f.step();f.capture_refusal="source_stale"
        f.publish();denied(f.step(),"refused capture cannot admit input")
        local attempts=f.count("lease_capture")
        for _=1,3 do denied(f.step(),"same refused ordinal stays unqualified") end
        check(f.count("lease_capture")==attempts,"capture retry needs a later fresh observation")
        f.capture_refusal=nil;f.publish();denied(f.step(),"admission still waits for capture publication")
        check(f.count("lease_capture")==attempts+1,"one retry on a later observation")
    end
    local faults = {
        function(f)f.sample.observation_serial="9007199254740999"end,
        function(f)f.sample.observed_ms="9007199254740999"end,
        function(f)f.sample.pad.buttons=0x1000 end,
        function(f)f.sample.packet+=1 end,
        function(f)f.sample.source_epoch="9007199254741010"end,
        function(f)f.sample.context_generation="9007199254741012"end,
        function(f)f.sample.user=1 end,
        function(f)f.sample.source_epoch="09007199254741009"end,
        function(f)f.sample.source_epoch="18446744073709551616"end,
        function(f)f.sample.pad.left_x=0/0 end,
        function(f)f.sample.pad.buttons=nil end,
        function(f)f.capture.quarantined=true end,
        function(f)f.capture.debt=false end,
        function(f)f.capture.native_consumption="proven"end,
        function(f)f.capture.phase="waiting_neutral" end,
        function(f)f.capture.generation="1"end,
        function(f)f.capture.revision="1"end,
    }
    for _, fault in ipairs(faults) do
        cases += 1
        local f=fixture();check(f.start().input_ok,"fault begins from constructed admitted input")
        fault(f);denied(f.step(),"regression/replacement/inconsistent source or capture facts revoke input")
        check(f.count("lease")==1,"loss never automatically acquires a replacement lease")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"public-contract source captures before proof inspection")
        local renew,capture
        for _,entry in ipairs(f.calls) do
            if entry.name=="lease_renew" then renew=entry.args[2] end
            if entry.name=="lease_capture" then capture=entry.args[2] end
        end
        for _,issued in ipairs({renew,capture}) do
            check(type(issued)=="table" and type(issued.epoch)=="userdata" and table.isfrozen(issued),
                "renewal and admission retain the whole actual issued sample")
            check(type(issued.pad.buttons)=="number" and issued.pad.playstation==nil and table.isfrozen(issued.pad),
                "normalization never edits the SDK's frozen raw Pad")
        end
        check(f.api.lease_renew(f.handle,f.last_issued.epoch)==false,"epoch-only private renewal shape is refused")
        check(f.api.lease_capture(f.handle,f.last_issued.epoch)==false,"epoch-only private capture shape is refused")
        local next_pad=neutral();next_pad.left_x=-32768;next_pad.right_trigger=255;next_pad.buttons=0x8000
        f.publish(next_pad,false,false)
        local frame=f.step()
        check(frame.input_ok and frame.sample.pad.left_x==-1 and frame.sample.pad.right_trigger==1 and frame.sample.pad.buttons.y,
            "raw public sample becomes the existing normalized action view")
        check(f.last_issued.pad.left_x==-32768 and f.last_issued.pad.right_trigger==255 and f.last_issued.pad.buttons==0x8000,
            "the issued proof still carries its original integers after mapping")
    end
    for index,name in ipairs(button_names) do
        cases += 1
        local f=fixture();check(f.start().input_ok,"button mapping begins with a public source")
        local pad=neutral();pad.buttons=button_bits[index]
        f.publish(pad,false,false)
        local frame=f.step()
        check(frame.input_ok,"one raw XInput button remains a valid observation")
        for _,other in ipairs(button_names) do
            check(frame.sample.pad.buttons[other]==(other==name),"only the corresponding named action bit is set: "..name)
        end
    end
    for _,name in ipairs({"left_x","left_y","right_x","right_y"}) do
        for _,value in ipairs({-32768,-32767,-1,0,1,32766,32767}) do
            cases += 1
            local f=fixture();check(f.start().input_ok,"axis mapping begins with a public source")
            local pad=neutral();pad[name]=value
            f.publish(pad,false,math.abs(value)<7000)
            local frame=f.step()
            check(frame.input_ok and frame.sample.pad[name]==value/(value<0 and 32768 or 32767),
                "signed integer normalization preserves both endpoints and near-zero signs: "..name)
        end
    end
    for _,name in ipairs({"left_trigger","right_trigger"}) do
        for _,value in ipairs({0,1,30,31,254,255}) do
            cases += 1
            local f=fixture();check(f.start().input_ok,"trigger mapping begins with a public source")
            local pad=neutral();pad[name]=value
            f.publish(pad,false,value<=30)
            local frame=f.step()
            check(frame.input_ok and frame.sample.pad[name]==value/255,"trigger normalization keeps proportional travel: "..name)
        end
    end
    for _,bad in ipairs({
        function(f)f.sample.pad.left_x=.5 end,
        function(f)f.sample.pad.left_y=-32769 end,
        function(f)f.sample.pad.right_x=32768 end,
        function(f)f.sample.pad.left_trigger=-1 end,
        function(f)f.sample.pad.right_trigger=256 end,
        function(f)f.sample.pad.buttons=65536 end,
        function(f)f.sample.pad.buttons={} end,
        function(f)f.sample.native_consumption=nil end,
        function(f)f.sample.neutral=nil end,
        function(f)f.capture.debt=nil end,
        function(f)f.capture.callbacks_unknown=nil end,
        function(f)f.capture.polls_in_flight=nil end,
        function(f)f.capture.polls_in_flight=129 end,
        function(f)f.capture.orphaned=nil end,
        function(f)f.passive.polls_in_flight=nil end,
    }) do
        cases += 1
        local f=fixture();check(f.start().input_ok,"malformed public fact starts from a valid source")
        bad(f);denied(f.step(),"missing public facts and private/invalid pad shapes stop the source")
        check(f.source:status().lease_handle~=nil and f.count("lease_acknowledge")==0,
            "malformed facts cannot discharge retained cleanup")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"reserved-bit observation begins with a public source")
        local pad=neutral();pad.buttons=0x0c00
        f.publish(pad,false,false)
        local frame=f.step()
        check(frame.input_ok and frame.sample.neutral==false,"unknown physical bits are not mistaken for exact neutral")
        for _,name in ipairs(button_names) do check(not frame.sample.pad.buttons[name],"reserved bits invent no named action") end
    end
    do
        cases += 1
        local f=fixture();local active=f.start();check(active.input_ok,"menu trial begins with an actual capturing receipt")
        f.passive.status,f.passive.reason="revoked","menu_open"
        f.capture.phase,f.capture.reason="releasing","menu_open"
        f.capture.generation,f.capture.revision=increment(f.capture.generation),increment(f.capture.revision)
        denied(f.step(),"opening the native menu stops the selected source")
        check(f.source:authorize(active)==false,"a pre-menu action frame cannot authorize another force")
        f.now+=1001
        denied(f.step(),"the one-second native boundary is not completion")
        check(f.capture.debt and f.capture.phase=="releasing" and f.count("lease_acknowledge_capture")==0,
            "menu bypass leaves native debt and the exact source handle retained")
        local acquisitions=f.count("lease")
        denied(f.step({allow_acquire=true,allow_drive=true}),"closing the menu does not revive a revoked source")
        check(f.count("lease")==acquisitions,"restoring gameplay gates cannot acquire replacement input")
        f.complete_capture()
        check(f.step().phase=="complete","confirmed same-source raw handback permits the two native acknowledgements")
        check(f.count("lease_acknowledge_capture")==1 and f.count("lease_acknowledge")==1,"each ownership is acknowledged once")
        check(f.source:arm(f.user,f.now),"only explicit rearming after handback permits a new source")
        check(f.count("lease")==acquisitions,"rearming itself still publishes no native request")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"unknown-callback trial begins with capture output")
        f.capture.phase,f.capture.reason,f.capture.callbacks_unknown,f.capture.quarantined="releasing","exhausted",true,true
        denied(f.step(),"unknown callback duty stops input")
        f.now+=5000
        denied(f.step({allow_cleanup_reconcile=true}),"reconciliation cannot erase unknown callback duty")
        check(f.source:status().cleanup_unknown and f.capture.debt and f.count("lease_acknowledge_capture")==0,
            "timeouts and a zero known callback count do not manufacture full drain")
    end
    do
        -- The controller is unplugged mid-ride. No report of that stream can come again, so the SDK closes the
        -- release without a handback and says so. The Source acknowledges that receipt, and a later session
        -- leases the controller that comes back.
        cases += 1
        local f=fixture();local active=f.start();check(active.input_ok,"lost-stream trial begins with capture output")
        f.lose_stream()
        denied(f.step(),"the failed poll stops the selected source")
        check(f.source:authorize(active)==false,"a frame from before the loss cannot authorize another force")
        check(f.count("lease_release_capture")==1 and f.count("lease_release")==1,"each release is asked for once")
        local frame=f.step()
        check(frame.phase=="complete" and frame.lease_handle==nil and not frame.cleanup_pending and
            not frame.cleanup_unknown and frame.input_ok==false,"the ended stream's receipt finishes cleanup")
        check(f.count("lease_acknowledge_capture")==1 and f.count("lease_acknowledge")==1,"each ownership is acknowledged once")
        local receipt=frame.capture_state
        check(receipt.phase=="complete" and receipt.debt==false and receipt.quarantined==true and
            receipt.reason=="source_changed" and receipt.publications=="1" and receipt.neutral_releases=="0",
            "the receipt kept says the stream ended and claims no neutral handback")
        check(frame.lease_state.status=="revoked" and frame.lease_state.reason=="source_unavailable",
            "and the lease receipt says what stopped it")
        local reads={f.count("lease_capture_state"),f.count("lease_state")}
        f.step();f.step()
        check(f.count("lease_capture_state")==reads[1] and f.count("lease_state")==reads[2],"a finished key is not read again")
        -- The slot is still empty: a new session asks once, is refused and owes nothing.
        check(f.source:arm(f.user,f.now),"a finished source can be armed again")
        local refused=f.step()
        check(refused.phase=="complete" and refused.lease_handle==nil and not refused.cleanup_pending and
            f.count("lease")==2,"an empty slot refuses the lease and leaves nothing to clean up")
        f.return_pad()
        check(f.source:arm(f.user,f.now),"and can be armed again after that refusal")
        f.step();f.publish();f.step()
        check(f.capture and f.capture.source_epoch==f.source_epoch and f.count("lease")==3,
            "the returned controller is leased and captured as another stream")
        f.activate();f.publish()
        local again=f.step()
        check(again.input_ok==true and again.sample.source_epoch==f.source_epoch,"and drives again")
    end
    do
        -- An original that began under the capture is still out when its stream ends: the SDK keeps the release
        -- until that callback has drained, and the Source keeps the handle with it.
        cases += 1
        local f=fixture();check(f.start().input_ok,"in-flight trial begins with capture output")
        f.lose_stream();f.in_flight=true
        denied(f.step(),"the failed poll stops the selected source")
        for _,wait in ipairs({1,1001,5000}) do
            f.now+=wait
            local held=f.source:step(f.now,{allow_cleanup_reconcile=true})
            check(held.cleanup_pending and held.lease_handle~=nil and held.capture_state.phase=="releasing" and
                held.capture_state.debt and held.capture_state.quarantined and held.capture_state.polls_in_flight==1,
                "an ended stream stays releasing while one of its originals is still out")
        end
        check(f.source:status().cleanup_unknown and f.count("lease_acknowledge_capture")==0 and
            f.count("lease_acknowledge")==0,"and neither acknowledgement is asked for meanwhile")
        f.in_flight=false;f.now+=16
        local frame=f.source:step(f.now,{allow_cleanup_reconcile=true})
        check(frame.phase=="complete" and frame.lease_handle==nil and frame.capture_state.reason=="source_changed" and
            frame.capture_state.neutral_releases=="0","it closes as ended once that callback has drained")
        check(f.count("lease_acknowledge_capture")==1 and f.count("lease_acknowledge")==1,"with one acknowledgement each")
    end
    -- What must stay retained beside it. Each row is a capture receipt the Source can read during cleanup. None is
    -- the SDK's stream-ended completion, and none may be acknowledged however long the Source waits. The last four
    -- start from that completion and change one fact of it, which the constructed ACK would still accept.
    local function ended(f) f.lose_stream();f.api.lease_capture_state(f.handle) end
    local retained_receipts={
        {"a control still held on a live stream past the SDK's one second",function(f) f.capture.quarantined=true end},
        {"a release that names a changed source but has not closed",function(f)
            f.capture.quarantined,f.capture.reason=true,"source_changed" end},
        {"a lost stream with unknown callbacks",function(f)
            f.lose_stream();f.capture.callbacks_unknown,f.capture.reason=true,"exhausted" end},
        {"a lost stream on a failed service",function(f) f.lose_stream();f.service_failed=true end},
        {"a quarantined completion that does not say its stream ended",function(f) ended(f);f.capture.reason="authority_lost" end},
        {"a completion that names an ended stream without quarantine or a neutral release",function(f)
            ended(f);f.capture.quarantined=false end},
        {"a stream-ended completion with a callback still counted",function(f) ended(f);f.capture.polls_in_flight=1 end},
        {"a stream-ended completion still in debt",function(f) ended(f);f.capture.debt=true end},
    }
    for _,spec in ipairs(retained_receipts) do
        cases += 1
        local f=fixture();check(f.start().input_ok,"retained trial begins with capture output: "..spec[1])
        f.source:stop("constructed stop");spec[2](f)
        for _,wait in ipairs({1,1001,4000,30000}) do
            f.now+=wait
            local frame=f.source:step(f.now,{allow_cleanup_reconcile=true})
            check(frame.input_ok==false and frame.cleanup_pending and frame.lease_handle~=nil,"stays retained: "..spec[1])
        end
        check(f.source:status().cleanup_unknown,"and reads unknown past the cleanup bound: "..spec[1])
        check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,
            "neither acknowledgement is asked for: "..spec[1])
        check(not f.source:arm(f.user,f.now),"and no new session can be armed over it: "..spec[1])
    end
    do
        cases += 1
        local row=Record.lifecycle({source={capture_state={phase="releasing",debt=true,callbacks_unknown=true,polls_in_flight=0},
            lease_state={status="revoked",capture_reserved=true,polls_in_flight=2}}})
        check(row.capture_report_debt and row.capture_callbacks_unknown and row.capture_polls_in_flight==0 and
            row.lease_capture_reserved and row.lease_polls_in_flight==2,
            "lifecycle diagnostics keep unknown callback duty separate from known in-flight counts")
        check(row.lease_report_debt==nil,"passive observation does not invent its own capture debt field")
        row=Record.lifecycle({source={capture_state={},lease_state={}}})
        check(row.capture_report_debt==nil and row.capture_callbacks_unknown==nil and row.lease_capture_reserved==nil,
            "missing lifecycle facts remain absent rather than becoming false cleanup claims")
        row=Record.lifecycle({ride={backpressure_steps=3,inbox_depth=2,sent_behind_queued=5}})
        check(row.ride_backpressure_steps==3 and row.ride_inbox_depth==2 and row.ride_sent_behind_queued==5,
            "the ride's inbox depth and the commands it sent behind a queued one are recorded beside its held steps")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"record regression starts with admitted public input")
        f.source:stop("recorded return");f.complete_capture()
        local frame=f.step()
        check(frame.phase=="complete" and frame.lease_handle==nil,"actual Source handback and both ACKs completed")
        -- Core's diagnostic projection omits the opaque handle, preserving only
        -- whether it is still held. Feed its public receipts through lifecycle
        -- and the final result checks, rather than constructing private aliases.
        local removed={true,true,true,true,true,true,true,true}
        local c=Record.lifecycle({phase="done",completed_acknowledged=true,acknowledged=true,
            terminal_receipt={final_revision="17",returned_revision="17",park_observed=true},
            force_cleanup_clear=true,force_cleanup_unknown=false,
            visual_remove_attempted=removed,visual_remove_call_accepted=removed,
            source={phase=frame.phase,lease_handle_present=frame.lease_handle~=nil,
                cleanup_pending=frame.cleanup_pending,cleanup_unknown=frame.cleanup_unknown,
                capture_state=frame.capture_state,lease_state=frame.lease_state}})
        local checks=Record.cleanup_checks(c)
        for _,name in ipairs(Record.CLEANUP_NAMES) do check(checks[name]==true,"completed public lifecycle passes cleanup: "..name) end
        local _,reasons=Record.verdict({rows=0,rows_dropped=0},c)
        for _,why in ipairs(reasons) do
            check(not string.find(why,"cleanup not CLEAN",1,true),"unrelated missing ride evidence does not turn clean input into cleanup failure")
        end
        for _,missing in ipairs({"capture_report_debt","capture_callbacks_unknown","capture_polls_in_flight",
            "capture_quarantined","lease_capture_reserved","lease_polls_in_flight","lease_source_released"}) do
            local incomplete=copy(c);incomplete[missing]=nil
            check(Record.cleanup_checks(incomplete).source_complete_no_debt~=true,"missing public cleanup evidence stays unknown: "..missing)
        end
        for _,fault in ipairs({
            {"capture_phase","releasing"},{"capture_report_debt",true},{"capture_callbacks_unknown",true},
            {"capture_polls_in_flight",1},{"capture_quarantined",true},{"lease_status","active"},
            {"lease_capture_reserved",true},{"lease_polls_in_flight",1},{"lease_source_released",false},
        }) do
            local unsafe=copy(c);unsafe[fault[1]]=fault[2]
            check(Record.cleanup_checks(unsafe).source_complete_no_debt~=true,"retained public duty cannot pass cleanup: "..fault[1])
        end
    end
    do
        cases += 1
        local f=fixture();assert(f.source:arm(f.user,f.now));f.step();f.publish();f.step()
        check(f.capture.phase=="waiting_neutral","waiting capture has written no output")
        f.source:stop("cancel waiting request")
        check(f.step().phase=="complete" and f.count("lease_acknowledge_capture")==1,
            "no-output cancellation can acknowledge without fabricating a neutral publication")
    end
    do
        cases += 1
        local f=fixture();assert(f.source:arm(f.user,f.now));f.step()
        f.in_flight=true;f.source:stop("cancel before a readable sample")
        local frame=f.step()
        check(frame.lease_state.polls_in_flight==1 and frame.lease_state.capture_reserved==false and
            frame.lease_state.source_released==false,"passive callbacks retain their own duty without inventing capture")
        check(f.count("lease_acknowledge")==0,"a terminal passive receipt still waits for its exact callbacks")
        f.in_flight=false
        check(f.step().phase=="complete" and f.count("lease_acknowledge")==1,
            "a no-capture passive source can acknowledge after actual callback drain")
    end
    do
        cases += 1
        -- The SDK's rest fact is copied as given, so Core uses it without thresholds of its own.
        local f=fixture();local active=f.start()
        check(active.input_ok and active.sample.neutral==true,"the public SDK supplies its rest fact")
        local noisy=neutral();noisy.left_x,noisy.right_trigger=6553,25
        f.publish(noisy,false,true)
        local frame=f.step()
        check(frame.input_ok and frame.sample.neutral==true and frame.sample.pad.left_x==6553/32767,
            "the SDK's neutral fact is copied beside the pad")
        local pushed=neutral();pushed.left_x=29490
        f.publish(pushed,false,false)
        frame=f.step()
        check(frame.input_ok and frame.sample.neutral==false,"a false fact is copied too")
    end
    local contradictions={
        {"string",function(pad) return pad,"true" end},
        {"number",function(pad) return pad,1 end},
        {"pressed button called neutral",function(pad) pad.buttons=0x1000;return pad,true end},
        {"exact zero called active",function(pad) return pad,false end},
    }
    for _, spec in ipairs(contradictions) do
        cases += 1
        local f=fixture();check(f.start().input_ok,"constructed admitted input")
        local pad,value=spec[2](neutral())
        f.publish(pad,false,value)
        denied(f.step(),"a malformed or contradictory neutral fact stops input: "..spec[1])
        check(f.source:status().reason=="invalid neutral fact","the stop names the neutral fact: "..spec[1])
        check(f.count("lease")==1,"a bad fact never acquires a replacement lease")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"constructed admitted input")
        local noisy=neutral();noisy.left_y=-3276
        f.publish(noisy,false,true);check(f.step().input_ok,"a fresh neutral observation is admitted")
        f.sample.neutral=false
        denied(f.step(),"a duplicate observation whose neutral fact changed stops input")
        check(f.source:status().reason=="changed duplicate observation","the stop names the changed duplicate")
    end
    do
        cases += 1
        local f=fixture();local active=f.start();check(active.input_ok,"constructed capturing source before cleanup")
        local release_start=#f.calls+1
        f.on_call=function(name)
            if name=="lease_release_capture" or name=="lease_release" then
                check(f.source:status().input_ok==false,"permission invalidated before release callback")
                check(f.source:status().generation>active.generation,"generation invalidated before release callback")
                local count=#f.calls
                denied(f.source:step(f.now,{allow_acquire=true,allow_drive=true}),"release callback cannot reenter driving/drain")
                check(not f.source:arm(2,f.now) and #f.calls==count,"release reentry neither invokes API nor rearms")
            end
        end
        denied(f.source:stop("fixture owner loss"),"stop revokes synchronously")
        for _=1,3 do denied(f.step(),"debt retains cleanup without driving") end
        check(f.count("lease_acknowledge_capture")==0 and f.count("lease_acknowledge")==0,"releasing debt is not acknowledged")
        local capture_release,passive_release
        for index=release_start,#f.calls do
            local name=f.calls[index].name
            if name=="lease_release_capture" and not capture_release then capture_release=index end
            if name=="lease_release" and not passive_release then passive_release=index end
        end
        check(capture_release and passive_release and capture_release<passive_release,"capture release precedes passive release")
        f.complete_capture();f.in_flight=true;denied(f.step(),"inflight drain still withholds source acknowledgement")
        check(f.count("lease_acknowledge")==0,"clean capture DTO alone is not source drain")
        f.in_flight=false
        for _=1,3 do f.step() end
        local state=f.source:status()
        check(state.phase=="complete" and not state.cleanup_pending and state.lease_handle==nil,"both native-shaped acknowledgements finish cleanup")
        local capture_ack,passive_ack
        for index,item in ipairs(f.calls) do
            if item.name=="lease_acknowledge_capture" and not capture_ack then capture_ack=index end
            if item.name=="lease_acknowledge" and not passive_ack then passive_ack=index end
        end
        check(capture_ack and passive_ack and capture_ack<passive_ack,"capture acknowledgement precedes passive acknowledgement")
        local counts={f.count("lease_capture_state"),f.count("lease_state"),f.count("lease")}
        f.step();f.step()
        check(f.count("lease_capture_state")==counts[1] and f.count("lease_state")==counts[2] and f.count("lease")==counts[3],
            "completed cleanup neither queries acknowledged objects nor reacquires")
    end
    do
        cases += 1
        local f=fixture({cleanup_ms=5});check(f.start().input_ok,"constructed active source")
        f.source:unload();f.now+=6
        local state=f.step()
        denied(state,"unload/unknown cleanup never permits input")
        check(state.cleanup_unknown and state.cleanup_pending,"cleanup timeout retains unknown debt")
        check(not f.source:arm(2,f.now),"unknown cleanup cannot be bypassed with another arm")
        check(f.capture and f.capture.debt and f.count("lease_acknowledge")==0,"timeout never clears native-shaped debt")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"constructed active capture before in-flight reopening")
        f.source:stop("fixture stop before delayed outer report")
        f.complete_capture();f.in_flight=true
        denied(f.step(),"complete capture still cannot acknowledge an in-flight source call")
        local refused=f.count("lease_acknowledge_capture")
        check(refused==0 and f.count("lease_acknowledge")==0,"known in-flight public receipt blocks capture acknowledgement before source drain")
        f.capture.phase,f.capture.debt="releasing",true
        f.capture.generation,f.capture.revision=increment(f.capture.generation),increment(f.capture.revision)
        f.capture.publications=increment(f.capture.publications)
        denied(f.step(),"advancing same-key complete-to-releasing reopening retains cleanup duty")
        check(f.count("lease_acknowledge_capture")==refused and f.count("lease_acknowledge")==0,
            "reopened debt is never acknowledged as an old complete receipt")
        f.in_flight=false;f.complete_capture()
        for _=1,3 do f.step()end
        check(f.source:status().phase=="complete" and f.handle==nil,"later advancing neutral cleanup can finish after legitimate reopening")
    end
    for _, name in ipairs(names) do
        cases += 1
        local f=fixture();f.api[name]=nil
        f.source=Source.new(f.api)
        f.source:arm(2,f.now);denied(f.step(),"missing official method keeps source unavailable")
        check(f.count("lease")==0,"missing one of ten methods never admits native ownership")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"constructed source before caller loss")
        denied(f.step({allow_acquire=true,allow_drive=false}),"caller drive loss stops an active session")
        f.complete_capture();for _=1,3 do f.step()end
        check(f.count("lease")==1,"restoring caller gates does not auto-resume")
    end
    do
        cases += 1
        local f=fixture();local active=f.start()
        local snapshot=f.source:status()
        check(active.input_ok and snapshot.input_ok==false and snapshot.new_observation==false,
            "diagnostic status cannot be reused as a force/input permission")
        f.now-=10;denied(f.source:step(f.now,{allow_acquire=true,allow_drive=true}),"Lua watchdog regression stops input")
        check(f.source:status().generation>active.generation,"clock loss invalidates old permit generation")
    end
    for _, options in ipairs({{setup_ms=0},{capture_ms=60001},{cleanup_ms=1.5},{setup_ms="5"},{capture_ms=0/0}}) do
        cases += 1
        local f=fixture(options)
        check(not f.source:arm(2,f.now),"malformed/out-of-bound watchdog configuration disables arm")
        check(#f.calls==0,"invalid options never invoke native-shaped methods")
    end
    do
        cases += 1
        local f=fixture();check(f.start().input_ok,"constructed active source before API error")
        f.api.lease_capture_state=function()error("fixture API exception")end
        denied(f.step(),"API exception cannot preserve input permission")
        check(f.count("lease")==1 and not f.source:arm(2,f.now),"uncertain API outcome cannot trigger reacquisition")
    end
    do
        cases += 1
        local f=fixture();local stopped=false
        f.on_call=function(name)
            if name=="lease" and not stopped then
                stopped=true
                denied(f.source:stop("fixture admission callback revoked owner"),"reentrant stop is synchronous")
            end
        end
        check(f.source:arm(2,f.now),"explicit fixture arm before late admission")
        denied(f.step(),"late handle admission cannot resurrect a revoked generation")
        check(stopped and f.count("lease")==1 and f.count("lease_capture")==0,"stale admission result never proceeds to capture")
        check(f.count("lease_release")>0,"late returned handle is retained for native-shaped release")
        check(not f.source:arm(2,f.now),"late admission cleanup cannot be bypassed")
    end
    do
        -- authorize afresh makes the three lease reads; from the step it judges the rows that
        -- step read, the same way, and makes no SDK call. Core uses the step's rows only for
        -- checks that publish nothing and reads afresh before it publishes a force.
        cases += 1
        local f=fixture();local frame=f.start()
        check(frame.input_ok,"constructed capturing source before authorization")
        local before=#f.calls
        local ok,why=f.source:authorize(frame)
        local reads={}
        for i=before+1,#f.calls do reads[#reads+1]=f.calls[i].name end
        check(ok==true and why==nil and table.concat(reads," ")=="lease_read lease_state lease_capture_state",
            "afresh: the sample, the lease and the capture are read, in that order")
        before=#f.calls
        ok,why=f.source:authorize(frame,true)
        check(ok==true and why==nil and #f.calls==before,"from the step: the same answer with no SDK call")
        local later=f.step()
        check(later.input_ok,"a later step")
        before=#f.calls
        for _,from_step in ipairs({true,false}) do
            ok,why=f.source:authorize(frame,from_step)
            check(ok==false and why=="selected Source publication is not current" and #f.calls==before,
                "an earlier step's frame is refused before any read, either way")
        end
        ok,why=f.source:authorize(later,true)
        check(ok==true and #f.calls==before,"the latest step's rows authorize without a read")
        -- The native lease ends after the step: only a fresh read can see it.
        f.passive.status,f.passive.reason="revoked","focus_lost"
        ok,why=f.source:authorize(later,true)
        check(ok==true and #f.calls==before,"the step's rows still hold, unread: why Core reads afresh before a force")
        ok,why=f.source:authorize(later)
        check(ok==false and why=="fresh selected input unavailable","afresh, the revoked lease refuses at its first read: "..tostring(why))
    end
    do
        cases += 1
        -- loop2 in game: the VM stopped at 64 MB after four rides. Luau's weak keys are not ephemerons, and a Core's
        -- services lead back to the Core that holds its Source, so every Source of the launch stayed, with its Core.
        -- A full collection has run once a table nothing holds is gone. It is made in its own call: a register of the
        -- running function stays marked until it is reused.
        local function collected()
            local sentinel = setmetatable({}, {__mode = "v"})
            local function plant() sentinel[1] = {} end
            plant()
            local ring = {}
            for i = 1, 4000000 do
                ring[i % 64 + 1] = {i, i, i, i}
                if sentinel[1] == nil then return true end
            end
            return false
        end
        local probe = setmetatable({}, {__mode = "v"})
        local function make()
            local api = {}
            local source = Source.new(api)
            api.owner = source
            check(source:arm(2, 1000) == false, "a Source on a stand-in api arms nothing")
            probe[1] = source
        end
        make()
        check(collected() and collected(), "the collector ran twice")
        check(probe[1] == nil, "a Source nothing holds is collected, though its api leads back to it")
    end
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false,gameplay=false}
end
return Tests
