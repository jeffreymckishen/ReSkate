-- The drawn bike's fit to the ground at a kerb's edge, on the real Ride (ride_fall_tests' harness) with posed bodies
-- and constructed wheel rays: what the fit draws rolling off a kerb, up one, landing beside and across one and riding
-- along one, and where the rider's hips go with it. No game, no SDK beyond the harness's constructed transport.
--
-- The roll-off is game trial t77's body (2026-11-15, collect-004826, TRIAL_FOLLOW n=563 to 600), its centre of mass
-- logged every tick, rolling at about 0.43 m/s off the kerb beside where it was mounted. The kerb there is 19.8 cm,
-- not 10: the body came down 10.2 cm when its front fell and stood 12 degrees nose down (TRIAL_POSE Y -0.08,0.98,0.19)
-- for three seconds, then came down 9.6 cm more, level, when its rear followed. Posed with its rear hub on the kerb's
-- top, the logged heights give its pitch each tick (12.2 degrees at rest, as logged), and its front hub, 64 cm under
-- its centre of mass, swings back 2.5 cm toward the kerb while the nose goes down at up to 0.8 degrees a tick, and
-- forward again once it lands. Its ray, straight down from the hub, then reads the kerb's top for the ticks its hub is
-- back over it. In trials t79, t81 and t82 the drawn bike was lifted and pitched for three ticks at the end of the
-- fall (t82 TRIAL_KERB n=587 to 589: pitch -0.054, -0.108, -0.054 rad, lift 0.040, 0.078, 0.040 m). The edge is put
-- where that swing has the ray over the top for two ticks, as t82's two rising ticks show.
local Fall=require("./ride_fall_tests")
local Geometry=require("./bike_geometry")
local Visual=require("./bike_visual")
local MP=require("./mounted_pose")
local M=require("./force_math")
local Forces=require("./forces")
local T={}
local h=Forces.native_seconds
local R=Geometry.wheel_radius
local COM,FRONT,REAR=Geometry.com,Geometry.front_axle,Geometry.rear_axle
local WB=FRONT[3]-REAR[3]
-- ride_runtime.lua's LIFT_RATE (3 m/s) over a step, and its LIFT_SLACK: a wheel is drawn this far into what its ray found.
local STEP_RISE,SLACK=3*h,.01
-- The kerb under t77: its top 19.8 cm over the road.
local T77_TOP=.198
-- t77's centre of mass from n=563, along its travel and up, from where it was at n=563 (TRIAL_FOLLOW bk).
local T77_ALONG={0.0000,0.0076,0.0139,0.0215,0.0292,0.0355,0.0431,0.0507,0.0579,0.0646,0.0722,0.0795,0.0862,0.0938,
    0.1010,0.1086,0.1153,0.1226,0.1302,0.1369,0.1441,0.1508,0.1571,0.1647,0.1710,0.1777,0.1850,0.1916,0.1980,0.2046,
    0.2119,0.2186,0.2249,0.2316,0.2379,0.2446,0.2509,0.2572}
local T77_UP={0.000,-0.002,-0.005,-0.008,-0.013,-0.018,-0.023,-0.029,-0.035,-0.042,-0.048,-0.055,-0.062,-0.069,-0.076,
    -0.083,-0.090,-0.096,-0.100,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102,
    -0.102,-0.102,-0.102,-0.102,-0.102,-0.102,-0.102}
local function turned(v,phi)
    local c,s=math.cos(phi),math.sin(phi)
    return {v[1],v[2]*c-v[3]*s,v[2]*s+v[3]*c}
end
local function yawed(v,a)
    local c,s=math.cos(a),math.sin(a)
    return {v[1]*c+v[3]*s,v[2],-v[1]*s+v[3]*c}
end
local function quat_mul(a,b)
    return {a[4]*b[1]+a[1]*b[4]+a[2]*b[3]-a[3]*b[2],a[4]*b[2]-a[1]*b[3]+a[2]*b[4]+a[3]*b[1],
        a[4]*b[3]+a[1]*b[2]-a[2]*b[1]+a[3]*b[4],a[4]*b[4]-a[1]*b[1]-a[2]*b[2]-a[3]*b[3]}
end
-- The body pitched phi, nose down positive, and heading yaw about up, its centre of mass at com.
local function rotation(phi,yaw)
    return quat_mul({0,math.sin(yaw/2),0,math.cos(yaw/2)},{math.sin(phi/2),0,0,math.cos(phi/2)})
end
-- A body's axle in the world, from its centre of mass, pitch and heading.
local function hub(com,axle,phi,yaw) return M.add(com,yawed(turned(M.sub(axle,COM),phi),yaw)) end
-- Poses from a list of {com, phi}, heading yaw, each with the velocity and turn rate that brought it there from the
-- one before (the first carries `first`), as a body's sample carries them.
local function posed(track,yaw,first)
    local out={}
    for k,p in ipairs(track) do
        local v,w=first or {0,0,0},{0,0,0}
        if k>1 then
            local q=track[k-1]
            v=M.mul(M.sub(p.com,q.com),1/h)
            w=yawed({(p.phi-q.phi)/h,0,0},yaw)
        end
        if p.velocity then v=p.velocity end
        out[k]={position=p.com,rotation=rotation(p.phi,yaw),velocity=v,angular_velocity=w,phi=p.phi}
    end
    return out
end
local function hit(from,to,y)
    local fraction=(from.y-y)/(from.y-to.y)
    if fraction<0 or fraction>1 then return {status="clear"} end
    return {status="hit",position=vector.create(from.x,y,from.z),fraction=fraction,normal=vector.create(0,1,0),
        surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
end
-- Ground whose height under a wheel's ray is height(x, z); every other ray finds the road.
local function terrain(height)
    return function(from,to,count)
        if count~=2 then return hit(from,to,0) end
        return hit(from,to,height(from.x,from.z))
    end
end
-- A kerb top high on the side z<edge (or z>edge with up), the road at 0 beyond.
local function kerb(top,edge,high_after)
    return terrain(function(_,z) if (z>=edge)==(high_after==true) then return top end return 0 end)
end
-- Where a drawn wheel's tyre touches down, the lowest point of its disc.
local function touch(m)
    local axle=M.unit({m[1],m[2],m[3]})
    local toward=M.unit(M.sub({0,-1,0},M.mul(axle,-axle[2])))
    return M.add({m[13],m[14],m[15]},M.mul(toward,R))
end
local function drawn(shown) return shown.movement_bike_pitch~=0 or shown.movement_bike_lift~=nil or shown.movement_bike_shift~=nil end
-- The rider on the bike as drawn, as Core poses it (bike_runtime_core pose_step), its hips in the body's frame.
local Q=MP.math
local function hips(pose,shown)
    local c=MP.compose({bike={center_of_mass=pose.position,rotation=pose.rotation},articulation={steer=shown.steer,
        crank_phase=shown.crank_phase,movement_bike_pitch=shown.movement_bike_pitch,movement_bike_lift=shown.movement_bike_lift,
        movement_bike_shift=shown.movement_bike_shift}})
    assert(c and MP.validate_pose(c.pose),"the rider composes")
    return Q.turn(Q.conjugate(pose.rotation),M.sub(c.planned.hips.position,pose.position))
end
-- Rides the poses over ground; for each step the shown pose, the drawn front and rear tyre bottoms and the body's,
-- and the hips. stop: whether a step may stop the ride (none here should).
local function run(ground,poses,check,what,with_hips)
    local w=Fall.harness(ground)
    w.prompt=true
    local steps={}
    for k,pose in ipairs(poses) do
        local out=w.step(pose)
        check(not out.stop_requested,what..": step "..k.." rides on: "..tostring(out.issue))
        local shown=out.presentation_pose
        local sample=w.samples[w.serial]
        local body,shownm=Visual.from_sample(sample),Visual.from_sample(sample,shown)
        steps[k]={shown=shown,front=touch(shownm[4]),rear=touch(shownm[3]),body_front=touch(body[4]),body_rear=touch(body[3]),
            hips=with_hips and hips(pose,shown) or nil}
    end
    return steps
end
local function largest_hip_step(steps,from)
    local most,at=0,nil
    for k=math.max(2,from or 2),#steps do
        local d=M.length(M.sub(steps[k].hips,steps[k-1].hips))
        if d>most then most,at=d,k end
    end
    return most,at
end
-- t77's roll-off: lead-in ticks rolling level on the kerb's top at the logged 0.43 m/s, then n=563 to 600 as logged.
local LEAD=30
local function t77_track(yaw)
    local up_c,fwd_c=COM[2]-REAR[2],COM[3]-REAR[3]
    local A,a0=math.sqrt(up_c*up_c+fwd_c*fwd_c),math.atan2(fwd_c,up_c)
    local level=T77_TOP+R-REAR[2]+COM[2]
    local track={}
    for k=1,LEAD do
        local along=-(LEAD-k+1)*.43*h
        track[k]={com=yawed({0,level,along},yaw),phi=0}
    end
    for k,along in ipairs(T77_ALONG) do
        -- The rear hub on the kerb's top: the logged height gives the pitch.
        local d=level+T77_UP[k]-(T77_TOP+R)
        local phi=math.max(0,math.acos(math.clamp(d/A,-1,1))-a0)
        track[LEAD+k]={com=yawed({0,level+T77_UP[k],along},yaw),phi=phi}
    end
    return track
end
-- Of a track's front hubs, along the travel, which way the edge must lie for the ray to be over the kerb's top for
-- exactly the logged ticks n=579 and 580: halfway between the nearer of those two and the nearest other after n=563.
local function t77_edge(track)
    local nearest,others=-math.huge,math.huge
    for k=LEAD+1,#track do
        local z=hub(track[k].com,FRONT,track[k].phi,0)[3]
        local n=562+k-LEAD
        if n==579 or n==580 then nearest=math.max(nearest,z) else others=math.min(others,z) end
    end
    return (nearest+others)/2,nearest,others
end
function T.run()
    local n,cases=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(body) cases+=1;body() end

    case(function() -- t77's roll-off: the front hub's ray swings back over the kerb's top at the end of the fall, and nothing is drawn.
        local track=t77_track(0)
        local edge,nearest,others=t77_edge(track)
        check(nearest<edge and edge<others and others-nearest>.001,
            string.format("the logged motion swings the front hub back over an edge %.4f for two ticks only (%.4f, %.4f)",edge,nearest,others))
        local poses=posed(track,0,{0,0,.43})
        local steps=run(kerb(T77_TOP,edge),poses,check,"t77 roll-off",true)
        -- What the rays read, from the body alone: where its front hub's ray lands and how far its tyre is into that.
        local over,deepest={},0
        for k=LEAD+1,#poses do
            local front=hub(poses[k].position,FRONT,poses[k].phi,0)
            local ground=front[3]<edge and T77_TOP or 0
            local gap=front[2]-ground-R
            if front[3]<edge then over[#over+1]=562+k-LEAD;deepest=math.min(deepest,gap) end
        end
        check(#over==2 and over[1]==579 and over[2]==580,"the front ray is over the kerb's top at n=579 and 580 only: "..table.concat(over," "))
        check(deepest<-.17 and deepest>-.19,string.format("and reads its tyre %.3f into it, deeper than the 10 cm a held row starts at",deepest))
        -- The front hub is coming down at 0.6 to 0.75 m/s on those ticks, from 3.4 cm over the road.
        for _,at in ipairs({579,580}) do
            local p=poses[LEAD+at-562]
            local v=M.point_velocity({linear_velocity=p.velocity,angular_velocity=p.angular_velocity,center_of_mass=p.position},
                hub(p.position,FRONT,p.phi,0))
            check(v[2]<-.55 and v[2]>-.8,string.format("n=%d: the front hub comes down at %.2f m/s",at,-v[2]))
        end
        -- On the logged ticks the drawn bike is the body: no pitch, no lift, no shift, as before and after them.
        local published={}
        for k,s in ipairs(steps) do
            if drawn(s.shown) then
                published[#published+1]=string.format("n=%d pitch %.4f lift %.4f shift %.4f",k>LEAD and 562+k-LEAD or k-LEAD-1,
                    s.shown.movement_bike_pitch,s.shown.movement_bike_lift or 0,s.shown.movement_bike_shift or 0)
            end
        end
        local most,at=largest_hip_step(steps,LEAD+1)
        print(string.format("MEASURE t77 roll-off: the hips move %.1f mm at most in a tick on the bike (n=%d); drawn: %s",most*1000,
            562+(at or LEAD)-LEAD,table.concat(published,"; ")))
        check(#published==0,"rolled off the kerb, the drawn bike is the body's on every tick: "..table.concat(published,"; "))
        check(most<.002,string.format("and the rider's hips move %.1f mm at most in a tick on the bike",most*1000))
        -- The front tyre is drawn on the road where the body has it once it has landed.
        local last=steps[#steps]
        check(M.length(M.sub(last.front,last.body_front))<1e-6 and math.abs(last.front[2])<.003,
            "and the landed front tyre is drawn on the road: "..last.front[2])
    end)

    -- A kerb ridden over, posed as the physics moves the body: the centre of mass at a steady speed along the travel,
    -- each hub's height from its own ray. Going down, a hub whose ray has left the top falls `lag` steps later,
    -- faster each step by 4.4 m/s^2 up to 0.75 m/s, as t77's front did (19.8 cm in about 0.3 s), to the road. Going
    -- up, a hub whose ray has found the top climbs at the kernel's recovery, the kerb in 0.3 s. speed is signed:
    -- forward the front meets the edge first, backward the rear. The bike heads yaw from the edge's normal.
    local function over_edge(top,speed,yaw,up,lag)
        local dir=speed>0 and 1 or -1
        local lead,trail=dir>0 and 1 or 2,dir>0 and 2 or 1
        local axles={FRONT,REAR}
        local y={up and R or top+R,up and R or top+R}
        local fall_v={0,0}
        local crossed={}
        -- Track coordinates: s along the heading, the edge at s=0, the high side behind for down, ahead for up.
        local function hubs(s,yf,yr)
            local phi=math.asin(math.clamp((yr-yf)/WB,-1,1))
            local up_c=COM[2]-REAR[2]
            local com_y=yr+up_c*math.cos(phi)-(COM[3]-REAR[3])*math.sin(phi)
            local com={0,com_y,s}
            return com,phi,hub(com,FRONT,phi,0)[3],hub(com,REAR,phi,0)[3]
        end
        -- Start with the leading hub 15 cm before the edge.
        local start=-dir*.15-(dir>0 and FRONT[3]-COM[3] or REAR[3]-COM[3])
        local track,s,k,settled={},start,0,0
        while k<600 do
            k+=1
            local com,phi,zf,zr=hubs(s,y[1],y[2])
            track[k]={com=yawed(com,yaw),phi=phi,along={zf,zr}}
            for i=1,2 do
                local z=i==1 and zf or zr
                if not crossed[i] and dir*z>0 then crossed[i]=k end
                if crossed[i] then
                    if up then y[i]=math.min(top+R,y[i]+top/.3*h)
                    elseif k>=crossed[i]+lag then
                        fall_v[i]=math.min(fall_v[i]+4.4*h,.75)
                        y[i]=math.max(R,y[i]-fall_v[i]*h)
                    end
                end
            end
            s+=speed*h
            if crossed[1] and crossed[2] and y[1]==(up and top+R or R) and y[2]==y[1] then
                settled+=1
                if settled>12 then break end
            end
        end
        return track,lead,trail,crossed
    end
    -- In world terms the edge runs along x at z=0, and a heading yaw crosses it obliquely: a ray at s along the travel
    -- is at z = s cos(yaw), on the same side of the edge as s. Both hubs' rays are on the bike's centre line, so the
    -- angle moves nothing along the travel; it turns the body, its velocities and the ground's frame in the world.
    local function world_kerb(top,up,dir)
        return terrain(function(_,z)
            local high=(z>0)==(up==true)
            if dir<0 then high=(z<0)==(up==true) end
            return high and top or 0
        end)
    end
    case(function() -- Rolled off a kerb, front first or rear first, 10 to 19.8 cm, 0.25 to 6 m/s, square and at 40 degrees: nothing is drawn as a hub falls.
        -- Below about 0.4 m/s the leading hub swings back over the edge as the nose goes down, as t77's did; faster, it
        -- never comes back.
        local glanced,rides,wrong,relanded=0,0,{},0
        for _,top in ipairs({.10,.17,.198}) do
            for _,speed in ipairs({.25,.4,2,6,-.25,-.4,-2,-6}) do
                for _,yaw in ipairs({0,math.rad(40)}) do
                    for _,lag in ipairs({0,1}) do
                        local what=string.format("down %.3f at %.1f m/s, %d degrees, falling %d steps after",top,speed,math.deg(yaw),lag)
                        local track,lead=over_edge(top,speed,yaw,false,lag)
                        local dir=speed>0 and 1 or -1
                        -- Whether the leading hub's ray comes back over the top while the hub is below it: the logged fault.
                        local back=false
                        for k=2,#track do
                            local z=track[k].along[lead]
                            local hy=hub(yawed(track[k].com,-yaw),lead==1 and FRONT or REAR,track[k].phi,0)[2]
                            if dir*z<0 and hy<top+R-.02 then back=true end
                        end
                        if back then glanced+=1 end
                        rides+=1
                        local poses=posed(track,yaw,yawed({0,0,speed},yaw))
                        local steps=run(world_kerb(top,false,dir),poses,check,what)
                        local most,held=0,false
                        for k,st in ipairs(steps) do
                            -- A leading hub that has landed with its ray still over the top is held by that ray: the
                            -- kernel's held row is its only support, and lifts the body back toward the top. From there
                            -- it is drawn as before, coming down again 5 cm a step once its ray has left the top. Before
                            -- that, and on every step a hub is still coming down, nothing is drawn.
                            local p=poses[k]
                            local at=hub(p.position,lead==1 and FRONT or REAR,p.phi,yaw)
                            local v=M.point_velocity({linear_velocity=p.velocity,angular_velocity=p.angular_velocity,center_of_mass=p.position},at)
                            local landed_over=dir*track[k].along[lead]<0 and at[2]<top+R-.02 and v[2]>=-.25
                            if landed_over and drawn(st.shown) then held=true end
                            if drawn(st.shown) and (v[2]<-.25 or not held) then
                                do
                                    for _,part in ipairs({"front","rear"}) do most=math.max(most,math.abs(st[part][2]-st["body_"..part][2])) end
                                end
                            end
                        end
                        if held then relanded+=1 end
                        if most>0 then wrong[#wrong+1]=string.format("%s: a tyre drawn %.3f off the body's",what,most) end
                    end
                end
            end
        end
        print(string.format("MEASURE roll-off sweep: %d rides, %d of them with the leading hub's ray back over the top below it",rides,glanced))
        print(string.format("MEASURE roll-off sweep: %d rides drawn off the body while a hub falls or off the top; %d landed with the ray still over the top and drawn on it",#wrong,relanded))
        check(glanced>=24,"the sweep holds rides whose leading hub swings back over the edge as it falls: "..glanced)
        check(#wrong==0,"rolled off a kerb, the drawn bike is the body's throughout: "..table.concat(wrong,"; "))
    end)

    -- What c9f5610d drew climbing each kerb of the sweep below, run on that commit's ride_runtime.lua with this file:
    -- over every step, the sum of both drawn tyres' heights over the body's, and the sum of their squares.
    local CLIMB_BEFORE={
        ["up 0.100 at 0.25 m/s, 0 degrees"]="1.546789 0.092560",
        ["up 0.100 at 0.25 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.100 at 0.40 m/s, 0 degrees"]="1.456789 0.084460",
        ["up 0.100 at 0.40 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.100 at 2.00 m/s, 0 degrees"]="1.456789 0.084460",
        ["up 0.100 at 2.00 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.100 at 6.00 m/s, 0 degrees"]="1.456789 0.084460",
        ["up 0.100 at 6.00 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.100 at -0.25 m/s, 0 degrees"]="1.546789 0.092560",
        ["up 0.100 at -0.25 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.100 at -0.40 m/s, 0 degrees"]="1.456789 0.084460",
        ["up 0.100 at -0.40 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.100 at -2.00 m/s, 0 degrees"]="1.456789 0.084460",
        ["up 0.100 at -2.00 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.100 at -6.00 m/s, 0 degrees"]="1.456789 0.084460",
        ["up 0.100 at -6.00 m/s, 40 degrees"]="1.456789 0.084460",
        ["up 0.170 at 0.25 m/s, 0 degrees"]="1.624356 0.159349",
        ["up 0.170 at 0.25 m/s, 40 degrees"]="1.474400 0.136864",
        ["up 0.170 at 0.40 m/s, 0 degrees"]="1.810336 0.179293",
        ["up 0.170 at 0.40 m/s, 40 degrees"]="1.810336 0.179293",
        ["up 0.170 at 2.00 m/s, 0 degrees"]="2.547818 0.243676",
        ["up 0.170 at 2.00 m/s, 40 degrees"]="2.547818 0.243676",
        ["up 0.170 at 6.00 m/s, 0 degrees"]="2.547740 0.243660",
        ["up 0.170 at 6.00 m/s, 40 degrees"]="2.547740 0.243660",
        ["up 0.170 at -0.25 m/s, 0 degrees"]="1.473897 0.146814",
        ["up 0.170 at -0.25 m/s, 40 degrees"]="1.323941 0.124328",
        ["up 0.170 at -0.40 m/s, 0 degrees"]="2.007480 0.203367",
        ["up 0.170 at -0.40 m/s, 40 degrees"]="2.007480 0.203367",
        ["up 0.170 at -2.00 m/s, 0 degrees"]="2.547818 0.243676",
        ["up 0.170 at -2.00 m/s, 40 degrees"]="2.547818 0.243676",
        ["up 0.170 at -6.00 m/s, 0 degrees"]="2.547739 0.243660",
        ["up 0.170 at -6.00 m/s, 40 degrees"]="2.547739 0.243660",
        ["up 0.198 at 0.25 m/s, 0 degrees"]="1.685039 0.190174",
        ["up 0.198 at 0.25 m/s, 40 degrees"]="1.518986 0.162604",
        ["up 0.198 at 0.40 m/s, 0 degrees"]="1.669647 0.175154",
        ["up 0.198 at 0.40 m/s, 40 degrees"]="1.669647 0.175154",
        ["up 0.198 at 2.00 m/s, 0 degrees"]="2.938269 0.320350",
        ["up 0.198 at 2.00 m/s, 40 degrees"]="2.938269 0.320350",
        ["up 0.198 at 6.00 m/s, 0 degrees"]="2.937876 0.320243",
        ["up 0.198 at 6.00 m/s, 40 degrees"]="2.937876 0.320243",
        ["up 0.198 at -0.25 m/s, 0 degrees"]="1.685040 0.190174",
        ["up 0.198 at -0.25 m/s, 40 degrees"]="1.518987 0.162604",
        ["up 0.198 at -0.40 m/s, 0 degrees"]="1.921042 0.207867",
        ["up 0.198 at -0.40 m/s, 40 degrees"]="1.921042 0.207867",
        ["up 0.198 at -2.00 m/s, 0 degrees"]="2.938269 0.320350",
        ["up 0.198 at -2.00 m/s, 40 degrees"]="2.938269 0.320350",
        ["up 0.198 at -6.00 m/s, 0 degrees"]="2.937876 0.320243",
        ["up 0.198 at -6.00 m/s, 40 degrees"]="2.937876 0.320243",
    }
    case(function() -- Rolled up a kerb, front first or rear first: each tyre is drawn up onto its top exactly as before.
        local reach,digests={},{}
        for _,top in ipairs({.10,.17,.198}) do
            for _,speed in ipairs({.25,.4,2,6,-.25,-.4,-2,-6}) do
                for _,yaw in ipairs({0,math.rad(40)}) do
                    local what=string.format("up %.3f at %.2f m/s, %d degrees",top,speed,math.deg(yaw))
                    local dir=speed>0 and 1 or -1
                    local track,lead,_,crossed=over_edge(top,speed,yaw,true,0)
                    local steps=run(world_kerb(top,true,dir),posed(track,yaw,yawed({0,0,speed},yaw)),check,what)
                    local sum,squares,full=0,0,nil
                    for k,st in ipairs(steps) do
                        for _,part in ipairs({"front","rear"}) do
                            local up=st[part][2]-st["body_"..part][2]
                            sum+=up;squares+=up*up
                        end
                        local tyre=st[lead==1 and "front" or "rear"][2]
                        if crossed[lead] and k>=crossed[lead] and not full and math.abs(tyre-top)<SLACK+.002 then full=k-crossed[lead] end
                    end
                    local digest=string.format("%.6f %.6f",sum,squares)
                    digests[#digests+1]=string.format("[%q]=%q,",what,digest)
                    reach[#reach+1]=string.format("%.3f m at %.2f m/s %d deg: %s",top,speed,math.deg(yaw),tostring(full))
                    check(full~=nil,what..": the leading tyre is drawn on the top")
                    local before=CLIMB_BEFORE[what]
                    check(before==digest,string.format("%s: drawn as before, %s against %s",what,digest,tostring(before)))
                end
            end
        end
        print("MEASURE climb: steps after the leading ray finds the top until its tyre is drawn on it: "..table.concat(reach,"; "))
        print("CLIMB_DIGESTS "..table.concat(digests," "))
        check(#digests==48,"48 climbs are pinned: "..#digests)
    end)

    -- A level body coming down at `fall` m/s onto the road just short of a kerb ahead, its front hub's ray within
    -- millimetres of the edge and over the top on alternate steps (the body rocking a hair), its rear on the road,
    -- then landed, the front ray still crossing the edge every other step: a wheel along the kerb's foot. It starts
    -- 30 cm up, or 8 steps' fall, whichever is higher.
    local function beside(top,fall,sink_drift)
        local level=R-REAR[2]+COM[2]
        local edge=FRONT[3]-COM[3]
        local track={}
        local y=level+math.max(.30,8*fall*h)
        for k=1,60 do
            local landed=y<=level
            local over=k%2==0
            local com={0,math.max(y,level),over and .003 or -.003}
            local v={0,landed and -(sink_drift or 0) or -fall,0}
            track[k]={com=com,phi=0,velocity=v,landed=landed}
            y-=fall*h
        end
        return track,edge
    end
    case(function() -- A hop landed beside a kerb, the front ray crossing its edge as it comes down: nothing is drawn until it has landed.
        for _,row in ipairs({{.198,2},{.198,.4},{.05,2},{.17,6}}) do
            local top,fall=row[1],row[2]
            local what=string.format("a %.3f kerb beside a hop landing at %.1f m/s",top,fall)
            local track,edge=beside(top,fall)
            local steps=run(kerb(top,edge,true),posed(track,0),check,what)
            local landed_at
            for k,st in ipairs(steps) do
                if track[k].landed and not landed_at then landed_at=k end
                if not track[k].landed then
                    check(not drawn(st.shown),string.format("%s: step %d, still coming down, the drawn bike is the body's: pitch %.4f lift %s",
                        what,k,st.shown.movement_bike_pitch,tostring(st.shown.movement_bike_lift)))
                end
            end
            check(landed_at and landed_at>5,what..": it lands at step "..tostring(landed_at))
        end
    end)
    case(function() -- Riding along a kerb, a wheel on the road whose ray finds the top every other step is drawn as before: up 5 cm and down.
        -- Not seen in the game. The ray reads the top under a tyre on the road, the wheel not coming down, so the fit is
        -- drawn as it always was: this case says what it draws, and that a hub sinking 0.15 m/s on its spring is not falling.
        local track,edge=beside(.198,2,.15)
        local steps=run(kerb(.198,edge,true),posed(track,0),check,"riding along a kerb")
        local lifted,flat=0,0
        for k,st in ipairs(steps) do
            if track[k].landed and k>2 and track[k-1].landed then
                local up=st.front[2]-st.body_front[2]
                if k%2==0 then
                    check(math.abs(up-STEP_RISE)<.004,string.format("step %d: the front over the top is drawn up %.4f",k,up))
                    lifted+=1
                else
                    check(math.abs(up)<.001,string.format("step %d: and back down on the road %.4f",k,up))
                    flat+=1
                end
            end
        end
        check(lifted>=10 and flat>=10,"riding along: "..lifted.." steps lifted, "..flat.." on the road")
    end)

    -- A level body coming down at `fall` m/s across a kerb, its front over the top and its rear over the road, pitched
    -- so both land together, then rolling on at 0.4 m/s. sink: how far the landing takes each hub past its ground on
    -- the step it lands, coming down slower on it (the spring), and back up the step after. seam: how far the top
    -- comes up under the front's ray on the landing step (a mesh seam on the top). cross: the front ray crosses onto
    -- the top this many steps before the landing step, with the tyre still above it.
    local function across(top,fall,sink,seam,cross)
        local phi=-math.asin(top/WB)
        local axle_up=REAR[2]-COM[2]
        local rest_com=M.sub({0,R,0},turned({0,axle_up,REAR[3]-COM[3]},phi))
        local front_rest=hub(rest_com,FRONT,phi,0)
        local track={}
        local land=12
        for k=1,40 do
            local drop=(land-k)*fall*h
            local com=M.add(rest_com,{0,math.max(drop,0),(k-land)*.4*h})
            local v={0,k<land and -fall or 0,.4}
            if k==land then com=M.add(com,{0,-sink,0});v={0,-fall/2,.4} end
            track[k]={com=com,phi=phi,velocity=v}
        end
        -- The edge lies where the front hub's ray passes onto the top `cross` steps before the landing step.
        local edge=front_rest[3]-(cross+.5)*.4*h
        return track,edge,land,front_rest
    end
    case(function() -- A hop landed across a kerb, front on the top: its landing sink is drawn as before, its ray having found the top first.
        for _,row in ipairs({{.17,2.4,.04,0,3},{.10,2.4,.04,.02,3},{.198,4,.05,0,2}}) do
            local top,fall,sink,seam,cross=row[1],row[2],row[3],row[4],row[5]
            local what=string.format("a %.3f kerb landed across at %.1f m/s, sinking %.2f, a %.2f seam",top,fall,sink,seam)
            local track,edge,land,front_rest=across(top,fall,sink,seam,cross)
            local ground=terrain(function(_,z)
                if z<edge then return 0 end
                return top+(z>front_rest[3]-.2*h and seam or 0)
            end)
            local steps=run(ground,posed(track,0),check,what)
            for k=1,land-1 do check(not drawn(steps[k].shown),what..": coming down over the top, step "..k.." is drawn on the body") end
            local st=steps[land]
            local up=st.front[2]-st.body_front[2]
            -- The landing step: the front tyre is drawn up out of the top by what its ray measured, less the slack.
            local want=sink+seam-SLACK
            check(math.abs(up-want)<1e-4,string.format("%s: the landing sink is drawn, the front up %.4f against %.4f",what,up,want))
        end
    end)
    case(function() -- A hop landed at a kerb's edge, its front ray crossing onto the top as the tyre comes down into it: drawn once it stops falling.
        -- The front hub's ray finds the top on the step it is already 10 cm under it, still coming down at 2.4 m/s;
        -- the body is then held in the kerb, as the kernel's held row holds it, and climbs out.
        local top=.17
        local level=R-REAR[2]+COM[2]
        local edge=FRONT[3]-COM[3]
        local track={}
        local y
        for k=1,40 do
            local v={0,-2.4,.4}
            if k<=11 then y=level+.07+(10-k)*2.4*h
            elseif k<=14 then y=level+.03;v={0,0,.4}
            else
                y=math.min(level+top,y+top/.3*h)
                v={0,y<level+top and top/.3 or 0,.4}
            end
            track[k]={com={0,y,(k-10)*.4*h},phi=0,velocity=v}
        end
        local steps=run(kerb(top,edge,true),posed(track,0),check,"edge landing")
        local first,stopped
        for k,st in ipairs(steps) do
            if drawn(st.shown) and not first then first=k end
            if track[k].velocity[2]>-.25 and not stopped and track[k].com[3]>=0 then stopped=k end
        end
        print(string.format("MEASURE edge landing: the front ray finds the top at step 10, the fit is drawn from step %s",tostring(first)))
        check(stopped~=nil and first==stopped,string.format("the front is drawn up out of the top from the step its hub stops coming down: %s against %s",
            tostring(first),tostring(stopped)))
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
