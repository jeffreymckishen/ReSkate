-- Messages describe only accepted bike drawings. They never own a body, rider,
-- input, score or board. The SDK supplies membership and fresh native roots.
local M=require("./force_math")
local G=require("./bike_geometry")
local Visual=require("./bike_visual")
local P={}
local CAP,INTERVAL,POSE_AGE,TTL=3,100,250,750
local RANGE,RIDING_RANGE,PARKED_RANGE=96,12,64
local BYTES,MAGIC,VERSION=96,0x56584d42,1 -- BMXV, little endian.
local KEYS={"steer","front_wheel_phase","rear_wheel_phase","crank_phase","barspin","tailwhip",
    "movement_bike_pitch","movement_bike_roll","movement_bike_lift","movement_bike_shift"}
local SPIN_KEYS={"front_wheel_phase","rear_wheel_phase","crank_phase"}
local function wrap(x) return (x+math.pi)%(2*math.pi)-math.pi end
local function quaternion(q)
    if type(q)~="table" then return false end
    local n=0
    for i=1,4 do if not M.finite(q[i]) then return false end;n+=q[i]^2 end
    return math.abs(n-1)<=.0001
end
local function valid(state)
    if type(state)~="table" or (state.mode~=0 and state.mode~=1 and state.mode~=2)
        or not M.vec(state.root,99900) or not quaternion(state.rotation)
        or not Visual.valid_pose(state.pose) or not M.vec(state.spin,200) then return false end
    for i=1,8 do if math.abs(state.pose[KEYS[i]])>math.pi+.000001 then return false end end
    return true
end
local function stamp_ok(stamp) return M.finite(stamp) and stamp>=0 and stamp<=9007199254740991 end
local function encode(state,stamp)
    if not valid(state) or not stamp_ok(stamp) then return nil end
    local bytes=buffer.create(BYTES)
    buffer.writeu32(bytes,0,MAGIC);buffer.writeu8(bytes,4,VERSION);buffer.writeu8(bytes,5,state.mode)
    buffer.writef64(bytes,8,stamp)
    local offset=16
    for _,values in {state.root,state.rotation} do
        local count=values==state.root and 3 or 4
        for i=1,count do buffer.writef32(bytes,offset,values[i]);offset+=4 end
    end
    for _,key in ipairs(KEYS) do buffer.writef32(bytes,offset,state.pose[key] or 0);offset+=4 end
    for i=1,3 do buffer.writef32(bytes,offset,state.spin[i]);offset+=4 end
    return bytes
end
local function decode(data)
    if type(data)=="string" then if #data~=BYTES then return nil end;data=buffer.fromstring(data)
    elseif typeof(data)~="buffer" or buffer.len(data)~=BYTES then return nil end
    if buffer.readu32(data,0)~=MAGIC or buffer.readu8(data,4)~=VERSION or buffer.readu16(data,6)~=0 then return nil end
    local stamp=buffer.readf64(data,8)
    local state={mode=buffer.readu8(data,5),root={},rotation={},pose={},spin={}}
    local offset=16
    for _,values in {state.root,state.rotation} do
        local count=values==state.root and 3 or 4
        for i=1,count do values[i]=buffer.readf32(data,offset);offset+=4 end
    end
    for _,key in ipairs(KEYS) do state.pose[key]=buffer.readf32(data,offset);offset+=4 end
    for i=1,3 do state.spin[i]=buffer.readf32(data,offset);offset+=4 end
    if not stamp_ok(stamp) or not valid(state) then return nil end
    state.rotation=M.normalized(state.rotation)
    return state,stamp
end
local function state_of(mode,root,q,pose)
    if not M.vec(root,99900) or not quaternion(q) or pose~=nil and not Visual.valid_pose(pose) then return nil end
    local state={mode=mode,root=table.clone(root),rotation=M.normalized(q),pose=Visual.neutral(),spin={0,0,0}}
    pose=pose or state.pose
    for i,key in ipairs(KEYS) do state.pose[key]=i<=8 and wrap(pose[key]) or pose[key] or 0 end
    return valid(state) and state or nil
