-- Shared synchronous admission policy; imported only after explicit valid intent.
-- One state table passes to the delayed core. No body/source ownership lives here.
local Admission={}
local KEY="bmx_bike_lifecycle_v1"
local MAX=9007199254740991
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function short(v) return type(v)=="string" and v:gsub("[%c]"," "):sub(1,180) or "unavailable or malformed result" end
function Admission.matches(before,after)
    return before and after and before.state==after.state and before.level==after.level
        and before.wipeouts==after.wipeouts
end
function Admission.ready(f)
    return f and f.focused and f.gameplay and f.upright_stock and f.grounded
end
local function copy_diagnostic(row)
    if type(row)~="table" then return nil end
    local out={}
    local function scalar(v) return type(v)=="boolean" or finite(v) or type(v)=="string" and #v<=200 end
    for key,value in pairs(row) do
        if scalar(value) then out[key]=value
        elseif type(value)=="table" then
            local fields={}
            for name,v in pairs(value) do if scalar(v) then fields[name]=v end end
            out[key]=fields
        end
    end
    return out
end
function Admission.snapshot(T,qualification_only)
    -- Fresh nested tables: pristine/startup diagnostics never expose owner state.
    return {schema=1,kind="bike-lifecycle-v1",storage_key=KEY,mount_enabled=false,
        qualification_only=qualification_only,used=T.used==true,phase=T.phase,detail=T.detail,
        bike_authority=false,cleanup_pending=T.reload_blocked==true or T.marker_unknown==true,
        cleanup_unknown=T.reload_blocked==true or T.marker_unknown==true or T.storage_fault==true or T.clock_unknown==true,
        stock_toggle_blocked=T.startup_closed==true or T.startup_pending==true or T.reload_blocked==true or T.marker_unknown==true
            or T.storage_fault==true or T.clock_unknown==true or T.unloaded==true or T.used==true and not T.bike_cleanup_complete,
        retained_reload_marker=T.reload_blocked==true,marker_unknown=T.marker_unknown==true,
        unloaded=T.unloaded==true,stop_latched=T.stop_latched==true,stop_reason=T.stop_reason,
        arm_ms=T.arm_at,qualification_ms=500,one_attempt_per_vm=T.experimental_attempt_limit==nil,
        experimental_attempt_limit=T.experimental_attempt_limit,
        equipment={phase="idle",retained=false,unloaded=false},
        startup={pending=T.startup_pending==true,loaded=T.startup_loaded or 0,last_module=T.startup_last,
            core_ready=T.core_ready==true,backend_ready=T.backend_ready==true,
            admission=copy_diagnostic(T.startup_admission)}}
