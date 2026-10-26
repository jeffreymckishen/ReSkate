-- Explicit one-shot test of the general Lua recovery API. No fall is induced here.
local ID="LuaNativeRecovery_20261023_v1"
local RUN="983319dc-2b21-411f-adde-49bd45e9d094"
local KEY="native_recovery_v1_ledger"
local S=reskate.skater
local ARM_MS,DRAIN_MS,MAX_ROWS,MAX_JSON=120000,20000,40,64000
local phase,detail,used="idle","Arm once while fallen, then close the menu.",false
local ledger,armed_at,deadline,handle,last_now,sequence,last_status,last_saved
local cancel_attempted,ack_attempted=false,false
local terminal={pending=false,entered=false,reset=false,completed=true,already_true=true,
    rejected=true,cancelled=true,expired=true,invalidated=true}
local function finite(x) return type(x)=="number" and x==x and math.abs(x)<math.huge end
local function copy(x,depth)
    depth=depth or 0
    if type(x)=="vector" then return {x=x.x,y=x.y,z=x.z} end
    if type(x)~="table" then return x end
    if depth>8 then return "nesting refused" end
    local r={} for k,v in pairs(x) do r[k]=copy(v,depth+1) end return r
end
local function now()
    local t=reskate.time.now()
    if not finite(t) or t<0 or (last_now and t<last_now) then return nil end
    last_now=t return t
end
local function context()
    local p,t=S.get(),S.telemetry()
    return {focus=copy(reskate.input.focus()),player=p and {position=copy(p.position),airborne=p.airborne},
        telemetry=t and {skater=t.skater,teleport_pending=t.teleport_pending,airborne=t.airborne,watch=copy(t.watch)}}
end
local function common(c)
    local f,p,t=c.focus,c.player,c.telemetry
    return f and f.focused==true and f.gameplay==true and f.interface_open==false and p and p.position
        and finite(p.position.x) and finite(p.position.y) and finite(p.position.z)
        and t and t.skater==true and t.teleport_pending==false and t.watch and t.watch.valid==true
end
local function fallen(c)
    return common(c) and c.player.airborne==false and c.telemetry.airborne==false
        and c.telemetry.watch.state==504 and c.telemetry.watch.ragdoll_known==true
        and c.telemetry.watch.ragdoll==true
end
local function persist()
    ledger.record_count=#ledger.records
    for _=1,3 do
        local ok,text=pcall(reskate.json.encode,ledger)
        if not ok or #text>MAX_JSON then phase,detail="stopped","JSON bound refused; retained prefix may be older." return false end
        if ledger.json_bytes==#text then break end
        ledger.json_bytes=#text
    end
    local ok,text=pcall(reskate.json.encode,ledger)
    if not ok or #text>MAX_JSON or #text~=ledger.json_bytes then phase,detail="stopped","Exact JSON size refused." return false end
    local stored,why=pcall(reskate.storage.set,KEY,ledger)
    if not stored then phase,detail="stopped","Storage refused: "..tostring(why) return false end
    return true
end
local function finish(reason,t)
    if not ledger or phase=="stopped" then return end
    phase,detail="stopped",reason
    ledger.phase,ledger.result,ledger.finished_wall_ms,ledger.handle_retained=phase,reason,t,handle~=nil
    persist()
    reskate.log("native-recovery-v1 run="..RUN.." result="..reason)
