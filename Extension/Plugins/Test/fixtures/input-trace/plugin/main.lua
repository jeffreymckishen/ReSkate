-- Read-only logical input trial. All game input comes from the external guarded HID driver.
local ID="LuaNativeInputTrace_20261023_v1"
local RUN="bb83dc22-44be-4164-849e-00fbd1d2277b"
local KEY="native_input_trace_v1"
local S=reskate.skater
local phase,detail,used="idle","Arm, then close the menu. Only the external controller delivers input.",0
local ledger,handle,armed_at,last_now,last_context_at
local function copy(x,depth)
    depth=depth or 0
    if type(x)=="vector" then return {x=x.x,y=x.y,z=x.z} end
    if type(x)~="table" then return x end
    if depth>8 then return "depth refused" end
    local r={} for k,v in pairs(x) do r[k]=copy(v,depth+1) end return r
end
local function now()
    local t=reskate.time.now()
    if type(t)~="number" or t~=t or t<0 or t==math.huge or (last_now and t<last_now) then return nil end
    last_now=t return t
end
local function context(t)
    local p,w=S.get(),S.telemetry()
    return {wall_ms=t,focus=copy(reskate.input.focus()),player=p and {position=copy(p.position),airborne=p.airborne},
        telemetry=w and {skater=w.skater,teleport_pending=w.teleport_pending,airborne=w.airborne,watch=copy(w.watch)}}
end
local function persist()
    local ok,s=pcall(reskate.json.encode,ledger)
    if not ok or #s>62000 then phase,detail="stopped","Storage JSON bound refused" return false end
    local stored,why=pcall(reskate.storage.set,KEY,ledger)
    if not stored then phase,detail="stopped",tostring(why) return false end return true
end
local function finish(reason,t)
    phase,detail="stopped",reason
    ledger.phase,ledger.result,ledger.finished_wall_ms,ledger.handle_retained=phase,reason,t,handle~=nil
    persist();reskate.log("native-input-trace run="..RUN.." trial="..used.." result="..reason)
end
local fresh,keys=pcall(reskate.storage.keys)
if reskate.id~=ID or not fresh or type(keys)~="table" or next(keys)~=nil then
    phase,detail,used="refused","Fresh package identity and empty storage required",3
end
reskate.menu.page("Lua Input Trace",function(ui)
    ui:note("Read-only: 5 seconds, 128 changes. No mount/recovery/body calls. External HID owns all controller input.")
    ui:note("At most 3 explicit arms in this VM. Root must archive each finished receipt before another arm.")
    if (phase=="idle" or phase=="stopped") and not handle and used<3 and ui:button("arm","Arm one trace",true) then
        local t=now();if not t then phase,detail="refused","Invalid clock" return end
        used+=1;phase,detail,armed_at,last_context_at="armed","Close menu; 30s arm watchdog",t,nil
        ledger={schema=1,fixture="native-input-observer-v1",plugin=ID,run_id=RUN,trial=used,phase=phase,
            armed_wall_ms=t,calls={request=0,read=0,stop=0,acknowledge=0},contexts={},
            limits={arm_ms=30000,native_window_ms=5000,records=128,json_bytes=62000},
            scope="Read-only sampled logical inputs; no inferred asset name, world authority or gameplay parity."}
        persist()
    end
    ui:info("Phase",phase);ui:info("Status",detail);ui:info("Trial",tostring(used))
end)
reskate.on("tick",function()
    if not ledger or phase=="stopped" or phase=="refused" then return end
    local t=now();if not t then finish("Invalid clock",nil) return end
    if t-armed_at>30000 then
        if handle then ledger.calls.stop+=1;S.input_trace_stop(handle) end
        finish("Arm watchdog expired",t);return
    end
    local c=context(t)
    if phase=="armed" then
        local f=c.focus
        if not f or f.focused~=true then finish("Focus unavailable before request",t);return end
        if f.interface_open then return end
        if f.gameplay~=true or not c.player or not c.telemetry or c.telemetry.skater~=true or c.telemetry.teleport_pending then
            finish("Local gameplay unavailable before request",t);return
        end
        ledger.calls.request=1;ledger.baseline_context=c
        local h,why=S.input_trace()
        ledger.request={accepted=h~=nil,detail=tostring(why or "handle returned"),wall_ms=t}
        if not h then finish("Trace request refused",t);return end
        handle=h;phase,ledger.phase="tracing","tracing";persist();return
    end
    if not last_context_at or t-last_context_at>=500 then
        last_context_at=t
        if #ledger.contexts<16 then table.insert(ledger.contexts,c) end
    end
    ledger.calls.read+=1
    local r,why=S.input_trace_state(handle)
    if not r then finish("Read refused: "..tostring(why),t);return end
    if r.terminal then
        ledger.receipt=copy(r);ledger.final_context=c
        if not persist() then return end
        ledger.calls.acknowledge=1
        ledger.acknowledged=S.input_trace_acknowledge(handle)==true
        if ledger.acknowledged then handle=nil end
        finish("Terminal receipt retained",t)
    end
end)
reskate.on("unload",function()
    if ledger and phase~="stopped" then finish("VM unloaded; service revokes read-only tickets",now()) end
end)
