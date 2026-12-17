-- A single measured batch checks all four visible pegs. An edge needs top
-- support ahead and behind it and a drop beside it; a flat floor is no rail.
local M=require("./force_math")
local G=require("./bike_geometry")
local Pegs=require("./peg_geometry")
local Frame=require("./frame_identity")
local Contact=require("./contact_runtime")
local Probe={ray_count=20}
local plans=setmetatable({},{__mode="k"})
local facts=setmetatable({},{__mode="k"})
local UP={0,1,0}
local names=Pegs.names()
local source_keys={"generation","user","sequence","source_epoch","context_generation","observation_serial","observed_ms","packet"}
local function plain(x) return type(x)=="table" and getmetatable(x)==nil end
local function freeze(x)
    for _,v in pairs(x) do if type(v)=="table" and not table.isfrozen(v) then freeze(v) end end
    return table.isfrozen(x) and x or table.freeze(x)
end
local function same_frame(a,b)
    if not a or not b or a.serial~=b.serial or a.time~=b.time or a.seconds~=b.seconds
        or a.body_handle~=b.body_handle or a.physics_epoch~=b.physics_epoch
        or a.source.lease_handle~=b.source.lease_handle then return false end
    for _,key in ipairs(source_keys) do if a.source[key]~=b.source[key] then return false end end
    return true
