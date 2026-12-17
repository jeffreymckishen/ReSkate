-- Actual bike part transforms in Lua. Visual placement follows measured body
-- pose; it does not drive that body or attach the rider.
local M = require("./force_math")
local G = require("./bike_geometry")
local V = {}
local function rotation(q)
    if type(q)~="table" then return nil end
    local n=0
    for i=1,4 do if not M.finite(q[i]) then return nil end n+=q[i]^2 end
    if math.abs(n-1)>.0001 then return nil end
    return M.normalized(q)
end
-- A part is posed in scalars. Each operation, and its order, is that of the
-- table forms these replaced (rotate's M.sub, turn and M.add about a pivot;
-- steering's M.around about the unit steering axis; M.turn by q), and each
-- angle's sine and cosine is taken once a sample where they took it again for
-- every point, so every matrix is the same numbers, made without the 25 or so
-- tables a posed point took, 32 points a sample. A ride passes its pose on
-- every sample: posed by tables, that cost 80 us a sample in the runner,
-- against 15 for the neutral pose, which cached its posed points; in scalars
-- either costs 16.
local turn3=M.turn3
-- The unit steering axis, as steering computed it on every call.
local AXIS=M.unit(G.steering_axis)
-- rotate(p,1,angle,c): about +X through c, y and z turned; co and si are the
-- angle's cosine and sine.
local function about_x(x,y,z,co,si,c)
    local v1,v2,v3=x-c[1],y-c[2],z-c[3]
    v2,v3=v2*co-v3*si,v2*si+v3*co
    return v1+c[1],v2+c[2],v3+c[3]
end
-- rotate(p,3,angle,c): about +Z through c, x and y turned.
local function about_z(x,y,z,co,si,c)
    local v1,v2,v3=x-c[1],y-c[2],z-c[3]
    v1,v2=v1*co-v2*si,v1*si+v2*co
    return v1+c[1],v2+c[2],v3+c[3]
end
-- steering(p,angle): M.around about the steering axis through its pivot.
local function steered(x,y,z,co,si)
    local c0=G.steering_pivot
    local v1,v2,v3=x-c0[1],y-c0[2],z-c0[3]
    local k1,k2,k3=AXIS[1],AXIS[2],AXIS[3]
    local e=(k1*v1+k2*v2+k3*v3)*(1-co)
    return v1*co+(k2*v3-k3*v2)*si+k1*e+c0[1],v2*co+(k3*v1-k1*v3)*si+k2*e+c0[2],
        v3*co+(k1*v2-k2*v1)*si+k3*e+c0[3]
end
-- One pose's cosines and sines, its lift and shift, and each pedal's offset as its
-- spindle turns with the cranks, set by set_pose before any point of that pose is posed.
local rear_c,rear_s,front_c,front_s,crank_c,crank_s,bars_c,bars_s,whip_c,whip_s,pitch_c,pitch_s,roll_c,roll_s,lift,shift
local pedal_offsets={{0,0,0},{0,0,0}}
local function set_pose(pose)
    lift,shift=pose.movement_bike_lift or 0,pose.movement_bike_shift or 0
    rear_c,rear_s=math.cos(pose.rear_wheel_phase),math.sin(pose.rear_wheel_phase)
    front_c,front_s=math.cos(pose.front_wheel_phase),math.sin(pose.front_wheel_phase)
    -- A Crankflip turns the drawn cranks and pedals on from crank_phase, in whole turns from 0 as
    -- mounted_pose.lua turns its pedal spindles, so a whole turn draws exactly as none.
    local crank,flip=pose.crank_phase,pose.crankflip
    if flip~=nil and flip~=0 then crank+=flip%(2*math.pi) end
    crank_c,crank_s=math.cos(crank),math.sin(crank)
    local bars=pose.steer+pose.barspin
    bars_c,bars_s=math.cos(bars),math.sin(bars)
    whip_c,whip_s=math.cos(pose.tailwhip),math.sin(pose.tailwhip)
    pitch_c,pitch_s=math.cos(pose.movement_bike_pitch),math.sin(pose.movement_bike_pitch)
    roll_c,roll_s=math.cos(pose.movement_bike_roll),math.sin(pose.movement_bike_roll)
    for i=1,2 do
        local spindle,offset=G.pedals[i],pedal_offsets[i]
        local s1,s2,s3=about_x(spindle[1],spindle[2],spindle[3],crank_c,crank_s,G.bottom_bracket)
        offset[1],offset[2],offset[3]=s1-spindle[1],s2-spindle[2],s3-spindle[3]
    end
end
-- A part-local point after the pose set_pose was given, before the body rotation q.
local function posed_point(part,x,y,z)
    if part==3 then x,y,z=about_x(x,y,z,rear_c,rear_s,G.rear_axle) end
    if part==4 then x,y,z=about_x(x,y,z,front_c,front_s,G.front_axle) end
    if part==5 then x,y,z=about_x(x,y,z,crank_c,crank_s,G.bottom_bracket) end
    if part==7 or part==8 then
        local offset=pedal_offsets[part-6]
        x,y,z=x+offset[1],y+offset[2],z+offset[3]
    end
    -- A barspin turns the whole front end (fork, front wheel and bars) about the head tube, as
    -- steering does; turning the bars alone would spin them off the fork.
    if part==2 or part==4 or part==6 then x,y,z=steered(x,y,z,bars_c,bars_s)
    else x,y,z=steered(x,y,z,whip_c,whip_s) end
    x,y,z=about_x(x,y,z,pitch_c,pitch_s,G.steering_pivot)
    x,y,z=about_z(x,y,z,roll_c,roll_s,G.steering_pivot)
    -- The lift raises the whole bike along its own up and the shift moves it along its own forward, after the
    -- pitch, so G.hub_rise says where each hub goes up, along the ground's normal Ride gives it, and G.pitch_lift's
    -- lift and shift keep the lower one where the body has it across that normal.
    return x,y+lift,z+shift
end
local POSE_KEYS={"steer","front_wheel_phase","rear_wheel_phase","crank_phase",
    "barspin","tailwhip","movement_bike_pitch","movement_bike_roll"}
-- The lift and shift are in metres, and a pose may leave either out: Ride sends them only while it draws a wheel
-- up out of the ground its ray measured. It lifts the bike at most about 23 cm. The shift undoes what the pitch
-- moved the lower wheel along the bike, up to 15 cm, and carries the forward part of a lift along the ground's
-- normal: on one wheel in a manual that normal stands up to 45 degrees off the bike's up (ride_runtime LIFT_TILT),
-- so the shift reaches about 16 cm with no pitch at all. Ride clamps it to SHIFT_LIMIT, and these bounds refuse
-- anything else.
local LIFT_LIMIT,SHIFT_LIMIT=.5,.25
function V.neutral()
    return {steer=0,front_wheel_phase=0,rear_wheel_phase=0,crank_phase=0,
        barspin=0,tailwhip=0,movement_bike_pitch=0,movement_bike_roll=0,movement_bike_lift=0,movement_bike_shift=0}
end
local NEUTRAL=table.freeze(V.neutral())
-- A trick's roll, pose.trick_roll in radians (nil or 0 when none): the Invert draws the whole bike and the rider
-- laid over together, rigidly, while the physics body stays upright, which the user allowed in the air only ("Yes,
-- in the air"; Ride clears the field on every grounded step). It is a turn of the drawn frame about the bike's own
-- forward (+Z) through TRICK_ROLL_PIVOT, made on the measured centre of mass and rotation before anything is posed,
-- so every part and every bone turn about the one world line. It is not an articulation: matrices and posed_point
-- never read it, so the pegs (peg_geometry.lua) and the parked bike's rest frames stay on the physics body, and
-- mounted_pose.lua, given the turned frame, maps its memo as for any other frame. A positive roll turns the bike's
-- +Y toward its -X, the rider's right, for the stick pushed right. The Invert reaches pi/2; pi lays the bike upside
-- down, and anything past it is a smaller roll the other way round.
local ROLL_LIMIT,PITCH_LIMIT=math.pi,2*math.pi
-- The hips of the neutral pose as mounted_pose composes them, in the bike's frame: (0, .9579, -.2878), measured by
-- the Invert study's rigid designer. Turning about them leaves the hips where the physics has them, so they do not
-- move at all through the roll, the best case if the game's camera follows a bone. 304 of 304 runs of the study's
-- skeptic (invert_r_tests.lua) kept every joint's place 0.00 mm out and back about this point.
V.TRICK_ROLL_PIVOT=table.freeze({0,.958,-.288})
-- The pivot from the centre of mass, in the bike's frame: the arm the turn swings the centre of mass round.
local ARM1,ARM2,ARM3=V.TRICK_ROLL_PIVOT[1]-G.com[1],V.TRICK_ROLL_PIVOT[2]-G.com[2],V.TRICK_ROLL_PIVOT[3]-G.com[3]
-- The flip turns the whole drawing about the measured bike and rider centre of mass, on its local +X axis.
-- Positive pitch brings the nose down. The Invert's hip pivot travels with that frame, so even in combination
-- the rider and every part of the bike have the same rigid transform. At rest or after a full flip return
-- the original numbers exactly.
function V.trick_frame(com,q,pose)
    if type(pose)~="table" then return com,q end
    local roll,pitch=pose.trick_roll,pose.trick_pitch
    if (roll==nil or roll==0) and (pitch==nil or pitch==0) then return com,q end
    if roll~=nil and (not M.finite(roll) or math.abs(roll)>ROLL_LIMIT) then return nil end
    if pitch~=nil and (not M.finite(pitch) or math.abs(pitch)>PITCH_LIMIT) then return nil end
    if not M.vec(com) or type(q)~="table" then return nil end
    local x,y,z,w=q[1],q[2],q[3],q[4]
    if not (M.finite(x) and M.finite(y) and M.finite(z) and M.finite(w)) then return nil end
    if pitch~=nil and pitch~=0 and math.abs(pitch)~=PITCH_LIMIT then
        local s,c=math.sin(pitch*.5),math.cos(pitch*.5)
        x,y,z,w=x*c+w*s,y*c+z*s,z*c-y*s,w*c-x*s
        if roll==nil or roll==0 then return com,{x,y,z,w} end
    elseif roll==nil or roll==0 then return com,q end
    local s,c=math.sin(roll*.5),math.cos(roll*.5)
    -- Turn about the bike's own +Z inside the flip. Wheel lift and shift stay local to the bike.
    local t1,t2,t3,t4=x*c+y*s,y*c-x*s,z*c+w*s,w*c-z*s
    -- The pivot stays where it is in the world: com' = com + q (P - C) - q' (P - C).
    local a1,a2,a3=turn3(x,y,z,w,ARM1,ARM2,ARM3)
    local b1,b2,b3=turn3(t1,t2,t3,t4,ARM1,ARM2,ARM3)
    return {com[1]+a1-b1,com[2]+a2-b2,com[3]+a3-b3},{t1,t2,t3,t4}
end
-- Whether pose is an articulation matrices accepts: a table with every field finite, and a lift and a shift, if it
-- has them, within LIFT_LIMIT and SHIFT_LIMIT, a finite crankflip and any trick angles within their limits.
-- The limb target names Ride sends beside them are the rider's (mounted_pose.lua
-- refuses an unknown one); no bike part reads them.
function V.valid_pose(pose)
    if type(pose)~="table" then return false end
    for _,key in POSE_KEYS do if not M.finite(pose[key]) then return false end end
    if pose.crankflip~=nil and not M.finite(pose.crankflip) then return false end
    local roll=pose.trick_roll
    if roll~=nil and (not M.finite(roll) or math.abs(roll)>ROLL_LIMIT) then return false end
    local pitch=pose.trick_pitch
    if pitch~=nil and (not M.finite(pitch) or math.abs(pitch)>PITCH_LIMIT) then return false end
    local up=pose.movement_bike_lift
    if up~=nil and (not M.finite(up) or math.abs(up)>LIFT_LIMIT) then return false end
    local along=pose.movement_bike_shift
    if along~=nil and (not M.finite(along) or math.abs(along)>SHIFT_LIMIT) then return false end
    return true
end
function V.matrices(root,orientation,pose)
    if not M.vec(root,999990) then return nil,"invalid visual root" end
    local q=rotation(orientation)
    if not q then return nil,"invalid measured rotation" end
    pose=pose or NEUTRAL
    if not V.valid_pose(pose) then return nil,"invalid articulation" end
    set_pose(pose)
    local q1,q2,q3,q4=q[1],q[2],q[3],q[4]
    local out={}
    for part=1,8 do
        local at=G.part_origins[part]
        local a1,a2,a3=0,0,0
        if at then a1,a2,a3=at[1],at[2],at[3] end
        local o1,o2,o3=turn3(q1,q2,q3,q4,posed_point(part,a1,a2,a3))
        local m=table.create(16,0) m[16]=1
        -- Each unit axis, posed and turned, less the posed origin.
        local b1,b2,b3=turn3(q1,q2,q3,q4,posed_point(part,a1+1,a2,a3))
        m[1],m[2],m[3]=b1-o1,b2-o2,b3-o3
        b1,b2,b3=turn3(q1,q2,q3,q4,posed_point(part,a1,a2+1,a3))
        m[5],m[6],m[7]=b1-o1,b2-o2,b3-o3
        b1,b2,b3=turn3(q1,q2,q3,q4,posed_point(part,a1,a2,a3+1))
        m[9],m[10],m[11]=b1-o1,b2-o2,b3-o3
        m[13],m[14],m[15]=root[1]+o1,root[2]+o2,root[3]+o3
        out[part]=m
    end
    return out
end
function V.from_sample(sample,pose)
    local q=rotation(sample.rotation)
    if not q then return nil,"invalid measured rotation" end
    local p=sample.position
    local com={p.x,p.y,p.z}
    -- Only the follow visual and the parked bike's first frame come here.
    if type(pose)=="table" and ((pose.trick_roll or 0)~=0 or (pose.trick_pitch or 0)~=0) then
        if not V.valid_pose(pose) then return nil,"invalid articulation" end
        com,q=V.trick_frame(com,q,pose)
        if not com then return nil,"invalid measured position" end
    end
    local root=M.sub(com,M.turn(q,G.com))
    return V.matrices(root,q,pose)
end
function V.definition(root,orientation)
    local q=rotation(orientation)
    if not q or not M.vec(root,99900) then return nil end
    local at=M.add(root,M.turn(q,G.com))
    local v=vector.create
    local d={mass=G.mass,inertia=v(unpack(G.inertia)),position=v(unpack(at)),rotation=q,capsules={}}
    -- Wheel support is solved from the measured hub rays. The two tyre
    -- spheres would add a second collision response at a curb face before
    -- those vertical rays can see its top. Keep only frame and rider solids.
    -- Leave G.capsules intact: mounted_pose also uses its saddle metadata.
    for i=3,#G.capsules do
        local c=G.capsules[i]
        d.capsules[#d.capsules+1]={a=v(unpack(M.sub(c.a,G.com))),b=v(unpack(M.sub(c.b,G.com))),radius=c.radius}
    end
    return d
end
return V
