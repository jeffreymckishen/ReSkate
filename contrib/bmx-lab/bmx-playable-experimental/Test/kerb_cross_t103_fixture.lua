-- kerb_cross_t103_fixture: a TRIAL_FIT window for a test, cut by cut_fixture.py (trial tooling) from fit_1.lua, ticks 2122 to 2170.
-- Game trial t103 (2026-11-16, collect-150815), ride 1, f95c455c's traced runtime (TRIAL_FIT v1): the front rolling off a kerb.
-- The fed-back state at n=2122 is f95c455c's replay of the ride up to n=2122 (SUMMARY build=f95c455c ride=fit_ride v1 strict recorded_by=f95c455c ticks=3433 seeded_left_out=0 differ=0 first_differ=nil digest_differ=0 dprev_differ=0 fit_over=0 peg_pose=0 skipped=0 restarts=0 seeded_raised=0 problems=0).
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
F.meta={first=1,header=true,last=3433,load="6afb1c23534b",problems={},ride=1,source="ReSkate.log",ticks=3433,version=1,windows={{first=1,last=3433}}}
F.window={first=2122,last=2170}
F.geometry={blueprints={[1]="reskate/bmx/frame",[2]="reskate/bmx/fork",[3]="reskate/bmx/rear_wheel",[4]="reskate/bmx/front_wheel",[5]="reskate/bmx/cranks",[6]="reskate/bmx/handlebars",[7]="reskate/bmx/left_pedal",[8]="reskate/bmx/right_pedal"},bottom_bracket={[1]=0.0,[2]=0.3102172305018515,[3]=-0.10582857717896653},capsules={[1]={a={[1]=0.0,[2]=0.258027644883869,[3]=0.46579076860836216},b={[1]=0.0,[2]=0.268027644883869,[3]=0.46579076860836216},radius=0.2280808},[2]={a={[1]=0.0,[2]=0.25802757455140674,[3]=-0.46579076860836216},b={[1]=0.0,[2]=0.26802757455140674,[3]=-0.46579076860836216},radius=0.2280808},[3]={a={[1]=0.0,[2]=0.34819517647058823,[3]=-0.2321301176470588},b={[1]=0.0,[2]=0.4642602352941176,[3]=0.1547534117647059},radius=0.09285204705882352},[4]={a={[1]=-0.2588831460027135,[2]=0.9532408156838063,[3]=0.26356361597477723},b={[1]=0.258883148809726,[2]=0.9532408264903995,[3]=0.26356358836188204},radius=0.04255718823529411},[5]={a={[1]=0.0,[2]=0.5648499529411765,[3]=-0.2398677882352941},b={[1]=0.0,[2]=0.5648499529411765,[3]=-0.06963903529411763},radius=0.07737670588235294},[6]={a={[1]=-0.12,[2]=0.89,[3]=-0.305},b={[1]=0.12,[2]=0.89,[3]=-0.305},radius=0.16},[7]={a={[1]=0.0,[2]=0.97,[3]=-0.3},b={[1]=0.0,[2]=1.2,[3]=-0.15},radius=0.18},[8]={a={[1]=0.0,[2]=1.3,[3]=0.135},b={[1]=0.0,[2]=1.5,[3]=0.135},radius=0.16}},com={[1]=0.0,[2]=0.9,[3]=-0.05},front_axle={[1]=0.0,[2]=0.263027644883869,[3]=0.46579076860836216},inertia={[1]=26.0,[2]=32.0,[3]=10.0},left_grip={[1]=0.258883148809726,[2]=0.9532408264903995,[3]=0.26356358836188204},mass=106.0,part_origins={[3]={[1]=0.0,[2]=0.26302757455140674,[3]=-0.46579076860836216},[4]={[1]=0.0,[2]=0.263027644883869,[3]=0.46579076860836216},[5]={[1]=0.0,[2]=0.3102172305018515,[3]=-0.10582857717896653}},pedals={[1]={[1]=0.0657552860314673,[2]=0.16348544408706986,[3]=0.008702436444229673},[2]={[1]=-0.0657552860314673,[2]=0.45694915925294394,[3]=-0.22035943300741442}},rear_axle={[1]=0.0,[2]=0.26302757455140674,[3]=-0.46579076860836216},right_grip={[1]=-0.2588831460027135,[2]=0.9532408156838063,[3]=0.26356361597477723},scale=0.7737670588235294,steering_axis={[1]=0.0,[2]=0.9601195908265842,[3]=-0.279589648075517},steering_pivot={[1]=0.0,[2]=0.7430127591707393,[3]=0.28516884639734547},wheel_radius=0.2630808,wheelbase=0.9315815372167271}
F.up={[1]=(-0),[2]=1.0,[3]=(-0)}
F.schema={body={angular_velocity=true,center_of_mass=true,linear_velocity=true,orientation=true},["body.angular_velocity"]={[1]=true,[2]=true,[3]=true},["body.center_of_mass"]={[1]=true,[2]=true,[3]=true},["body.linear_velocity"]={[1]=true,[2]=true,[3]=true},["body.orientation"]={[1]=true,[2]=true,[3]=true,[4]=true},centers={[1]=true,[2]=true},["centers.*"]={[1]=true,[2]=true,[3]=true},model={front_steer_angle=true,manual_active=true,manual_shift=true,nose_manual_active=true,pedaling=true},orientation={[1]=true,[2]=true,[3]=true,[4]=true},samples={[1]=true,[2]=true},["samples.*"]={contact=true,ray_point=true,ray_separation=true,separation=true,wheel_center=true},["samples.*.contact"]={normal=true,point=true,status=true},["samples.*.contact.normal"]={[1]=true,[2]=true,[3]=true},["samples.*.contact.point"]={[1]=true,[2]=true,[3]=true},["samples.*.ray_point"]={[1]=true,[2]=true,[3]=true},["samples.*.wheel_center"]={[1]=true,[2]=true,[3]=true},up={[1]=true,[2]=true,[3]=true},wheels={[1]=true,[2]=true},["wheels.*"]={angular_speed=true}}
F.states={[2122]="BwMABgZncm91bmQHAwAEAACAPwWT8RJzGA4dvwQAAABABR6fAOf//+8/BAAAQEAF1Hk7LB6iMj8GBm1vdGlvbgcCAAYGY3JhbmtzBwEABgZzdHJva2UFNR0LL9cBCUAGA2ZpdAcCAAQAAIA/BwUABgJhdAcDAAQAAIA/Ba1lOL44aYNABAAAAEAF5f93h3/maEAEAABAQAXmU77GLK+QQAYDZ2FwBYCO77IGwW6/BgZub3JtYWwHAwAEAACAPwX0fmBcGA4tvwQAAABABaJ8Apz//+8/BAAAQEAF6S6tHR6iQj8GAm9uAwYFcG9pbnQHAwAEAACAPwTGSRtEBAAAAEAEmfFGQwQAAEBABGZ5hUQEAAAAQAcFAAYCYXQHAwAEAACAPwWdy9rc+GuDQAQAAABABUTfQkBp5mhABAAAQEAFhW4AL7arkEAGA2dhcAUAzKcTFfR6vwYGbm9ybWFsBwMABAAAgD8EAAAAAAQAAABABAAAgD8EAABAQAQAAAAABgJvbgMGBXBvaW50BwMABAAAgD8Ex18bRAQAAABABKDxRkMEAABAQASxXYVEBghwcmV2aW91cwcIAAYHYmFyc3BpbgQAAAAABgtjcmFua19waGFzZQW4VAnLBI7svwYRZnJvbnRfd2hlZWxfcGhhc2UF0smnKw7vCMAGE21vdmVtZW50X2Jpa2VfcGl0Y2gEAAAAAAYSbW92ZW1lbnRfYmlrZV9yb2xsBAAAAAAGEHJlYXJfd2hlZWxfcGhhc2UFpDIKYhPvCMAGBXN0ZWVyBAAAAIAGCHRhaWx3aGlwBAAAAAA="}
F.blob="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"
function F.replay(present,opts)
    opts=table.clone(opts or {})
    if not opts.recording then opts.seed_first=true end
    opts.collect=true
    return TFX.replay(F,present,opts)
end
function F.published() return TFX.published(F) end
return F
