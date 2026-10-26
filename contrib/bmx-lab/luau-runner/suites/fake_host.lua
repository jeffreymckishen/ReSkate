-- A reskate-shaped services table for the suites that take the place of plugin Host tests. It answers
-- the way those tests' fake game and environment answered (Extension/Plugins/Test/plugin_tests.cpp,
-- FakeGame and TestEnvironment at cb1c246), behind the Host's own permission refusals and return
-- shapes (Extension/Plugins/plugin_api*.cpp): input focus and pulses, skater reads, level, time,
-- storage, JSON, mesh bounds, entities and owned bodies (create, read, release). Every function
-- counts its calls by path, refused or not, and the parts the Host's fake counted are counted again
-- under the same names. Anything else the API has is a stub that counts and raises, so a suite sees
-- any reach it did not expect. This is a fake: it shows what the Lua asks of the API and what it does
-- with these answers, never what the SDK or the game does.
local Json=require("./runner_json")
local FakeHost={}
FakeHost.__index=FakeHost

-- The permissions of the BMX plugin's reskate-plugin.json.
FakeHost.plugin_permissions={"input","input.control","input.lease","input.capture","skater.read","menu","storage",
    "world.physics","world.physics.follow","world.entities"}

local TERMINAL={released=true,cancelled=true,expired=true,revoked=true}
local BUTTONS={up=0x1,down=0x2,left=0x4,right=0x8,start=0x10,back=0x20,left_stick=0x40,right_stick=0x80,
    lb=0x100,rb=0x200,a=0x1000,b=0x2000,x=0x4000,y=0x8000}

-- The Host passes 64-bit counters and times as decimal text, above 2^53 here as there.
function FakeHost.add_u64(text,delta)
    local digits={}
    for index=1,#text do digits[index]=string.byte(text,index)-48 end
    local carry=delta
    for index=#digits,1,-1 do
        if carry==0 then break end
        local sum=digits[index]+carry
        digits[index]=sum%10
        carry=(sum-sum%10)/10
    end
    while carry>0 do table.insert(digits,1,carry%10) carry=(carry-carry%10)/10 end
    local out={}
    for index,digit in digits do out[index]=string.char(48+digit) end
    return table.concat(out)
end

-- SkaterTelemetry with its zero defaults, then the fields a test sets. Its name must differ from every
-- field new() leaves unset (see UNSET below).
function FakeHost.make_telemetry(fields)
    local watch={valid=false,ragdoll_known=false,ragdoll=false,state=0,previous=0,previous_seconds=0,changes=0,wipeouts=0,runouts=0}
    for key,value in (fields and fields.watch) or {} do watch[key]=value end
    local out={skater=false,airborne=false,position={0,0,0},heading=0,speed=0,vertical=0,air_time=0,height=0,top_speed=0,
        physics_state=0,teleport_pending=false,slam=false,struck=false,watch=watch}
    for key,value in fields or {} do if key~="watch" then out[key]=value end end
    return out
end

-- What static_cast<float> makes of a number. The Host keeps a body's definition and sample and an
-- entity's matrix as floats, and a Luau vector holds floats too.
function FakeHost.float(value) return vector.create(value,0,0).x end

local function valid_button(bit) return bit>0 and bit<=65535 and bit%1==0 and bit32.band(bit,bit-1)==0 and bit32.band(bit,0x0c00)==0 end

