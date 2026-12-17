-- kerb_stall_t112_fixture: a TRIAL_FIT window for a test, cut by cut_fixture.py (trial tooling) from fit_1.lua, ticks 2246 to 2364.
-- Game trial t112 (2026-11-16, collect-155909), ride 1, f95c455c's traced runtime (TRIAL_FIT v1): the front stalled at a kerb's lip.
-- The fed-back state at n=2246 is f95c455c's replay of the ride up to n=2246 (SUMMARY build=f95c455c ride=fit_ride v1 strict recorded_by=f95c455c ticks=3792 seeded_left_out=0 differ=0 first_differ=nil digest_differ=0 dprev_differ=0 fit_over=0 peg_pose=0 skipped=0 restarts=0 seeded_raised=0 problems=0).
-- F.replay(present, opts) replays the window through a build's presentation() (tfx.lua's TFX.replay, strict: a
-- read of a key the recording does not hold raises, naming it); F.published() is what the game published.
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
