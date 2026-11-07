-- Two observed peg contacts share one body solve. Friction changes normal
-- speed at an offset contact, so all six rows are solved together. These
-- are force requests only; the ride owner must avoid solving a contact twice.
local M=require("./force_math")
local Contact={fixed_step=1/60,force_limit=40000,torque_limit=4000}
local GRAVITY=table.freeze({0,-9.8,0})
local ITERATIONS=240
local SPEED_TOLERANCE=1e-7
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function array(v,n,bound)
    if not plain(v) or #v~=n then return false end
    local count=0
    for k,x in pairs(v) do
        count+=1
        if type(k)~="number" or k%1~=0 or k<1 or k>n or not M.finite(x) or math.abs(x)>bound then return false end
    end
    return count==n
end
local function zero(issue)
    return {valid=false,active=false,issue=issue,force={0,0,0},torque={0,0,0},
        linear_impulse={0,0,0},angular_impulse={0,0,0},normal_impulse={0,0},friction_impulse={0,0},lateral_impulse={0,0},speed=0}
end
local function body_copy(b)
    if not plain(b) or not array(b.orientation,4,1.001) or not array(b.center_of_mass,3,100000)
        or not array(b.linear_velocity,3,1e5) or not array(b.angular_velocity,3,1e5)
        or not array(b.inertia_body,3,1e9) or not M.valid_body(b) or b.inertia_orientation~=nil then return nil end
    return {mass=b.mass,inertia_body=M.copy(b.inertia_body),orientation=M.copy(b.orientation),
        center_of_mass=M.copy(b.center_of_mass),linear_velocity=M.copy(b.linear_velocity),angular_velocity=M.copy(b.angular_velocity)}
end
local function contact_copy(c,body)
    if not plain(c) or not array(c.point,3,100000) or not array(c.surface_velocity,3,50)
        or not array(c.normal,3,1.001) or not array(c.tangent,3,1.001)
        or not M.finite(c.separation) or math.abs(c.separation)>1000
        or not M.finite(c.friction) or c.friction<0 or c.friction>1 then return nil end
    local nn,tt=M.length(c.normal),M.length(c.tangent)
    if math.abs(nn-1)>.001 or math.abs(tt-1)>.001 then return nil end
    local n,t=M.mul(c.normal,1/nn),M.mul(c.tangent,1/tt)
    if math.abs(M.dot(n,t))>1e-6 then return nil end
    local arm=M.sub(c.point,body.center_of_mass)
    if not M.vec(arm,10) then return nil end
    local target=c.normal_target_speed
    if target~=nil and (not M.finite(target) or target< -10 or target>0
        or c.separation<=0 or c.separation>.15) then return nil end
    local touching=c.separation<=.005 and c.separation>=-.03
    return {point=M.copy(c.point),surface_velocity=M.copy(c.surface_velocity),normal=n,tangent=t,lateral=M.cross(n,t),arm=arm,
        touching=touching or target~=nil,normal_target_speed=target or 0,
        -- An approach cushions descent but has no rail under the peg to
        -- supply sliding friction until the measured contact window.
        friction=touching and c.friction or 0}
end
local function row(body,c,direction)
    local angular=M.cross(c.arm,direction)
    local relative=M.sub(M.point_velocity(body,c.point),c.surface_velocity)
    return {linear=direction,angular=angular,inverse_angular=M.tensor(body,angular,true),speed=M.dot(relative,direction)}
end
local function current_speed(index,rows,matrix,impulse)
    local v=rows[index].speed
    for j=1,6 do v+=matrix[index][j]*impulse[j] end
    return v
end
local function friction_disk(along,across,limit)
    local length=math.sqrt(along*along+across*across)
    if length>limit then local scale=limit/length return along*scale,across*scale end
    return along,across
end

