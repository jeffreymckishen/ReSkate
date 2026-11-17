-- The drawn bike's fit to the ground at a kerb's edge, on the real Ride (ride_fall_tests' harness) with constructed
-- wheel rays: what the fit draws rolling off a kerb, up one, landing on, beside and across one and riding along one,
-- and where the rider's hips go with it. Some bodies are posed; the closed-loop cases move the body by
-- World.integrate under the forces Ride sends (ride_step), as the game applies them, the rider holding the speed
-- along the bike's heading. No game, no SDK beyond the harness's constructed transport.
--
-- The posed roll-off is game trial t77's body (2026-11-15, collect-004826, TRIAL_FOLLOW n=563 to 600), its centre of
-- mass logged every tick, rolling at about 0.43 m/s off the kerb beside where it was mounted. The kerb there is 19.8
-- cm, not 10: the body came down 10.2 cm when its front fell and stood 12 degrees nose down (TRIAL_POSE Y
-- -0.08,0.98,0.19) for three seconds, then came down 9.6 cm more, level, when its rear followed. Posed with its rear hub
-- on the kerb's top, the logged heights give its pitch each tick (12.2 degrees at rest, as logged), and its front hub,
-- 64 cm under its centre of mass, swings back 2.5 cm toward the kerb while the nose goes down at up to 0.8 degrees a
-- tick, and forward again once it lands. Its ray, straight down from the hub, then reads the kerb's top for the ticks
-- its hub is back over it. In trial t82 the drawn bike was lifted and pitched for three ticks at the end of the fall
-- (TRIAL_KERB n=587 to 589: pitch -0.054, -0.108, -0.054 rad, lift 0.040, 0.078, 0.040 m); t79 and t81 have no
-- TRIAL_KERB lines and show it as the rider's hips stepping 4.5 to 4.8 cm a tick (TRIAL_BODY hipjump, t79 n=587 to
-- 590, t81 n=586 to 589). The edge is put where that swing has the ray over the top for two ticks, as t82's two rising
-- ticks show. With e7a102e4's fit, game trial t84 rode off that kerb at t82's 0.4 m/s and published no pitch, lift or
-- shift (TRIAL_KERB has nothing after n=1). Two of e7a102e4's expectations here were overturned on purpose by 42054c02:
-- a hop landing beside the edge is drawn as a landing, and a held front is let go when its ray leaves the top's level,
-- a tick after its hub stops coming down. t87's log, read for 42054c02's form, has no TRIAL_KERB line after n=1 and
-- does not show a kerb crossing. The crawl cases (the review's rides A1 to A3, B1 and B2) and the teleport and
-- level-shift rides are this form's; it has not been trialled. The stall at a kerb's lip that game trial t112
-- recorded is replayed in kerb_replay_tests; the rest case here is drawn by the hold and the ease it set.
local Fall=require("./ride_fall_tests")
local Geometry=require("./bike_geometry")
local Visual=require("./bike_visual")
local MP=require("./mounted_pose")
local M=require("./force_math")
local Forces=require("./forces")
local World=require("./sim_world")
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
local function run(ground,poses,check,what,with_hips,before)
    local w=Fall.harness(ground)
    w.prompt=true
    local steps={}
    for k,pose in ipairs(poses) do
        if before then before(k) end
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
-- Every ray, wheel or not, finds ground at height(x, z): the closed-loop rides' ground.
local function everywhere(height) return function(from,to) return hit(from,to,height(from.x,from.z)) end end
local function g17(x) return string.format("%.17g",x) end
-- A short checksum of a text, to pin a whole ride's drawn poses to what another build drew.
local function checksum(text)
    local a,b=0,0
    for i=1,#text do a=(a+string.byte(text,i))%65521;b=(b+a)%65521 end
    return string.format("%08x:%d",b*65536+a,#text)
end
-- A closed-loop ride. The body is placed by World.place on the ground place.on (by default the ground under x), and
-- each step Ride observes it and it moves on by World.integrate under the packet Ride sent the step before
-- (ride_step); the rider then holds place.speed, signed, along the bike's heading, its fall the physics' own.
-- opts.steer is the left stick held from the first step whose body opts.steer_when(body) accepts (every step
-- without one). opts.teleport[k] moves the body by that much before step k, and opts.shift[k] moves all the ground up
-- by that much from step k on. Each row: the body Ride saw (b), the shown pose, the drawn tyres' height over the body's
-- (u, front and rear), and with opts.hips the rider's hips. Also returns a checksum of every step's drawn pitch, lift
-- and shift.
local function closed(opts)
    local height,place=opts.height,opts.place
    local dy=0
    local w=Fall.harness(everywhere(function(x,z) return height(x,z)+dy end))
    w.prompt=true
    local on=place.on or function(z) return height(place.x or 0,z) end
    local b=World.place({height=on},{speed=place.speed,yaw=place.yaw or 0,x=place.x or 0,z=place.z or 0})
    if place.y_add then b.center_of_mass=M.add(b.center_of_mass,{0,place.y_add,0}) end
    if place.vy then b.linear_velocity=M.add(b.linear_velocity,{0,place.vy,0}) end
    local speed=place.speed or 0
    local rows,text,steering={},{},false
    for k=1,opts.steps do
        if opts.speed_at and opts.speed_at[k] then speed=opts.speed_at[k] end
        if opts.shift and opts.shift[k] then dy+=opts.shift[k] end
        if opts.teleport and opts.teleport[k] then b=table.clone(b);b.center_of_mass=M.add(b.center_of_mass,opts.teleport[k]) end
        if opts.steer and not steering and (not opts.steer_when or opts.steer_when(b)) then w.set_pad(0,opts.steer);steering=true end
        local seen=b
        local out,moved=w.ride_step(b)
        local shown=out.presentation_pose
        local sample=w.samples[w.serial]
        local body,shownm=Visual.from_sample(sample),Visual.from_sample(sample,shown)
        local row={k=k,b=seen,shown=shown,stop=out.stop_requested,front=touch(shownm[4]),rear=touch(shownm[3]),
            body_front=touch(body[4]),body_rear=touch(body[3])}
        row.u={row.front[2]-row.body_front[2],row.rear[2]-row.body_rear[2]}
        if opts.hips then row.hips=hips({position=seen.center_of_mass,rotation=seen.orientation},shown) end
        text[k]=g17(shown.movement_bike_pitch)..","..(shown.movement_bike_lift and g17(shown.movement_bike_lift) or "n")..","..
            (shown.movement_bike_shift and g17(shown.movement_bike_shift) or "n")
        rows[k]=row
        b=moved
        if speed~=0 then
            local f=M.turn(M.normalized(b.orientation),{0,0,1})
            local s=math.sqrt(f[1]*f[1]+f[3]*f[3])
            if s>1e-6 then b.linear_velocity={f[1]*speed/s,b.linear_velocity[2],f[3]*speed/s} end
        end
    end
    return rows,checksum(table.concat(text,";"))
end
-- Of a ride's rows, the largest drawn lift at a wheel that appears and reverses within six ticks: over every window
-- of up to seven rows, how far an inner row's drawn tyre stands past both ends'. With where it was.
local function reversing(rows)
    local most,at=0,"-"
    for a=1,#rows do
        for c=a+2,math.min(#rows,a+6) do
            for i=1,2 do
                local hi,lo=math.max(rows[a].u[i],rows[c].u[i]),math.min(rows[a].u[i],rows[c].u[i])
                for m=a+1,c-1 do
                    local e=math.max(rows[m].u[i]-hi,lo-rows[m].u[i])
                    if e>most then most,at=e,(i==1 and "front" or "rear").." step "..rows[m].k end
                end
            end
        end
    end
    return most,at
end
local function hub_of(b,axle)
    return M.add(b.center_of_mass,M.turn(M.normalized(b.orientation),M.sub(axle,COM)))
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
    case(function() -- A hop landed beside a kerb, the front ray crossing its edge as it comes down: nothing is drawn until it has landed, but on its edge.
        -- The body comes straight down, its hub going neither toward the kerb nor away, so a ray that finds the top with
        -- the tyre already under it is beside the face. A step whose tyre was still over the top's level the step before
        -- has come down onto the top at its edge, a landing, and is drawn up as any landing is, one LIFT_RATE step.
        local edge_landings=0
        for _,row in ipairs({{.198,2},{.198,.4},{.05,2},{.17,6}}) do
            local top,fall=row[1],row[2]
            local what=string.format("a %.3f kerb beside a hop landing at %.1f m/s",top,fall)
            local track,edge=beside(top,fall)
            local steps=run(kerb(top,edge,true),posed(track,0),check,what)
            local landed_at
            for k,st in ipairs(steps) do
                if track[k].landed and not landed_at then landed_at=k end
                if not track[k].landed then
                    local was=k>1 and track[k-1].com[2]-(COM[2]-FRONT[2])-R-top or math.huge
                    local over=track[k].com[3]>0
                    if drawn(st.shown) and over and was>=-SLACK then
                        edge_landings+=1
                        check(st.front[2]-st.body_front[2]<=STEP_RISE+1e-6,string.format("%s: step %d, landed on the edge, drawn up one step at most: %.4f",
                            what,k,st.front[2]-st.body_front[2]))
                    else
                        check(not drawn(st.shown),string.format("%s: step %d, still coming down beside it, the drawn bike is the body's: pitch %.4f lift %s",
                            what,k,st.shown.movement_bike_pitch,tostring(st.shown.movement_bike_lift)))
                    end
                end
            end
            check(landed_at and landed_at>5,what..": it lands at step "..tostring(landed_at))
        end
        print("MEASURE hop beside a kerb: "..edge_landings.." steps landed on its edge from above")
        check(edge_landings>=1,"a step comes down onto the edge from above: "..edge_landings)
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
    -- The shown pitch, lift and shift of every step of a run, as one checksum.
    local function drawn_checksum(steps)
        local text={}
        for k,st in ipairs(steps) do
            local s=st.shown
            text[k]=g17(s.movement_bike_pitch)..","..(s.movement_bike_lift and g17(s.movement_bike_lift) or "n")..","..
                (s.movement_bike_shift and g17(s.movement_bike_shift) or "n")
        end
        return checksum(table.concat(text,";"))
    end
    -- What c9f5610d drew in the rides below, run on that commit's ride_runtime.lua with this file (this file's
    -- LAND_DIGESTS line).
    local BEFORE={
        ["posed: a hop come down at a kerb's face"]="4babc98c:958",
        ["hop just past the edge, 25 cm up at 1 m/s"]="ef3a9ec9:3174",
        ["hop at the edge, 25 cm up at 1 m/s"]="4f575402:2798",
        ["hop with the rear at the edge, 25 cm up at 1 m/s"]="350d03e5:2376",
        ["hop just past the edge, 10 cm up at 1 m/s"]="305a5922:4138",
        ["landed front 0.30 past the edge of 0.20 m from 0.10 m up at 3.0 m/s"]="b2e7986e:3067",
        ["landed rear 0.30 past the edge of 0.20 m from 0.10 m up at 3.0 m/s"]="a753884e:2996",
        ["landed front 0.01 past the edge of 0.15 m from 0.20 m up at 8.0 m/s"]="2eef76ce:2889",
        ["landed front 0.01 past the edge of 0.10 m from 0.05 m up at 0.2 m/s"]="d86cf2ef:899",
        ["landed rear 0.05 past the edge of 0.15 m from 0.40 m up at 1.0 m/s"]="e946311b:2543",
        ["landed rear 0.30 past the edge of 0.20 m from 0.40 m up at 8.0 m/s"]="c8e86763:2825",
        ["teleported 1.5 m back at step 27, 0.4 m/s"]="002d7597:2648",
        ["teleported 1.5 m back at step 35, 0.4 m/s"]="d3bd26e8:3567",
        ["teleported 1.5 m back at step 18, 1 m/s"]="049ba5dd:1880",
        ["the ground raised 0.15 m at step 31, 0.4 m/s"]="34cbfd0b:3345",
        ["the ground raised 0.05 m at step 35, 0.4 m/s"]="23ee3835:2332",
        ["a gutter 0.15 m wide between two 0.15 m tops at 0.4 m/s"]="83d8df9c:4553",
        ["a gutter 0.15 m wide between two 0.15 m tops at 1.0 m/s"]="89c761c7:2922",
        ["a gutter 0.02 m wide between two 0.15 m tops at 0.4 m/s"]="c8a2b2c5:1730",
        ["a gutter 0.02 m wide between a 0.15 m top and a 0.17 m top at 0.4 m/s"]="7d3f3a00:2430",
    }
    local digests={}
    local function as_before(what,got)
        digests[#digests+1]=string.format("[%q]=%q,",what,got)
        check(BEFORE[what]~=nil and BEFORE[what]==got,string.format("%s: drawn tick for tick as c9f5610d drew it, %s against %s",what,got,tostring(BEFORE[what])))
    end
    case(function() -- A hop come down at a kerb's face, its front ray crossing onto the top with the tyre 10 cm under it as it goes on toward the kerb: drawn as before.
        -- The front hub's ray finds the top when the tyre is already 10 cm under it, the hub still coming down at 2.4
        -- m/s but moving on toward the kerb with the bike: a wheel meeting the face, which the kernel's held row lifts
        -- out as it does a climbing wheel. It is drawn up from step 11, as c9f5610d drew it; e7a102e4 held it until its
        -- hub stopped coming down, step 12.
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
        local first
        for k,st in ipairs(steps) do
            if drawn(st.shown) and not first then first=k end
            check(st.front[2]-st.body_front[2]-(k>1 and steps[k-1].front[2]-steps[k-1].body_front[2] or 0)<=STEP_RISE+1e-6,
                "edge landing: step "..k.." draws the front up one LIFT_RATE step at most")
        end
        print(string.format("MEASURE edge landing: the fit is drawn from step %s",tostring(first)))
        check(first==11,"the front is drawn up out of the top from step 11, as c9f5610d drew it: "..tostring(first))
        as_before("posed: a hop come down at a kerb's face",drawn_checksum(steps))
    end)

    -- Closed loop. Rolled off a kerb's edge along x at z=0, front first (dir 1, travel +z) or rear first (dir -1, travel
    -- -z), the leading hub starting 30 cm before the edge.
    local function roll_off(top,speed,dir,yaw_d,more)
        local yaw=math.rad(yaw_d)
        local function height(_,z) return dir*z>0 and 0 or top end
        local lead=dir>0 and FRONT or REAR
        local opts={height=height,place={speed=dir*speed,yaw=yaw,z=-dir*.3-(lead[3]-COM[3])*math.cos(yaw)},
            steps=math.floor(math.min(1500,(.9+WB)/speed/h+60))}
        for key,value in pairs(more or {}) do opts[key]=value end
        return closed(opts)
    end
    -- The steps a leading hub's ray is back over the top it rolled off, its tyre more than 3 cm under it, after it has
    -- been over the road, and the hub's own vertical speed on each.
    local function glances(rows,top,dir)
        local axle=dir>0 and FRONT or REAR
        local off,found=false,{}
        for _,r in ipairs(rows) do
            local at=hub_of(r.b,axle)
            local over=dir*at[3]<0
            if not over then off=true end
            if off and over and at[2]-R<top-.03 then
                found[#found+1]={k=r.k,vy=M.point_velocity(r.b,at)[2],under=top-(at[2]-R)}
            end
        end
        return found
    end
    local function published(rows)
        local out={}
        for _,r in ipairs(rows) do
            if drawn(r.shown) then
                out[#out+1]=string.format("step %d pitch %.4f lift %.4f shift %.4f",r.k,r.shown.movement_bike_pitch,
                    r.shown.movement_bike_lift or 0,r.shown.movement_bike_shift or 0)
            end
        end
        return out
    end
    case(function() -- Closed loop: rolled at 0.2 m/s off a 20 cm kerb, the front hub's ray comes back over the top as it falls and is bounced up there; nothing is drawn.
        -- The review of e7a102e4 found this ride: the front hub falls at 0.57 m/s as its ray comes back over the top, and
        -- the kernel's held row bounces it up at 0.14 m/s while the ray is still there. Asking whether the hub was
        -- falling let go on the bounce and drew pitch -0.054, lift 0.040 for that one step, the hips 2.9 cm up and back.
        local rows=roll_off(.20,.2,1,0,{hips=true})
        local found=glances(rows,.20,1)
        local rising,list=0,{}
        for _,f in ipairs(found) do
            if f.vy>0 then rising+=1 end
            list[#list+1]=string.format("step %d up %.2f m/s %.3f under",f.k,f.vy,f.under)
        end
        print("MEASURE closed-loop roll-off 0.2 m/s off 20 cm: the front ray back over the top at "..table.concat(list,", "))
        check(#found>=4 and rising>=2,"the front hub's ray comes back over the top as it falls, and is bounced up there: "..table.concat(list,", "))
        local shown=published(rows)
        check(#shown==0,"rolled off the kerb, the drawn bike is the body's on every step: "..table.concat(shown,"; "))
        local most,at=0,0
        for k=2,#rows do
            local d=M.length(M.sub(rows[k].hips,rows[k-1].hips))
            if d>most then most,at=d,k end
        end
        print(string.format("MEASURE closed-loop roll-off 0.2 m/s off 20 cm: the hips move %.2f mm at most in a step (step %d)",most*1000,at))
        check(most<.002,string.format("and the rider's hips move %.2f mm at most in a step",most*1000))
        for _,r in ipairs(rows) do check(not r.stop,"the ride goes on at step "..r.k) end
    end)
    case(function() -- Closed loop: rolled off kerbs of 5 to 20 cm at 0.1 to 0.4 m/s, front or rear first, square or at 30 degrees: no drawn lift appears and goes.
        -- At these speeds the leading hub's ray comes back over the top in most rides; faster it does not (the sweep
        -- behind this file rode 1 to 8 m/s and steered too, and drew nothing in any of 224 roll-offs).
        local worst,where,glanced,rides,t82=0,"",0,0,nil
        for _,top in ipairs({.05,.10,.15,.20}) do
            for _,speed in ipairs({.1,.2,.4}) do
                for _,dir in ipairs({1,-1}) do
                    for _,yaw in ipairs({0,30}) do
                        local what=string.format("%.2f m at %.1f m/s %s, %d degrees",top,speed,dir>0 and "front first" or "rear first",yaw)
                        local rows=roll_off(top,speed,dir,yaw)
                        rides+=1
                        if #glances(rows,top,dir)>0 then glanced+=1 end
                        local most,at=reversing(rows)
                        if most>worst then worst,where=most,what.." at "..at end
                        if top==.20 and speed==.4 and dir==1 and yaw==0 then t82=published(rows) end
                    end
                end
            end
        end
        print(string.format("MEASURE closed-loop roll-offs: %d rides, %d with the leading ray back over the top; the largest lift that appears and goes within six steps %.4f m (%s)",
            rides,glanced,worst,where))
        check(glanced>=20,"the sweep holds rides whose leading ray comes back over the top: "..glanced)
        check(worst<=.01,string.format("no drawn lift at a wheel over 1 cm appears and goes within six steps: %.4f m (%s)",worst,where))
        -- Game trial t82's ride, 0.4 m/s off its 20 cm kerb (t84 drew nothing there with e7a102e4).
        check(t82 and #t82==0,"t82's roll-off draws nothing: "..table.concat(t82 or {"not ridden"},"; "))
    end)
    case(function() -- Closed loop: the bars turned at the edge as the bike rolls off it: nothing is drawn.
        -- Steered, the front hub the rays are cast from moves with the bars (wheel_plan), and the fit takes the hub
        -- from the ray's own row. The left stick is pushed as the front hub comes within 5 cm of the edge.
        for _,row in ipairs({{.20,.2},{.20,.4},{.10,.2},{.15,.1}}) do
            local top,speed=row[1],row[2]
            local what=string.format("steered at the edge of %.2f m at %.1f m/s",top,speed)
            local rows=roll_off(top,speed,1,0,{steer=.5,steer_when=function(b) return hub_of(b,FRONT)[3]>-.05 end})
            local turned=0
            for _,r in ipairs(rows) do if math.abs(hub_of(r.b,FRONT)[3])<.05 then turned=math.max(turned,math.abs(r.shown.steer)) end end
            check(turned>.05,string.format("%s: the bars are turned at the edge, %.3f rad",what,turned))
            local most,at=reversing(rows)
            check(most<=.01,string.format("%s: no drawn lift over 1 cm appears and goes, %.4f (%s)",what,most,at))
        end
    end)
    case(function() -- Closed loop: hops landed on a kerb's top, at its edge and past it, front and rear, and a rear meeting the face just landed: drawn as before.
        -- The review's hop: a 15 cm top for z>0, the bike 25 cm up over the road at z=-0.66, rolling at 1 m/s. The step
        -- before the front ray finds the top the tyre is just over its level; it comes down 2.2, 5.0 and 5.6 cm into it
        -- while its hub falls at 1.47, 1.63 and 0.38 m/s. e7a102e4 drew nothing for those three steps and then lifted
        -- the bike 4 cm in one; c9f5610d drew lift 0.0125, 0.0397 and 0.0461 from the first, and so does this.
        local function kerb_at(top,sign) return function(_,z) return sign*z>0 and top or 0 end end
        local rows,sum=closed({height=kerb_at(.15,1),place={speed=1,z=-.66,y_add=.25},steps=120})
        local lifts={}
        for k=10,12 do lifts[#lifts+1]=rows[k].shown.movement_bike_lift or 0 end
        check(math.abs(lifts[1]-.0125)<5e-5 and math.abs(lifts[2]-.0397)<5e-5 and math.abs(lifts[3]-.0461)<5e-5,
            string.format("the review's hop is drawn up from the step its front ray finds the top: lift %.4f, %.4f, %.4f",lifts[1],lifts[2],lifts[3]))
        as_before("hop just past the edge, 25 cm up at 1 m/s",sum)
        for _,row in ipairs({{"hop at the edge, 25 cm up at 1 m/s",-.64,.25},{"hop with the rear at the edge, 25 cm up at 1 m/s",0,.25},
            {"hop just past the edge, 10 cm up at 1 m/s",-.66,.10}}) do
            as_before(row[1],select(2,closed({height=kerb_at(.15,1),place={speed=1,z=row[2],y_add=row[3]},steps=120})))
        end
        -- Landed from above onto a top, the leading hub d past its edge: front travels +z, rear travels -z. Landed
        -- 30 cm past it at 3 m/s, the other wheel lands on the road and meets the kerb's face still coming down.
        for _,row in ipairs({{.20,.10,3,.30,1},{.20,.10,3,.30,-1},{.15,.20,8,.01,1},{.10,.05,.2,.01,1},{.15,.40,1,.05,-1},{.20,.40,8,.30,-1}}) do
            local top,drop,speed,d,dir=row[1],row[2],row[3],row[4],row[5]
            local axle=dir>0 and FRONT or REAR
            local z=dir*d-(axle[3]-COM[3])-dir*speed*math.sqrt(2*drop/9.81)
            local what=string.format("landed %s %.2f past the edge of %.2f m from %.2f m up at %.1f m/s",dir>0 and "front" or "rear",d,top,drop,speed)
            as_before(what,select(2,closed({height=kerb_at(top,dir),place={speed=dir*speed,z=z,y_add=drop,on=function() return top end},steps=150})))
        end
    end)

    -- Closed loop, as the motion review of 42054c02 rode it: off a kerb's edge along x at z=0, front first (dir 1) or rear
    -- first (dir -1), the leading hub starting `lead` (10 cm) short of the edge, for long enough that both wheels cross
    -- and the bike rolls `after` (40 cm) on, at most `cap` (1500) steps.
    local function review_kerb(top,speed,dir,yaw_d,o)
        o=o or {}
        local yaw=math.rad(yaw_d)
        local lead,c=o.lead or .1,math.cos(yaw)
        local axle=dir>0 and FRONT or REAR
        local opts={height=function(_,z) return dir*z>0 and 0 or top end,
            place={speed=dir*speed,yaw=yaw,z=-dir*lead-(axle[3]-COM[3])*c},
            steps=o.steps or math.floor(math.min(o.cap or 1500,(lead+WB*c+(o.after or .4))/(speed*c)/h+40)),
            teleport=o.teleport,shift=o.shift,hips=o.hips,speed_at=o.speed_at,steer=o.steer,steer_when=o.steer_when}
        return closed(opts)
    end
    -- Each step a wheel's drawn tyre is off the body's by more than 1 mm, as "step k front/rear +0.0500".
    local function off_body(rows,from,to)
        local out={}
        for _,r in ipairs(rows) do
            if r.k>=(from or 1) and r.k<=(to or math.huge) then
                for i=1,2 do
                    if math.abs(r.u[i])>.001 then out[#out+1]=string.format("step %d %s %+.4f",r.k,i==1 and "front" or "rear",r.u[i]) end
                end
            end
        end
        return out
    end
    case(function() -- Closed loop: rolled off at a crawl, or off a drop deeper than the ray reaches, a wheel whose ray comes back onto the top it rolled off is drawn on the body.
        -- The motion review of 42054c02 found these rides, where 42054c02 drew the pop exactly as c9f5610d does. In A1 to A3
        -- the hub is falling slower than FIT_FALL when its ray comes back over the top (0.20, 0.15 and 0.24 m/s); in B1 the
        -- row before reads clear, the tyre 24.1 cm under the top and so past HELD_FLAT_FLOOR; in B2 the ray never reaches
        -- the road 1 m down, so every row over the road is clear. Each ray comes back onto the very top it last stood on.
        -- B1 is ridden to step 600: from about step 690 the rear hub has sunk inside the harness's kerb (its flat-step
        -- ground has no face), a pose no game kerb makes, drawn as c9f5610d draws it. Off a 3 cm top the ray finds
        -- ground 3 cm higher, which a FIT_JUMP of 3 cm did not judge: 42054c02 drew the wheel 2.1 cm up and down again.
        for _,ride in ipairs({{"A1: 0.15 m at 0.02 m/s front first",.15,.02,1,0,{hips=true}},
            {"A2: 0.22 m at 0.05 m/s front first, 30 degrees",.22,.05,1,30,{}},
            {"A3: 0.12 m at 0.1 m/s rear first, 30 degrees",.12,.10,-1,30,{}},
            {"B1: 0.25 m at 0.05 m/s rear first",.25,.05,-1,0,{steps=600}},
            {"B2: 1 m at 0.2 m/s front first",1,.2,1,0,{after=1.2,hips=true}},
            {"B2: 1 m at 0.4 m/s front first",1,.4,1,0,{after=1.2}},
            {"a 0.03 m top at 0.1 m/s front first",.03,.10,1,0,{}},
            {"a 0.03 m top at 0.1 m/s rear first",.03,.10,-1,0,{}}}) do
            local what=ride[1]
            local rows=review_kerb(ride[2],ride[3],ride[4],ride[5],ride[6])
            local most,at=reversing(rows)
            local shown=off_body(rows)
            print(string.format("MEASURE review ride %s: largest lift that appears and goes within six steps %.4f m (%s); drawn off the body at %d steps%s",
                what,most,at,#shown,#shown>0 and ": "..table.concat(shown,", ",1,math.min(#shown,6)) or ""))
            check(most<=.01,string.format("%s: no drawn lift at a wheel over 1 cm appears and goes within six steps: %.4f m (%s)",what,most,at))
            if ride[6].hips then
                local hip,k=0,0
                for j=2,#rows do
                    local d=M.length(M.sub(rows[j].hips,rows[j-1].hips))
                    if d>hip then hip,k=d,rows[j].k end
                end
                print(string.format("MEASURE review ride %s: the hips move %.2f mm at most in a step (step %d)",what,hip*1000,k))
                check(hip<.002,string.format("%s: the rider's hips move %.2f mm at most in a step",what,hip*1000))
            end
            for _,r in ipairs(rows) do check(not r.stop,what..": the ride goes on at step "..r.k) end
        end
    end)
    case(function() -- Closed loop: rolled off a 15 cm kerb at 45 degrees with the bars turned full at the edge, a wheel whose ray keeps coming back onto the top it left is drawn on the body.
        -- The motion review of f95c455c's form (round 3) found these rides: the front at 0.2 m/s, the bars full left 0.1 m
        -- before the edge, and the rear first at 0.1 m/s, the bars full right. The turned wheel creeps along the edge,
        -- its hub within a few centimetres of it, and its ray comes back onto the top every few steps, the hub drifting
        -- either way. f95c455c drew the front of the first lifted over 5 mm on 64 steps from step 78 on, up to 3.6 cm,
        -- and the rear of the second on 98, up to 2.7 cm, each lift set down again within a few steps. The front of the
        -- first lands on the road at about step 315 and climbs the kerb's foot there, drawn as before.
        local c=math.cos(math.rad(45))
        local function from(k0) local seen=0 return function() seen+=1 return seen>=k0 end end
        local rows=review_kerb(.15,.2,1,45,{steer=-1,steer_when=from(math.max(1,math.floor(.1/(.2*c)/h)))})
        -- Lifted, as a climb: a tyre drawn more than 5 mm over the body's (a held tyre is drawn where the body has it).
        local function lifted(rows,i,to)
            local out,most=0,0
            for _,r in ipairs(rows) do
                if r.k<=to and r.u[i]>.005 then out+=1 end
                if r.k<=to then most=math.max(most,r.u[i]) end
            end
            return out,most
        end
        local count,most=lifted(rows,1,300)
        print(string.format("MEASURE turned off at 45 degrees, front first: drawn lifted over 5 mm at %d steps before step 300, at most %.4f m",count,most))
        check(count==0,string.format("turned off at 45 degrees, front first: the front is not drawn lifted before it lands on the road: %d steps, at most %.4f m",count,most))
        rows=review_kerb(.15,.1,-1,45,{steer=1,steer_when=from(math.max(1,math.floor(.1/(.1*c)/h)))})
        count,most=lifted(rows,2,math.huge)
        print(string.format("MEASURE turned off at 45 degrees, rear first: the rear drawn lifted over 5 mm at %d steps, at most %.4f m",count,most))
        check(count==0,string.format("turned off at 45 degrees, rear first: the rear is not drawn lifted: %d steps, at most %.4f m",count,most))
        for _,r in ipairs(rows) do check(not r.stop,"turned off at 45 degrees: the ride goes on at step "..r.k) end
    end)
    case(function() -- Closed loop: rolled off a kerb and back up it, the front climbing back onto the top is drawn climbing, not held in it.
        -- Front first off 15 or 20 cm at 0.4 m/s, the held speed reversed when the front hub is 15 cm past the edge. The
        -- front hub then moves along the bike's travel and back the way it left the top: a wheel meeting the face.
        for _,top in ipairs({.15,.20}) do
            local k0=math.floor((.1+.15)/.4/h)
            local rows=review_kerb(top,.4,1,0,{speed_at={[k0]=-.4},steps=k0+math.floor(.75/.4/h)})
            local run,most=0,0
            for _,r in ipairs(rows) do
                if r.k>k0 then
                    local e=r.front[2]-(r.front[3]<0 and top or 0)
                    if e< -.02 then run+=1 else run=0 end
                    most=math.max(most,run)
                end
            end
            print(string.format("MEASURE rolled back up %.2f m: the front drawn more than 2 cm into the ground %d steps running at most",top,most))
            check(most<=2,string.format("rolled back up %.2f m at 0.4 m/s: the front is drawn more than 2 cm into the ground %d steps running",top,most))
        end
    end)
    case(function() -- Closed loop: a teleport and a level change in the middle of a ride start no hold: drawn tick for tick as c9f5610d draws them.
        -- The motion review of 42054c02 found these: moved 1.5 m back in a step, or the ground under the bike raised 15 or
        -- 5 cm in a step, as the front falls off a 20 cm kerb; 42054c02 held the front drawn 9.3 cm into the ground for
        -- the whole quarter second, where c9f5610d draws it 3 cm in for one step.
        for _,ride in ipairs({{"teleported 1.5 m back at step 27, 0.4 m/s",.4,{teleport={[27]={0,0,-1.5}}}},
            {"teleported 1.5 m back at step 35, 0.4 m/s",.4,{teleport={[35]={0,0,-1.5}}}},
            {"teleported 1.5 m back at step 18, 1 m/s",1,{teleport={[18]={0,0,-1.5}}}},
            {"the ground raised 0.15 m at step 31, 0.4 m/s",.4,{shift={[31]=.15}}},
            {"the ground raised 0.05 m at step 35, 0.4 m/s",.4,{shift={[35]=.05}}}}) do
            as_before(ride[1],select(2,review_kerb(.20,ride[2],1,0,ride[3])))
        end
    end)
    case(function() -- Closed loop: a gutter 15 or 2 cm wide between two tops of one height: the front meeting the far top is drawn climbing it, as before.
        -- The far top is the plane the front's ray left, a tyre's radius (or 2 cm) away, and the front hub moves on along
        -- the bike's travel and away from the top it left; but it is ahead of where it left it, not back over it. At 0.4
        -- m/s the 2 cm gutter is three steps' travel: further out than one step past where the ray left.
        -- A far top 2 cm higher puts the tyre under its level as the ray reaches it, within FIT_JUMP of the near top.
        for _,ride in ipairs({{.15,.4,.15},{.15,1,.15},{.02,.4,.15},{.02,.4,.17}}) do
            local wide,speed,far=ride[1],ride[2],ride[3]
            local rows,sum=closed({height=function(_,z) if z<0 then return .15 elseif z>=wide then return far end return 0 end,
                place={speed=speed,z=-.1-(FRONT[3]-COM[3])},steps=math.floor((.1+wide+WB+.4)/speed/h)})
            as_before(far==.15 and string.format("a gutter %.2f m wide between two 0.15 m tops at %.1f m/s",wide,speed)
                or string.format("a gutter %.2f m wide between a 0.15 m top and a %.2f m top at %.1f m/s",wide,far,speed),sum)
        end
    end)

    -- Posed from t77's roll-off: its track up to n=579, the first step its front ray is back over the top, the tyre 17
    -- to 19 cm under it and the hub coming down at 0.6 m/s, then the track entries after(last) gives, posed as the log
    -- is (posed: each step's velocity what brought it there), after(last,edge) given the edge. Returns the poses and the edge.
    local at579=LEAD+579-562
    local function from_t77(after)
        local track=t77_track(0)
        local edge=t77_edge(track)
        local kept={}
        for k=1,at579 do kept[k]=track[k] end
        for _,entry in ipairs(after(kept[at579],edge)) do kept[#kept+1]=entry end
        return posed(kept,0,{0,0,.43}),edge
    end
    -- A track entry with the rear hub on t77's kerb top, the centre of mass `along` the travel and `up` from level on
    -- the top: the pitch that puts it there, as t77_track poses the log.
    local function on_top(along,up)
        local up_c,fwd_c=COM[2]-REAR[2],COM[3]-REAR[3]
        local A,a0=math.sqrt(up_c*up_c+fwd_c*fwd_c),math.atan2(fwd_c,up_c)
        local level=T77_TOP+R-REAR[2]+COM[2]
        local d=level+up-(T77_TOP+R)
        return {com={0,level+up,along},phi=math.max(0,math.acos(math.clamp(d/A,-1,1))-a0)}
    end
    local LEVEL=T77_TOP+R-REAR[2]+COM[2]
    local function front_of(pose) return hub_of({center_of_mass=pose.position,orientation=pose.rotation},FRONT) end
    case(function() -- A bike come to rest with its front ray over a kerb it fell beside is drawn in it FIT_HOLD, 0.6 s, then eased up onto it at FIT_EASE, 0.3 m/s.
        -- Game trial t112's front, stalled at a kerb's lip, was held 0.317 s before its tyre came up to the top
        -- (kerb_replay_tests); a quarter second let go of it four ticks early. Let go, it is eased up 5 mm a step,
        -- about the rate the kernel lifted t112's front tyre there, never LIFT_RATE's 5 cm.
        local poses,edge=from_t77(function(last)
            local out={}
            for i=1,100 do out[i]={com=last.com,phi=last.phi} end
            return out
        end)
        local steps=run(kerb(T77_TOP,edge),poses,check,"come to rest beside a kerb")
        check(front_of(poses[#poses])[3]<edge,"at rest, the front ray is over the top")
        -- FIT_HOLD: the step it is first held and the 35 after it are the body's, the 37th is drawn.
        local held=math.floor(.6/h+.5)
        for k=at579,at579+held-1 do
            check(not drawn(steps[k].shown),string.format("step %d of the rest, held beside the kerb, is the body's",k-at579+1))
        end
        check(drawn(steps[at579+held].shown),"the step after FIT_HOLD is drawn")
        local ease=.3*h
        local last,full=0,nil
        for k=at579+held,#steps do
            local up=steps[k].front[2]-steps[k].body_front[2]
            check(up-last<=ease+1e-6,string.format("step %d of the rest: drawn up %.4f, no more than one FIT_EASE step on %.4f",k-at579+1,up,last))
            -- The first step that rises less than a whole FIT_EASE step is the one that reaches the top.
            if not full then
                if up-last<ease-1e-6 then full=k-at579-held end
            elseif k>at579+held+full then
                check(math.abs(up-last)<1e-6,string.format("step %d of the rest: once on the top it stays there, %.4f on %.4f",k-at579+1,up,last))
            end
            last=up
        end
        print(string.format("MEASURE come to rest beside a kerb: held %d steps, then eased up to %.4f, reached %s steps after",held,last,tostring(full)))
        check(last>.15 and full and full>=30 and full<=40,string.format("and is eased up out of it in 30 to 40 steps, to %.4f (%s)",last,tostring(full)))
    end)
    case(function() -- A front eased up onto a kerb's top after a full hold comes down no faster than it went up when its ray leaves the top, and is then drawn as before.
        -- As the rest case, then the body rolls on 5 cm at 1 cm a step, its front ray off the top onto the road with the
        -- tyre about 3 cm over it, rests, rolls back to where it rested for three steps (its ray back on the top it
        -- left, held again) and on again, rests, and rolls on to a second kerb of the same height half a metre past the
        -- first, its rear hub still on the first. fd7983bc let the eased front go at LIFT_RATE once its ray left the
        -- top: the motion review's held14 dropped 4 cm a step after easing up at 5 mm a step. Back on the top while it
        -- comes down, the front is held again and keeps coming down. The second kerb, more than a tyre's radius from
        -- where the front left the first, is climbed by travel and drawn up at LIFT_RATE as before: an ease that never
        -- ended would draw it up at 5 mm a step.
        local poses,edge=from_t77(function(last)
            local out={}
            local function at(dz) out[#out+1]={com=M.add(last.com,{0,0,dz}),phi=last.phi} end
            for i=1,100 do at(0) end
            for i=1,5 do at(.01*i) end
            for i=1,8 do at(.05) end
            at(.025);at(0);at(0);at(0);at(.025)
            for i=1,47 do at(.05) end
            for i=1,60 do at(.05+.01*i) end
            return out
        end)
        local second=edge+.5
        local ground=terrain(function(_,z) if z<edge or z>=second then return T77_TOP end return 0 end)
        local steps=run(ground,poses,check,"eased up onto a kerb, then off it")
        -- The step the rest ends on, and the first step the front ray is past the first kerb's edge.
        local rest_end=at579+100
        local leave
        for k=rest_end+1,#poses do if not leave and front_of(poses[k])[3]>=edge then leave=k end end
        check(leave and leave<=rest_end+5,"the front ray leaves the top within the 5 cm roll")
        local peak=steps[rest_end].front[2]-steps[rest_end].body_front[2]
        check(peak>.15,string.format("at the end of the rest the front is drawn eased up onto the top, %.4f",peak))
        local ease=.3*h
        local last,down=peak,nil
        for k=rest_end+1,rest_end+65 do
            local up=steps[k].front[2]-steps[k].body_front[2]
            check(last-up<=ease+1e-6,string.format("step %d after the rest: drawn %.4f on %.4f, down no faster than one FIT_EASE step",k-rest_end,up,last))
            check(up<=last+1e-6,string.format("step %d after the rest: drawn %.4f on %.4f, never back up",k-rest_end,up,last))
            if not down and math.abs(up)<1e-4 then down=k-leave end
            last=up
        end
        print(string.format("MEASURE let go after a full hold: from %.4f, on the body %s steps after the ray left the top",peak,tostring(down)))
        check(down and down>=math.floor(peak/ease)-1,string.format("it comes down to the body over %s steps, no fewer than %.4f at FIT_EASE",tostring(down),peak))
        local climb
        for k=rest_end+66,#poses do if not climb and front_of(poses[k])[3]>=second then climb=k end end
        check(climb~=nil,"the front ray reaches the second kerb")
        local up=steps[climb].front[2]-steps[climb].body_front[2]
        local before=steps[climb-1].front[2]-steps[climb-1].body_front[2]
        check(math.abs(before)<1e-4 and math.abs(up-STEP_RISE)<.004,
            string.format("the second kerb is drawn up at LIFT_RATE as before: %.4f on %.4f",up,before))
    end)
    case(function() -- A rear eased up onto a kerb's top after a full hold comes down at FIT_EASE when its ray leaves the top, though the front stands on the ground and the rear does not.
        -- The rear hub falls at 0.30 m/s back over the edge of a top 30 cm deep behind the bike, its tyre 5 cm under the
        -- top's level (as the falling case below poses it), while the front tyre stands on ground of its own 5 mm under
        -- it. It rests there past FIT_HOLD, is eased up toward the top, and the body rolls on 3 cm: the rear ray finds
        -- the road 15 cm under the tyre, so the rear is off the ground and the front on it. A wheel off the ground takes
        -- the other's rise, here none; the eased rear keeps its own and comes down 5 mm a step.
        local edge=1
        local rel=M.sub(REAR,COM)
        local za=edge+.001-rel[3]
        local phi=0
        for _=1,60 do
            local z=za+rel[2]*math.sin(phi)+rel[3]*math.cos(phi)
            phi+=(z-(edge-.001))/-rel[2]
        end
        local y3=LEVEL-.05
        local y4=y3-.30*h-(rel[2]*math.cos(phi)-rel[3]*math.sin(phi)-rel[2])
        local track={}
        for k=1,3 do track[k]={com={0,y3,za},phi=0} end
        for k=4,4+55 do track[k]={com={0,y4,za},phi=phi} end
        local rest_end=#track
        for i=1,3 do track[#track+1]={com={0,y4,za+.01*i},phi=phi} end
        for i=1,40 do track[#track+1]={com={0,y4,za+.03},phi=phi} end
        local front_ground=hub(track[4].com,FRONT,phi,0)[2]-R-.005
        local ground=terrain(function(_,z)
            if z<edge and z>edge-.3 then return T77_TOP elseif z>=edge+.5 then return front_ground end
            return 0
        end)
        local what="a rear eased up onto a top behind the bike, then rolled off it"
        local steps=run(ground,posed(track,0),check,what)
        local held=math.floor(.6/h+.5)
        for k=4,3+held do check(not drawn(steps[k].shown),string.format("%s: step %d, held, is the body's",what,k)) end
        local peak=steps[rest_end].rear[2]-steps[rest_end].body_rear[2]
        check(peak>.02,string.format("%s: eased up %.4f by the end of the rest",what,peak))
        local ease=.3*h
        local last,down=peak,nil
        for k=rest_end+1,#steps do
            local up=steps[k].rear[2]-steps[k].body_rear[2]
            check(last-up<=ease+1e-6,string.format("%s: step %d after the rest, drawn %.4f on %.4f, down no faster than one FIT_EASE step",what,k-rest_end,up,last))
            if not down and math.abs(up)<1e-4 then down=k-rest_end end
            last=up
        end
        print(string.format("MEASURE rear let go after a full hold: from %.4f, on the body %s steps after the rest",peak,tostring(down)))
        check(down~=nil,what..": the rear comes down to the body")
    end)
    case(function() -- A front held beside a kerb stays held when its ray crosses a 1 cm seam on the top: the ground under it moved less than FIT_JUMP.
        local poses,edge=from_t77(function(last)
            local out={}
            for i=1,20 do out[i]={com=last.com,phi=last.phi} end
            return out
        end)
        -- The top 1 cm higher within 20 cm of the edge, under the front ray only, from the fifth step of the rest on.
        local seam=0
        local ground=terrain(function(_,z)
            if z>=edge then return 0 end
            return T77_TOP+(z>edge-.2 and seam or 0)
        end)
        local steps=run(ground,poses,check,"a seam under a held front",false,function(k) if k>=at579+4 then seam=.01 end end)
        check(front_of(poses[#poses])[3]>edge-.2,"the front ray is within the seam")
        for k=at579,at579+math.floor(.25/h+.5)-1 do
            check(not drawn(steps[k].shown),string.format("step %d of the rest, the seam under it from step 5, is the body's",k-at579+1))
        end
    end)
    case(function() -- A front held beside a kerb whose top slopes 30 degrees across it stays held as it slides along that slope: its hub moves along the ground's normal, not up, by what its gap does.
        local slope=math.rad(30)
        local poses,edge=from_t77(function(last)
            local out={}
            for i=1,3 do out[i]={com=last.com,phi=last.phi} end
            -- Then 7 cm a step across the travel and up the slope, so the front hub keeps its distance from the top.
            for i=1,5 do out[#out+1]={com=M.add(last.com,{.07*i,.07*i*math.tan(slope),0}),phi=last.phi} end
            return out
        end)
        -- Within 20 cm of the edge the top is a plane through the flat top's line x=0, rising with x; behind that, flat.
        local n=vector.create(-math.sin(slope),math.cos(slope),0)
        local ground=function(from,to,count)
            if count~=2 or from.z>=edge then return hit(from,to,0) end
            if from.z<=edge-.2 then return hit(from,to,T77_TOP) end
            local row=hit(from,to,T77_TOP+from.x*math.tan(slope))
            if row.status=="hit" then row.normal=n end
            return row
        end
        local steps=run(ground,poses,check,"a held front sliding along a sloped top")
        check(front_of(poses[#poses])[3]>edge-.2,"the front ray is on the sloped top")
        for k=at579,#steps do
            check(not drawn(steps[k].shown),string.format("step %d held, %d of them sliding along the slope, is the body's",k-at579+1,math.max(0,k-at579-3)))
        end
    end)
    case(function() -- A held front still coming down past the face 3 cm or more a step is still held: its true depth is read, not the held row's.
        -- A held row pushes from HELD_DEPTH; its ray_separation is the tyre's true depth. Read from the held row, a hub
        -- coming down more than FIT_JUMP in a step would have seen its ground come up by that much and let go.
        local poses,edge=from_t77(function(last)
            return {on_top(last.com[3]+.43*h,last.com[2]-LEVEL-.02)}
        end)
        local steps=run(kerb(T77_TOP,edge),poses,check,"coming down fast beside a kerb")
        local k=#poses
        local front,before=front_of(poses[k]),front_of(poses[k-1])
        local depth=T77_TOP-(front[2]-R)
        check(front[3]<edge and depth>.10 and depth<.24,string.format("the front ray is on the top, the tyre %.3f under it, a held row",depth))
        check(before[2]-front[2]>.03,string.format("the front hub came down %.3f in the step",before[2]-front[2]))
        check(not drawn(steps[k].shown),string.format("the drawn bike is the body's: pitch %.4f lift %s",steps[k].shown.movement_bike_pitch,
            tostring(steps[k].shown.movement_bike_lift)))
    end)
    case(function() -- A held front whose tyre comes back up over the top, then down onto it, is drawn as a landing on it.
        -- Once its tyre is no longer under the top the wheel is not beside it: coming down onto it again is a landing.
        local poses,edge=from_t77(function(last)
            local out={}
            -- Level, both tyres 2 cm over the top, then 3 cm into it, the front hub where it was across the edge.
            local z=hub(last.com,FRONT,last.phi,0)[3]-(FRONT[3]-COM[3])
            for i,y in ipairs({.02,.02,-.03}) do out[i]={com={0,LEVEL+y,z},phi=0} end
            return out
        end)
        local steps=run(kerb(T77_TOP,edge),poses,check,"back up over the top and down onto it")
        check(front_of(poses[#poses])[3]<edge,"the front ray is still over the top")
        local up=steps[#steps].front[2]-steps[#steps].body_front[2]
        check(math.abs(up-.02)<1e-3,string.format("the front, landed 3 cm into the top, is drawn up out of it as a landing: %.4f",up))
    end)
    case(function() -- A front whose tyre was 5 mm over the top's level, its ray on the road, then 3 cm into the top as the nose drops is a landing, drawn as before.
        -- The bike comes straight down, so its hub moves no way along its travel, and pitches nose down, which swings the
        -- front hub back across the edge: everything but where the tyre was the step before reads as beside the kerb.
        local edge=1
        local rel=M.sub(FRONT,COM)
        local za=edge+.004-rel[3]
        local track={}
        for k=1,3 do track[k]={com={0,LEVEL+.005,za},phi=0} end
        local phi=0
        for _=1,60 do
            local z=za+rel[2]*math.sin(phi)+rel[3]*math.cos(phi)
            phi+=(z-(edge-.004))/-rel[2]
        end
        local y=T77_TOP-.03+R-(rel[2]*math.cos(phi)-rel[3]*math.sin(phi))
        track[4]={com={0,y,za},phi=phi}
        local poses=posed(track,0)
        local steps=run(kerb(T77_TOP,edge),poses,check,"come down nose first across the edge")
        local a,b=front_of(poses[3]),front_of(poses[4])
        check(a[3]>edge and math.abs(a[2]-R-T77_TOP-.005)<1e-6,string.format("the step before, the front ray is on the road, the tyre %.4f over the top's level",a[2]-R-T77_TOP))
        check(b[3]<edge and math.abs(b[2]-R-(T77_TOP-.03))<1e-6,string.format("then on the top, the tyre %.4f into it",T77_TOP-(b[2]-R)))
        check(poses[4].velocity[3]==0 and poses[4].velocity[2]<-1,"the bike comes straight down")
        for k=1,3 do check(not drawn(steps[k].shown),"over the road, step "..k.." is the body's") end
        local up=steps[4].front[2]-steps[4].body_front[2]
        check(math.abs(up-.02)<1e-3,string.format("the front, landed from 5 mm over the top, is drawn up out of it as a landing: %.4f",up))
    end)
    case(function() -- A wheel that never stood on the top, its hub falling at 0.30 or 3 m/s as it swings back over the top's edge with its tyre 5 cm under the top, is held: faster than FIT_FALL (0.25 m/s) is falling.
        -- The bike hangs in the air beside a top 30 cm deep, both tyres 5 cm under its level, and pitches nose down so
        -- the hub swings 2 mm back across the edge; its centre of mass moves no way along the ground, so the hub moves
        -- no way along the travel. Nothing is remembered of a top neither tyre stood on: only falling holds it. At 3 m/s
        -- the other wheel, over the road, also closes on its ground 5 cm in the step, by its own fall: the ground did not
        -- come up under both wheels, so this is no level change.
        for _,row in ipairs({{"front",FRONT,.30},{"front",FRONT,3},{"rear",REAR,3}}) do
            local name,axle,speed=row[1],row[2],row[3]
            local edge=1
            local rel=M.sub(axle,COM)
            local za=edge+.001-rel[3]
            local phi=0
            for _=1,60 do
                local z=za+rel[2]*math.sin(phi)+rel[3]*math.cos(phi)
                phi+=(z-(edge-.001))/-rel[2]
            end
            local y3=LEVEL-.05
            local y4=y3-speed*h-(rel[2]*math.cos(phi)-rel[3]*math.sin(phi)-rel[2])
            local track={}
            for k=1,3 do track[k]={com={0,y3,za},phi=0} end
            track[4]={com={0,y4,za},phi=phi}
            local poses=posed(track,0)
            local ground=terrain(function(_,z) return (z<edge and z>edge-.3) and T77_TOP or 0 end)
            local what=string.format("the %s falling at %.2f m/s back over a top",name,speed)
            local steps=run(ground,poses,check,what)
            local a,b=hub(track[3].com,axle,0,0),hub(track[4].com,axle,phi,0)
            local r4=M.sub(b,poses[4].position)
            local fall=poses[4].velocity[2]-poses[4].angular_velocity[1]*r4[3]
            check(a[3]>edge and b[3]<edge and math.abs(b[2]-a[2]+speed*h)<1e-6 and math.abs(a[2]-R-(T77_TOP-.05))<1e-6,
                string.format("%s: the hub crosses back over the edge, its tyre %.4f under the top",what,T77_TOP-(b[2]-R)))
            check(math.abs(fall+speed)<.02*speed+.01 and poses[4].velocity[3]==0,
                string.format("%s: the hub falls at %.3f m/s, the bike moving no way along the ground",what,fall))
            for k=1,4 do check(not drawn(steps[k].shown),string.format("%s: step %d, the hub falling back over the top, is the body's",what,k)) end
        end
    end)
    case(function() -- A front that stood on a top, left it and comes back over it at 0.1 m/s, under FIT_FALL, is held if its tyre stood on it (within ON_GROUND, 2 cm) and the top it comes back to is within FIT_JUMP of that level.
        -- The bike stands level with the front tyre g over a top 30 cm deep, 5 cm short of its edge; in one step the
        -- front hub is 2 mm past the edge, its ray on the road; it sinks at 0.1 m/s until its tyre is 5 cm under the top's
        -- level, then pitches nose down so the hub swings 4 mm back over the top, still coming down at 0.1 m/s and moving
        -- no way along the ground. The rear hangs over the road. The last 3 cm of the top may be `lip` lower than where
        -- the tyre stood.
        local rel=M.sub(FRONT,COM)
        for _,row in ipairs({{0,0,true},{.015,0,true},{.03,0,false},{0,.02,true}}) do
            local g,lip,held=row[1],row[2],row[3]
            local edge=1
            local y=T77_TOP+g+R-rel[2]
            local track={}
            for k=1,3 do track[k]={com={0,y,edge-.05-rel[3]},phi=0} end
            local za=edge+.002-rel[3]
            while y+rel[2]-R>T77_TOP-.05 do track[#track+1]={com={0,y,za},phi=0};y-=.1*h end
            local phi=0
            for _=1,60 do
                local z=za+rel[2]*math.sin(phi)+rel[3]*math.cos(phi)
                phi+=(z-(edge-.002))/-rel[2]
            end
            local last=track[#track]
            track[#track+1]={com={0,last.com[2]-.1*h-(rel[2]*math.cos(phi)-rel[3]*math.sin(phi)-rel[2]),za},phi=phi}
            local ground=terrain(function(_,z)
                if z>=edge or z<=edge-.3 then return 0 end
                return z>edge-.03 and T77_TOP-lip or T77_TOP
            end)
            local what=string.format("a front %.3f over a top it left, coming back over it%s",g,lip>0 and string.format(", its lip %.2f lower",lip) or "")
            local poses=posed(track,0)
            local steps=run(ground,poses,check,what)
            local n=#poses
            local a,b=hub(track[n-1].com,FRONT,0,0),hub(track[n].com,FRONT,phi,0)
            check(a[3]>edge and b[3]<edge-.001 and b[3]>edge-.03 and math.abs(b[2]-a[2]+.1*h)<1e-6,
                string.format("%s: the hub comes 4 mm back over the edge at 0.1 m/s, its tyre %.4f under the top",what,T77_TOP-(b[2]-R)))
            if held then
                check(not drawn(steps[n].shown),string.format("%s: drawn on the body",what))
            else
                check(steps[n].front[2]-steps[n].body_front[2]>.01,string.format("%s: drawn up out of the top as before: %.4f",what,steps[n].front[2]-steps[n].body_front[2]))
            end
        end
    end)
    case(function() -- A level bike come straight down onto a kerb's top far from its edge, still sinking the step after it lands, is drawn up out of it as before.
        -- Its ground did not come up under it, so nothing reads it as beside a kerb, though its hubs are falling, move no
        -- way along its travel and its tyres were already under the top the step before.
        local track={}
        for k,y in ipairs({.02,.02,-.02,-.04}) do track[k]={com={0,LEVEL+y,-1},phi=0} end
        local poses=posed(track,0)
        local steps=run(kerb(T77_TOP,1),poses,check,"come straight down onto a kerb's top")
        for k,want in ipairs({0,0,.01,.03}) do
            local front,rear=steps[k].front[2]-steps[k].body_front[2],steps[k].rear[2]-steps[k].body_rear[2]
            check(math.abs(front-want)<1e-4 and math.abs(rear-want)<1e-4,
                string.format("step %d, %.2f into the top: both tyres drawn up %.4f and %.4f, as before %.2f",k,-track[k].com[2]+LEVEL,front,rear,want))
        end
    end)
    case(function() -- A held front whose ray leaves the top for the road with the tyre sunk into it is drawn up out of the road as before.
        local poses,edge=from_t77(function(last,edge)
            -- The rear still on the top, on along the travel until the front ray is on the road, the front tyre 3 cm into it.
            local along=last.com[3]
            for _=1,200 do
                along+=.005
                local up=last.com[2]-LEVEL
                for _=1,400 do
                    local e=on_top(along,up)
                    local f=hub(e.com,FRONT,e.phi,0)
                    if f[2]-R<=-.03 then
                        if f[3]>edge then return {e} end
                        break
                    end
                    up-=.0005
                end
            end
            error("no pose puts the front ray on the road 3 cm into it")
        end)
        local steps=run(kerb(T77_TOP,edge),poses,check,"off the top onto the road")
        local front=front_of(poses[#poses])
        check(front[3]>edge and front[2]-R<=-.03 and front[2]-R>-.031,string.format("the front ray is on the road, the tyre %.4f into it",R-front[2]))
        local up=steps[#steps].front[2]-steps[#steps].body_front[2]
        check(up>.015,string.format("the front is drawn up out of the road: %.4f",up))
    end)
    case(function() -- A front held beside a kerb lets go when its ray finds the top 4 cm higher, and stays held over a 2.2 cm step: more than FIT_JUMP (2.5 cm) is other ground.
        for _,row in ipairs({{.04,true},{.022,false}}) do
            local poses,edge=from_t77(function(last)
                local out={}
                for i=1,8 do out[i]={com=last.com,phi=last.phi} end
                return out
            end)
            local seam=0
            local ground=terrain(function(_,z)
                if z>=edge then return 0 end
                return T77_TOP+(z>edge-.2 and seam or 0)
            end)
            local what=string.format("a %.1f cm step under a held front",row[1]*100)
            local steps=run(ground,poses,check,what,false,function(k) if k>=at579+4 then seam=row[1] end end)
            for k=at579,at579+3 do check(not drawn(steps[k].shown),string.format("%s: step %d of the rest, held beside the kerb, is the body's",what,k-at579+1)) end
            local up=steps[at579+4].front[2]-steps[at579+4].body_front[2]
            if row[2] then
                check(math.abs(up-STEP_RISE)<.002,string.format("%s: step 5, the top higher under it, is drawn up one LIFT_RATE step: %.4f",what,up))
            else
                check(not drawn(steps[at579+4].shown),string.format("%s: step 5, the top higher under it, is still the body's: %.4f",what,up))
            end
        end
    end)
    case(function() -- A held front whose tyre comes up to 5 or 7 mm under the top, then 3 cm into it, is drawn as a landing on it: FIT_ABOVE (1 cm) is the top's edge of a hold too.
        for _,under in ipairs({.005,.007}) do
            local poses,edge=from_t77(function(last)
                local out={}
                local z=hub(last.com,FRONT,last.phi,0)[3]-(FRONT[3]-COM[3])
                for i,y in ipairs({-under,-.03}) do out[i]={com={0,LEVEL+y,z},phi=0} end
                return out
            end)
            local what=string.format("up to %d mm under the top and down into it",math.floor(under*1000+.5))
            local steps=run(kerb(T77_TOP,edge),poses,check,what)
            check(front_of(poses[#poses])[3]<edge,what..": the front ray is still over the top")
            local up=steps[#steps].front[2]-steps[#steps].body_front[2]
            check(math.abs(up-.02)<1e-3,string.format("%s: the front, 3 cm into the top, is drawn up out of it as a landing: %.4f",what,up))
        end
    end)
    case(function() -- A level bike sinking 4 cm a step into a kerb's top far from its edge is drawn up out of it as before: its gap closed by its own motion, its ground did not come up.
        local track={}
        for k,y in ipairs({.02,.02,-.015,-.055}) do track[k]={com={0,LEVEL+y,-1},phi=0} end
        local steps=run(kerb(T77_TOP,1),posed(track,0),check,"sinking 4 cm a step into a kerb's top")
        local front,rear=steps[4].front[2]-steps[4].body_front[2],steps[4].rear[2]-steps[4].body_rear[2]
        check(math.abs(front-.045)<1e-4 and math.abs(rear-.045)<1e-4,
            string.format("step 4, 5.5 cm into the top: both tyres drawn up %.4f and %.4f, as before 0.045",front,rear))
    end)
    case(function() -- A held front whose body is moved 0.20 m along the kerb in a step, at rest, is still held; moved 0.30 m it is not, unless it moves at 18 m/s: FIT_LEAP is a path its own velocity does not explain.
        for _,row in ipairs({{.20,false,0},{.30,true,0},{.30,false,.30/h}}) do
            local d,lets_go,speed=row[1],row[2],row[3]
            local poses,edge=from_t77(function(last)
                local out={}
                for i=1,4 do out[i]={com=last.com,phi=last.phi} end
                for i=5,8 do out[i]={com=M.add(last.com,{d,0,0}),phi=last.phi,velocity={i==5 and speed or 0,0,0}} end
                return out
            end)
            local what=string.format("moved %.2f m along the kerb in a step at %.0f m/s",d,speed)
            local steps=run(kerb(T77_TOP,edge),poses,check,what)
            check(not drawn(steps[at579+4].shown),what..": the step before, held beside the kerb, is the body's")
            local up=steps[at579+5].front[2]-steps[at579+5].body_front[2]
            if lets_go then
                check(math.abs(up-STEP_RISE)<.002,string.format("%s: its path starts again and it is drawn up one LIFT_RATE step: %.4f",what,up))
            else
                check(math.abs(up)<1e-6,string.format("%s: still held, the body's: %.4f",what,up))
            end
        end
    end)
    -- A level body on the road rolls a front ray off a top `top` high (z<0, the tyre on it), on `d` metres at 1 cm a step
    -- coming down to the road at 0.2 m/s, then stands with its front ray crossing the edge of a kerb `kerb` high every
    -- other step, as beside() does, sinking 0.15 m/s on its spring. The rear's ray finds ground just under its tyre all
    -- along. Returns the steps and, for each step, whether its front ray is over the kerb.
    local function foot_after(top,kerb_top,d)
        local level=R-REAR[2]+COM[2]
        local reach=FRONT[3]-COM[3]
        local track,over={},{}
        local z,y=-reach-.02,level+top
        for _=1,4 do track[#track+1]={com={0,y,z},phi=0};z+=.01 end
        local edge=d
        while z+reach<edge-.003 or y>level do
            z=math.min(z+.01,edge-.003-reach);y=math.max(level,y-.2*h)
            track[#track+1]={com={0,y,z},phi=0}
        end
        local start=#track
        for k=1,24 do
            local up=k%2==0
            track[#track+1]={com={0,level,edge-reach+(up and .003 or -.003)},phi=0,velocity={0,-.15,0}}
            over[#track]=up
        end
        local ground=function(from,to,count,i)
            if count~=2 then return hit(from,to,0) end
            if i==2 then return hit(from,to,from.y-R+.005) end
            if from.z<0 then return hit(from,to,top) end
            return hit(from,to,from.z>=edge and kerb_top or 0)
        end
        return run(ground,posed(track,0),check,string.format("a foot %.2f m after a roll-off",d)),over,start
    end
    case(function() -- A front ray crossing a kerb's foot a tyre's radius or more from where it rolled off a top of that height is drawn as before; nearer, it is drawn on the body.
        for _,row in ipairs({{.198,.198,.35,"as before"},{.198,.198,.20,"held"},{.198,.238,.20,"as before"}}) do
            local top,kerb_top,d,want=row[1],row[2],row[3],row[4]
            local what=string.format("a %.3f kerb's foot %.2f m from where its ray left a %.3f top",kerb_top,d,top)
            local steps,over,start=foot_after(top,kerb_top,d)
            local lifted,held=0,0
            for k=start+3,#steps do
                local up=steps[k].front[2]-steps[k].body_front[2]
                if over[k] then
                    if math.abs(up-STEP_RISE)<.004 then lifted+=1 elseif math.abs(up)<.001 then held+=1 end
                end
            end
            if want=="held" then
                check(held>=10 and lifted==0,string.format("%s: drawn on the body on the steps its ray is over the kerb: %d held, %d lifted",what,held,lifted))
            else
                check(lifted>=10 and held==0,string.format("%s: drawn up 5 cm on the steps its ray is over the kerb, as before: %d lifted, %d held",what,lifted,held))
            end
        end
    end)
    case(function() -- A front that left a top and never touched down since is still beside it within a tyre's radius of where it was last held there, and no further.
        -- The front tyre stands on a 19.8 cm top, its hub 1 cm short of the edge; the hub passes the edge and sinks at
        -- 0.2 m/s while it slides 0.2 m along the kerb, until its tyre is 5 cm under the top; it swings 1 cm back over
        -- the top falling at 0.5 m/s (held, the hub's last place held beside the top), and out again; then it rolls on,
        -- its tyre 14 cm over the road and touching nothing, to a second kerb of the same height d past the first,
        -- where its ray crosses that kerb's foot every other step, the hub coming down at 0.15 m/s and moving no way
        -- along the ground (as foot_after poses it). From where its tyre left the top the foot is more than a tyre's
        -- radius away; from where it was last held, d. Landed on the road first, its tyre has touched down since it
        -- left: it is judged by its travel again, and crossing the foot rolling forward it is drawn up as before.
        -- Come down to hover over the road, its tyre 3 cm over it is still away (ON_GROUND is 2 cm), 1.5 cm over it has
        -- touched down; with the ray finding nothing over the road (a drop past its reach) it is still away. Landed,
        -- then up off the road again and swung back over the top a second time, falling (held), it has touched down
        -- since it left: where it was held that second time does not keep the top remembered.
        local rel=M.sub(FRONT,COM)
        local top=T77_TOP
        for _,row in ipairs({{.20,"held"},{.35,"as before"},{.20,"as before",0},{.20,"held",.03},{.20,"as before",.015},
            {.20,"held",nil,true},{.20,"as before",0,false,true}}) do
            local d,want,land,miss,bounce=row[1],row[2],row[3],row[4],row[5]
            local track,over={},{}
            local function at(x,y,z,velocity) track[#track+1]={com={x-rel[1],y-rel[2],z-rel[3]},phi=0,velocity=velocity} end
            local y=top+R
            for k=1,4 do at(0,y,-.05+.01*k) end
            local x=0
            while y-R>top-.05 do y-=.2*h;x=math.min(.2,x+.01);at(x,y,.005) end
            while x<.2 do x=math.min(.2,x+.01);at(x,y,.005) end
            y-=.5*h;at(x,y,-.005,{0,-.5,0})
            local flick=#track
            at(x,y,.005)
            local z=.005
            if land then while y>R+land do y=math.max(R+land,y-.2*h);at(x,y,z) end end
            if bounce then
                while y<R+.05 do y=math.min(R+.05,y+.2*h);at(x,y,z) end
                y-=.5*h;at(x,y,-.005,{0,-.5,0})
                flick=#track
                at(x,y,.005)
            end
            while z<d-.003 do z=math.min(d-.003,z+.01);at(x,y,z) end
            local start=#track
            for k=1,24 do
                local up=k%2==0
                at(x,y,d+(up and .003 or -.003),land~=0 and {0,-.15,0} or nil)
                over[#track]=up
            end
            local ground=function(from,to,count,i)
                if count~=2 then return hit(from,to,0) end
                if i==2 then return hit(from,to,from.y-R+.005) end
                if from.z<0 then return hit(from,to,top) end
                if from.z<d and miss then return {status="clear"} end
                return hit(from,to,from.z>=d and top or 0)
            end
            local how=bounce and "landed, bounced and held again" or land==0 and "landed on the road" or land and string.format("hovering %.3f over the road",land) or miss and "away over a drop" or "away"
            local what=string.format("a front %s from a top, last held 0.2 m along it, a kerb's foot %.2f m on",how,d)
            local steps=run(ground,posed(track,0),check,what)
            check(not drawn(steps[flick].shown),what..": swung back over the top it left, falling, it is held")
            -- ride_runtime.lua's ON_GROUND, 2 cm: no step's tyre is within it of the ground under its hub.
            for k=5,(land==0 or land==.015 or miss or bounce) and 0 or #steps do
                local hz=track[k].com[3]+rel[3]
                local gap=steps[k].body_front[2]-((hz<0 or hz>=d) and top or 0)
                check(math.abs(gap)>.02,string.format("%s: step %d, the tyre touches nothing: %.4f",what,k,gap))
            end
            local lifted,held=0,0
            for k=start+1,#steps do
                local up=steps[k].front[2]-steps[k].body_front[2]
                if over[k] then
                    if up>.02 then lifted+=1 elseif math.abs(up)<.001 then held+=1 end
                end
            end
            if want=="held" then
                check(held==12 and lifted==0,string.format("%s: within a tyre's radius of where it was held, drawn on the body over the kerb: %d held, %d lifted",what,held,lifted))
            else
                check(lifted==12 and held==0,string.format("%s: past a tyre's radius from where it was held, drawn up as before: %d lifted, %d held",what,lifted,held))
            end
        end
    end)
    print("LAND_DIGESTS "..table.concat(digests," "))
    check(#digests==20,"20 rides are pinned: "..#digests)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