local function receipt_view(r)
    local view={status=r.status,reason=r.reason,first_rejection_mask=r.first_rejection_mask,first_rejection_stage=r.first_rejection_stage,
        first_actor_observation_known=false,first_actor_owner_present=false,first_actor_call_active=false,
        first_actor_inspect_attempted=false,first_actor_inspect_succeeded=false,first_actor_equal=false,
        first_actor_clock_attempted=false,first_actor_clock_known=false,
        first_actor_enter_phase="not_attempted",first_actor_enter_reason="none",
        first_actor_inspect_phase="not_attempted",first_actor_inspect_reason="none",
        terminal=TERMINAL[r.status]==true,transport="xinput",source_identity="observed_stream",
        publication_scope="process_outer_xinput_buffer",consumption="unobserved",semantic_completion="unobserved",
        user=r.user,button=r.button,sequence=r.sequence,requested_ms=r.requested_ms,expires_ms=r.expires_ms,
        observed_ms=r.observed_ms,source_epoch=r.source_epoch,press_candidates=r.press_candidates,
        press_publications=r.press_publications,neutral_publications=r.neutral_publications,
        original_failures=r.original_failures,contentions=r.contentions,warmup_deferrals=r.warmup_deferrals,
        report_debt=r.report_debt,claim_released=r.claim_released,actor_retired=r.actor_retired,
        orphaned=r.orphaned,quarantined=r.quarantined,original_result_known=r.original_result_known}
    if r.original_result_known then view.original_result=r.original_result end
    return view
end

local function entity_id(id,name)
    if type(id)~="number" or id<1 or id>2147483647 or id%1~=0 then
        error("bad argument #1 to '"..name.."' (an object's id is a whole number from 1)",0)
    end
    return id
end

-- reskate.world.physics.create reads its definition before the game sees it
-- (Extension/Plugins/plugin_api_physics.cpp, create, and owned_body::valid in
-- Engine/Game/World/owned_body.h at cb1c246): only the five fields, then mass, inertia, position, a
-- four-value rotation and 1 to 8 capsules of a, b and radius, each bounded, raising as the Host raises.
-- The Host rounds each number to a float first; here they are checked as doubles, which differs only
-- at a bound.
local BODY_FIELDS={capsules=true,mass=true,inertia=true,position=true,rotation=true}
local CAPSULE_FIELDS={a=true,b=true,radius=true}
local function only_fields(value,names)
    if type(value)~="table" then error("bad argument to 'create' (table expected, got "..typeof(value)..")",0) end
    for key in value do
        if type(key)~="string" or not names[key] then error("unknown native body field",0) end
    end
end
local function body_number(value,name)
    if type(value)~="number" then error("bad argument to 'create' (number expected for "..name..", got "..typeof(value)..")",0) end
    if value~=value or math.abs(value)>1000000 then error("native body "..name.." must be finite and bounded",0) end
    return value
end
local function body_vector(value,name)
    if typeof(value)~="vector" then error("bad argument to 'create' (vector expected for "..name..", got "..typeof(value)..")",0) end
    local out={value.x,value.y,value.z}
    for _,v in out do
        if v~=v or math.abs(v)>1e5 then error(name.." must be a finite position within 100 km",0) end
    end
    return out
end
local function within(values,bound)
    for _,v in values do if v~=v or math.abs(v)>bound then return false end end
    return true