-- Contacts are a dense pair, with measured position, normal, rail tangent,
-- surface velocity, separation and friction. A separated peg contributes
-- nothing unless a nearby positive gap has a normal_target_speed in [-10,0].
-- That approach only removes descent beyond the target; it never attracts a
-- peg or supplies friction before contact. The caller owns that prediction.
function Contact.solve(raw_body,raw_contacts,gravity,seconds)
    local h=seconds==nil and Contact.fixed_step or seconds
    if not M.finite(h) or math.abs(h-Contact.fixed_step)>1e-9 then return zero("unsupported_step") end
    gravity=gravity==nil and GRAVITY or gravity
    if not array(gravity,3,100) then return zero("invalid_gravity") end
    local body=body_copy(raw_body)
    if not body then return zero("invalid_body") end
    if not plain(raw_contacts) or #raw_contacts~=2 then return zero("invalid_contacts") end
    local count=0
    for k in pairs(raw_contacts) do count+=1 if k~=1 and k~=2 then return zero("invalid_contacts") end end
    if count~=2 then return zero("invalid_contacts") end
    local contacts={contact_copy(raw_contacts[1],body),contact_copy(raw_contacts[2],body)}
    if not contacts[1] or not contacts[2] then return zero("invalid_contact") end
    if M.dot(contacts[1].normal,contacts[2].normal)<=0
        or math.abs(M.dot(contacts[1].tangent,contacts[2].tangent))<.95 then return zero("incompatible_contacts") end
    -- Gravity belongs to the native body. Predict it once for support, then
    -- return only the impulses the pegs add to that prediction.
    body.linear_velocity=M.add(body.linear_velocity,M.mul(gravity,h))
    local rows={row(body,contacts[1],contacts[1].normal),row(body,contacts[1],contacts[1].tangent),row(body,contacts[1],contacts[1].lateral),
        row(body,contacts[2],contacts[2].normal),row(body,contacts[2],contacts[2].tangent),row(body,contacts[2],contacts[2].lateral)}
    local matrix={}
    local maximum_response=0
    for i=1,6 do
        matrix[i]={}
        local response=0
        for j=1,6 do
            local k=M.dot(rows[i].linear,rows[j].linear)/body.mass+M.dot(rows[i].angular,rows[j].inverse_angular)
            if not M.finite(k) then return zero("invalid_response") end
            matrix[i][j]=k
            response+=math.abs(k)
        end
        if matrix[i][i]<=1e-12 then return zero("invalid_response") end
        maximum_response=math.max(maximum_response,response)
    end
    local friction_mass={}
    for peg=1,2 do
        local t,l=peg*3-1,peg*3
        local a,b,c=matrix[t][t],matrix[t][l],matrix[l][l]
        friction_mass[peg]=.5*(a+c+math.sqrt((a-c)*(a-c)+4*b*b))
    end
    local impulse={0,0,0,0,0,0}
    -- Accumulated impulses are replaced, not added again each iteration.
    -- Revisiting normal rows removes the closing speed that friction or the
    -- other peg introduced. Alternating the order avoids favoring one peg.
    for iteration=1,ITERATIONS do
        local change,magnitude=0,1
        for order=0,1 do
            local peg=(iteration+order)%2+1
            local n,t,l=peg*3-2,peg*3-1,peg*3
            if contacts[peg].touching then
                local old_n,old_t,old_l=impulse[n],impulse[t],impulse[l]
                local closing=current_speed(n,rows,matrix,impulse)-contacts[peg].normal_target_speed
                impulse[n]=math.max(0,impulse[n]-closing/matrix[n][n])
                local limit=contacts[peg].friction*impulse[n]
                -- Both sliding directions share the same grip. Projecting
                -- them together keeps the friction opposite actual slip;
                -- no heading or position target steers the bike onto a rail.
                local mass=friction_mass[peg]
                impulse[t],impulse[l]=friction_disk(impulse[t]-current_speed(t,rows,matrix,impulse)/mass,
                    impulse[l]-current_speed(l,rows,matrix,impulse)/mass,limit)
                change=math.max(change,math.abs(impulse[n]-old_n),math.abs(impulse[t]-old_t),math.abs(impulse[l]-old_l))
                magnitude=math.max(magnitude,math.abs(impulse[n]),math.abs(impulse[t]),math.abs(impulse[l]))
            end
        end
        -- Tiny impulses can still change a light body quickly. Stop only
        -- when their largest possible velocity effect is tiny too; the
        -- complete contact and energy checks below still decide acceptance.
        if iteration>=8 and change<=1e-9*magnitude and change*maximum_response<=1e-9 then break end
    end
    local out=zero("none")
    local work,scale,speed,supported=0,0,0,0
    for i=1,6 do
        local v=current_speed(i,rows,matrix,impulse)
        if not M.finite(v) or not M.finite(impulse[i]) then return zero("invalid_solution") end
        work+=impulse[i]*(rows[i].speed+v)*.5
        scale+=math.abs(impulse[i]*rows[i].speed)
    end
    for peg=1,2 do
        local c=contacts[peg]
        local n,t,l=peg*3-2,peg*3-1,peg*3
        local vn,vt,vl=current_speed(n,rows,matrix,impulse),current_speed(t,rows,matrix,impulse),current_speed(l,rows,matrix,impulse)
        local limit=c.friction*impulse[n]
        if c.touching then
            local residual=vn-c.normal_target_speed
            local mass=friction_mass[peg]
            local projected_t,projected_l=friction_disk(impulse[t]-vt/mass,impulse[l]-vl/mass,limit)
            local friction_residual=math.sqrt((projected_t-impulse[t])^2+(projected_l-impulse[l])^2)*mass
            if residual< -SPEED_TOLERANCE or impulse[n]>1e-8 and math.abs(residual)>SPEED_TOLERANCE
                or math.sqrt(impulse[t]^2+impulse[l]^2)>limit+1e-8 or friction_residual>SPEED_TOLERANCE
                or impulse[t]*vt+impulse[l]*vl>SPEED_TOLERANCE then return zero("contact_not_converged") end
            speed+=vt*(M.dot(c.tangent,contacts[1].tangent)<0 and -1 or 1)
            supported+=1
        end
        out.normal_impulse[peg],out.friction_impulse[peg],out.lateral_impulse[peg]=impulse[n],impulse[t],impulse[l]
        local j=M.add(M.mul(c.normal,impulse[n]),M.add(M.mul(c.tangent,impulse[t]),M.mul(c.lateral,impulse[l])))
        out.linear_impulse=M.add(out.linear_impulse,j)
        out.angular_impulse=M.add(out.angular_impulse,M.cross(c.arm,j))
    end
    -- Surface work is subtracted by the relative row speeds. A moving rail
    -- may carry the bike, but the contact itself must not create energy.
    if work>1e-7*math.max(1,scale) then return zero("contact_energy_gain") end
    out.force=M.mul(out.linear_impulse,1/h)
    out.torque=M.mul(out.angular_impulse,1/h)
    if not M.vec(out.force,1e9) or not M.vec(out.torque,1e9) then return zero("invalid_solution") end
    if M.length(out.force)>Contact.force_limit then return zero("force_limit") end
    if M.length(out.torque)>Contact.torque_limit then return zero("torque_limit") end
    out.valid,out.active=true,impulse[1]>1e-8 or impulse[4]>1e-8
    out.speed=supported>0 and speed/supported or 0
    return out
end
return table.freeze(Contact)