end
function Probe.plan(raw,pose)
    local frame=Frame.copy(raw)
    if not frame or not frame.fresh or not frame.valid or not frame.gates.focused or frame.gates.menu_open
        or math.abs(frame.seconds-1/60)>1e-7 then return nil,"frame_unavailable" end
    -- A spinning front end or frame is not a stable peg contact.
    if not plain(pose) or not M.finite(pose.barspin) or not M.finite(pose.tailwhip)
        or math.abs(pose.barspin)>.001 or math.abs(pose.tailwhip)>.001 then return nil,"trick_active" end
    -- Nor is a bike drawn rolled over (the Invert's pose.trick_roll, part I of round 17): a peg candidate would cut
    -- the trick (Ride's invalidate_authored_tricks) and stand the drawing up in mid air, up to 1.36 m at a tyre.
    local roll=pose.trick_roll
    if roll~=nil and not (M.finite(roll) and math.abs(roll)<=.001) then return nil,"trick_active" end
    -- A flip draws the pegs away from their measured contact points too.
    local pitch=pose.trick_pitch
    if pitch~=nil and not (M.finite(pitch) and math.abs(pitch)<=.001) then return nil,"trick_active" end
    local pegs=Pegs.world(frame.body,pose)
    if not pegs then return nil,"peg_geometry_unavailable" end
    local rays,slots={},{}
    local speed=M.length(frame.body.linear_velocity)
    local reach=math.clamp(speed*(2*frame.seconds+.02)+.04,.06,.45)
    for _,name in ipairs(names) do
        local peg=pegs[name]
        local left=M.unit(M.sub(peg.axis,M.mul(UP,M.dot(peg.axis,UP))))
        if not left then return nil,"peg_axis_unavailable" end
        local forward=M.unit(M.cross(left,UP))
        if M.dot(forward,M.turn(frame.body.orientation,{0,0,1}))<0 then forward=M.mul(forward,-1) end
        local cross=(Pegs.outer-Pegs.inner)*.65
        local offsets={{0,0,0},M.mul(left,cross),M.mul(left,-cross),M.mul(forward,reach),M.mul(forward,-reach)}
        slots[name]={peg=peg,forward=forward,reach=reach,first=#rays+1}
        for _,offset in ipairs(offsets) do
            local point=M.add(peg.center,offset)
            local a=M.add(point,{0,peg.radius+.05,0})
            local b=M.sub(point,{0,peg.radius+.15,0})
            if not M.vec(a,99900) or not M.vec(b,99900) then return nil,"ray_outside_world" end
            rays[#rays+1]={from=vector.create(a[1],a[2],a[3]),to=vector.create(b[1],b[2],b[3])}
        end
    end
    local plan=freeze({rays=rays})
    plans[plan]={frame=frame,pose=M.copy(pose),slots=slots}
    return plan
end
local function site(slot,rays)
    local rows={}
    for i=0,4 do
        local row=rays[slot.first+i]
        if not plain(row) or row.status~="clear" and row.status~="hit" then return nil,"contact_unavailable" end
        if row.status=="hit" and (row.normal_available~=true or row.surface_velocity_available~=true
            or row.motion~="measured" or not M.vec(row.normal,1.01) or not M.vec(row.position,100000)
            or not M.vec(row.surface_velocity,50) or M.length(row.surface_velocity)>.01) then
            return nil,"stationary_surface_unavailable"
        end
        rows[i+1]=row
    end
    local c=rows[1]
    if c.status=="clear" then return {touching=false} end
    local n=M.unit(c.normal)
    if not n or M.dot(n,UP)<.7 or math.abs(M.dot(n,slot.peg.axis))>.35 then return {touching=false} end
    local function top(r)
        return r.status=="hit" and math.abs(M.dot(M.sub(r.position,c.position),n))<=.006
            and M.dot(r.normal,n)>=.98
    end
    local function away(r)
        return r.status=="clear" or M.dot(M.sub(r.position,c.position),n)<-.02
    end
    -- Both along samples must remain on the top. There is no extrapolation
    -- across an observed rail end to keep a grind alive.
    if not top(rows[4]) or not top(rows[5]) then return {touching=false} end
    local one,two=away(rows[2]),away(rows[3])
    if not (one and (two or top(rows[3])) or two and top(rows[2])) then return {touching=false} end
    local separation=M.dot(M.sub(slot.peg.center,c.position),n)-slot.peg.radius
    return {eligible=separation>=-.004 and separation<=.15,touching=separation>=-.004 and separation<=.005,
        separation=separation,point=M.copy(c.position),
        normal=n,surface_velocity=M.copy(c.surface_velocity),friction=.12,
        class=one and two and "narrow_rail" or "ledge",center=M.copy(slot.peg.center),reach=slot.reach}
end
local function capsule_clear(body,point,normal)
    -- These are the six capsules Visual.definition actually creates. A broad
    -- ledge close enough to touch the frame needs native contact handling.
    for i=3,#G.capsules do
        local c=G.capsules[i]
        for _,p in ipairs({c.a,c.b}) do
            local world=M.add(body.center_of_mass,M.turn(body.orientation,M.sub(p,G.com)))
            if M.dot(M.sub(world,point),normal)-c.radius<.003 then return false end
        end
    end
    return true
end
local function pair(private,rows,side)
    local a,b=rows["front_"..side],rows["rear_"..side]
    if not a.eligible or not b.eligible or a.class~=b.class or M.dot(a.normal,b.normal)<.985 then return nil end
    local other=side=="left" and "right" or "left"
    if rows["front_"..other].touching or rows["rear_"..other].touching then return nil end
    local tangent=M.unit(M.sub(a.point,b.point))
    local normal=M.unit(M.add(a.normal,b.normal))
    if not tangent or not normal or math.abs(M.dot(tangent,a.normal))>.04 or math.abs(M.dot(tangent,b.normal))>.04 then return nil end
    tangent=M.unit(M.sub(tangent,M.mul(normal,M.dot(tangent,normal))))
    if not tangent or not capsule_clear(private.frame.body,a.point,normal) then return nil end
    local contacts={}
    for i,row in ipairs({a,b}) do
        contacts[i]={point=M.copy(row.point),normal=M.copy(normal),tangent=M.copy(tangent),
            separation=row.separation,surface_velocity=M.copy(row.surface_velocity),friction=row.friction,
            center=M.copy(row.center),reach=row.reach}
    end
    -- This axis joins the two actual peg contacts. It is the authored sliding
    -- direction, not an observed ledge heading and never a yaw alignment target.
    return {side=side,contacts=contacts,normal=normal,tangent=tangent,class=a.class,touching=a.touching and b.touching,
        sliding_axis_provenance="paired_peg_contacts",rail_heading_known=false}
end
function Probe.decode(plan,decoded)
    local private=plans[plan]
    local out={available=false,supported=false,reason="query_unavailable",native_grind=false}
    if not private then return freeze(out) end
    local f,b,q=private.frame,plain(decoded) and decoded.binding,plain(decoded) and decoded.query
    local d=plain(decoded) and decoded.frame
    if not plain(b) or not plain(q) or not plain(d) or not plain(d.source) or decoded.valid~=true
        or decoded.status~="available" or q.epoch_matches~=true or q.measurements_complete~=true
        or q.owned_bodies_excluded~=true or q.budget_exhausted~=false or not Contact.actor_lane_qualified(q)
        or b.body_handle~=f.body_handle or b.physics_epoch~=f.physics_epoch or b.lease_handle~=f.source.lease_handle
        or d.serial~=f.serial or d.time~=f.time or d.seconds~=f.seconds or not plain(decoded.rays)
        or #decoded.rays~=20 then return freeze(out) end
    for _,key in ipairs(source_keys) do if d.source[key]~=f.source[key] then return freeze(out) end end
    local rows={}
    for _,name in ipairs(names) do
        local row,why=site(private.slots[name],decoded.rays)
        if not row then out.reason=why;return freeze(out) end
        rows[name]=row
    end
    out.available=true;out.reason="no_double_peg_support"
    out.pair=pair(private,rows,"left") or pair(private,rows,"right")
    out.supported=out.pair~=nil and out.pair.touching==true
    out.approaching=out.pair~=nil and not out.supported
    if out.supported then out.reason="measured_double_peg_support" end
    facts[out]=private
    return freeze(out)
end
function Probe.supported(value,raw)
    local private=facts[value]
    return private~=nil and value.available==true and value.supported==true
        and same_frame(private.frame,Frame.copy(raw))
end
function Probe.project(value,raw,body)
    local private=facts[value]
    if not private or not value.available or not value.pair or not same_frame(private.frame,Frame.copy(raw))
        or not M.valid_body(body) then return nil end
    local pegs=Pegs.world(body,private.pose)
    if not pegs then return nil end
    local out=M.copy(value.pair)
    for i,axle in ipairs({"front","rear"}) do
        local row=out.contacts[i]
        local peg=pegs[axle.."_"..out.side]
        local advance=M.dot(M.sub(peg.center,row.center),row.tangent)
        -- The preview may move through pending forces, but not beyond the
        -- top that this same batch measured in front of and behind the peg.
        if math.abs(advance)>row.reach-.01 then return nil end
        local point=M.add(row.point,M.mul(row.tangent,advance))
        local relative=M.sub(point,peg.inner)
        local axial=M.dot(relative,peg.axis)
        if axial<-.003 or axial>Pegs.outer-Pegs.inner+.003 then return nil end
        row.point=point;row.separation=M.dot(M.sub(peg.center,point),row.normal)-Pegs.radius
        if row.separation<-.004 or row.separation>.15 then return nil end
        if row.separation>.005 then
            -- Start slowing a fast descent within the observed approach band,
            -- rather than wait for one 60 Hz step to cross a five-millimetre gap.
            row.normal_target_speed=-math.min(9,row.separation/raw.seconds,math.sqrt(50*row.separation))
        end
    end
    if not capsule_clear(body,out.contacts[1].point,out.normal) then return nil end
    return out
end
return table.freeze(Probe)
