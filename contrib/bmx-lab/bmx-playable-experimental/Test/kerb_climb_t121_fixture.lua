-- kerb_climb_t121_fixture: a TRIAL_FIT window for a test, cut by cut_fixture.py (trial tooling) from fit_1.lua, ticks 650 to 699.
-- Game trial t121 (2026-11-16, collect-164249), ride 1, f95c455c's traced runtime (TRIAL_FIT v1): the front climbing a kerb.
-- The fed-back state at n=650 is f95c455c's replay of the ride up to n=650 (SUMMARY build=f95c455c ride=fit_ride v1 strict recorded_by=f95c455c ticks=1198 seeded_left_out=0 differ=0 first_differ=nil digest_differ=0 dprev_differ=0 fit_over=0 peg_pose=0 skipped=0 restarts=0 seeded_raised=0 problems=0).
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
F.meta={first=1,header=true,last=1198,load="6afb325f126c",problems={},ride=1,source="ReSkate.log",ticks=1198,version=1,windows={{first=1,last=1198}}}
F.window={first=650,last=699}
F.geometry={blueprints={[1]="reskate/bmx/frame",[2]="reskate/bmx/fork",[3]="reskate/bmx/rear_wheel",[4]="reskate/bmx/front_wheel",[5]="reskate/bmx/cranks",[6]="reskate/bmx/handlebars",[7]="reskate/bmx/left_pedal",[8]="reskate/bmx/right_pedal"},bottom_bracket={[1]=0.0,[2]=0.3102172305018515,[3]=-0.10582857717896653},capsules={[1]={a={[1]=0.0,[2]=0.258027644883869,[3]=0.46579076860836216},b={[1]=0.0,[2]=0.268027644883869,[3]=0.46579076860836216},radius=0.2280808},[2]={a={[1]=0.0,[2]=0.25802757455140674,[3]=-0.46579076860836216},b={[1]=0.0,[2]=0.26802757455140674,[3]=-0.46579076860836216},radius=0.2280808},[3]={a={[1]=0.0,[2]=0.34819517647058823,[3]=-0.2321301176470588},b={[1]=0.0,[2]=0.4642602352941176,[3]=0.1547534117647059},radius=0.09285204705882352},[4]={a={[1]=-0.2588831460027135,[2]=0.9532408156838063,[3]=0.26356361597477723},b={[1]=0.258883148809726,[2]=0.9532408264903995,[3]=0.26356358836188204},radius=0.04255718823529411},[5]={a={[1]=0.0,[2]=0.5648499529411765,[3]=-0.2398677882352941},b={[1]=0.0,[2]=0.5648499529411765,[3]=-0.06963903529411763},radius=0.07737670588235294},[6]={a={[1]=-0.12,[2]=0.89,[3]=-0.305},b={[1]=0.12,[2]=0.89,[3]=-0.305},radius=0.16},[7]={a={[1]=0.0,[2]=0.97,[3]=-0.3},b={[1]=0.0,[2]=1.2,[3]=-0.15},radius=0.18},[8]={a={[1]=0.0,[2]=1.3,[3]=0.135},b={[1]=0.0,[2]=1.5,[3]=0.135},radius=0.16}},com={[1]=0.0,[2]=0.9,[3]=-0.05},front_axle={[1]=0.0,[2]=0.263027644883869,[3]=0.46579076860836216},inertia={[1]=26.0,[2]=32.0,[3]=10.0},left_grip={[1]=0.258883148809726,[2]=0.9532408264903995,[3]=0.26356358836188204},mass=106.0,part_origins={[3]={[1]=0.0,[2]=0.26302757455140674,[3]=-0.46579076860836216},[4]={[1]=0.0,[2]=0.263027644883869,[3]=0.46579076860836216},[5]={[1]=0.0,[2]=0.3102172305018515,[3]=-0.10582857717896653}},pedals={[1]={[1]=0.0657552860314673,[2]=0.16348544408706986,[3]=0.008702436444229673},[2]={[1]=-0.0657552860314673,[2]=0.45694915925294394,[3]=-0.22035943300741442}},rear_axle={[1]=0.0,[2]=0.26302757455140674,[3]=-0.46579076860836216},right_grip={[1]=-0.2588831460027135,[2]=0.9532408156838063,[3]=0.26356361597477723},scale=0.7737670588235294,steering_axis={[1]=0.0,[2]=0.9601195908265842,[3]=-0.279589648075517},steering_pivot={[1]=0.0,[2]=0.7430127591707393,[3]=0.28516884639734547},wheel_radius=0.2630808,wheelbase=0.9315815372167271}
F.up={[1]=(-0),[2]=1.0,[3]=(-0)}
F.schema={body={angular_velocity=true,center_of_mass=true,linear_velocity=true,orientation=true},["body.angular_velocity"]={[1]=true,[2]=true,[3]=true},["body.center_of_mass"]={[1]=true,[2]=true,[3]=true},["body.linear_velocity"]={[1]=true,[2]=true,[3]=true},["body.orientation"]={[1]=true,[2]=true,[3]=true,[4]=true},centers={[1]=true,[2]=true},["centers.*"]={[1]=true,[2]=true,[3]=true},model={front_steer_angle=true,manual_active=true,manual_shift=true,nose_manual_active=true,pedaling=true},orientation={[1]=true,[2]=true,[3]=true,[4]=true},samples={[1]=true,[2]=true},["samples.*"]={contact=true,ray_point=true,ray_separation=true,separation=true,wheel_center=true},["samples.*.contact"]={normal=true,point=true,status=true},["samples.*.contact.normal"]={[1]=true,[2]=true,[3]=true},["samples.*.contact.point"]={[1]=true,[2]=true,[3]=true},["samples.*.ray_point"]={[1]=true,[2]=true,[3]=true},["samples.*.wheel_center"]={[1]=true,[2]=true,[3]=true},up={[1]=true,[2]=true,[3]=true},wheels={[1]=true,[2]=true},["wheels.*"]={angular_speed=true}}
F.states={[650]="BwMABgZncm91bmQHAwAEAACAPwQAAAAABAAAAEAEAACAPwQAAEBABAAAAAAGBm1vdGlvbgcCAAYGY3JhbmtzBwQABgVjb2FzdAWamZkJIiL6PwYEcmF0ZQQAAAAABgVzdGlsbAQAAAAABgZ0YXJnZXQFBchI/FXeAUAGA2ZpdAcCAAQAAIA/BwIABgJhdAcDAAQAAIA/BSJnthswJoNABAAAAEAFeWqk4fbcaEAEAABAQAWrYqTxpsGQQAYCb24CBAAAAEAHBQAGAmF0BwMABAAAgD8F530EF5ktg0AEAAAAQAVYxz5zD+BoQAQAAEBABSnzcwaYwZBABgNnYXAFAMydH5cqdL8GBm5vcm1hbAcDAAQAAIA/BAAAAAAEAAAAQAQAAIA/BAAAQEAEAAAAAAYCb24DBgVwb2ludAcDAAQAAIA/BMlsGUQEAAAAQARlvkZDBAAAQEAEwAyGRAYIcHJldmlvdXMHCAAGB2JhcnNwaW4EAAAAAAYLY3JhbmtfcGhhc2UFBchI/FXeAUAGEWZyb250X3doZWVsX3BoYXNlBRr55ib63gRABhNtb3ZlbWVudF9iaWtlX3BpdGNoBAAAAAAGEm1vdmVtZW50X2Jpa2Vfcm9sbAQAAAAABhByZWFyX3doZWVsX3BoYXNlBaClQkQzsv2/BgVzdGVlcgUvZN0Vppy4vwYIdGFpbHdoaXAEAAAAAA=="}
F.blob="VEZYMWcAAQZzZXJpYWwAAQFoAAEMcGVnX3Jlc3BvbnNlAAEIcGVnX2Nhc3QAAQ1wZWdfY2FuZGlkYXRlAAENcGVnX3N1cHBvcnRlZAABBHBzcmMAAQRnc3JjAAEEbXNyYwABBW1vZGVsCgERZnJvbnRfc3RlZXJfYW5nbGUKAQhwZWRhbGluZwoBDW1hbnVhbF9hY3RpdmUKARJub3NlX21hbnVhbF9hY3RpdmUKAQxtYW51YWxfc2hpZnQAAQZ3aGVlbHMQAgIRAQ1hbmd1bGFyX3NwZWVkEAIEEwENYW5ndWxhcl9zcGVlZAABB3NhbXBsZXMVAgIWAQdjb250YWN0FwEGc3RhdHVzFwEGbm9ybWFsGQICGQIEGQIGFwEFcG9pbnQdAgIdAgQdAgYWAQpzZXBhcmF0aW9uFgEMd2hlZWxfY2VudGVyIgICIgIEIgIGFQIEJgEHY29udGFjdCcBBnN0YXR1cycBBm5vcm1hbCkCAikCBCkCBicBBXBvaW50LQICLQIELQIGJgEKc2VwYXJhdGlvbiYBDHdoZWVsX2NlbnRlcjICAjICBDICBgABC29yaWVudGF0aW9uNgICNgIENgIGNgIIAAEEYm9keTsBD2xpbmVhcl92ZWxvY2l0eTwCAjwCBDwCBjsBEGFuZ3VsYXJfdmVsb2NpdHlAAgJAAgRAAgY7AQ5jZW50ZXJfb2ZfbWFzc0QCAkQCBEQCBjsBC29yaWVudGF0aW9uAAEHY2VudGVyc0kCAkoCAkoCBEoCBkkCBE4CAk4CBE4CBgABAnVwUgICUgIEUgIGAAEEcHJldlYBBXBpdGNoAAEDb3V0WAEFcGl0Y2hYAQVkcG9zZVgBB2Rncm91bmRYAQdkbW90aW9uWAEGcmVzdWx0AAEFZHByZXYWAQ5yYXlfc2VwYXJhdGlvbhYBCXJheV9wb2ludGACAmACBGACBlgBBGxpZnRYAQVzaGlmdFYBBGxpZnRWAQVzaGlmdDKKBVEBBgM3MzUBBIiIiDwBAQEBAQEBAQEGAVIBBgFSAQYBUgEHAQWVuIJLQH64vwEBAQEBAQEDAAEHAQcBBSWv94KRvihAAQcBBZLmvj5XYixAAQcBBwEHAQYFY2xlYXIOBwEHAQYDaGl0AQcBAwABAwIBAwABBwEEBmkZRAEEZb5GQwEE0gyGRAEFAExztAPYdb8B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"
function F.replay(present,opts)
    opts=table.clone(opts or {})
    if not opts.recording then opts.seed_first=true end
    opts.collect=true
    return TFX.replay(F,present,opts)
end
function F.published() return TFX.published(F) end
return F