end
function Admission.bind(T,R,qualification_only)
    local api={}
    local function lookup(path)
        local value=R
        for part in path:gmatch("[^.]+") do value=type(value)=="table" and value[part] or nil end
        return type(value)=="function" and value or nil
    end
    local function call(name,fn,...)
        local result=table.pack(pcall(fn,...))
        T.counts[name]=(T.counts[name] or 0)+1
        local row={call=name,at_ms=T.now,called=result[1]==true,returns=result[1] and result.n-1 or 0,
            first_type=typeof(result[2])}
        if type(result[2])=="boolean" then row.accepted=result[2] end
        if type(result[3])=="string" then row.reason=short(result[3]) end
        if not result[1] then row.error=short(result[2]) end
        if #T.calls==64 then table.remove(T.calls,1);T.omitted_calls+=1 end
        table.insert(T.calls,row)
        return result
    end
    function api.persist()
        if not T.ledger_owned or T.storage_fault or T.saving then return false end
        T.saving=true
        local record=Admission.snapshot(T,qualification_only)
        local encoded=call("json.encode",lookup("json.encode"),record)
        local accepted=false
        if encoded[1] and encoded.n==2 and type(encoded[2])=="string" and #encoded[2]<=48000 then
            local stored=call("storage.set",lookup("storage.set"),KEY,record)
            accepted=stored[1]==true and stored.n==1
        end
        T.saving=false
        if not accepted then T.storage_fault=true end
        return accepted
    end
    function api.clock()
        local result=call("time.now",lookup("time.now"))
        local value=result[2]
        if not result[1] or result.n~=2 or not finite(value) or value<0 or value>MAX or T.now and value<T.now then
            T.clock_unknown=true;return nil
        end
        T.now=value;return value
    end
    function api.marker_clear()
        if T.ledger_owned then return true end
        if T.reload_blocked or T.marker_unknown then return false end
        local old=call("storage.get",lookup("storage.get"),KEY)
        if not old[1] or old.n~=2 then
            T.marker_unknown=true;T.phase="blocked";T.detail="Bike marker unreadable; no adoption, rearm or stock pulse."
            return false
        end
        if old[2]~=nil then
            T.reload_blocked=true;T.phase="blocked";T.detail="Prior bike marker retained; no handle adoption, rearm or stock pulse."
            return false
        end
        return true
    end
    function api.facts()
        local diagnostic={}
        local facts=Admission.facts(call,lookup,diagnostic)
        T.startup_fact_read=diagnostic
        return facts
    end
    function api.available()
        for _,path in ipairs(Admission.required) do if not lookup(path) then return false,path end end
        for _,name in ipairs(Admission.input_methods) do if not lookup("input."..name) then return false,"input."..name end end
        return type(vector)=="table" and type(vector.create)=="function","vector.create"
    end
    return api