end
local function interpolate(a,b,alpha,seconds)
    if not valid(a) or not valid(b) or not M.finite(alpha) or alpha<0 or alpha>1 then return nil end
    if a.mode~=b.mode then return M.copy(b) end
    seconds=M.finite(seconds) and math.clamp(seconds,0,TTL/1000) or 0
    local out=M.copy(b)
    for i=1,3 do out.root[i]=a.root[i]+(b.root[i]-a.root[i])*alpha end
    -- q and -q draw the same rotation. Choose the short arc before normalizing.
    local dot=0;for i=1,4 do dot+=a.rotation[i]*b.rotation[i] end
    local sign=dot<0 and -1 or 1
    for i=1,4 do out.rotation[i]=a.rotation[i]+(b.rotation[i]*sign-a.rotation[i])*alpha end
    out.rotation=M.normalized(out.rotation)
    for i,key in ipairs(KEYS) do
        local first,last=a.pose[key] or 0,b.pose[key] or 0
        local delta=last-first
        if i<=8 then delta=wrap(delta) end
        out.pose[key]=first+delta*alpha
    end
    -- At ten messages a second a fast wheel can turn more than half a turn.
    -- Its accepted high-rate phase changes choose the revolution count; a
    -- shortest-angle blend alone would make that wheel turn backward.
    for i,key in ipairs(SPIN_KEYS) do
        local delta=wrap(b.pose[key]-a.pose[key])
        local expected=(a.spin[i]+b.spin[i])*.5*seconds
        delta+=math.floor((expected-delta)/(2*math.pi)+.5)*2*math.pi
        out.pose[key]=a.pose[key]+delta*alpha
    end
    return out
end
local function token(s) return type(s)=="string" and #s>0 end
local function distance(a,b)
    local d1,d2,d3=a[1]-b[1],a[2]-b[2],a[3]-b[3]
    return d1*d1+d2*d2+d3*d3
end
local function position(v)
    if typeof(v)~="vector" then return nil end
    local p={v.x,v.y,v.z};return M.vec(p,99900) and p or nil
