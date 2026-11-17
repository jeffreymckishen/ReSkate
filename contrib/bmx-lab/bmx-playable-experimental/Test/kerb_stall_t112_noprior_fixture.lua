-- kerb_stall_t112_noprior_fixture: AN EDITED RECORDING, for a test. A TRIAL_FIT window of game trial t112 (2026-11-16, collect-155909), ride 1,
-- recorded by f95c455c's traced runtime (TRIAL_FIT v1), ticks 2246 to 2364, cut like cut_fixture.py --drop rays and then edited by
-- edit_fixture.py (trial tooling, scratch): on the 18 ticks from n=2250 to 2326 whose front ray found the kerb's top (n=2256-2258, 2268-2270, 2281-2283, 2294-2296, 2306-2308, 2317-2319),
-- the front row is replaced by an unheld hit on the road straight under the same hub, as the recorded road rows read
-- (normal 0,1,0, the point at the road's level 198.7437286376953 under the hub, separation the hub's height less the
-- wheel radius less that level, no ray_separation or ray_point). So the front's ray first comes back onto the top it
-- left at n=2327, after the bike has started rolling back, with no earlier hold. Nothing else is changed: every other
-- row, and F.published(), the values the game drew on the unedited ride, are the recording's. The fed-back state at
-- n=2246 is kerb_stall_t112_fixture's (f95c455c's replay of the unedited ride up to there), which the edit comes after.
-- F.replay(present, opts) replays the window through a build's presentation() (tfx.lua's TFX.replay, strict: a
-- read of a key the recording does not hold raises, naming it).
local TFX=(function()
-- Trial tooling (and the decoder a fixture module carries inline). TFX1: a TRIAL_FIT recording, or a window of one,
-- as one Luau value: F = {format="tfx1", meta, geometry, up, schema, states, blob}. extract_fit.py and cut_fixture.py
-- write it; this decodes it and replays it through a build's presentation(), with no Python and no tooling outside it.
--
-- blob (base64 of): "TFX1", the paths (varint count, then each as varint parent id and a key: 1 string, 2 integer
-- (zigzag varint), 3 double, 4 true, 5 false, 6 other), the ticks (varint count, then each as varint step of n from
-- the tick before (a step other than 1 starts from nothing: the tick after a gap is whole), varint count of changed
-- leaves, then each as varint id step and a value). A path's parent comes before it. Values: 0 gone, 1 false, 2 true,
-- 3 integer (zigzag varint), 4 float32, 5 double, 6 string, 7 a table, 8 vector, 9 other (its tostring, a string
-- here), 10 the same table as node id, 11 the same number as leaf id on this tick, 12 a double as its bits XOR the
-- leaf's last value's (a byte: high nibble the zero bytes at the top, low nibble at the bottom, then the bytes
-- between, low first), 13 the same for a float32. Every number reads back as the same double.
-- states[n] (base64 of version 1's tagged encoding): the fed-back state {previous, ground, motion} before tick n.
--
-- STRICT: every table a build is given (model, wheels, samples, rays, body, orientation, up, centers, geometry, and
-- every table in them) raises on a read of a key the recording does not hold, naming the key, the table and the tick;
-- a key the recording holds as nil (the table was recorded whole and the key is in its schema, or version 1 recorded
-- the field and it was nil) reads as nil. The schema of a table is every key any table in its place held in the
-- recording (rows of both wheels together, rays together), plus the keys the recording build's wheel_contacts can
-- set (trace_patch.py reads them from its row constructors). opts.lenient turns it off.
local TFX={}
local sbyte,ssub,sunpack,spack,schar,concat=string.byte,string.sub,string.unpack,string.pack,string.char,table.concat
local bxor=bit32.bxor

local B64="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DEC={}
for i=1,64 do DEC[sbyte(B64,i)]=i-1 end
function TFX.b64decode(s)
    local out,m,n={},0,#s
    local chunk={}
    local c=0
    for i=1,n,4 do
        local a,b,cc,d=sbyte(s,i,i+3)
        local x=DEC[a]*262144+DEC[b]*4096+(DEC[cc] or 0)*64+(DEC[d] or 0)
        if d==61 then
            if cc==61 then c+=1;chunk[c]=schar(x//65536)
            else c+=1;chunk[c]=schar(x//65536,(x//256)%256) end
        else c+=1;chunk[c]=schar(x//65536,(x//256)%256,x%256) end
        if c>=4096 then m+=1;out[m]=concat(chunk);chunk={};c=0 end
    end
    m+=1;out[m]=concat(chunk)
    return concat(out)
end
local function join(blob) if type(blob)=="table" then return concat(blob) end return blob end

-- A byte reader.
local function reader(s)
    local r={s=s,i=1}
    function r.byte() local b=sbyte(s,r.i);r.i+=1;return b end
    function r.varint()
        local x,mul=0,1
        while true do
            local b=sbyte(s,r.i);r.i+=1
            if b<128 then return x+b*mul end
            x+=(b-128)*mul;mul*=128
        end
    end
    function r.bytes(n) local v=ssub(s,r.i,r.i+n-1);r.i+=n;return v end
    function r.done() return r.i>#s end
    return r
end
local function unzig(x) return x%2==0 and x//2 or -(x+1)//2 end
TFX.reader=reader

-- Version 1's tagged encoding (trial_fit.lua T.encode): the states, and version 1 headers.
local function dec1(r)
    local t=r.byte()
    if t==1 then return nil elseif t==2 then return false elseif t==3 then return true
    elseif t==4 then return (sunpack("<f",r.bytes(4)))
    elseif t==5 then return (sunpack("<d",r.bytes(8)))
    elseif t==6 then return r.bytes(r.byte())
    elseif t==9 then local n=sunpack("<I2",r.bytes(2));return r.bytes(n)
    elseif t==10 then return {__other=r.bytes(r.byte())}
    elseif t==11 then local x,y,z=sunpack("<fff",r.bytes(12));return vector.create(x,y,z)
    elseif t==7 then
        local n=sunpack("<I2",r.bytes(2))
        local out={}
        for _=1,n do
            local k=dec1(r)
            local v=dec1(r)
            if k~=nil then out[k]=v end
        end
        return out
    end
    error("TFX: unknown tag "..tostring(t))
end
function TFX.decode1(binary) return dec1(reader(binary)) end
function TFX.state(F,n)
    local s=F.states and F.states[n]
    if not s then return nil end
    return dec1(reader(TFX.b64decode(s)))
end

local function key_of(r)
    local t=r.byte()
    if t==1 then return r.bytes(r.varint())
    elseif t==2 then return unzig(r.varint())
    elseif t==3 then return (sunpack("<d",r.bytes(8)))
    elseif t==4 then return true elseif t==5 then return false
    elseif t==6 then return {__other=r.bytes(r.varint())} end
    error("TFX: unknown key tag "..tostring(t))
end
local NODE={}
TFX.NODE=NODE
local function xor_bytes(prev,width,h,r)
    local lead,trail=h//16,h%16
    local mid=r.bytes(width-lead-trail)
    local p=spack(width==8 and "<d" or "<f",prev)
    local out={}
    for k=1,width do
        local x=0
        if k>trail and k<=width-lead then x=sbyte(mid,k-trail) end
        out[k]=schar(bxor(sbyte(p,k),x))
    end
    return (sunpack(width==8 and "<d" or "<f",concat(out)))
end

-- The class of a path: its keys joined by ".", an integer key under samples, rays, wheels or centers written "*",
-- so both wheels' rows share one schema.
local STAR={samples=true,rays=true,wheels=true,centers=true}
local function shown(k) if type(k)=="table" then return tostring(k.__other) end return tostring(k) end

-- Opens F. opts: lenient (no strict tables), absent_ok (a set of key names any whole-recorded table may lack).
-- Returns a decoder d with d.next() -> the next tick's tree (fresh tables), or nil at the end.
function TFX.open(F,opts)
    opts=opts or {}
    assert(F.format=="tfx1","TFX: not a tfx1 recording")
    local r=reader(TFX.b64decode(join(F.blob)))
    assert(r.bytes(4)=="TFX1","TFX: bad magic")
    local ndefs=r.varint()
    local parent,key,class={},{},{}
    for id=1,ndefs do
        parent[id]=r.varint();key[id]=key_of(r)
        local p=parent[id]
        local k=key[id]
        local pc=p==0 and "" or class[p]
        local name=(type(k)=="number" and p>0 and STAR[key[p]] and parent[p]==0) and "*" or shown(k)
        class[id]=pc=="" and name or pc.."."..name
    end
    local nticks=r.varint()
    local schema=F.schema or {}
    local strict_roots=F.strict_roots or {model=true,wheels=true,samples=true,rays=true,body=true,orientation=true,up=true,centers=true}
    local absent_ok=opts.absent_ok or {}
    local lenient=opts.lenient
    local values={}
    local d={ticks=nticks,read=0,n=0,classes=class}
    -- A strict table's metatable, per class and tick.
    local function strict(cls,n,where)
        local keys=schema[cls] or {}
        return {__index=function(_,k)
            if keys[k] or absent_ok[k] then return nil end
            local list={}
            for name in pairs(keys) do list[#list+1]=tostring(name) end
            table.sort(list)
            error(string.format("TFX_STRICT: %s has no recorded key %q at n=%d (recorded keys: %s)",where,tostring(k),n,
                table.concat(list,",")),2)
        end}
    end
    d.strict=strict
    local function root_of(id) while parent[id]~=0 do id=parent[id] end return key[id] end
    local function where_of(id)
        local parts={}
        while id~=0 do
            local k=key[id]
            table.insert(parts,1,type(k)=="number" and "["..k.."]" or "."..shown(k))
            id=parent[id]
        end
        local s=concat(parts)
        if ssub(s,1,1)=="." then s=ssub(s,2) end
        return s
    end
    local wheres={}
    function d.next()
        if d.read>=nticks then return nil end
        d.read+=1
        local step=r.varint()
        d.n+=step
        if step~=1 then values={} end
        local count=r.varint()
        local id=0
        local refs=nil
        for _=1,count do
            id+=r.varint()
            local t=r.byte()
            local v
            if t==0 then v=nil
            elseif t==1 then v=false elseif t==2 then v=true
            elseif t==3 then v=unzig(r.varint())
            elseif t==4 then v=(sunpack("<f",r.bytes(4)))
            elseif t==5 then v=(sunpack("<d",r.bytes(8)))
            elseif t==6 then v=r.bytes(r.varint())
            elseif t==7 then v=NODE
            elseif t==8 then local x,y,z=sunpack("<fff",r.bytes(12));v=vector.create(x,y,z)
            elseif t==9 then v={__other=r.bytes(r.varint())}
            elseif t==10 then v={alias=r.varint()}
            elseif t==11 then refs=refs or {};refs[#refs+1]={id,r.varint()};v=0
            elseif t==12 then v=xor_bytes(values[id],8,r.byte(),r)
            elseif t==13 then v=xor_bytes(values[id],4,r.byte(),r)
            else error("TFX: unknown value tag "..tostring(t).." at n="..d.n) end
            values[id]=v
        end
        if refs then for _,ref in ipairs(refs) do values[ref[1]]=values[ref[2]] end end
        -- The tree, in fresh tables.
        local n=d.n
        local tree,tables={},{}
        for i=1,ndefs do if values[i]==NODE then tables[i]={} end end
        for i=1,ndefs do
            local v=values[i]
            if v~=nil then
                if v==NODE then v=tables[i]
                elseif type(v)=="table" and v.alias then v=tables[v.alias] end
                local p=parent[i]
                local into=p==0 and tree or tables[p]
                if into then into[key[i]]=v end
            end
        end
        if not lenient then
            for i,tbl in pairs(tables) do
                if strict_roots[root_of(i)] then
                    wheres[i]=wheres[i] or where_of(i)
                    setmetatable(tbl,strict(class[i],n,wheres[i]))
                end
            end
        end
        tree.n=n
        return tree
    end
    return d
end
-- The geometry, strict like the inputs (its schema is its own keys, class "geometry...").
function TFX.geometry(F,opts)
    opts=opts or {}
    local g=F.geometry
    if g==nil then
        if opts.lenient then return nil end
        -- No header: every read of the geometry is refused rather than fed nil.
        return setmetatable({},{__index=function(_,k)
            error(string.format("TFX_STRICT: geometry has no recorded key %q (the ride's header was not recorded)",tostring(k)),2)
        end})
    end
    local function wrap(t,cls,where)
        if type(t)~="table" then return t end
        local out={}
        for k,v in pairs(t) do out[k]=wrap(v,cls.."."..tostring(k),where.."."..tostring(k)) end
        if not opts.lenient then
            local keys={}
            for k in pairs(t) do keys[k]=true end
            setmetatable(out,{__index=function(_,k)
                if keys[k] or (opts.absent_ok or {})[k] then return nil end
                error(string.format("TFX_STRICT: %s has no recorded key %q",where,tostring(k)),2)
            end})
        end
        return out
    end
    return wrap(g,"geometry","geometry")
end
function TFX.up(F) return F.up end

-- The replay. present is a build's presentation(); each tick gets the recorded inputs and this build's own fed-back
-- state (the pose, ground and motion it returned itself, put together as observe() did in the game: psrc/gsrc/msrc R
-- what it returned, P the call before's again, X a copy; the peg copy; what was set on the pose after the call, over).
-- After a gap it restarts at the next keyframe's state (the recording build's). opts:
--   recording  true when present is the build that made the recording: a restart is then exact;
--   rest_ticks a build other than the recording one, restarted at a keyframe, is SEEDED from another build's state:
--              its ticks are left out of every comparison until it has drawn and held nothing, with the game drawing
--              and holding nothing too, its pose and ground equal to the game's and its fit remembering no ground
--              left, on rest_ticks ticks running (default 16: FIT_HOLD's 15 steps and one);
--   lenient, absent_ok  as TFX.open;  peg_fields  the pose fields observe() copied back when pegs owned the step;
--   digest     a digest function (trial_fit's T.digest);  same  a bit-exact equality;
--   on_tick(t, row, previous, ground, motion)  called each tick with what the replay saw and drew.
-- Returns stats and, if a read was refused, refused = the message.
local PEG_FIELDS={"steer","barspin","tailwhip","movement_bike_pitch","movement_bike_roll","movement_bike_lift",
    "movement_bike_shift","movement_bike_normal"}
local function clone(t) if type(t)~="table" then return t end local o={} for k,v in pairs(t) do o[k]=v end return o end
local function plain(v)
    if type(v)~="table" then return v end
    local o={}
    for k,x in pairs(v) do o[k]=plain(x) end
    return o
end
TFX.plain=plain
-- trial_fit.lua's digest (32 bits over the exact bits of every number, a table as the sum of its pairs) and its
-- bit-exact equality, here too so a fixture needs nothing beside itself.
local MOD=4294967296
local function mixn(hh,x) return (hh*1000003+x)%MOD end
local function adler(s)
    local a,b=1,0
    for i=1,#s do a=(a+sbyte(s,i))%65521;b=(b+a)%65521 end
    return b*65536+a
end
local hash
local function hash_table(t,depth)
    if depth>12 then return 99 end
    local acc,n=0,0
    for k,x in pairs(t) do acc=(acc+mixn(mixn(hash(k,depth+1),7),hash(x,depth+1)))%MOD;n+=1 end
    return mixn(mixn(acc,n),11)
end
hash=function(v,depth)
    local t=type(v)
    if t=="number" then
        local lo,hi=sunpack("<I4I4",spack("<d",v))
        return mixn(mixn(5,lo),hi)
    elseif t=="string" then return mixn(adler(v),#v)
    elseif v==nil then return 1
    elseif v==true then return 2
    elseif v==false then return 3
    elseif t=="table" then return hash_table(v,depth or 0)
    elseif t=="vector" then return mixn(mixn(mixn(13,hash(v.x)),hash(v.y)),hash(v.z))
    else return hash(tostring(v)) end
end
function TFX.digest(v) return hash(v,0) end
function TFX.same(a,b)
    if type(a)=="number" and type(b)=="number" then return a==b and (a~=0 or 1/a==1/b) end
    return rawequal(a,b)
end
-- What the game published on each tick of F, in order: {n, pitch, lift, shift, hold1, hold2, dpose, dground,
-- dmotion, result}.
function TFX.published(F)
    local d=TFX.open(F,{lenient=true})
    local out={}
    while true do
        local t=d.next()
        if not t then break end
        local o=t.out or {}
        out[#out+1]={n=t.n,pitch=o.pitch,lift=o.lift,shift=o.shift,hold1=o.hold1,hold2=o.hold2,dpose=o.dpose,
            dground=o.dground,dmotion=o.dmotion,result=o.result}
    end
    return out
end
function TFX.replay(F,present,opts)
    opts=opts or {}
    local digest,same=opts.digest or TFX.digest,opts.same or TFX.same
    local d=TFX.open(F,opts)
    local geometry=TFX.geometry(F,opts)
    local peg_fields=opts.peg_fields or PEG_FIELDS
    local rest_need=opts.rest_ticks or 16
    local stats={ticks=0,differ=0,differ_digest=0,dprev_differ=0,fit_over=0,peg_pose=0,skipped=0,restarts=0,seeded=0,
        seeded_raised=0,first_differ=nil}
    local L,last_n=nil,nil
    local seeded,rest=false,0
    local FIT_KEYS={movement_bike_pitch=true,movement_bike_lift=true,movement_bike_shift=true,movement_bike_normal=true}
    local function expected_returned(L)
        if type(L.pose)~="table" then return nil end
        local e=clone(L.pose)
        if L.peg and type(L.previous)=="table" then for _,name in ipairs(peg_fields) do e[name]=L.previous[name] end end
        return e
    end
    while true do
        local t=d.next()
        if not t then break end
        local previous,ground,motion
        local restart=L==nil or t.n~=last_n+1
        last_n=t.n
        if restart then
            local snap=TFX.state(F,t.n)
            if not snap then stats.skipped+=1;L=nil;continue end
            previous,ground,motion=snap.previous,snap.ground,snap.motion
            if stats.ticks>0 or stats.skipped>0 then stats.restarts+=1 end
            if not opts.recording and (stats.ticks>0 or stats.skipped>0 or opts.seed_first) then
                -- Another build's state. Its pose and ground carry over (the same fields in every build); of its
                -- motion, cranks and rider carry over (the same code and shape in f95c455c and 42054c02); its fit,
                -- whose shape and meaning differ between builds (f95c455c keeps gap nil on a miss and a remembered
                -- ground, 42054c02 a number), is reset to none, as at a ride's first tick.
                if type(motion)=="table" then motion={cranks=motion.cranks,rider=motion.rider} end
                seeded,rest=true,0
            end
        else
            local over=t.over
            if t.psrc=="R" then previous=expected_returned(L)
            elseif t.psrc=="P" then previous=L.previous
            elseif t.psrc=="X" then previous=over and over.base=="R" and expected_returned(L) or L.previous
            else previous=L.pose end
            if over and (over.set or over.unset) then
                previous=clone(previous) or {}
                for k,v in pairs(over.set or {}) do previous[k]=v;if FIT_KEYS[k] then stats.fit_over+=1 end end
                for _,k in ipairs(over.unset or {}) do previous[k]=nil;if FIT_KEYS[k] then stats.fit_over+=1 end end
            end
            ground=t.gsrc=="R" and L.ground_out or t.gsrc=="P" and L.ground_in or (over and over.ground)
            motion=t.msrc=="R" and L.motion_out or t.msrc=="P" and L.motion_in or (over and over.motion)
        end
        if opts.on_state and opts.state_at==t.n then opts.on_state(t.n,previous,ground,motion) end
        local dprev=digest and digest(previous) or nil
        local prev=t.prev or {}
        local peg_pose=false
        if t.peg_cast and type(previous)=="table" and not (same(previous.movement_bike_pitch,prev.pitch)
            and same(previous.movement_bike_lift,prev.lift) and same(previous.movement_bike_shift,prev.shift)) then
            peg_pose=true;stats.peg_pose+=1
        end
        local ok,pose,ground2,motion2=pcall(present,previous,t.model,t.wheels,t.h,t.samples,geometry,t.orientation,t.up,
            ground,motion,t.body,t.centers)
        if not ok and type(pose)=="string" and string.find(pose,"TFX_STRICT:",1,true) then
            stats.refused=pose:sub((string.find(pose,"TFX_STRICT:",1,true)))
            stats.refused_n=t.n
            return stats
        end
        local result=not ok and "raised" or pose==nil and "nil" or "ok"
        local raised=not ok and tostring(pose) or nil
        if not ok then pose,ground2,motion2=nil,nil,nil end
        local pitch,lift,shift=nil,nil,nil
        if type(pose)=="table" then pitch,lift,shift=pose.movement_bike_pitch,pose.movement_bike_lift,pose.movement_bike_shift end
        local fit=type(motion2)=="table" and motion2.fit
        local hold1=type(fit)=="table" and type(fit[1])=="table" and fit[1].beside or nil
        local hold2=type(fit)=="table" and type(fit[2])=="table" and fit[2].beside or nil
        local o=t.out or {}
        local differ=not (same(pitch,o.pitch) and same(lift,o.lift) and same(shift,o.shift) and result==o.result)
        local dpose,dground,dmotion=pose~=nil and digest(pose) or nil,ground2~=nil and digest(ground2) or nil,
            motion2~=nil and digest(motion2) or nil
        local differ_digest=not (dpose==o.dpose and dground==o.dground and dmotion==o.dmotion)
        local dprev_differ=t.dprev~=nil and dprev~=t.dprev
        local was_seeded=seeded
        if seeded then
            stats.seeded+=1
            if not ok then stats.seeded_raised+=1 end
            -- Released after rest_need ticks running at rest, the game and this build alike.
            local function quiet(p,l,s,h1,h2) return (p==0 or p==nil) and l==nil and s==nil and h1==nil and h2==nil end
            local left=false
            if type(fit)=="table" then for i=1,2 do if type(fit[i])=="table" and fit[i].left~=nil then left=true end end end
            if ok and o.result=="ok" and quiet(o.pitch,o.lift,o.shift,o.hold1,o.hold2) and quiet(pitch,lift,shift,hold1,hold2)
                and not left and dpose==o.dpose and dground==o.dground then rest+=1 else rest=0 end
            if rest>=rest_need then seeded=false end
        else
            stats.ticks+=1
            if differ then stats.differ+=1;stats.first_differ=stats.first_differ or t.n end
            if differ_digest then stats.differ_digest+=1 end
            if dprev_differ then stats.dprev_differ+=1 end
        end
        local row={n=t.n,pitch=pitch,lift=lift,shift=shift,hold1=hold1,hold2=hold2,dpose=dpose,dground=dground,
            dmotion=dmotion,result=result,raised=raised,differ=differ,differ_digest=differ_digest,
            dprev_differ=dprev_differ,peg_pose=peg_pose,seeded=was_seeded}
        if opts.collect then stats.rows=stats.rows or {};stats.rows[#stats.rows+1]=row end
        if opts.on_tick then opts.on_tick(t,row,previous,ground,motion,motion2) end
        if not ok and was_seeded then L=nil
        else L={previous=previous,pose=pose,ground_in=ground,ground_out=ground2,motion_in=motion,motion_out=motion2,peg=t.peg_response==true} end
    end
    return stats
end
return TFX
end)()
local F={format="tfx1",TFX=TFX}
F.meta={first=1,header=true,last=3792,load="6afb280b0a17",problems={},ride=1,source="ReSkate.log",ticks=3792,version=1,windows={{first=1,last=3792}}}
F.window={first=2246,last=2364}
F.edited={2256,2257,2258,2268,2269,2270,2281,2282,2283,2294,2295,2296,2306,2307,2308,2317,2318,2319}
F.geometry={blueprints={[1]="reskate/bmx/frame",[2]="reskate/bmx/fork",[3]="reskate/bmx/rear_wheel",[4]="reskate/bmx/front_wheel",[5]="reskate/bmx/cranks",[6]="reskate/bmx/handlebars",[7]="reskate/bmx/left_pedal",[8]="reskate/bmx/right_pedal"},bottom_bracket={[1]=0.0,[2]=0.3102172305018515,[3]=-0.10582857717896653},capsules={[1]={a={[1]=0.0,[2]=0.258027644883869,[3]=0.46579076860836216},b={[1]=0.0,[2]=0.268027644883869,[3]=0.46579076860836216},radius=0.2280808},[2]={a={[1]=0.0,[2]=0.25802757455140674,[3]=-0.46579076860836216},b={[1]=0.0,[2]=0.26802757455140674,[3]=-0.46579076860836216},radius=0.2280808},[3]={a={[1]=0.0,[2]=0.34819517647058823,[3]=-0.2321301176470588},b={[1]=0.0,[2]=0.4642602352941176,[3]=0.1547534117647059},radius=0.09285204705882352},[4]={a={[1]=-0.2588831460027135,[2]=0.9532408156838063,[3]=0.26356361597477723},b={[1]=0.258883148809726,[2]=0.9532408264903995,[3]=0.26356358836188204},radius=0.04255718823529411},[5]={a={[1]=0.0,[2]=0.5648499529411765,[3]=-0.2398677882352941},b={[1]=0.0,[2]=0.5648499529411765,[3]=-0.06963903529411763},radius=0.07737670588235294},[6]={a={[1]=-0.12,[2]=0.89,[3]=-0.305},b={[1]=0.12,[2]=0.89,[3]=-0.305},radius=0.16},[7]={a={[1]=0.0,[2]=0.97,[3]=-0.3},b={[1]=0.0,[2]=1.2,[3]=-0.15},radius=0.18},[8]={a={[1]=0.0,[2]=1.3,[3]=0.135},b={[1]=0.0,[2]=1.5,[3]=0.135},radius=0.16}},com={[1]=0.0,[2]=0.9,[3]=-0.05},front_axle={[1]=0.0,[2]=0.263027644883869,[3]=0.46579076860836216},inertia={[1]=26.0,[2]=32.0,[3]=10.0},left_grip={[1]=0.258883148809726,[2]=0.9532408264903995,[3]=0.26356358836188204},mass=106.0,part_origins={[3]={[1]=0.0,[2]=0.26302757455140674,[3]=-0.46579076860836216},[4]={[1]=0.0,[2]=0.263027644883869,[3]=0.46579076860836216},[5]={[1]=0.0,[2]=0.3102172305018515,[3]=-0.10582857717896653}},pedals={[1]={[1]=0.0657552860314673,[2]=0.16348544408706986,[3]=0.008702436444229673},[2]={[1]=-0.0657552860314673,[2]=0.45694915925294394,[3]=-0.22035943300741442}},rear_axle={[1]=0.0,[2]=0.26302757455140674,[3]=-0.46579076860836216},right_grip={[1]=-0.2588831460027135,[2]=0.9532408156838063,[3]=0.26356361597477723},scale=0.7737670588235294,steering_axis={[1]=0.0,[2]=0.9601195908265842,[3]=-0.279589648075517},steering_pivot={[1]=0.0,[2]=0.7430127591707393,[3]=0.28516884639734547},wheel_radius=0.2630808,wheelbase=0.9315815372167271}
F.up={[1]=(-0),[2]=1.0,[3]=(-0)}
F.schema={body={angular_velocity=true,center_of_mass=true,linear_velocity=true,orientation=true},["body.angular_velocity"]={[1]=true,[2]=true,[3]=true},["body.center_of_mass"]={[1]=true,[2]=true,[3]=true},["body.linear_velocity"]={[1]=true,[2]=true,[3]=true},["body.orientation"]={[1]=true,[2]=true,[3]=true,[4]=true},centers={[1]=true,[2]=true},["centers.*"]={[1]=true,[2]=true,[3]=true},model={front_steer_angle=true,manual_active=true,manual_shift=true,nose_manual_active=true,pedaling=true},orientation={[1]=true,[2]=true,[3]=true,[4]=true},samples={[1]=true,[2]=true},["samples.*"]={contact=true,ray_point=true,ray_separation=true,separation=true,wheel_center=true},["samples.*.contact"]={normal=true,point=true,status=true},["samples.*.contact.normal"]={[1]=true,[2]=true,[3]=true},["samples.*.contact.point"]={[1]=true,[2]=true,[3]=true},["samples.*.ray_point"]={[1]=true,[2]=true,[3]=true},["samples.*.wheel_center"]={[1]=true,[2]=true,[3]=true},up={[1]=true,[2]=true,[3]=true},wheels={[1]=true,[2]=true},["wheels.*"]={angular_speed=true}}
F.states={[2246]="BwMABgZncm91bmQHAwAEAACAPwWT8RJzGA4dvwQAAABABR6fAOf//+8/BAAAQEAF1Hk7LB6iMj8GBm1vdGlvbgcCAAYGY3JhbmtzBwMABgVjb2FzdASIiAg9BgRyYXRlBAAAAAAGBXN0aWxsBAAAAAAGA2ZpdAcCAAQAAIA/BwUABgJhdAcDAAQAAIA/BRGdgFw3aYNABAAAAEAFYh+GXYTmaEAEAABAQAXahm1SLq+QQAYDZ2FwBQBAeucP62m/BgZub3JtYWwHAwAEAACAPwX0fmBcGA4tvwQAAABABaJ8Apz//+8/BAAAQEAF6S6tHR6iQj8GAm9uAwYFcG9pbnQHAwAEAACAPwS7SRtEBAAAAEAEmfFGQwQAAEBABHN5hUQEAAAAQAcFAAYCYXQHAwAEAACAPwUg9Td692uDQAQAAABABRg60gpk5mhABAAAQEAFmpy9u7erkEAGA2dhcAUAzD1mzY59vwYGbm9ybWFsBwMABAAAgD8EAAAAAAQAAABABAAAgD8EAABAQAQAAAAABgJvbgMGBXBvaW50BwMABAAAgD8EvF8bRAQAAABABKDxRkMEAABAQAS+XYVEBghwcmV2aW91cwcIAAYHYmFyc3BpbgQAAAAABgtjcmFua19waGFzZQWoIHFFrV3svwYRZnJvbnRfd2hlZWxfcGhhc2UF8/Zgwk3iCMAGE21vdmVtZW50X2Jpa2VfcGl0Y2gEAAAAAAYSbW92ZW1lbnRfYmlrZV9yb2xsBAAAAAAGEHJlYXJfd2hlZWxfcGhhc2UF8GGqglPiCMAGBXN0ZWVyBAAAAIAGCHRhaWx3aGlwBAAAAAA="}
F.blob="VEZYMWgAAQZzZXJpYWwAAQFoAAEMcGVnX3Jlc3BvbnNlAAEIcGVnX2Nhc3QAAQ1wZWdfY2FuZGlkYXRlAAENcGVnX3N1cHBvcnRlZAABBHBzcmMAAQRnc3JjAAEEbXNyYwABBW1vZGVsCgERZnJvbnRfc3RlZXJfYW5nbGUKAQhwZWRhbGluZwoBDW1hbnVhbF9hY3RpdmUKARJub3NlX21hbnVhbF9hY3RpdmUKAQxtYW51YWxfc2hpZnQAAQZ3aGVlbHMQAgIRAQ1hbmd1bGFyX3NwZWVkEAIEEwENYW5ndWxhcl9zcGVlZAABB3NhbXBsZXMVAgIWAQdjb250YWN0FwEGc3RhdHVzFwEGbm9ybWFsGQICGQIEGQIGFwEFcG9pbnQdAgIdAgQdAgYWAQpzZXBhcmF0aW9uFgEMd2hlZWxfY2VudGVyIgICIgIEIgIGFQIEJgEHY29udGFjdCcBBnN0YXR1cycBBm5vcm1hbCkCAikCBCkCBicBBXBvaW50LQICLQIELQIGJgEKc2VwYXJhdGlvbiYBDHdoZWVsX2NlbnRlcjICAjICBDICBgABC29yaWVudGF0aW9uNgICNgIENgIGNgIIAAEEYm9keTsBD2xpbmVhcl92ZWxvY2l0eTwCAjwCBDwCBjsBEGFuZ3VsYXJfdmVsb2NpdHlAAgJAAgRAAgY7AQ5jZW50ZXJfb2ZfbWFzc0QCAkQCBEQCBjsBC29yaWVudGF0aW9uAAEHY2VudGVyc0kCAkoCAkoCBEoCBkkCBE4CAk4CBE4CBgABAnVwUgICUgIEUgIGAAEEcHJldlYBBXBpdGNoAAEDb3V0WAEFcGl0Y2hYAQVkcG9zZVgBB2Rncm91bmRYAQdkbW90aW9uWAEGcmVzdWx0AAEFZHByZXZYAQVob2xkMRYBDnJheV9zZXBhcmF0aW9uFgEJcmF5X3BvaW50YQICYQIEYQIGWAEEbGlmdFgBBXNoaWZ0VgEEbGlmdFYBBXNoaWZ0d8YRXgEGBDIzMzABBIiIiDwBAQEBAQEBAQEGAVIBBgFSAQYBUgEHAQQAAACAAQEBAQEBAQMAAQcBBwEFmfrlpjmK5T8BBwEFyMHRSQSK5T8BBwEHAQcBBgNoaXQBBwEF9H5gXBgOLb8BBaJ8Apz//+8/AQXpLq0dHqJCPwEHAQSkSRtEAQSY8UZDAQSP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"
function F.replay(present,opts)
    opts=table.clone(opts or {})
    if not opts.recording then opts.seed_first=true end
    opts.collect=true
    return TFX.replay(F,present,opts)
end
function F.published() return TFX.published(F) end
return F