end
-- diagnostic, when given, is filled with which of the game's answers could be read and in what shape. The first
-- ride's is kept in the stored startup record (api.facts above, Admission.snapshot), which stays as it was. noted,
-- when given, gets the two things Core's on-foot gate needs beyond that of a read that stops at the shapes
-- (rider_not_ready in bike_runtime_core.lua): whether skater.get answered nil, which is what the SDK answers while
-- the game has no live skater where any other answer that is no table is one out of its shape, and the level's
-- name, which is read whether or not there is a skater.
function Admission.facts(call,lookup,diagnostic,noted)
    local f=call("input.focus",lookup("input.focus"))
    local a=call("input.allowed",lookup("input.allowed"))
    local m=call("menu.game",lookup("menu.game"))
    local p=call("skater.get",lookup("skater.get"))
    local w=call("skater.telemetry",lookup("skater.telemetry"))
    local l=call("level.current",lookup("level.current"))
    if diagnostic then
        diagnostic.stage="return_contract"
        diagnostic.focus_return=f[1] and f.n==2;diagnostic.allowed_return=a[1] and a.n==2
        diagnostic.menu_return=m[1] and m.n==2;diagnostic.skater_return=p[1] and p.n==2
        diagnostic.telemetry_return=w[1] and w.n==2;diagnostic.level_return=l[1] and l.n==2
    end
    -- The six results checked in order, without a list made for the loop.
    if not f[1] or f.n~=2 or not a[1] or a.n~=2 or not m[1] or m.n~=2 or not p[1] or p.n~=2
        or not w[1] or w.n~=2 or not l[1] or l.n~=2 then return nil end
    f,a,m,p,w,l=f[2],a[2],m[2],p[2],w[2],l[2]
    if diagnostic then
        diagnostic.stage="shape_contract"
        diagnostic.focus_table=type(f)=="table";diagnostic.allowed_boolean=type(a)=="boolean"
        diagnostic.menu_table=type(m)=="table"
        diagnostic.menu_open_boolean=type(m)=="table" and type(m.open)=="boolean"
        diagnostic.skater_table=type(p)=="table";diagnostic.telemetry_table=type(w)=="table"
        diagnostic.watch_table=type(w)=="table" and type(w.watch)=="table"
        diagnostic.level_table=type(l)=="table"
        diagnostic.level_name_valid=type(l)=="table" and type(l.name)=="string" and #l.name>0 and #l.name<=200
    end
    if noted then
        noted.skater_nil=p==nil
        noted.level_name=type(l)=="table" and type(l.name)=="string" and #l.name>0 and #l.name<=200 and l.name or nil
    end
    if type(f)~="table" or type(a)~="boolean" or type(m)~="table" or type(m.open)~="boolean"
        or type(p)~="table" or type(w)~="table" or type(w.watch)~="table" or type(l)~="table"
        or type(l.name)~="string" or #l.name==0 or #l.name>200 then return nil end
    local watch=w.watch
    if diagnostic then
        diagnostic.stage="decoded"
        diagnostic.skater=w.skater==true;diagnostic.watch_valid=watch.valid==true
        diagnostic.state_allowed=watch.state==100 or watch.state==504
        diagnostic.state=finite(watch.state) and watch.state or nil;diagnostic.state_type=type(watch.state)
        diagnostic.ragdoll_known=watch.ragdoll_known==true;diagnostic.ragdoll_false=watch.ragdoll==false
        diagnostic.teleport_clear=w.teleport_pending==false
        diagnostic.position_airborne=p.airborne;diagnostic.position_airborne_type=type(p.airborne)
        diagnostic.telemetry_airborne=w.airborne;diagnostic.telemetry_airborne_type=type(w.airborne)
        diagnostic.position_vector=typeof(p.position)=="vector";diagnostic.heading_finite=finite(p.heading)
        diagnostic.position_finite=typeof(p.position)=="vector" and finite(p.position.x) and finite(p.position.y) and finite(p.position.z)
    end
    local upright=w.skater==true and watch.valid==true and (watch.state==100 or watch.state==504)
        and watch.ragdoll_known==true and watch.ragdoll==false and w.teleport_pending==false
        and type(p.airborne)=="boolean" and type(w.airborne)=="boolean"
        and typeof(p.position)=="vector" and finite(p.heading)
        and finite(p.position.x) and finite(p.position.y) and finite(p.position.z)
    local wipeouts=finite(watch.wipeouts) and watch.wipeouts>=0 and watch.wipeouts<=MAX
        and watch.wipeouts%1==0 and watch.wipeouts or nil
    return {level=l.name,focused=f.focused==true,gameplay=f.gameplay==true,
        interface_closed=f.interface_open==false,game_menu_closed=m.open==false,input_allowed=a,
        upright_stock=upright,upright_onfoot=upright and watch.state==504,
        grounded=p.airborne==false and w.airborne==false,wipeouts=wipeouts,
        -- Metres a second up or down, or nil when it cannot be read. The airborne flags do not show a jump on foot
        -- (bike_runtime_core.lua, the armed stage).
        vertical=finite(w.vertical) and w.vertical or nil,
        state=watch.state,ragdoll_known=watch.ragdoll_known,ragdoll=watch.ragdoll,teleport_pending=w.teleport_pending,
        -- Whether the skater is there and its watch readable, so a state that left 504 can be told from no skater.
        skater=w.skater==true,watch_valid=watch.valid==true,
        scope="Sampled Lua observations only; not actor/allocation/session identity"}
end

Admission.required={"time.now","input.focus","input.allowed","skater.get","skater.telemetry","level.current",
    "menu.game","json.encode","storage.get","storage.set","entities.bounds","entities.set","entities.status","entities.remove",
    "world.physics.create","world.physics.read","world.physics.release","world.physics.reserve_follow","world.physics.publish_follow",
    "world.physics.read_follow","world.physics.stop_follow","world.physics.acknowledge_follow",
    -- Core's four force closures call these. A missing one refuses here, before
    -- any body or Ride exists, instead of raising inside a ride. Presence only:
    -- probe_batch still needs world.raycast at call time.
    "world.physics.probe_batch","world.physics.submit","world.physics.receipt","world.physics.acknowledge",
    "input.pulse","input.pulse_state","input.pulse_cancel","input.pulse_acknowledge"}
Admission.input_methods={"lease","lease_read","lease_renew","lease_state","lease_release","lease_acknowledge",
    "lease_capture","lease_capture_state","lease_release_capture","lease_acknowledge_capture"}

return table.freeze(Admission)