end
local function decimal(x)
    return type(x)=="string" and #x>0 and #x<=20 and x:match("^[0-9]+$")~=nil
        and (#x==1 or x:sub(1,1)~="0")
end
local function valid(r)
    if type(r)~="table" or terminal[r.status]==nil or r.terminal~=terminal[r.status]
        or not decimal(r.sequence) or r.sequence=="0" or not decimal(r.requested_ms)
        or type(r.reason)~="string" or type(r.quarantined)~="boolean" or type(r.unresolved)~="boolean" then return false end
    if sequence and sequence~=r.sequence then return false end
    sequence=r.sequence return true
end
local function read()
    ledger.calls.read=ledger.calls.read+1
    local called,r,why=pcall(S.recovery_state,handle)
    if not called then return nil,tostring(r),true end
    if not r then return nil,tostring(why or "receipt unavailable"),false end
    if not valid(r) then return nil,"invalid receipt",true end
    return r
end
local function retain(r,t,c)
    ledger.last_receipt=copy(r)
    if r.terminal or r.status~=last_status or not last_saved or t-last_saved>=500 then
        if #ledger.records>=MAX_ROWS then return false end
        table.insert(ledger.records,{wall_ms=t,receipt=copy(r),context=c})
        last_saved,last_status=t,r.status
    end
    return persist()
end
local function cancel_pending(r,t)
    if cancel_attempted or r.status~="pending" or r.terminal then return end
    ledger.cancel={attempted=false,wall_ms=t,rollback_claimed=false};if not persist() then return end
    cancel_attempted=true;ledger.calls.cancel=1
    local called,ok,why=pcall(S.recovery_cancel,handle)
    ledger.cancel={attempted=true,wall_ms=t,call_returned=called,accepted=called and ok==true,
        detail=tostring(called and (ok and "pending cancellation accepted" or why) or ok),rollback_claimed=false}
    persist()
end
local function observe(t,c)
    local r,why,invalid=read()
    if not r then
        ledger.read_failure=why;ledger.read_unavailable_count=(ledger.read_unavailable_count or 0)+1
        if invalid then finish("Receipt call/schema refused; handle retained",t) else persist() end
        return -- Bounded read-only polling; never another recovery request.
    end
    if not retain(r,t,c) then finish("record/storage bound; native cleanup remains authoritative",t);return end
    if r.terminal then
        local good=r.status=="completed" and r.reason=="none" and r.stable_observed==true
            and r.true_entered==true and r.true_returned==true and r.true_readback==true
            and r.native_true_calls==1
            and r.reset_false==true and r.unresolved==false and r.quarantined==false
            and finite(r.standing_seconds) and r.standing_seconds>=2 and finite(r.standing_samples) and r.standing_samples>=30
        ledger.qualified=good
        if good and phase~="draining" and common(c) and not ack_attempted then
            ledger.success_receipt=copy(r);ledger.acknowledgement={attempted=false,receipt_stored=true}
            if not persist() then return end
            ack_attempted=true;ledger.calls.acknowledge=1
            local called,ok,why=pcall(S.recovery_acknowledge,handle)
            ledger.acknowledgement={attempted=true,wall_ms=t,call_returned=called,accepted=called and ok==true,
                detail=tostring(called and (ok and "acknowledged" or why) or ok)}
            if called and ok==true then handle=nil end
            ledger.qualified=good and called and ok==true
            finish(ledger.qualified and "native reset and 2s observed standing stored; visual review still required" or "acknowledgement refused",t)
        else finish("terminal "..r.status.." retained; no retry or inferred recovery",t) end
    elseif phase=="draining" then cancel_pending(r,t) end
end
local ok,keys=pcall(reskate.storage.keys)
if reskate.id~=ID or not ok or type(keys)~="table" or next(keys)~=nil then
    used,phase,detail=true,"refused","Fresh strict package identity and empty storage required."
elseif type(S.recover)~="function" or type(S.recovery_state)~="function" or type(S.recovery_cancel)~="function" or type(S.recovery_acknowledge)~="function" then
    used,phase,detail=true,"refused","Recovery API unavailable." end
reskate.menu.page("Lua Recovery V1",function(ui)
    ui:note("One native recovery request from known fallen504. No induced fall, retries, body or force writes.")
    ui:note("Arm120s; after request drain20s. Native cleanup survives timeout/unload. Visual judgment is separate.")
    if not used and ui:button("arm","Arm one recovery",true) then
        local t=now();local fresh,k=pcall(reskate.storage.keys)
        if not t or not fresh or type(k)~="table" or next(k)~=nil then used,phase,detail=true,"refused","Fresh storage/clock refused.";return end
        used,phase,armed_at=true,"armed",t
        ledger={schema=1,fixture="lua-native-recovery-v1",plugin=ID,run_id=RUN,phase=phase,armed_wall_ms=t,
            limits={arm_ms=ARM_MS,drain_ms=DRAIN_MS,records=MAX_ROWS,json_bytes=MAX_JSON},
            runtime_binding="Root must independently bind the actual process and runtime hashes.",
            scope="One general recovery action; native intent/readback/stability and visual gameplay remain separate.",
            calls={request=0,read=0,cancel=0,acknowledge=0},records={},json_bytes=0,qualified=false}
        detail="Armed; close menu while fallen.";persist()
    end
    if ledger and phase~="stopped" and ui:button("stop","Stop recovery test") then
        local t=now();if not t then finish("Invalid stop clock",nil);return end
        if t-armed_at>=ARM_MS then finish("Arming watchdog at Stop; unresolved handle retained",t);return end
        if handle and (not deadline or t>=deadline) then finish("Observation deadline at Stop; unresolved handle retained",t);return end
        if handle then phase,ledger.phase="draining","draining";local r=read();if r then retain(r,t,context());cancel_pending(r,t) end
        else finish("Explicit stop before request",t) end
    end
    ui:info("Phase",phase);ui:info("Status",detail);ui:info("Run",RUN)
end)
reskate.on("tick",function(dt)
    if not ledger or phase=="stopped" then return end
    local t=now();if not t or not finite(dt) or dt<0 then finish("Invalid clock; no further API calls",t);return end
    if t-armed_at>=ARM_MS then finish("Arming watchdog; native cleanup remains authoritative",t);return end
    local c=context()
    if handle then
        if t>=deadline then finish("20s observation deadline; handle retained, cleanup not assumed",t);return end
        if not common(c) then phase,ledger.phase="draining","draining" end
        observe(t,c);return
    end
    if phase~="armed" then return end
    if not c.focus or c.focus.focused~=true then finish("Focus lost before request",t);return end
    if c.focus.interface_open==true then return end
    if not fallen(c) then finish("Known fallen504/local/focus/gameplay readiness refused",t);return end
    if t-armed_at>=ARM_MS-DRAIN_MS then finish("Admission window closed to reserve drain",t);return end
    ledger.baseline_context,ledger.request_wall_ms=c,t;if not persist() then return end
    ledger.calls.request=1;deadline=t+DRAIN_MS
    local called,h,why=pcall(S.recover)
    ledger.request={call_returned=called,accepted=called and h~=nil,detail=tostring(called and (h and "handle returned" or why) or h)}
    if not called or not h then finish("Recovery request refused; no retry",t);return end
    handle=h;phase,ledger.phase="observing","observing";persist()
end)
reskate.on("unload",function()
    if ledger and phase~="stopped" then finish("VM unload; native cleanup authoritative, no rollback claim",now()) end
end)