end
local function valid_definition(d)
    only_fields(d,BODY_FIELDS)
    local mass,inertia,position=body_number(d.mass,"mass"),body_vector(d.inertia,"inertia"),body_vector(d.position,"position")
    local rotation=d.rotation
    if type(rotation)~="table" then error("bad argument to 'create' (table expected for rotation, got "..typeof(rotation)..")",0) end
    if #rotation~=4 then error("a body rotation has four XYZW values",0) end
    local norm=0
    for index=1,4 do
        local v=rawget(rotation,index)
        if type(v)~="number" then error("bad argument to 'create' (number expected for rotation, got "..typeof(v)..")",0) end
        norm+=v*v
    end
    local capsules=d.capsules
    if type(capsules)~="table" then error("bad argument to 'create' (table expected for capsules, got "..typeof(capsules)..")",0) end
    if #capsules<1 or #capsules>8 then error("a body has 1 to 8 capsules",0) end
    local shapes={}
    for index=1,#capsules do
        local c=rawget(capsules,index)
        only_fields(c,CAPSULE_FIELDS)
        shapes[index]={a=body_vector(c.a,"a"),b=body_vector(c.b,"b"),radius=body_number(c.radius,"radius")}
    end
    local valid=mass>=1 and mass<=1000 and within(inertia,10000) and within(position,100000)
        and inertia[1]>=.01 and inertia[2]>=.01 and inertia[3]>=.01 and norm==norm and math.abs(norm-1)<=.0001
    for _,c in shapes do
        valid=valid and within(c.a,10) and within(c.b,10) and c.radius>=.01 and c.radius<=2
    end
    if not valid then
        error("invalid native body: mass 1..1000, inertia .01..10000, unit XYZW rotation, capsule endpoints +/-10m and radius .01..2m",0)
    end
    -- The Definition the game receives: every number a float (vectors are already).
    for _,c in shapes do c.radius=FakeHost.float(c.radius) end
    local quaternion={}
    for index=1,4 do quaternion[index]=FakeHost.float(rawget(rotation,index)) end
    return {count=#shapes,capsules=shapes,mass=FakeHost.float(mass),inertia=inertia,position=position,rotation=quaternion}
end

-- Instance fields new() leaves nil. An unset field finds FakeHost's own member of that name through
-- __index, so none may share a name with one: an unset telemetry once read as the telemetry helper.
local UNSET={"skater","telemetry"}
for _,name in UNSET do assert(rawget(FakeHost,name)==nil,"fake_host: FakeHost."..name.." would shadow an unset instance field") end

function FakeHost.new(options)
    options=options or {}
    local h=setmetatable({
        now=1000,permissions={},calls={},storage={},
        focus={focused=false,interface_open=false,gameplay=false},input_allowed=false,
        menu={open=false,skaters=false,buttons={}},skater=nil,telemetry=nil,level="",
        -- FakeGame's input pulses: availability, refusal, and the receipts by handle.
        input_pulse_available=true,input_pulse_refusal="unsupported_transport",pulse_sequence="9007199254740994",
        pulses={},pulse_order={},handles={},control_second=0,controls=0,
        -- FakeGame's mesh bounds and placed entities.
        entity_boxes={},entities={},entity_fail_id=0,forbid_blueprint_enumeration=false,bounds_names={},
        -- FakeGame's owned bodies by generation, the handles it gave out, and its two refusals.
        owned={},body_handles={},body_create_refusal="",body_release_refused=false,
        game={input_pulse_requests=0,input_pulse_reads=0,input_pulse_cancels=0,input_pulse_acks=0,focus_reads=0,
            telemetry_reads=0,bounds_lookups=0,blueprint_enumerations=0,body_create_calls=0,body_creates=0,entity_sets=0,
            body_read_calls=0,body_release_calls=0,body_release_alls=0},
    },FakeHost)
    for _,permission in options.permissions or FakeHost.plugin_permissions do h.permissions[permission]=true end
    local services={}
    local function api(path,permission,what,body)
        local table_at=services
        local parts=string.split(path,".")
        for index=1,#parts-1 do
            table_at[parts[index]]=table_at[parts[index]] or {}
            table_at=table_at[parts[index]]
        end
        table_at[parts[#parts]]=function(...)
            h.calls[path]=(h.calls[path] or 0)+1
            if permission and not h.permissions[permission] then
                error(string.format('%s needs the "%s" permission in reskate-plugin.json',what,permission),0)
            end
            return body(...)
        end
    end
    local function stub(path,permission)
        api(path,permission,"reskate."..path,function()
            error("fake_host: reskate."..path.." is not modelled; a scenario that needs it still needs the plugin Host",0)
        end)
    end

    api("time.now",nil,nil,function() return h.now end)
    api("level.current",nil,nil,function() if h.level~="" then return {name=h.level} end return nil end)
    api("json.encode",nil,nil,function(...)
        if select("#",...)==0 then error("bad argument #1 to 'encode' (value expected)",0) end
        return Json.encode((...))
    end)
    api("input.focus","input","reskate.input.focus",function()
        h.game.focus_reads+=1
        return {focused=h.focus.focused,interface_open=h.focus.interface_open,gameplay=h.focus.gameplay}
    end)
    api("input.allowed","input","reskate.input.allowed",function() return h.input_allowed end)
    api("menu.game","menu","reskate.menu.game",function()
        return {open=h.menu.open,skaters=h.menu.open and h.menu.skaters,buttons=table.clone(h.menu.buttons)}
    end)
    api("skater.get","skater.read","reskate.skater.get",function()
        local s=h.skater
        if not s then return nil end
        local out={position=vector.create(s.position[1],s.position[2],s.position[3]),heading=s.heading or 0,speed=s.speed or 0,
            vertical_speed=s.vertical or 0,airborne=s.airborne==true,air_time=s.air_time or 0}
        if s.right then out.right=vector.create(s.right[1],s.right[2],s.right[3]) out.switch=s.switch==true end
        return out
    end)
    api("skater.telemetry","skater.read","reskate.skater.telemetry",function()
        h.game.telemetry_reads+=1
        local t=h.telemetry
        if not t then return nil end
        local out=table.clone(t)
        out.position=vector.create(t.position[1],t.position[2],t.position[3])
        out.watch=table.clone(t.watch)
        return out
    end)

    -- Storage keeps what the Host's would: the value after a JSON round trip, refusing what JSON refuses.
    local function storage_key(key)
        if type(key)~="string" or #key==0 or #key>128 then error("a storage key must be 1 to 128 characters",0) end
        return key
    end
    api("storage.get","storage","reskate.storage",function(key)
        local value=h.storage[storage_key(key)]
        if value==nil then return nil end
        return Json.copy(value)
    end)
    api("storage.set","storage","reskate.storage",function(key,value)
        h.storage[storage_key(key)]=Json.copy(value)
    end)
    api("storage.keys","storage","reskate.storage",function()
        local keys={}
        for key in h.storage do table.insert(keys,key) end
        table.sort(keys)
        return keys
    end)

    -- Input pulses: Extension/Plugins/plugin_api_input_pulse.cpp over FakeGame's receipts.
    local function pulse_of(name,...)
        if select("#",...)~=1 then error("an input pulse handle is the only argument",0) end
        local handle=...
        if not h.handles[handle] then error("bad argument #1 to '"..name.."' (reskate.input.pulse expected)",0) end
        return handle
    end
    api("input.pulse","input.control","reskate.input report pulses",function(...)
        if select("#",...)~=2 then error("pulse takes a user slot and one button",0) end
        local user,button=...
        if type(user)~="number" or user%1~=0 or user<0 or user>3 then
            error("bad argument #1 to 'pulse' (an integral XInput user slot from 0 to 3)",0)
        end
        local bit=type(button)=="string" and BUTTONS[button] or button
        if type(bit)~="number" or not valid_button(bit) then error("bad argument #2 to 'pulse' (one valid XInput button bit)",0) end
        if h.now-h.control_second>=1000 then h.control_second=h.now h.controls=0 end
        h.controls+=1
        if h.controls>4 then return nil,"asked more than 4 times in a second" end
        h.game.input_pulse_requests+=1
        if not h.input_pulse_available then return nil,h.input_pulse_refusal end
        h.pulse_sequence=FakeHost.add_u64(h.pulse_sequence,1)
        local requested="9007199254740997"
        local receipt={sequence=h.pulse_sequence,status="queued",reason="none",first_rejection_stage="none",first_rejection_mask=0,
            user=user,button=bit,requested_ms=requested,expires_ms=FakeHost.add_u64(requested,1000),observed_ms=requested,
            source_epoch="9007199254741009",press_candidates="0",press_publications="0",neutral_publications="0",
            original_failures="0",contentions="0",warmup_deferrals="0",report_debt=false,claim_released=false,
            actor_retired=false,orphaned=false,quarantined=false,original_result_known=false,original_result=0}
        local handle=newproxy(true)
        getmetatable(handle).__metatable="locked"
        h.handles[handle]=true
        h.pulses[handle]=receipt
        table.insert(h.pulse_order,handle)
        return handle
    end)
    api("input.pulse_state","input.control","reskate.input report pulses",function(...)
        local handle=pulse_of("pulse_state",...)
        h.game.input_pulse_reads+=1
        local r=h.pulses[handle]
        if not r then return nil,"input pulse unavailable" end
        return receipt_view(r)
    end)
    api("input.pulse_cancel","input.control","reskate.input report pulses",function(...)
        local handle=pulse_of("pulse_cancel",...)
        h.game.input_pulse_cancels+=1
        local r=h.pulses[handle]
        if not r or TERMINAL[r.status] then return false,"input pulse is busy, terminal or unavailable" end
        r.reason="cancelled"
        r.status=r.report_debt and "releasing" or "cancelled"
        if not r.report_debt then r.claim_released=true end
        return true
    end)
    api("input.pulse_acknowledge","input.control","reskate.input report pulses",function(...)
        local handle=pulse_of("pulse_acknowledge",...)
        h.game.input_pulse_acks+=1
        local r=h.pulses[handle]
        if not r or not TERMINAL[r.status] or r.report_debt or not r.claim_released or r.quarantined then
            return false,"input pulse duty or claim is unresolved, or handle unavailable"
        end
        h.pulses[handle]=nil
        return true
    end)
    for _,name in {"lease","lease_read","lease_renew","lease_state","lease_release","lease_acknowledge"} do stub("input."..name,"input.lease") end
    for _,name in {"lease_capture","lease_capture_state","lease_release_capture","lease_acknowledge_capture"} do stub("input."..name,"input.capture") end
    stub("input.gamepad","input")

    -- Mesh bounds and entities: plugin_api_world.cpp over FakeGame's boxes and placed objects.
    api("entities.bounds","world.entities","reskate.entities.bounds",function(name)
        if type(name)~="string" or #name>200 then error("bad argument #1 to 'bounds' (a blueprint's name)",0) end
        h.game.bounds_lookups+=1
        table.insert(h.bounds_names,name)
        local box=h.entity_boxes[name]
        if box then
            return vector.create(box[1][1],box[1][2],box[1][3]),vector.create(box[2][1],box[2][2],box[2][3])
        end
        return nil
    end)
    api("entities.blueprints","world.entities","reskate.entities.blueprints",function()
        h.game.blueprint_enumerations+=1
        if h.forbid_blueprint_enumeration then return {} end
        local names={}
        for name in h.entity_boxes do table.insert(names,name) end
        table.sort(names)
        return names
    end)
    -- A transform as plugin_api_world.cpp's transform_of reads it: a table, whose {matrix = {16
    -- numbers}} is kept as the 16 floats the game receives. The other forms are accepted unread.
    local function transform(value)
        if type(value)~="table" then error("invalid argument #3 to 'set' (table expected, got "..typeof(value)..")",0) end
        local matrix=value.matrix
        if matrix==nil then return nil end
        if type(matrix)~="table" then error("bad argument to 'set' (table expected for matrix, got "..typeof(matrix)..")",0) end
        if #matrix~=16 then error("a matrix is 16 numbers",0) end
        local out={}
        for index=1,16 do
            local v=rawget(matrix,index)
            if type(v)~="number" then error("bad argument to 'set' (number expected in matrix, got "..typeof(v)..")",0) end
            out[index]=FakeHost.float(v)
        end
        return out
    end
    api("entities.set","world.entities","reskate.entities.set",function(id,asset,placement,hidden)
        entity_id(id,"set")
        if type(asset)~="string" then error("bad argument #2 to 'set' (an asset name)",0) end
        local matrix=transform(placement)
        h.game.entity_sets+=1
        if id==h.entity_fail_id then return false,"constructed part failure" end
        local count=0
        for _ in h.entities do count+=1 end
        if count>=600 then return false,"too many" end
        h.entities[id]={asset=asset,hidden=hidden==true,matrix=matrix}
        return true
    end)
    api("entities.status","world.entities","reskate.entities.status",function(id)
        local entity=h.entities[entity_id(id,"status")]
        if not entity then return nil end
        return entity.hidden and "hidden" or "ready"
    end)
    api("entities.remove","world.entities","reskate.entities.remove",function(id)
        h.entities[entity_id(id,"remove")]=nil
    end)
    stub("entities.clear","world.entities")
    stub("entities.ready","world.entities")

    -- Owned bodies, as FakeGame kept them (body_create, body_read and body_release) behind
    -- plugin_api_physics.cpp's create, read and release. create reads the definition as the API reads
    -- it, then, as FakeGame did, counts the call, refuses once 8 bodies are held (released ones stay
    -- held, as there), gives the scripted refusal, and otherwise holds a body whose sample is the
    -- definition at epoch serial 100, time 3 s and steps of 1/60 s, in world 77. The handle is opaque
    -- and locked. A suite moves a body by changing host.owned[generation].sample, as the Host test
    -- changed FakeGame's. read gives a new table each time, in push_sample's shape with a new opaque
    -- epoch, or refuses a released body; release marks the body released, again if it already was,
    -- unless the scripted refusal is set. Commands, receipts, probes and follow are not modelled.
    local function owned_body(name,value)
        local generation=h.body_handles[value]
        if not generation then
            error("invalid argument #1 to '"..name.."' (reskate.world.physics.body expected, got "..typeof(value)..")",0)
        end
        return h.owned[generation]
    end
    local function locked()
        local value=newproxy(true)
        getmetatable(value).__metatable="locked"
        return value
    end
    api("world.physics.create","world.physics","reskate.world.physics",function(definition)
        local d=valid_definition(definition)
        h.game.body_create_calls+=1
        local held=0
        for _ in h.owned do held+=1 end
        if held>=8 then return nil,"definition or capacity" end
        if h.body_create_refusal~="" then return nil,h.body_create_refusal end
        h.game.body_creates+=1
        local generation=h.game.body_creates
        local handle=locked()
        h.body_handles[handle]=generation
        h.owned[generation]={handle=handle,generation=generation,slot=generation-1,definition=d,released=false,
            sample={epoch={world=77,body=generation,serial="100",time=3,seconds=FakeHost.float(1/60)},
                position=table.clone(d.position),velocity={0,0,0},angular_velocity={0,0,0},
                inertia=table.clone(d.inertia),rotation=table.clone(d.rotation),mass=d.mass}}
        return handle
    end)
    api("world.physics.read","world.physics","reskate.world.physics",function(value)
        local body=owned_body("read",value)
        h.game.body_read_calls+=1
        if body.released then return nil,"owner or generation" end
        local s=body.sample
        local function v(x) return vector.create(x[1],x[2],x[3]) end
        return {epoch=locked(),serial=s.epoch.serial,time=s.epoch.time,seconds=s.epoch.seconds,
            position=v(s.position),velocity=v(s.velocity),angular_velocity=v(s.angular_velocity),inertia=v(s.inertia),
            mass=s.mass,rotation={s.rotation[1],s.rotation[2],s.rotation[3],s.rotation[4]}}
    end)
    api("world.physics.release","world.physics","reskate.world.physics",function(value)
        local body=owned_body("release",value)
        h.game.body_release_calls+=1
        if h.body_release_refused then return false,"constructed unknown park" end
        body.released=true
        return true
    end)
    for _,name in {"submit","receipt","acknowledge","probe_batch"} do stub("world.physics."..name,"world.physics") end
    for _,name in {"reserve_follow","publish_follow","read_follow","stop_follow","acknowledge_follow"} do
        stub("world.physics."..name,"world.physics.follow")
    end
    h.services=services
    return h
end

-- The receipts the Host would still own, oldest first.
function FakeHost:pulse_receipts()
    local out={}
    for _,handle in self.pulse_order do
        local r=self.pulses[handle]
        if r then table.insert(out,r) end
    end
    return out
end

-- Every API path called that is not in `allowed`, as "path=count", sorted.
function FakeHost:calls_outside(allowed)
    local permitted={}
    for _,path in allowed do permitted[path]=true end
    local out={}
    for path,count in self.calls do
        if not permitted[path] then table.insert(out,path.."="..count) end
    end
    table.sort(out)
    return out
end

function FakeHost:entity_count()
    local count=0
    for _ in self.entities do count+=1 end
    return count
end

-- What closing the VM does to its owned bodies, after its unload handlers ran (plugin_vm.cpp,
-- Plugin::close, and FakeGame::body_release_all): every body is released with no release call.
function FakeHost:release_all_bodies()
    self.game.body_release_alls+=1
    for _,body in self.owned do body.released=true end
end

return FakeHost