end
local function invoke(fn,...) if type(fn)~="function" then return false end;return pcall(fn,...) end
function P.new(R)
    local object={}
    local enabled,closed,busy=false,false,false
    local context,world,last_clock,last_send,last_stamp=nil,nil,nil,nil,-1
    local retired_context=nil
    local local_state,accepted_at,local_world=nil,nil,nil
    local slots,watermarks,targets={},{},{}
    local generation=0
    local function remove(slot)
        for id in pairs(slot.requested) do
            local ok=invoke(type(R.entities)=="table" and R.entities.remove,id)
            if ok then slot.requested[id]=nil end
        end
    end
    local function retire(slot)
        slot.latest=nil;slot.previous=nil;slot.received=nil;remove(slot)
    end
    local function clear()
        generation+=1
        for _,slot in pairs(slots) do retire(slot);slot.player=nil end
        -- A removal that throws remains owed and is retried before slot reuse.
        -- The send cadence survives toggles and context changes: those must
        -- not restart the per-VM transport budget inside its rolling window.
        watermarks={};targets={};context=nil;world=nil
    end
    local function suspend()
        generation+=1
        for _,slot in pairs(slots) do retire(slot);slot.player=nil end
        targets={}
        -- Missing pose/roster/clock evidence is not a new connection. Keep
        -- ordering marks so its return cannot revive an old accepted packet.
        local_state=nil;accepted_at=nil;local_world=nil
    end
    local function clock()
        local ok,now=invoke(type(R.time)=="table" and R.time.now)
        if closed or not enabled then return nil end
        if not ok or not stamp_ok(now) or last_clock and now<last_clock then suspend();return nil end
        last_clock=now;return now
    end
    local function available()
        return type(R.session)=="table" and type(R.session.context)=="function"
            and type(R.session.players)=="function" and type(R.session.skaters)=="function"
            and type(R.net)=="table" and type(R.net.send)=="function"
            and type(R.level)=="table" and type(R.level.current)=="function"
            and type(R.skater)=="table" and type(R.skater.get)=="function"
            and type(R.entities)=="table" and type(R.entities.set)=="function" and type(R.entities.remove)=="function"
    end
    local function snapshot()
        if not available() then suspend();return nil end
        local version=generation
        local ok,scope=invoke(R.session.context)
        local level_ok,level=invoke(R.level.current)
        if closed or not enabled or generation~=version then return nil end
        local name=level_ok and type(level)=="table" and level.name or nil
        if not ok or not token(scope) or not token(name) then suspend();return nil end
        if retired_context and scope==retired_context then suspend();return nil end
        if context~=scope or world~=name then
            clear();context=scope;world=name
            retired_context=nil
            -- A retained candidate cannot cross a same-name world reload.
            local_state=nil;accepted_at=nil;local_world=nil
        end
        version=generation
        local roster_ok,players=invoke(R.session.players)
        local pose_ok,poses=invoke(R.session.skaters)
        local own_ok,own=invoke(R.skater.get)
        if closed or not enabled or generation~=version then return nil end
        local origin=own_ok and type(own)=="table" and position(own.position) or nil
        if not roster_ok or type(players)~="table" or #players>128 or not pose_ok or type(poses)~="table"
            or #poses>128 or not origin then suspend();return nil end
        local members={}
        for _,player in ipairs(players) do
            if type(player)=="table" and token(player.id) and player.context==scope and token(player.connection)
                and player.me~=true and player.server~=true then members[player.id]=player end
        end
        local nearby,recipients={},{}
        local send_root=origin
        if local_state and local_world==world then
            local limit=local_state.mode==1 and RIDING_RANGE or PARKED_RANGE
            local fresh=local_state.mode==2 or accepted_at and last_clock-accepted_at<=POSE_AGE
            if fresh and distance(local_state.root,origin)<=limit^2 then send_root=local_state.root end
        end
        for _,peer in ipairs(poses) do
            local member=type(peer)=="table" and members[peer.id] or nil
            local root=member and position(peer.position) or nil
            if root and M.finite(peer.age_ms) and peer.age_ms>=0 and peer.age_ms<=POSE_AGE then
                local d=distance(root,origin)
                -- A parked bike stays where its accepted batch was drawn,
                -- even as its owner gets up or walks beyond the viewer's
                -- avatar discovery radius. Rank that retained bike by its
                -- own position, with a separate bounded owner envelope.
                for _,slot in pairs(slots) do
                    local state=slot.latest
                    if slot.player and slot.player.id==member.id and slot.player.connection==member.connection
                        and state and state.mode==2 and last_clock-slot.received<=TTL
                        and distance(state.root,root)<=PARKED_RANGE^2 and distance(state.root,origin)<=RANGE^2 then
                        d=distance(state.root,origin);break
                    end
                end
                -- Discovery includes the furthest legitimate parked owner;
                -- packet admission still requires its bike within RANGE.
                if d<=(RANGE+PARKED_RANGE)^2 then nearby[#nearby+1]={player=member,root=root,distance=d} end
                local sent_distance=distance(root,send_root)
                if sent_distance<=RANGE^2 then recipients[#recipients+1]={player=member,distance=sent_distance} end
            end
        end
        local function nearest(a,b)
            return a.distance<b.distance or a.distance==b.distance and a.player.id<b.player.id
        end
        table.sort(nearby,nearest);table.sort(recipients,nearest)
        targets={}
        for i=1,math.min(CAP,#recipients) do targets[i]=recipients[i].player end
        local selected={}
        for i=1,math.min(CAP,#nearby) do selected[nearby[i].player.id]=nearby[i] end
        for id,mark in pairs(watermarks) do
            local member=members[id]
            if not member or member.connection~=mark.connection then watermarks[id]=nil end
        end
        for _,slot in pairs(slots) do
            local peer=slot.player and selected[slot.player.id] or nil
            if not peer or peer.player.connection~=slot.player.connection then retire(slot);slot.player=nil
            else slot.player=peer.player;slot.root=peer.root end
        end
        local cleanup_pending=false
        for _,slot in pairs(slots) do
            if not slot.player then
                remove(slot)
                if next(slot.requested)~=nil then cleanup_pending=true end
            end
        end
        -- An old context/member's uncertain prop cannot coexist with a new
        -- incarnation in a spare slot. Finish its individual removals first.
        if cleanup_pending then return origin end
        for i=1,math.min(CAP,#nearby) do
            local peer=nearby[i]
            local found
            for _,slot in pairs(slots) do if slot.player and slot.player.id==peer.player.id then found=slot;break end end
            if not found then
                for index=1,CAP do
                    local slot=slots[index]
                    if not slot then slot={index=index,requested={}};slots[index]=slot end
                    if not slot.player then
                        remove(slot)
                        if next(slot.requested)==nil then found=slot;slot.player=peer.player;break end
                    end
                end
            end
            if found then found.player=peer.player;found.root=peer.root end
        end
        return origin
    end
    function object:enabled() return enabled end
    function object:set_enabled(value)
        if closed or type(value)~="boolean" then return false end
        if value~=enabled then enabled=value;suspend() end
        return true
    end
    function object:accept_riding(sample,pose,where,now)
        if closed or not enabled or not stamp_ok(now) or not token(where) or type(sample)~="table" then return false end
        local p=position(sample.position)
        if not p or not quaternion(sample.rotation) then return false end
        local q=M.normalized(sample.rotation)
        local root=M.sub(p,M.turn(q,G.com))
        local state=state_of(1,root,q,pose)
        if not state then return false end
        if local_state and local_state.mode==1 and accepted_at and now>accepted_at and now-accepted_at<=50 then
            for i,key in ipairs(SPIN_KEYS) do
                local rate=wrap(state.pose[key]-local_state.pose[key])*1000/(now-accepted_at)
                if math.abs(rate)<=200 then state.spin[i]=rate end
            end
        end
        local_state=state;accepted_at=now;local_world=where
        return true
    end
    function object:hide_riding()
        if local_state and local_state.mode==1 then local_state=nil;accepted_at=nil;local_world=nil end
    end
    function object:accept_parked(root,q,pose,where)
        if closed or not enabled or not token(where) then return false end
        local now=clock();local state=state_of(2,root,q,pose)
        if closed or not enabled or not now or not state then return false end
        local_state=state;accepted_at=now;local_world=where;return true
    end
    function object:hide_parked()
        if local_state and local_state.mode==2 then local_state=nil;accepted_at=nil;local_world=nil end
    end
    function object:message(from,data)
        if closed or not enabled or busy or type(from)~="table" then return false end
        local size=type(data)=="string" and #data or typeof(data)=="buffer" and buffer.len(data) or nil
        if size~=BYTES or from.context~=context or from.me==true or from.server==true then return false end
        local selected=false
        for _,slot in pairs(slots) do
            if slot.player and slot.player.id==from.id and slot.player.connection==from.connection then selected=true;break end
        end
        -- Other session members cannot make this VM rescan the roster for
        -- every packet. The tick chooses at most three candidates; selected
        -- messages still recheck their current SDK context and native roots.
        if not selected then return false end
        busy=true
        local now=clock()
        local mark=watermarks[from.id]
        if now and mark and now-mark.at<INTERVAL/2 then busy=false;return false end
        local origin=now and snapshot()
        local slot
        if origin and from.context==context and token(from.connection) and from.me~=true and from.server~=true then
            for _,candidate in pairs(slots) do
                if candidate.player and candidate.player.id==from.id and candidate.player.connection==from.connection then slot=candidate;break end
            end
        end
        if not slot then busy=false;return false end
        if not slot.latest and next(slot.requested)~=nil then
            remove(slot)
            if next(slot.requested)~=nil then busy=false;return false end
        end
        mark=watermarks[from.id]
        if mark and now-mark.at<INTERVAL/2 then busy=false;return false end
        local state,stamp=decode(data)
        if not state or mark and stamp<=mark.stamp then busy=false;return false end
        local limit=state.mode==1 and RIDING_RANGE or PARKED_RANGE
        if state.mode~=0 and (distance(state.root,slot.root)>limit^2 or distance(state.root,origin)>RANGE^2) then busy=false;return false end
        watermarks[from.id]={stamp=stamp,at=now,connection=from.connection}
        if state.mode==0 then retire(slot)
        else
            local continuous=slot.received and now-slot.received<=POSE_AGE
            slot.previous=continuous and slot.latest or nil
            slot.previous_at=continuous and slot.received or nil
            slot.latest=state;slot.received=now
        end
        busy=false;return true
    end
    local function hidden()
        return {mode=0,root={0,0,0},rotation={0,0,0,1},pose=Visual.neutral(),spin={0,0,0}}
    end
    function object:step()
        if closed or busy then return end
        if not enabled then for _,slot in pairs(slots) do remove(slot) end;return end
        busy=true
        local now=clock()
        local origin=now and snapshot()
        if not origin then busy=false;return end
        local version=generation
        for _,slot in pairs(slots) do
            if slot.latest and (now-slot.received>TTL or not slot.player) then retire(slot) end
            local state=slot.latest
            if state then
                local limit=state.mode==1 and RIDING_RANGE or PARKED_RANGE
                if distance(state.root,slot.root)>limit^2 or distance(state.root,origin)>RANGE^2 then retire(slot);state=nil end
            end
            if state then
                if slot.previous and slot.previous_at and slot.received>slot.previous_at then
                    local span=slot.received-slot.previous_at
                    state=interpolate(slot.previous,state,math.clamp((now-slot.received)/span,0,1),span/1000)
                end
                -- A new native root can jump while the old drawing is still
                -- in the blend. Only draw a root that passes today's bounds.
                local limit=state.mode==1 and RIDING_RANGE or PARKED_RANGE
                if distance(state.root,slot.root)>limit^2 or distance(state.root,origin)>RANGE^2 then state=slot.latest end
                local matrices=Visual.matrices(state.root,state.rotation,state.pose)
                if matrices then
                    for part,matrix in ipairs(matrices) do
                        if closed or not enabled or generation~=version then break end
                        local id=16+(slot.index-1)*8+part
                        slot.requested[id]=true
                        local ok,yes=invoke(R.entities.set,id,G.blueprints[part],{matrix=matrix},false,nil,{solid=false})
                        if closed or not enabled or generation~=version or not ok or yes~=true then
                            retire(slot);break
                        end
                    end
                else retire(slot) end
            else remove(slot) end
        end
        if not closed and enabled and generation==version and (not last_send or now-last_send>=INTERVAL) then
            -- Use one shared packet and a pinned SDK player table for at most three
            -- recipients: 30 messages/s, 3,300 bytes/s including SDK envelopes.
            last_send=now
            local state=local_state
            if not state or local_world~=world or state.mode==1 and now-accepted_at>POSE_AGE then state=hidden() end
            if now>last_stamp then
                local bytes=encode(state,now)
                if bytes then
                    last_stamp=now
                    for _,player in ipairs(targets) do
                        if closed or not enabled or generation~=version then break end
                        invoke(R.net.send,player,bytes)
                    end
                end
            end
        end
        busy=false
    end
    function object:world_changed()
        retired_context=context or retired_context
        clear();local_state=nil;accepted_at=nil;local_world=nil
    end
    function object:unload()
        closed=true;enabled=false;self:world_changed()
    end
    function object:status()
        local peers=0;local pending=0
        for _,slot in pairs(slots) do if slot.latest then peers+=1 end;for _ in pairs(slot.requested) do pending+=1 end end
        return {enabled=enabled,closed=closed,peers=peers,entity_requests=pending,context=context,world=world}
    end
    return object
end
P.codec=table.freeze({encode=encode,decode=decode,interpolate=interpolate})
P.limits=table.freeze({peers=CAP,interval_ms=INTERVAL,pose_age_ms=POSE_AGE,ttl_ms=TTL,payload_bytes=BYTES,
    range_m=RANGE,discovery_range_m=RANGE+PARKED_RANGE,riding_range_m=RIDING_RANGE,
    parked_range_m=PARKED_RANGE,first_entity=17,last_entity=40})
return table.freeze(P)
