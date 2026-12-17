-- How the bike rides, on the real ForceStage and kernel with the two-step command delay and InFlight.fold Ride uses.
-- Constructed terrain, wheel rays as Ride casts them, no native collision and no game. These are model numbers.
local Stage=require("./force_stage")
local Forces=require("./forces")
local InFlight=require("./ride_inflight")
local World=require("./sim_world")
local G=require("./bike_geometry")
local M=require("./force_math")
local T={}
local h=Forces.native_seconds
local gravity={0,-9.8,0}
local R=G.wheel_radius
local PROBE=.75
local Ground={}
function Ground.plane(rise_x,rise_z)
    return {height=function(x,z) return x*rise_x+z*rise_z end,grad=function() return rise_x,rise_z end}
end
-- The surface twists about the line of travel, so a bike going +z at x=0 keeps its height and meets a side slope.
function Ground.twist(angle,from,length)
    local k=math.tan(angle)
    local function bank(z) local u=math.clamp((z-from)/length,0,1);return k*u*u*(3-2*u) end
    local function slope(z)
        local u=(z-from)/length
        if u<=0 or u>=1 then return 0 end
        return k*6*u*(1-u)/length
    end
    return {height=function(x,z) return x*bank(z) end,grad=function(x,z) return bank(z),x*slope(z) end}
end
-- A smooth bump across the road, this high, from z=at for length metres.
function Ground.bump(at,height,length)
    local function u(z) return (z-at)/length end
    return {height=function(x,z) local s=u(z);if s<=0 or s>=1 then return 0 end;return height*.5*(1-math.cos(2*math.pi*s)) end,
        grad=function(x,z) local s=u(z);if s<=0 or s>=1 then return 0,0 end;return 0,height*math.pi*math.sin(2*math.pi*s)/length end}
end
-- A kicker across the road from z=at: a face this steep up to a deck this high, curved into at its foot and over at
-- its lip along blend metres.
function Ground.kicker(at,angle,blend,top)
    local k=math.tan(angle)
    local lip=at+top/k
    local function height(z)
        if z<=at then return 0 end
        if z<=at+blend then return k*(z-at)^2/(2*blend) end
        if z<=lip then return k*(z-at-blend/2) end
        if z<=lip+blend then local d=z-lip;return k*(lip-at-blend/2)+k*d-k*d*d/(2*blend) end
        return k*(lip-at-blend/2)+k*blend/2
    end
    local function slope(z)
        if z<=at or z>=lip+blend then return 0 end
        if z<=at+blend then return k*(z-at)/blend end
        if z<=lip then return k end
        return k*(1-(z-lip)/blend)
    end
    return {height=function(x,z) return height(z) end,grad=function(x,z) return 0,slope(z) end}
end
-- A kerb ramp across the road from z=at: a smooth step this high over length metres.
function Ground.rise(at,high,length)
    local function height(z) local u=math.clamp((z-at)/length,0,1);return high*u*u*(3-2*u) end
    local function slope(z) local u=(z-at)/length;if u<=0 or u>=1 then return 0 end;return high*6*u*(1-u)/length end
    return {height=function(x,z) return height(z) end,grad=function(x,z) return 0,slope(z) end}
end
local function turned(yaw) return {0,math.sin(yaw/2),0,math.cos(yaw/2)} end
local function place(ground,speed,yaw)
    local body,wheels=Forces.proposed_body(),Forces.proposed_wheels()
    local dx,dz=ground.grad(0,0)
    local n=M.unit({-dx,1,-dz})
    local q=turned(yaw or 0)
    local forward=M.turn(q,{0,0,1})
    local along=M.unit(M.sub(forward,M.mul(n,M.dot(forward,n))))
    local up=n
    local left=M.cross(up,along)
    -- The quaternion of the frame (left,up,along).
    local m00,m01,m02,m10,m11,m12,m20,m21,m22=left[1],up[1],along[1],left[2],up[2],along[2],left[3],up[3],along[3]
    local s=math.sqrt(math.max(0,1+m00+m11+m22))*2
    body.orientation=M.normalized({(m21-m12)/s,(m02-m20)/s,(m10-m01)/s,s/4})
    local lift=-math.huge
    for _,axle in ipairs({G.front_axle,G.rear_axle}) do
        local o=M.turn(body.orientation,M.sub(axle,G.com))
        lift=math.max(lift,ground.height(o[1],o[3])+R/n[2]-o[2])
    end
    body.center_of_mass={0,lift,0}
    body.linear_velocity=M.mul(along,speed)
    for _,wheel in ipairs(wheels) do wheel.angular_speed=speed/wheel.radius end
    return body,wheels
end
local function contacts(ground,body,steer)
    local q=M.normalized(body.orientation)
    local forward=M.turn(q,{0,0,1})
    local samples={}
    for i,axle in ipairs({G.front_axle_at(G,steer) or G.front_axle,G.rear_axle}) do
        local center=M.add(body.center_of_mass,M.turn(q,M.sub(axle,G.com)))
        local y=ground.height(center[1],center[3])
        if y>center[2] or y<center[2]-(R+PROBE) then samples[i]={contact={status="clear"}}
        else
            local dx,dz=ground.grad(center[1],center[3])
            local point={center[1],y,center[3]}
            local basis=M.basis(M.unit({-dx,1,-dz}),forward)
            local separation=basis and M.dot(M.sub(center,point),basis.normal)-R
            if basis and separation>=-.10 then
                samples[i]={contact={status="hit",point=point,normal=basis.normal,forward=basis.forward,surface_velocity={0,0,0}},
                    separation=separation,wheel_center=M.copy(center),wheel_radius=R,verified_plane=false,balance_normal_available=false}
            else samples[i]={contact={status="clear"}} end
        end
    end
    return samples
end
local function tilt_of(body)
    return math.deg(math.acos(math.clamp(M.turn(M.normalized(body.orientation),{0,1,0})[2],-1,1)))
end
-- ride.steps, and ride.controls(step,body,folded,forecast) -> {pedal,steer,brake,hop,manual,nose,nose_held}, from the
-- measured body and the forecast body and wheel rays the stage previews with. hop is true for a full hop (R3) or a
-- flick's strength, .25 to 1. ride.pitch starts the
-- bike that many degrees nose up on its rear wheel, or nose down on its front wheel when it is negative, and ride.lift
-- raises it that far. ride.push(step,body,command) may return a force sent with the command, as Ride's car stop adds
-- one. Returns the peaks, and calls ride.each(step,body,out,wheels,samples) with the wheel rays this step's command
-- was made from.
local function run(ride)
    local stage=Stage.new()
    local body,wheels=place(ride.ground or Ground.plane(0,0),ride.speed or 0,ride.yaw)
    if ride.pitch then
        local a=-math.rad(ride.pitch)
        body.orientation={math.sin(a/2),0,0,math.cos(a/2)}
        local axle=M.turn(body.orientation,M.sub(ride.pitch>=0 and G.rear_axle or G.front_axle,G.com))
        body.center_of_mass={0,R-axle[2]-.005,0}
    end
    if ride.roll then
        local a=math.rad(ride.roll)
        body.orientation={0,0,math.sin(a/2),math.cos(a/2)}
        local axle=M.turn(body.orientation,M.sub(G.rear_axle,G.com))
        body.center_of_mass={0,R-axle[2]-.005,0}
    end
    if ride.roll_rate then body.angular_velocity={0,0,ride.roll_rate} end
    if ride.lift then body.center_of_mass={body.center_of_mass[1],body.center_of_mass[2]+ride.lift,body.center_of_mass[3]} end
    local previous
    local angle,hop_id=0,0
    local peak={tilt=0,speed=0,refused=0,slip=0,height=0,torque=0}
    local start=body.center_of_mass[2]
    for step=1,ride.steps do
        local samples=contacts(ride.ground or Ground.plane(0,0),body,angle)
        local inflight={}
        if previous then inflight[1]={age=1,force=previous.force,torque=previous.torque,
            impulse=previous.hop_applied and previous.hop_impulse or nil,impulse_id=previous.hop_applied and previous.hop_event_id or nil} end
        local folded,forecast=body,samples
        if not ride.immediate then
            folded,forecast=InFlight.fold(h,gravity,inflight,body,samples)
            assert(folded,"the forecast stays bounded")
        end
        local want=ride.controls and ride.controls(step,body,folded,forecast) or {}
        local input={pedal=want.pedal or 0,steer=want.steer or 0,brake=want.brake or 0}
        input.manual_unassisted=want.manual_unassisted
        if want.hop_kind then input.hop_kind=want.hop_kind end
        if want.hop and want.hop_side then input.hop_side=want.hop_side end
        if want.hop then hop_id+=1;input.hop_event_id=hop_id;input.hop_strength=type(want.hop)=="number" and want.hop or 1 end
        -- Mapping's flag for an early or landing hop (forces.lua, the hop block's give-back), sent with a hop only.
        if want.hop and want.give_back then input.hop_give_back=true end
        if want.manual or want.nose then
            -- As Mapping sends them: only while a wheel is on the ground, and whether the stick holds one either way.
            local grounded=false
            for i=1,2 do grounded=grounded or samples[i].contact.status=="hit" and Forces.eligible_support(body,samples[i],.005,.10) end
            if want.manual then
                input.manual=grounded and want.manual or 0
                input.manual_held=want.manual>0
            end
            if want.nose then
                input.nose_manual=grounded and want.nose or 0
                input.nose_manual_held=want.nose_held==nil and want.nose>0 or want.nose_held==true
            end
        end
        if ride.hitch and ride.hitch(step) then stage:invalidate_continuity() end
        local out,candidate=stage:preview(h,folded,wheels,forecast,input)
        local command
        if out.valid then
            stage:_adopt(candidate)
            wheels=out.wheels;angle=out.front_steer_angle;command=out
        else peak.refused+=1;peak.first_issue=peak.first_issue or out.issue;stage:invalidate_continuity() end
        -- A command shows in the sample two steps after the one it was made from.
        if ride.immediate and command then body=World.integrate(body,command,gravity,h)
        elseif previous then body=World.integrate(body,previous,gravity,h)
        else
            body=M.copy(body)
            body.linear_velocity=M.add(body.linear_velocity,M.mul(gravity,h))
            body.center_of_mass=M.add(body.center_of_mass,M.mul(body.linear_velocity,h))
        end
        previous=command
        if command and ride.push then
            local push=ride.push(step,body,command)
            if push then previous=M.copy(command);previous.force=M.add(previous.force,push) end
        end
        if command then peak.torque=math.max(peak.torque,M.length(command.torque)) end
        local flat=math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2)
        local forward=M.turn(M.normalized(body.orientation),{0,0,1})
        if flat>1 then
            local dot=(forward[1]*body.linear_velocity[1]+forward[3]*body.linear_velocity[3])/(flat*math.sqrt(forward[1]^2+forward[3]^2))
            peak.slip=math.max(peak.slip,math.deg(math.acos(math.clamp(dot,-1,1))))
        end
        peak.tilt=math.max(peak.tilt,tilt_of(body));peak.speed=math.max(peak.speed,flat)
        peak.height=math.max(peak.height,body.center_of_mass[2]-start)
        if ride.each then ride.each(step,body,out,wheels,samples) end
    end
    peak.body,peak.wheels=body,wheels
    return peak
end
function T.run()
    local n,cases=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(body) cases+=1;body() end
    case(function() -- Top speed is drag meeting the fading pedal, and the rider coasts through the top of it.
        -- With the command applied at once: the rigid fixture bounces a wheel on the delayed one, which the game does not.
        local changes,last,lowest,highest,pedaled=0,nil,math.huge,0,0
        run({steps=1500,immediate=true,controls=function() return {pedal=1} end,each=function(step,body,out)
            check(out.valid and out.brake_impulse[1]==0 and out.brake_impulse[2]==0,"nothing brakes a bike holding its top speed")
            if step>360 then
                local speed=M.length(body.linear_velocity)
                lowest=math.min(lowest,speed);highest=math.max(highest,speed)
                if out.pedaling then pedaled+=1 end
                if last~=nil and last~=out.pedaling then changes+=1 end
                last=out.pedaling
            end
        end})
        check(lowest>=7 and highest<=7.75,string.format("the cruise holds its band: %.2f to %.2f",lowest,highest))
        check(pedaled>0 and pedaled<1140,"the rider pedals and coasts in turn at the top")
        check(changes>=2 and changes<=19,"the cranks start and stop less than once a second: "..changes)
    end)
    case(function() -- Weaving gently at the top speed, the rider does not start and stop the cranks every half turn.
        -- Pedal held for 30 s from 7.4 m/s, the stick flipped every 1.5 s, counted after 8 s. The weave swings the rear
        -- wheel's speed through the whole band, and with stick .5 the rider pedalled .6 s and coasted .9 s, 29 changes
        -- in 22 s (1.32 a second), and as many with stick .7. With the least coast of 2 s, 14 for both (.64 a second),
        -- pedalling about 1 s each time, as a straight cruise does.
        for _,stick in ipairs({.5,.7}) do
            local changes,last,counted,lowest,highest=0,nil,0,math.huge,0
            run({steps=1800,speed=7.4,controls=function(step)
                return {pedal=1,steer=step<=30 and 0 or (math.floor((step-31)/90)%2==0 and stick or -stick)}
            end,each=function(step,body,out)
                if step>480 then
                    counted+=1
                    if last~=nil and last~=out.pedaling then changes+=1 end
                    last=out.pedaling
                    local speed=math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2)
                    lowest=math.min(lowest,speed);highest=math.max(highest,speed)
                end
            end})
            check(changes>=2 and changes<counted*h,string.format("stick %.1f: %d changes in %.0f s",stick,changes,counted*h))
            check(lowest>=6.9 and highest<=7.75,string.format("and the speed keeps to the band: %.2f to %.2f",lowest,highest))
        end
    end)
    case(function() -- A brake, a manual or a climb ends the least coast: with A held the rider pedals once under the band.
        -- Cruising with A held from 7.4 m/s, at eight points of the pedal and coast cycle. With the least coast kept
        -- through them, up 3, 6 and 10% the rider pedalled again only at 6.85, 6.69 and 6.66 m/s (1.68, 1.45 and
        -- 1.07 s after the foot), let go of B after .2 s at 7.18 m/s or less they waited up to 1.73 s, and after a .5 s
        -- manual up to 1.55 s. Ended by them: 7.17, 7.13 and 7.05 m/s (.97, .80 and .63 s), .07 s and .33 s.
        local function flat(body) return math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2) end
        local resume=Forces.tuning().pedal_resume_speed
        local function climb(at,grade)
            local blend=4
            return {height=function(x,z) if z<=at then return 0 end if z<=at+blend then return grade*(z-at)^2/(2*blend) end return grade*(z-at-blend/2) end,
                grad=function(x,z) if z<=at then return 0,0 end if z<=at+blend then return 0,grade*(z-at)/blend end return 0,grade end}
        end
        for _,grade in ipairs({.03,.06,.1}) do
            local longest,lowest=0,math.huge
            for k=0,7 do
                local at=30+k*3.3
                local started,first,v_first
                run({steps=600,speed=7.4,immediate=true,ground=climb(at,grade),controls=function() return {pedal=1} end,each=function(step,body,out)
                    if not started and body.center_of_mass[3]>=at then started=step end
                    if started and not first and out.pedaling then first=step v_first=flat(body) end
                end})
                check(started~=nil and first~=nil,"the bike reaches the climb and pedals up it")
                longest=math.max(longest,(first-started)*h) lowest=math.min(lowest,v_first)
            end
            check(longest<=1 and lowest>=7,string.format("up %.0f%%: pedals again within %.2f s of the foot, at %.2f m/s or more",grade*100,longest,lowest))
        end
        local longest,top=0,0
        for k=0,7 do
            local from=200+k*13
            local released,first,v
            run({steps=from+150,speed=7.4,immediate=true,controls=function(step) return {pedal=1,brake=(step>from and step<=from+12) and 1 or 0} end,
                each=function(step,body,out)
                    if step==from+12 then released=step v=flat(body) end
                    if released and step>released and not first and out.pedaling then first=step end
                end})
            check(first~=nil,"A held pedals again after B")
            longest=math.max(longest,(first-released)*h) top=math.max(top,v)
        end
        check(longest<=.1 and top<resume,string.format("B for .2 s: let go at %.2f m/s at most, pedals within %.2f s",top,longest))
        longest=0
        for k=0,7 do
            local from=200+k*13
            local first
            run({steps=from+150,speed=7.4,controls=function(step) return {pedal=1,manual=(step>from and step<=from+30) and .5 or nil} end,
                each=function(step,body,out) if step>from+30 and not first and out.pedaling then first=step end end})
            check(first~=nil,"A held pedals again after a manual")
            longest=math.max(longest,(first-from-30)*h)
        end
        check(longest<=.6,string.format("a .5 s manual: pedals within %.2f s of letting go",longest))
    end)
    case(function() -- A coast slows by itself, and speed from a hill is not taken away on the flat.
        local coast=run({steps=600,speed=7.4})
        local speed=M.length(coast.body.linear_velocity)
        check(speed<6.3 and speed>5,"a coast from top speed loses about a quarter in 10 s: "..speed)
        local fast=run({steps=60,speed=12})
        check(M.length(fast.body.linear_velocity)>11.3,"nothing brakes a fast bike that is not asked to")
        local long=run({steps=2400,speed=.8})
        check(math.abs(long.body.linear_velocity[3])<.01,"a coast ends at rest, and does not roll back")
    end)
    case(function() -- Weaving does not make speed: the lean the rider throws is paid from the bike's speed.
        -- 20 s coasting, the stick flipped from side to side after half a second. Before the balance couple's work was
        -- paid from the speed, full lock flipped every second from 7.5 m/s ended at 6.80 m/s and every 0.75 s at 5.03,
        -- where a straight coast ended at 3.96; paid, both ended at 2.39. Stick 0.7 every 0.6 s from 6 m/s ended at 2.27
        -- (2.21 before, 3.08 straight), and stick 0.4 from 5 m/s at 2.17 (2.09 before, 2.43 straight). Measured again
        -- before the lean came to give back only what it owed, they ended at 2.37, 2.36, 2.24 and 2.16, and now at
        -- 2.37, 2.35, 1.93 and 2.01: the quicker weaves lose more.
        local function flat(body) return math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2) end
        local straight={}
        local function coast(speed,stick,every)
            return flat(run({steps=1200,speed=speed,controls=function(step)
                if step<=30 or stick==0 then return {steer=0,pedal=0} end
                return {steer=math.floor((step-31)/every)%2==0 and stick or -stick,pedal=0}
            end}).body)
        end
        for _,weave in ipairs({{speed=6,stick=.7,every=36},{speed=7.5,stick=1,every=60},{speed=7.5,stick=1,every=45},{speed=5,stick=.4,every=36}}) do
            straight[weave.speed]=straight[weave.speed] or coast(weave.speed,0,1)
            local weaving=coast(weave.speed,weave.stick,weave.every)
            check(weaving<=straight[weave.speed],string.format("stick %.1f flipped every %.2f s from %.1f m/s coasts to %.2f m/s, a straight coast to %.2f",
                weave.stick,weave.every*h,weave.speed,weaving,straight[weave.speed]))
        end
        -- Pedalling with the stick flipped, the replay that once passed the band's top, still stops there. It reached
        -- 7.68, 7.71 and 7.75 m/s before, and 7.65, 7.70 and 7.70 now.
        for _,flip in ipairs({{stick=1,every=60},{stick=.7,every=36},{stick=1,every=45}}) do
            local fastest=0
            run({steps=1800,speed=2.9,controls=function(step)
                return {steer=step<=120 and 0 or (math.floor((step-121)/flip.every)%2==0 and flip.stick or -flip.stick),pedal=1}
            end,each=function(step,body)
                local f=M.turn(M.normalized(body.orientation),{0,0,1}) local across=math.sqrt(f[1]^2+f[3]^2)
                fastest=math.max(fastest,math.abs(body.linear_velocity[1]*f[1]+body.linear_velocity[3]*f[3])/across)
            end})
            check(fastest<=7.75,string.format("pedalled with stick %.1f flipped every %.2f s, the bike tops out at %.2f m/s",flip.stick,flip.every*h,fastest))
        end
    end)
    case(function() -- A knock from the side does not push the bike on: the lean gives back only what it took.
        -- Coasting straight, a knock about the roll axis, then 2 s more, its speed along its heading. When the couple's
        -- catch was given back in full it sent the bike on faster than it was going: 2.5 rad/s at 1.2 m/s by .23 m/s,
        -- at 1.6 by .23 and at 3 by .12. Owing only what the couple took, a knock three seconds after 6 s of weaving at
        -- 6 m/s still did, by .08, until a lean that has stopped moving owed nothing. Now none goes faster than at the
        -- knock: the most is .004 m/s slower, rolling resistance's.
        local function along(body)
            local f=M.turn(M.normalized(body.orientation),{0,0,1})
            return (f[1]*body.linear_velocity[1]+f[3]*body.linear_velocity[3])/math.sqrt(f[1]^2+f[3]^2)
        end
        local function knocked(speed,at,rate,steer)
            local start,most=nil,-math.huge
            run({steps=at+120,speed=speed,controls=function(step,body)
                if step==at then
                    start=along(body)
                    local f=M.turn(M.normalized(body.orientation),{0,0,1})
                    body.angular_velocity=M.add(body.angular_velocity,M.mul(M.unit({f[1],0,f[3]}),rate))
                end
                return {steer=steer and steer(step) or 0}
            end,each=function(step,body) if start and step>at then most=math.max(most,along(body)-start) end end})
            return most
        end
        for _,speed in ipairs({.8,1.2,1.6,2,3}) do for _,rate in ipairs({2,2.5,3,-2.5}) do
            local gain=knocked(speed,3,rate)
            check(gain<=.001,string.format("a %.1f rad/s knock at %.1f m/s gains %+.3f m/s",rate,speed,gain))
        end end
        local gain=knocked(6,540,2.5,function(step) return step>30 and step<=360 and (math.floor((step-31)/36)%2==0 and .7 or -.7) or 0 end)
        check(gain<=.001,string.format("a knock 3 s after a weave gains %+.3f m/s",gain))
    end)
    case(function() -- Manuals, nose manuals and a landing's first steps keep their own laws: the lean is not paid there.
        -- The steps on both wheels are the ones that matter: a manual's first, a nose manual's first two and the landing's
        -- one step of recovery were paid before they were left out, and the weave around them still is.
        local function weave(step) return step>30 and (math.floor(step/30)%2==0 and .7 or -.7) or 0 end
        local function count(ride,state)
            local held,paid,two=0,0,0
            run({steps=ride.steps,speed=ride.speed,lift=ride.lift,controls=ride.controls,each=function(step,body,out)
                if out.valid and state(out) then held+=1 if out.balance_work~=0 then paid+=1 end
                elseif out.valid and out.balance_support_mask==3 and out.balance_work~=0 then two+=1 end
            end})
            return held,paid,two
        end
        local held,paid,two=count({steps=240,speed=5,controls=function(step) return {steer=weave(step),manual=step>90 and step<=180 and 1 or 0} end},
            function(out) return out.manual_active end)
        check(held>0 and paid==0 and two>0,string.format("a steered manual: %d steps, %d paid; %d paid on two wheels",held,paid,two))
        held,paid,two=count({steps=240,speed=5,controls=function(step) return {steer=weave(step),nose=step>90 and step<=180 and .5 or 0} end},
            function(out) return out.nose_manual_active end)
        check(held>0 and paid==0 and two>0,string.format("a steered nose manual: %d steps, %d paid; %d paid on two wheels",held,paid,two))
        held,paid,two=count({steps=120,speed=5,lift=.3,controls=function() return {steer=-1} end},function(out) return out.landing_recovery_mask~=0 end)
        check(held>0 and paid==0 and two>0,string.format("a steered landing: %d steps, %d paid; %d paid on two wheels",held,paid,two))
    end)
    case(function() -- Corners: tighter than the old 11 m at speed, leaned as far as the speed asks.
        -- The radius breathes with the pedal, 8.18 to 9.52 m from 5 to 10 s, so its mean there is held, 8.82 m. One step
        -- at 7 s was, and read 9.19, then 9.22 once the lean gave back only what it owed with the mean unchanged.
        local radius,lean,samples=0,0,0
        run({steps=600,speed=7.4,controls=function(step) return {steer=-1,pedal=1} end,each=function(step,body,out)
            if step>=300 then
                local v=M.length(body.linear_velocity)
                radius+=v/math.abs(body.angular_velocity[2]);lean+=tilt_of(body);samples+=1
            end
        end})
        radius/=samples;lean/=samples
        check(radius<9.2 and radius>8,"radius at top speed: "..radius)
        check(lean>21 and lean<30,"lean at top speed: "..lean)
    end)
    case(function() -- Rocking the stick, the test the leaner tuning fell over on.
        for _,slope in ipairs({0,math.tan(math.rad(12))}) do
            for _,rock in ipairs({{speed=5,stick=.7,every=50},{speed=2,stick=1,every=40}}) do
                local peak=run({steps=1200,speed=rock.speed,ground=Ground.plane(slope,0),controls=function(step,body)
                    local speed=M.length(body.linear_velocity)
                    return {steer=math.floor(step/rock.every)%2==0 and rock.stick or -rock.stick,pedal=speed<rock.speed and 1 or 0}
                end})
                check(peak.tilt<40 and peak.refused==0,"rocked at "..rock.speed.." m/s peaks at "..peak.tilt)
            end
        end
    end)
    case(function() -- The landing cushion cannot throw a bike over: hops with the stick held, the 59.7 degree stop's likely cause.
        for _,speed in ipairs({3,5,7.4}) do
            for _,stick in ipairs({.3,.5,1}) do
                local peak=run({steps=240,speed=speed,controls=function(step)
                    return {steer=-stick,pedal=1,hop=step==60}
                end})
                check(peak.tilt<42,string.format("hop at %.1f m/s, stick %.1f, peaks at %.1f",speed,stick,peak.tilt))
                -- A full hop rises .61 m; leaned into the held stick its centre of mass rises .53 to .60 (.99 m hop: over .8).
                check(peak.height>.5,"the hop still rises: "..peak.height)
            end
        end
        local leaned=Forces.proposed_body()
        leaned.orientation={0,0,math.sin(.2),math.cos(.2)}
        leaned.center_of_mass={0,1,0}
        leaned.linear_velocity={0,-3,0}
        local landing=Forces.controls({contact_compliance_available=true,landing_contact_compliance_selected=true})
        local out=Forces.new():preview(h,leaned,Forces.proposed_wheels(),contacts(Ground.plane(0,0),leaned,0),landing)
        check(out.valid and out.landing_approach_mask~=0 and out.approach_normal_force[1]>1000,"a leaned bike is braked on the way down")
        local forward=M.turn(M.normalized(leaned.orientation),{0,0,1})
        check(math.abs(M.dot(out.contact_torque,forward))<1,"and that brake has no lever to roll it with: "..M.dot(out.contact_torque,forward))
        local drop=place(Ground.plane(0,0),0)
        drop.center_of_mass={0,drop.center_of_mass[2]+.03,0}
        drop.linear_velocity={0,-9,0}
        local catch=Stage.new():preview(h,drop,Forces.proposed_wheels(),contacts(Ground.plane(0,0),drop,0),{})
        check(catch.valid and M.length(catch.force)>6001 and M.length(catch.force)<=12000.001,
            "a big drop gets more than a rolling step may send: "..M.length(catch.force))
        leaned.center_of_mass={0,.85,0}
        out=Forces.new():preview(h,leaned,Forces.proposed_wheels(),contacts(Ground.plane(0,0),leaned,0),landing)
        check(out.valid and out.landing_recovery_mask~=0 and math.abs(M.dot(out.contact_torque,forward))<600,
            "nor does the first hard step of a touchdown: "..M.dot(out.contact_torque,forward))
    end)
    case(function() -- Acquiring load on a bank cannot discard an impact while the tyres are still compressed.
        local ground=Ground.plane(math.tan(math.rad(31.45)),0)
        local normal=M.unit({-math.tan(math.rad(31.45)),1,0})
        local body,wheels=place(ground,0)
        body.center_of_mass=M.sub(body.center_of_mass,M.mul(normal,.02))
        body.linear_velocity=M.mul(normal,-.6)
        local landing=Forces.controls({contact_compliance_available=true,landing_contact_compliance_selected=true})
        local kernel=Forces.new()
        local samples=contacts(ground,body,0)
        check(samples[1].contact.status=="hit" and samples[2].contact.status=="hit"
            and M.dot(samples[1].contact.normal,samples[2].contact.normal)>1-1e-10,"two current measurements agree on the bank")
        local first=kernel:step(h,body,wheels,samples,landing)
        check(first.valid and first.landing_recovery_mask==3 and first.compliant_normal_mask==3
            and first.normal_load[1]>0 and first.normal_load[2]>0,"the first bank impact admits compliance and loads both tyres")
        body.linear_velocity=M.mul(normal,-.2)
        local second=kernel:step(h,body,wheels,contacts(ground,body,0),landing)
        check(second.valid and second.landing_recovery_mask==3 and second.compliant_normal_mask==3,
            "the newly loaded bank keeps its impact law while still compressed")
        -- Once the existing compression envelope is recovered, the ordinary steep-bank law resumes.
        body.center_of_mass=M.add(body.center_of_mass,M.mul(normal,.015))
        body.linear_velocity={0,0,0}
        local releasing=kernel:step(h,body,wheels,contacts(ground,body,0),landing)
        local released=kernel:step(h,body,wheels,contacts(ground,body,0),landing)
        check(releasing.valid and releasing.landing_recovery_mask==0 and released.valid
            and released.landing_recovery_mask==0 and released.compliant_normal_mask==0,"settled compression ends bank impact retention")
        for _,reset in ipairs({"clear","reset","moving","manual","nose"}) do
            local fresh=Forces.new()
            body.center_of_mass=M.sub(body.center_of_mass,M.mul(normal,.015))
            body.linear_velocity=M.mul(normal,-.6)
            local impact=fresh:step(h,body,wheels,contacts(ground,body,0),landing)
            check(impact.valid and impact.landing_recovery_mask==3,reset..": impact history is first admitted")
            if reset=="clear" then
                local cleared=fresh:step(h,body,wheels,{{contact={status="clear"}},{contact={status="clear"}}},landing)
                check(cleared.valid and cleared.landing_recovery_mask==0,"clear measurements end the prior impact")
            elseif reset=="moving" then
                local moving=contacts(ground,body,0)
                for _,s in ipairs(moving) do s.contact.surface_velocity={0,0,.01} end
                local changed=fresh:step(h,body,wheels,moving,landing)
                check(changed.valid and changed.landing_recovery_mask==0 and changed.compliant_normal_mask==0,
                    "current moving-surface evidence ends the stationary impact law")
            elseif reset=="manual" or reset=="nose" then
                local controls=M.copy(landing)
                controls[reset=="manual" and "manual" or "nose_manual"]=.75
                local changed=fresh:step(h,body,wheels,contacts(ground,body,0),controls)
                check(changed.valid and changed.landing_recovery_mask==0 and changed.compliant_normal_mask==0,
                    reset..": wheel balance keeps its own contact law")
            else fresh:reset() end
            body.linear_velocity=M.mul(normal,-.2)
            local initial=fresh:step(h,body,wheels,contacts(ground,body,0),landing)
            local ordinary=fresh:step(h,body,wheels,contacts(ground,body,0),landing)
            check(initial.valid and initial.landing_recovery_mask==0 and ordinary.valid
                and ordinary.landing_recovery_mask==0 and ordinary.compliant_normal_mask==0,reset..": old impact history cannot return")
            body.center_of_mass=M.add(body.center_of_mass,M.mul(normal,.015))
        end
    end)
    case(function() -- Established rolling retains the existing ramp boundary without an impact in progress.
        local landing=Forces.controls({contact_compliance_available=true,landing_contact_compliance_selected=true})
        for _,angle in ipairs({17,19,31.45}) do
            local ground=Ground.plane(math.tan(math.rad(angle)),0)
            local body,wheels=place(ground,0)
            local kernel=Forces.new()
            local first=kernel:step(h,body,wheels,contacts(ground,body,0),landing)
            check(first.valid and first.landing_recovery_mask==0 and first.normal_load[1]>0 and first.normal_load[2]>0,
                angle.." degrees: ordinary support first carries both tyres")
            local loaded=kernel:step(h,body,wheels,contacts(ground,body,0),landing)
            local expected=angle==17 and 3 or 0
            check(loaded.valid and loaded.landing_recovery_mask==0 and loaded.compliant_normal_mask==expected,
                angle.." degrees: ordinary loaded rolling keeps its original contact law")
        end
    end)
    -- A full hop on the flat, R3 on step 40: the step its command is made (pop), the first step neither wheel is on the
    -- ground and the first one either is again, as Ride reads support for the tricks, and how far the centre of mass
    -- rises. strength is a flick's, or nil for R3.
    local function full_hop(speed,strength)
        local measured,pop,start,top,grounded=nil,nil,nil,-math.huge,{}
        -- The measured centre of mass's height and upward speed on each step, as the trick adapter reads its frame.
        local heights,rising={},{}
        local ride=run({steps=160,speed=speed,controls=function(step,body)
            measured=body
            return step==40 and {hop=strength or true} or {}
        end,each=function(step,body,out,wheels,samples)
            local on=false
            for i=1,2 do on=on or samples[i].contact.status=="hit" and Forces.eligible_support(measured,samples[i],.005,.10) end
            grounded[step]=on
            heights[step],rising[step]=measured.center_of_mass[2],measured.linear_velocity[2]
            if out.valid and out.hop_applied then pop=step;start=measured.center_of_mass[2] end
            if pop then top=math.max(top,body.center_of_mass[2]) end
        end})
        local off,touch
        for step=(pop or 160)+1,160 do
            if not off then
                if not grounded[step] then off=step end
            elseif not touch and grounded[step] then touch=step end
        end
        return {refused=ride.refused,pop=pop,off=off,touch=touch,rise=pop and top-start or 0,grounded=grounded,
            heights=heights,rising=rising}
    end
    case(function() -- A full hop rises about .6 m on the flat from a stop to 7 m/s, a street bunny hop, and a flick its share.
        -- With 4.5 m/s of pop every hop rose .99 m with 58 steps in the air, here and in the game (trial f9): a contest
        -- hop on every tap.
        local t=Forces.tuning()
        check(t.hop_delta_speed==3.55 and t.hop_pitch_push==1.5,"the hop's tuning: "..t.hop_delta_speed.." and "..t.hop_pitch_push)
        for _,speed in ipairs({0,3,5,7}) do
            local r=full_hop(speed)
            local what=string.format("at %d m/s",speed)
            check(r.refused==0 and r.pop==40 and r.off==42 and r.touch~=nil,what..": the hop leaves two steps after R3 and lands")
            check(r.rise>=.55 and r.rise<=.65,string.format("%s: a full hop rises %.3f m",what,r.rise))
            check(r.touch-r.off>=43 and r.touch-r.off<=47,what..": "..(r.touch-r.off).." steps in the air")
        end
        local full,half,least=full_hop(5),full_hop(5,.5),full_hop(5,.25)
        check(half.rise>.1 and half.rise<full.rise/3,string.format("half a flick's charge rises %.3f m",half.rise))
        check(least.rise>.02 and least.rise<.05,string.format("the least flick rises %.3f m",least.rise))
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,4)
        local samples=contacts(flat,body,0)
        local function valid(overrides)
            return Forces.new(Forces.tuning(overrides)):preview(h,body,wheels,samples,Forces.controls()).valid
        end
        check(valid(nil),"the defaults are valid")
        for _,bad in ipairs({{hop_delta_speed=4.6},{hop_delta_speed=-1},{hop_pitch_push=.9},{hop_pitch_push=3.1},{hop_pitch_push=0/0}}) do
            local name,value=next(bad)
            check(not valid(bad),"a step is refused on "..name.."="..value)
        end
    end)
    local function preview_hop(ground,speed,strength,change,kernel)
        local body,wheels=place(ground,speed)
        local samples=contacts(ground,body,0)
        if change then change(body,wheels,samples) end
        local out=(kernel or Forces.new()):preview(h,body,wheels,samples,Forces.controls({hop_event_id=1,hop_strength=strength or 1,
            contact_compliance_available=true,landing_contact_compliance_selected=true}))
        return out,body,wheels,samples
    end
    case(function() -- A pop from a plane clears that plane without adding a kick along an uphill, downhill or bank.
        for _,rise in ipairs({{0,.3},{0,-.3},{.4,0},{-.4,0}}) do
            local ground=Ground.plane(rise[1],rise[2])
            local normal=M.unit({-rise[1],1,-rise[2]})
            for _,strength in ipairs({1,.5,.25}) do
                local out,body=preview_hop(ground,5,strength)
                local magnitude=body.mass*Forces.tuning().hop_delta_speed*strength
                local what=string.format("grade %.1f, bank %.1f, charge %.2f",rise[2],rise[1],strength)
                check(out.valid and out.hop_applied,what..": the supported pop is admitted")
                check(math.abs(M.length(out.hop_impulse)-magnitude)<1e-8,what..": the pop keeps its delta-speed")
                check(M.length(M.sub(out.hop_impulse,M.mul(normal,magnitude)))<1e-8,what..": the impulse leaves the plane")
                local tangent=M.sub(out.hop_impulse,M.mul(normal,M.dot(out.hop_impulse,normal)))
                check(M.length(tangent)<1e-8,what..": the pop adds no speed along the plane")
                local energy=M.dot(out.hop_impulse,out.hop_impulse)/(2*body.mass)
                check(math.abs(energy-magnitude*magnitude/(2*body.mass))<1e-8,what..": the pop keeps its energy from rest")
            end
        end
        local flat,body=preview_hop(Ground.plane(0,0),5)
        check(flat.valid and flat.hop_impulse[1]==0 and flat.hop_impulse[3]==0
            and flat.hop_impulse[2]==body.mass*Forces.tuning().hop_delta_speed,"flat ground keeps the exact vertical pop")
    end)
    case(function() -- Only an explicit quick-hop request selects world up, independent of full flick strength.
        for _,rise in ipairs({{.4,0},{-.4,0},{0,.3},{0,-.3}}) do
            local ground=Ground.plane(rise[1],rise[2])
            local normal=M.unit({-rise[1],1,-rise[2]})
            for _,kind in ipairs({"quick","flick","legacy"}) do
                local body,wheels=place(ground,3)
                local samples=contacts(ground,body,0)
                local stage=Stage.new()
                local controls={hop_event_id=1,hop_strength=1}
                if kind~="legacy" then controls.hop_kind=kind end
                local out,candidate=stage:preview(h,body,wheels,samples,controls)
                local magnitude=body.mass*Forces.tuning().hop_delta_speed
                local direction=kind=="quick" and {0,1,0} or normal
                check(out.valid and out.hop_applied and out.hop_kind==kind,"the accepted stage carries "..kind.." without inferring from strength")
                check(M.length(M.sub(out.hop_impulse,M.mul(direction,magnitude)))<1e-8,
                    "both bank and grade signs keep the explicit "..kind.." direction")
                check(math.abs(M.length(out.hop_impulse)-magnitude)<1e-8,"kind does not change hop magnitude")
                stage:_adopt(candidate)
                local replay=stage:preview(h,body,wheels,samples,controls)
                check(replay.valid and not replay.hop_applied and replay.hop_kind=="none","the accepted ID cannot replay or relabel its kind")
            end
        end
        local ground=Ground.plane(.4,0)
        local body,wheels=place(ground,3)
        local samples=contacts(ground,body,0)
        local stage=Stage.new()
        local bad=stage:preview(h,body,wheels,samples,{hop_event_id=1,hop_strength=1,hop_kind="guessed"})
        check(not bad.valid and bad.issue=="invalid_hop_kind","unrecognized kinds are refused before application")
        local unaccepted=stage:preview(h,body,wheels,samples,{hop_event_id=1,hop_strength=1,hop_kind="quick"})
        local flick=stage:preview(h,body,wheels,samples,{hop_event_id=1,hop_strength=1,hop_kind="flick"})
        check(unaccepted.valid and unaccepted.hop_kind=="quick" and flick.valid and flick.hop_kind=="flick",
            "a refused or unadopted preview cannot consume another request's event")
        check(M.length(M.sub(flick.hop_impulse,M.mul(samples[1].contact.normal,body.mass*Forces.tuning().hop_delta_speed)))<1e-8,
            "a strength-one flick remains surface-directed after a quick preview")
    end)
    case(function() -- Lateral quick hops split the same impulse between height and sideways travel.
        for _,yaw in ipairs({0,math.pi*.5,-math.pi*.5}) do
            for _,side in ipairs({-1,-.5,.5,1}) do
                local right=M.turn(turned(yaw),{-1,0,0})
                local ground=Ground.plane(0,0)
                local body,wheels=place(ground,3,yaw)
                local stage=Stage.new()
                local input={hop_event_id=1,hop_strength=1,hop_kind="quick",hop_side=side}
                local samples=contacts(ground,body,0)
                local out,candidate=stage:preview(h,body,wheels,samples,input)
                local magnitude=body.mass*Forces.tuning().hop_delta_speed
                check(out.valid and out.hop_applied and out.hop_side==side,"a directed hop can pop on a flat street")
                check(math.abs(M.length(out.hop_impulse)-magnitude)<1e-8,"unchanged total impulse")
                check(math.abs(M.dot(out.hop_impulse,right)/magnitude-side*math.sin(math.rad(10.5)))<1e-8,
                    "the right trigger goes toward the right grip at every heading")
                stage:_adopt(candidate)
                local again=stage:preview(h,body,wheels,samples,input)
                check(again.valid and not again.hop_applied and again.hop_side==nil,"one pop per event")
            end
        end
        for _,speed in ipairs({0,3,7}) do
            for _,side in ipairs({-1,1}) do
                local drift
                local peak=run({speed=speed,steps=140,controls=function(step)
                    return {hop=step==40,hop_kind="quick",hop_side=side}
                end,each=function(step,body,out)
                    if step==40 then check(out.hop_side==side,"the hop survives the forecast") end
                    if step>50 and not drift and out.grounded then drift=-body.center_of_mass[1]*side end
                end})
                print("SIDE_HOP",speed,side,drift,peak.height,peak.tilt,peak.refused)
                check(drift and drift>.35 and drift<.55 and peak.height>.5 and peak.height<.65,
                    "a short hop across at "..speed.." m/s: "..tostring(drift))
                check(peak.refused==0 and peak.tilt<25,"the landing stays upright and inside the force budget")
            end
        end
    end)
    case(function() -- Direction needs two steady tyres and an ordinary quick hop.
        local ground=Ground.plane(0,0)
        local function preview(controls,modify,slope)
            local g=slope or ground
            local body,wheels=place(g,3)
            local samples=contacts(g,body,0)
            if modify then modify(body,samples) end
            local input={hop_event_id=1,hop_strength=1,hop_kind="quick",hop_side=1}
            for k,v in controls do input[k]=v end
            return Stage.new():preview(h,body,wheels,samples,input)
        end
        local function vertical(out)
            check(out.valid and out.hop_applied and not out.hop_side and out.hop_impulse[1]==0 and out.hop_impulse[3]==0,
                "fallback to the original vertical pop: "..tostring(out.issue))
        end
        vertical(preview({manual_held=true}))
        vertical(preview({nose_manual_held=true}))
        vertical(preview({trick_rotation=true}))
        vertical(preview({},function(_,samples) samples[1]={contact={status="clear"}} end))
        vertical(preview({},function(_,samples) samples[2].contact.surface_velocity={.1,0,0} end))
        vertical(preview({},function(body) body.linear_velocity[1]=-1 end))
        vertical(preview({},nil,Ground.plane(0,.3)))
        for _,bad in ipairs({{hop_kind="flick"},{hop_give_back=true},{hop_event_id=0,hop_strength=0},
            {hop_side=1.1},{hop_side=-1.1},{hop_side=0/0},{hop_side=true}}) do
            local out=preview(bad)
            check(not out.valid and out.issue=="invalid_hop_side","invalid direction refused")
        end
    end)
    case(function() -- Quick hops clear and reacquire real model support before a distinct second request.
        for _,rise in ipairs({{.4,0},{-.4,0},{0,.3},{0,-.3}}) do
            local ground=Ground.plane(rise[1],rise[2])
            local normal=M.unit({-rise[1],1,-rise[2]})
            local hops,stable,air,second=0,0,false,false
            local peak=run({steps=400,speed=3,ground=ground,controls=function(step)
                local hop=step==30 or hops==1 and stable>=20 and not second
                if hops==1 and hop then second=true end
                return {hop=hop,hop_kind="quick"}
            end,each=function(step,body,out)
                if out.hop_applied then
                    hops+=1;stable=0;air=false
                    check(out.hop_kind=="quick" and math.abs(out.hop_impulse[1])+math.abs(out.hop_impulse[3])<1e-8,
                        "each accepted quick hop keeps the vertical request")
                end
                if hops>0 then
                    local samples=contacts(ground,body,0)
                    local front=Forces.eligible_support(body,samples[1],.005,.10)
                    local rear=Forces.eligible_support(body,samples[2],.005,.10)
                    if not front and not rear then air=true end
                    stable=air and front and rear and math.abs(M.dot(body.linear_velocity,normal))<=.4 and stable+1 or 0
                end
            end})
            check(peak.refused==0,"explicit quick-hop bank/grade ride retains its command budgets")
            check(hops==2 and second,"only two separate supported quick hops are applied")
            check(air and stable>=10,"the second quick hop lands and remains supported")
        end
    end)
    case(function() -- One wheel, a distant floor and a sharp join do not establish a takeoff plane.
        local ground=Ground.plane(.3,0)
        local function vertical(change,why)
            local out,body=preview_hop(ground,0,1,change)
            check(out.valid and out.hop_applied,why..": the existing supported hop remains available")
            check(M.length(M.sub(out.hop_impulse,{0,body.mass*Forces.tuning().hop_delta_speed,0}))<1e-8,why..": vertical fallback")
            return out
        end
        vertical(function(body,wheels,samples) samples[2]={contact={status="clear"}} end,"one actual tyre")
        local approach=vertical(function(body,wheels,samples)
            local s=samples[2]
            s.separation=.03
            s.contact.point=M.sub(s.contact.point,M.mul(s.contact.normal,.03))
        end,"one actual tyre and a landing ray")
        check(bit32.band(approach.landing_approach_mask,2)~=0,"the distant rear ray really uses approach policy")
        vertical(function(body,wheels,samples)
            local s=samples[2]
            local basis=M.basis(M.unit({.3,1,0}),s.contact.forward)
            s.contact.normal=basis.normal s.contact.forward=basis.forward
            s.contact.point=M.sub(s.wheel_center,M.mul(basis.normal,R)) s.separation=0
        end,"opposing banks")
        local trusted,body=preview_hop(ground,0,1,function(body,wheels,samples)
            for _,s in ipairs(samples) do s.balance_normal_available=true s.balance_normal={0,1,0} end
        end)
        local normal=M.unit({-.3,1,0})
        check(trusted.valid and M.length(M.sub(trusted.hop_impulse,M.mul(normal,body.mass*Forces.tuning().hop_delta_speed)))<1e-8,
            "balance normals cannot substitute for the actual plane")
        local unavailable=preview_hop(ground,0,1,function(body,wheels,samples) samples[2]={contact={status="unavailable"}} end)
        check(not unavailable.valid and not unavailable.hop_applied,"unavailable contact still refuses the whole command")
        local steep,steep_body=preview_hop(Ground.plane(math.tan(math.rad(65)),0),0)
        check(steep.valid and steep.hop_applied,"a steep pair still admits its existing hop")
        check(M.length(M.sub(steep.hop_impulse,{0,steep_body.mass*Forces.tuning().hop_delta_speed,0}))<1e-8,
            "an agreed steep pair cannot turn the pop toward a wall")
    end)
    case(function() -- A wheel's short continuation can carry balance, but cannot aim a pop away from vertical.
        local ground=Ground.plane(.3,0)
        local body,wheels=place(ground,0)
        local samples=contacts(ground,body,0)
        local kernel=Forces.new()
        local supported=kernel:step(h,body,wheels,samples,Forces.controls())
        check(supported.valid and supported.normal_load[1]>0 and supported.normal_load[2]>0,"both tyres first carry load")
        local normal=samples[1].contact.normal
        body.angular_velocity=M.mul(M.turn(body.orientation,{1,0,0}),.1/Forces.tuning().wheelbase)
        local front_velocity=M.cross(body.angular_velocity,M.sub(samples[1].contact.point,body.center_of_mass))
        body.linear_velocity=M.mul(normal,-M.dot(front_velocity,normal))
        check(Forces.eligible_support(body,samples[1],.005,.10) and not Forces.eligible_support(body,samples[2],.005,.10),
            "the front is current support while the rear is opening")
        local out=kernel:preview(h,body,wheels,samples,Forces.controls({hop_event_id=1,hop_strength=1}))
        check(out.valid and out.hop_applied and out.balance_support_mask==3 and bit32.band(out.balance_continuation_mask,2)~=0,
            "the rear continues balance without current support")
        check(M.length(M.sub(out.hop_impulse,{0,body.mass*Forces.tuning().hop_delta_speed,0}))<1e-8,"continuation cannot aim the hop")
    end)
    case(function() -- The delayed physics path clears a bank or grade and settles on both tyres on the same force budgets.
        local bank=math.tan(math.rad(31.45))
        for _,rise in ipairs({{0,.3},{0,-.3},{.4,0},{-.4,0},{bank,0},{-bank,0}}) do
            local ground=Ground.plane(rise[1],rise[2])
            local normal=M.unit({-rise[1],1,-rise[2]})
            local measured,pop,start,highest=nil,nil,nil,-math.huge
            local settled,best_settled,settled_at=0,0,nil
            local ride=run({ground=ground,steps=180,speed=3,controls=function(step,body)
                measured=body
                return step==40 and {hop=true} or {}
            end,each=function(step,body,out,wheels,samples)
                if out.valid and out.hop_applied then pop=step start=M.dot(measured.center_of_mass,normal) end
                if pop then
                    highest=math.max(highest,M.dot(body.center_of_mass,normal))
                    if step>pop+15 then
                        local both=true
                        for i=1,2 do
                            both=both and samples[i].contact.status=="hit" and Forces.eligible_support(measured,samples[i],.005,.10)
                        end
                        settled=both and math.abs(M.dot(measured.linear_velocity,normal))<=.4 and settled+1 or 0
                        best_settled=math.max(best_settled,settled)
                        if settled>=10 and not settled_at then settled_at=step end
                    end
                end
            end})
            local what=string.format("grade %.1f, bank %.1f",rise[2],rise[1])
            check(ride.refused==0 and pop==40,what..": the pop stays inside the delayed force budgets")
            check(start~=nil and highest-start>=.55 and highest-start<=.8,what..": finite clearance above the plane")
            check(best_settled>=10 and settled_at~=nil and 180-settled_at>=30,
                string.format("%s: ten consecutive settled two-wheel samples, then at least30 more observed steps (%d at %s)",what,best_settled,tostring(settled_at)))
            check(settled>=10,what..": both tyres remain settled at the end: "..settled)
        end
    end)
    case(function() -- Each air trick picked as the chop-tricks pad picks it finishes in a full hop, 2 or more steps clear.
        -- The pad picks 320 ms after R3, the 19th or 20th step depending on where the frames fall, with the stick over for
        -- 180 ms (11 steps) and then back in the middle. The channels are trick_adapter's own, stepped as its preview
        -- steps them on Ride's support. A turn is done when its re-grip blend ends and a pose when the hand or foot is
        -- back, as their authored events count them. With the 1 m hop's .55 s tail and .45 s bar both landed mid-turn.
        local C=require("./trick_adapter").channels
        local twelfth=math.rad(30)
        -- Slice 2: the turn's re-grip and a held pose's let-go read the flight as the preview does, from the take-off
        -- sample (the first step off the ground) and each step's measured height (trick_adapter.lua regrip, let_go).
        local function trick(r,kind,pick)
            local bar,tail,hand,foot=C.Model.new(),C.Model.new(),C.OneHand.new(),C.OneFoot.new()
            local stepped,started,finished,steepest,turned=true,false,nil,0,0
            local y0,vy0=r.off and r.heights[r.off],r.off and r.rising[r.off]
            for step=1,#r.grounded do
                local grounded=r.grounded[step]
                local picked=step==pick
                local neutral=not (step>=pick and step<pick+11)
                local free=not hand.active and not foot.active
                local air=bar.airborne and not grounded and r.off~=nil
                local elapsed=air and (step-r.off)*h or nil
                local regrip=air and (bar.rotating or tail.rotating) and C.regrip(y0,vy0,r.heights[step],elapsed) or nil
                local let_go=air and (hand.active or foot.active) and C.too_late(C.need.let_go,y0,vy0,r.heights[step],elapsed)
                local next_bar=C.Model.advance(bar,h,grounded,picked and kind=="barspin" and "left" or "none",neutral,C.bar_seconds,free,
                    regrip)
                local next_tail=C.Model.advance(tail,h,grounded,picked and kind=="tailwhip" and "right" or "none",neutral,C.tail_seconds,
                    free,regrip)
                if not next_bar or not next_tail then stepped=false;break end
                local can_pose=not next_bar.rotating and not next_bar.waiting and next_bar.release==0
                    and not next_tail.rotating and not next_tail.waiting and next_tail.release==0
                local takeoff=not bar.airborne and next_bar.airborne
                local next_hand=C.OneHand.advance(hand,h,grounded,takeoff,picked and kind=="one hander",neutral,
                    can_pose and not foot.active,"left",let_go)
                local next_foot=C.OneFoot.advance(foot,h,grounded,takeoff,picked and kind=="one footer",neutral,
                    can_pose and not hand.active,"left",let_go)
                if kind=="barspin" or kind=="tailwhip" then
                    local before,after=kind=="barspin" and bar or tail,kind=="barspin" and next_bar or next_tail
                    started=started or after.rotating
                    if before.airborne and after.airborne then steepest=math.max(steepest,math.abs(after.angle-before.angle)) end
                    if not finished and before.caught and before.blend_remaining>0 and after.airborne
                        and after.blend_remaining==0 and after.release==0 then
                        finished=step;turned=math.abs(after.angle-after.origin)
                    end
                else
                    local before,after=kind=="one hander" and hand or foot,kind=="one hander" and next_hand or next_foot
                    started=started or after.active
                    if not finished and before.active and before.recovering and before.progress==1 and not after.active
                        and next_bar.airborne then finished=step end
                end
                bar,tail,hand,foot=next_bar,next_tail,next_hand,next_foot
            end
            return stepped and started,finished,steepest,turned
        end
        for _,speed in ipairs({0,3,5,7}) do
            local r=full_hop(speed)
            for _,kind in ipairs({"barspin","tailwhip","one hander","one footer"}) do
                for _,late in ipairs({19,20}) do
                    local what=string.format("a %s picked %d steps after R3 at %d m/s",kind,late,speed)
                    local started,finished,steepest,turned=trick(r,kind,r.pop+late)
                    check(started and finished~=nil and r.touch-finished>=2,
                        string.format("%s: done on step %s, the first wheel touching on %d",what,tostring(finished),r.touch))
                    if kind=="barspin" or kind=="tailwhip" then
                        -- One turn, drawn over 19 or more frames: no step turns it more than a twelfth of the way round.
                        check(math.abs(turned-2*math.pi)<1e-9 and steepest<=twelfth,
                            string.format("%s: one turn, at most %.1f degrees a step",what,math.deg(steepest)))
                    end
                end
            end
        end
        -- The late refusal (trick_adapter.lua time_left and its needs), against these same stepped flights: a pick is
        -- allowed if and only if the trick finishes in the air, or it is refused at most two steps before the last
        -- pick that does, and a pick 19 or 20 steps after R3 is never refused. The adapter reads the take-off sample
        -- (the first step off the ground) and each pick step's measured centre of mass and frame time. Slice 2 made
        -- that one step two: the margin went from half a step to 2 for the game's 44-step flights, which these
        -- flights (45 steps at 3.39 m/s, as predicted) do not have.
        local function gate(r,kind,pick)
            local need=kind=="barspin" and C.need.bar or kind=="tailwhip" and C.need.tail or C.need.pose
            local left=C.time_left(r.heights[r.off],r.rising[r.off],r.heights[pick],(pick-r.off)*h)
            return left==nil or left>=need
        end
        local function finishes(r,kind,pick)
            local started,finished=trick(r,kind,pick)
            return started and finished~=nil
        end
        local function check_gate(r,what,first,last,full)
            check(r.rising[r.off]>=C.takeoff_speed,what..": the take-off is a measured hop the gate acts on")
            for _,kind in ipairs({"barspin","tailwhip","one hander","one footer"}) do
                for late=first,last do
                    local pick=r.pop+late
                    local allowed,fits=gate(r,kind,pick),finishes(r,kind,pick)
                    local where=string.format("%s: a %s picked %d steps after R3",what,kind,late)
                    check(not allowed or fits,where.." is allowed but does not finish in the air")
                    check(allowed or not fits or not finishes(r,kind,pick+1) or not finishes(r,kind,pick+2),
                        where.." finishes but is refused")
                    if full and (late==19 or late==20) then check(allowed,where.." is refused") end
                end
            end
        end
        for _,speed in ipairs({0,3,5,7}) do check_gate(full_hop(speed),string.format("R3 at %d m/s",speed),17,26,true) end
        -- The flick hops the floor now gives, on the same rule from the first air step to the last.
        for _,ride in ipairs({{0,.6},{7,.6},{3,.8},{5,.8}}) do
            local r=full_hop(ride[1],ride[2])
            check_gate(r,string.format("a flick of %.1f at %d m/s",ride[2],ride[1]),r.off-r.pop+1,r.touch-r.pop-1)
        end
        -- And from a manual or a nose manual, ridden as their hop cases ride them: the stick held, then R3 with it let
        -- go (rear) or still held (nose). Those hops are 45 or 46 steps in the air, against 43 to 47 from two wheels.
        local function hop_from(speed,m,front)
            local measured,pop,grounded,heights,rising=nil,nil,{},{},{}
            run({steps=200,speed=speed,controls=function(step,body)
                measured=body
                if step<=15 then return {} end
                if front then return step==106 and {hop=true,nose=0,nose_held=true} or {nose=m} end
                if step<76 then return {manual=m} end
                return {manual=0,hop=step==76}
            end,each=function(step,body,out,wheels,samples)
                local on=false
                for i=1,2 do on=on or samples[i].contact.status=="hit" and Forces.eligible_support(measured,samples[i],.005,.10) end
                grounded[step]=on
                heights[step],rising[step]=measured.center_of_mass[2],measured.linear_velocity[2]
                if out.valid and out.hop_applied then pop=step end
            end})
            local off,touch
            for step=(pop or 200)+1,200 do
                if not off then
                    if not grounded[step] then off=step end
                elseif not touch and grounded[step] then touch=step end
            end
            return {pop=pop,off=off,touch=touch,grounded=grounded,heights=heights,rising=rising}
        end
        for _,ride in ipairs({{2.5,.3},{2.5,1},{4,.3},{4,1},{7,.3},{7,1},{4,.5,true},{4,1,true},{7,1,true}}) do
            local r=hop_from(ride[1],ride[2],ride[3])
            local from=string.format("%s m=%.1f at %.1f m/s",ride[3] and "a nose manual" or "a manual",ride[2],ride[1])
            check(r.pop~=nil and r.off~=nil and r.touch~=nil and r.touch-r.off>=43,from..": a full hop that lands")
            for _,kind in ipairs({"barspin","tailwhip","one hander","one footer"}) do
                for _,late in ipairs({19,20}) do
                    local started,finished=trick(r,kind,r.pop+late)
                    check(started and finished~=nil and r.touch-finished>=2,string.format("a %s picked %d steps after R3 from %s: done on step %s, the first wheel touching on %d",
                        kind,late,from,tostring(finished),r.touch))
                end
            end
            check_gate(r,from,17,26,true)
        end
    end)
    case(function() -- A bank does not add to the lean: gravity sets the roll, not the ground.
        for _,side in ipairs({-1,1}) do
            local torque=0
            local peak=run({steps=360,speed=5,ground=Ground.twist(side*math.rad(33),2,6),each=function(step,body,out)
                if out.valid then
                    local forward=M.turn(M.normalized(body.orientation),{0,0,1})
                    torque=math.max(torque,math.abs(M.dot(out.balance_torque,forward)))
                end
            end})
            check(peak.tilt<5 and peak.refused==0,"crossing a 33 degree bank stays near plumb: "..peak.tilt)
            check(torque<100,"the bank does not add a competing roll-rate command: "..torque)
        end
        local falling=run({steps=240,speed=7,ground=Ground.plane(math.tan(math.rad(30)),0),controls=function() return {steer=-1} end})
        check(falling.tilt<=31,"full left down a 30 degree plane: "..falling.tilt)
        local clamped=false
        run({steps=30,speed=3,ground=Ground.plane(math.tan(math.rad(50)),0),each=function(step,body,out)
            if out.valid and M.length(out.desired_balance_up)>.5 then
                local camber=math.acos(math.clamp(M.dot(out.desired_balance_up,out.balance_reference_up),-1,1))
                check(camber<=.8+1e-6,"a very steep surface keeps its tyres on it: "..camber)
                clamped=clamped or camber>=.79
            end
        end})
        check(clamped,"the surface is steep enough for that to bind")
    end)
    case(function() -- A camber-clamped bank keeps its roll transport, and pitch still follows a rising road.
        for _,kind in ipairs({"camber","pitch"}) do
            local first=kind=="camber" and Ground.plane(math.tan(math.rad(50)),0) or Ground.plane(0,math.tan(math.rad(20)))
            local second=kind=="camber" and Ground.plane(math.tan(math.rad(50.1)),0) or Ground.plane(0,math.tan(math.rad(20.1)))
            local body,wheels=place(first,3)
            local controller=Forces.new()
            local prime=controller:step(h,body,wheels,contacts(first,body,0),Forces.controls())
            local out=controller:step(h,body,wheels,contacts(second,body,0),Forces.controls())
            check(prime.valid and out.valid and out.balance_support_mask==3,kind..": two measured tyres support transport")
            local up=out.balance_reference_up
            local body_up=M.turn(M.normalized(body.orientation),{0,1,0})
            local forward=M.turn(M.normalized(body.orientation),{0,0,1})
            forward=M.unit(M.sub(forward,M.mul(up,M.dot(forward,up))))
            local axis=kind=="camber" and forward or M.cross(up,forward)
            local desired_omega=M.sub(out.desired_support_angular_velocity,M.mul(up,M.dot(out.desired_support_angular_velocity,up)))
            check(math.abs(M.dot(desired_omega,axis))>.01,kind..": the road supplies a nonzero transport rate")
            local expected=M.limited(M.add(M.mul(M.cross(body_up,out.desired_balance_up),Forces.tuning().balance_stiffness),
                M.mul(desired_omega,Forces.tuning().balance_damping)),Forces.tuning().balance_torque_limit)
            check(math.abs(M.dot(M.sub(out.balance_torque,expected),axis))<1e-7,kind..": the physical target retains its transport")
        end
    end)
    case(function() -- Small roll disturbances settle through the actual two-step command path.
        for _,row in ipairs({{speed=0,roll=5},{speed=5,roll=5},{speed=5,roll=-5},
            {speed=5,roll_rate=.5},{speed=5,roll_rate=-.5},{speed=5,roll=5,lift=.6},{speed=5,roll=-5,lift=.6}}) do
            local after_three,tail,last,flips=0,0,0,0
            row.steps=600
            row.each=function(step,body,out)
                local up=M.turn(M.normalized(body.orientation),{0,1,0})
                local roll=math.deg(math.atan2(-up[1],up[2]))
                if step>180 then
                    after_three=math.max(after_three,math.abs(roll))
                    if math.abs(roll)>.01 then
                        if last*roll<0 then flips+=1 end
                        last=roll
                    end
                end
                if step>480 then tail=math.max(tail,math.abs(roll)) end
            end
            local peak=run(row)
            check(peak.refused==0,"roll recovery retains its command budget")
            check(after_three<.1,"roll settles within three seconds: "..after_three)
            check(tail<.005,"the final two seconds remain settled: "..tail)
            check(flips==0,"the settled bike does not rock from side to side: "..flips)
        end
    end)
    case(function() -- A wheel pushing back up out of a step is still on the ground.
        local body=Forces.proposed_body()
        local function sample(separation,rising)
            body.linear_velocity={0,rising,0}
            return {contact={status="hit",point={0,0,0},normal={0,1,0},forward={0,0,1},surface_velocity={0,0,0}},separation=separation}
        end
        check(Forces.eligible_support(body,sample(-.02,.2),.005,.10),"rising at the recovery speed keeps support")
        check(not Forces.eligible_support(body,sample(-.02,.5),.005,.10),"rising faster than recovery is a real lift")
        check(not Forces.eligible_support(body,sample(0,.1),.005,.10),"with nothing to recover from, the old limit stands")
    end)
    case(function() -- A brake in a corner does not swap the ends, flat or down a street grade, and keeps the corner.
        -- The rear tyre is where braking and cornering meet, and it keeps some grip in hand, so the rear does not slide
        -- out. With no brake_lateral_cut the full-lock rows took all of it (1.00), and at 9 and 11 m/s down 10% the rear
        -- swung round, 72 and 91 degrees. At .2 the most is .93, at 9 m/s down 10%.
        for _,row in ipairs({{speed=6,stick=1,grade=0},{speed=7.4,stick=.5,grade=0},{speed=6,stick=1,grade=.05},{speed=7.4,stick=1,grade=.05},
            {speed=7.4,stick=.5,grade=.1},{speed=9,stick=1,grade=.1},{speed=11,stick=1,grade=.1}}) do
            local locked,rear_load,rear_grip=0,0,0
            local peak=run({steps=300,speed=row.speed,ground=Ground.plane(0,-row.grade),controls=function(step)
                return {steer=-row.stick,brake=step>90 and 1 or 0}
            end,each=function(step,body,out,wheels)
                local speed=M.length(body.linear_velocity)
                if step>90 and speed>1.5 and math.abs(wheels[2].angular_speed)*R<.2*speed then locked+=1 end
                if step>91 then check(math.abs(out.brake_impulse[2])<=.6*rear_load*R*h+1e-6,"the rear brake eases to what the tyre can hold") end
                if step>91 and out.valid and out.normal_impulse[2]>1e-6 then
                    rear_grip=math.max(rear_grip,math.sqrt(out.longitudinal_impulse[2]^2+out.lateral_impulse[2]^2)/out.normal_impulse[2])
                end
                rear_load=out.normal_load[2]
            end})
            check(peak.slip<12,string.format("%.1f m/s, stick %.1f, grade %.2f: peak slip %.1f",row.speed,row.stick,row.grade,peak.slip))
            check(locked==0,"the rear wheel keeps turning")
            check(rear_grip<=.95,string.format("%.1f m/s, stick %.1f, grade %.2f: the rear tyre uses at most %.2f of its grip",row.speed,row.stick,row.grade,rear_grip))
        end
        -- Braked in a corner the bike holds its line. It stands up a little as the brake comes on and the corner opens
        -- for a moment, then tightens as the speed falls. The corner is the path's: its radius from how fast the
        -- direction of travel turns. At brake_lateral_cut .6 the corner from 7.4 m/s opened from 9.0 m to 21.4 m a
        -- quarter of a second into B and was still 14.4 m half a second in (1.60 times): braking for a turn ran the bike
        -- wide into what it was turning away from, as g11 did in game (9.9 m to 16 m). At .25 it opened to 1.36 times on
        -- the flat and 1.44 down a 10% grade; at .2, 1.22 and 1.30.
        local opened={}
        for _,row in ipairs({{6,1,0,1.25},{7.4,1,0,1.25},{7.4,.5,0,1.25},{6,1,.05,1.25},{7.4,1,.05,1.27},{7.4,.5,.1,1.32},
            {9,1,.1,1.32},{11,1,.1,1.32}}) do
            local speed,stick,grade,most=row[1],row[2],row[3],row[4]
            local what=string.format("from %.1f m/s, stick %.1f, grade %.2f",speed,stick,grade)
            local before,widest,later,was
            run({steps=120,speed=speed,ground=Ground.plane(0,-grade),controls=function(step) return {steer=-stick,brake=step>90 and 1 or 0} end,
                each=function(step,body)
                    local heading=math.atan2(body.linear_velocity[1],body.linear_velocity[3])
                    if was then
                        local turned=math.atan2(math.sin(heading-was),math.cos(heading-was))
                        local r=math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2)/math.max(1e-6,math.abs(turned/h))
                        if step==88 then before=r end
                        if step>90 then widest=math.max(widest or 0,r) end
                        if step==120 then later=r end
                    end
                    was=heading
                end})
            check(later<=1.05*before,string.format("%s: half a second into B the corner is %.2f m against %.2f",what,later,before))
            check(widest<=most*before,string.format("%s: it opens to at most %.2f m against %.2f, %.2f times",what,widest,before,widest/before))
            opened[#opened+1]=string.format("%.2f",widest/before)
        end
        print("MEASURE B in a corner: the path opens to "..table.concat(opened," ").." times for a moment")
        local stop=run({steps=210,speed=7.4,controls=function() return {brake=1} end})
        check(M.length(stop.body.linear_velocity)<.5,"a straight stop from top speed takes under 3.5 s")
        local first,squeezed
        run({steps=45,speed=7.4,controls=function(step) return {brake=step>30 and 1 or 0} end,each=function(step,body,out)
            if step==31 then first=math.abs(out.brake_impulse[1]) end
            if step==42 then squeezed=math.abs(out.brake_impulse[1]) end
        end})
        check(first>0 and first<.3*squeezed,"B is squeezed on, not snapped: "..first.." then "..squeezed)
        local braked=0
        run({steps=120,speed=7.4,controls=function() return {brake=1} end,hitch=function(step) return step%10==0 end,each=function(step,body,out)
            if step>60 and step%10==0 and math.abs(out.brake_impulse[2])>.1 then braked+=1 end
        end})
        check(braked==6,"a hitch leaves the rear brake on: "..braked)
    end)
    case(function() -- At a walk the bars turn far enough to turn round in a street, and from 3 m/s steering is as it was.
        local t=Forces.tuning()
        local flat=Ground.plane(0,0)
        local function speed_of(body) return math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2) end
        -- The lock the kernel asks for at full stick, on a bike placed rolling straight on the flat.
        local function lock_at(speed,tuning)
            local body,wheels=place(flat,speed)
            local out=Forces.new(tuning):preview(h,body,wheels,contacts(flat,body,0),Forces.controls({steer=1}))
            return out.valid and -out.requested_front_steer_angle or nil,out.issue
        end
        for _,speed in ipairs({3,3.5,4.5,5.5,7.4,9}) do
            local lock=lock_at(speed)
            check(lock and math.abs(lock-t.steer_limit/(1+speed/t.steer_speed_scale))<1e-9,
                string.format("at %.1f m/s the lock is as it was: %s",speed,tostring(lock)))
        end
        for _,speed in ipairs({0,.5,1}) do
            local lock=lock_at(speed)
            check(lock and math.abs(lock-t.walk_lock)<1e-9,string.format("at %.1f m/s the bars turn to the walk's lock: %s",speed,tostring(lock)))
        end
        -- From a walk to 4 m/s the lock only narrows, with no step, and its slope has no corner where the walk's
        -- widening starts or ends: a rider slowing through 3 m/s with the stick held does not feel the bars change law.
        local last,last_slope,steepest,bend=nil,nil,0,0
        for i=0,400 do
            local lock=lock_at(i*.01)
            if last then
                check(lock<=last+1e-12,string.format("the lock narrows with speed: %.4f after %.4f at %.2f m/s",lock,last,i*.01))
                local slope=(lock-last)/.01
                steepest=math.max(steepest,-slope)
                if last_slope then bend=math.max(bend,math.abs(slope-last_slope)) end
                last_slope=slope
            end
            last=lock
        end
        check(steepest<.25,string.format("at most %.3f rad less lock per m/s",steepest))
        check(bend<.01,string.format("and its slope changes by at most %.4f rad per m/s between 1 cm/s steps",bend))
        -- Held at a walking pace at full lock: the circle, the drawn bars (the kernel's angle is what Ride draws), the
        -- slew and the lean. With the old lock alone these circles were 2.64 and 2.79 m.
        for _,row in ipairs({{speed=1,low=1.45,high=1.75},{speed=1.5,low=1.55,high=1.8}}) do
            local radius,count,bars,step_most,tilt,previous=0,0,0,0,0,nil
            local ride=run({steps=420,speed=row.speed,controls=function(step,body)
                return {steer=step>30 and -1 or 0,pedal=speed_of(body)<row.speed and 1 or 0}
            end,each=function(step,body,out)
                if not out.valid then return end
                if step>360 then radius+=speed_of(body)/math.max(1e-6,math.abs(body.angular_velocity[2]));count+=1 end
                bars=math.max(bars,math.abs(out.front_steer_angle))
                if previous then step_most=math.max(step_most,math.abs(out.front_steer_angle-previous)) end
                previous=out.front_steer_angle
                if step>30 then tilt=math.max(tilt,tilt_of(body)) end
            end})
            radius/=count
            check(ride.refused==0,"a walking turn is sent every step")
            check(radius>=row.low and radius<=row.high,string.format("at %.1f m/s full lock turns at %.2f m",row.speed,radius))
            check(bars<=t.walk_lock+1e-9 and bars>=t.walk_lock-.04,string.format("and the bars are at %.3f rad",bars))
            check(step_most<=5*t.steer_limit*h+1e-12,
                string.format("the bars still turn no further in a step than before: %.4f rad",step_most))
            check(tilt<10,string.format("leaned at most %.1f degrees",tilt))
        end
        -- Turning round from a walk takes a circle about 3.3 m across, where it took 5.3 m.
        for _,speed in ipairs({1,1.3}) do
            local x0,across,round
            run({steps=600,speed=speed,controls=function(step,body)
                return {steer=step>30 and -1 or 0,pedal=speed_of(body)<speed and 1 or 0}
            end,each=function(step,body)
                if step==30 then x0=body.center_of_mass[1] end
                if step>30 and not round then
                    across=math.max(across or 0,math.abs(body.center_of_mass[1]-x0))
                    if M.turn(M.normalized(body.orientation),{0,0,1})[3]< -.99 then round=step end
                end
            end})
            check(round~=nil and across<=3.5,string.format("from %.1f m/s the bike turns round %.2f m across",speed,across))
        end
        -- Rocking the stick at a walk, and coasting a full-lock circle down to a stop, neither wobbles nor tips it.
        for _,rock in ipairs({{speed=1.2,every=30},{speed=1.5,every=40},{speed=2,every=40}}) do
            local peak=run({steps=900,speed=rock.speed,controls=function(step,body)
                return {steer=math.floor(step/rock.every)%2==0 and 1 or -1,pedal=speed_of(body)<rock.speed and 1 or 0}
            end})
            check(peak.tilt<12 and peak.refused==0,string.format("rocked at %.1f m/s peaks at %.1f degrees",rock.speed,peak.tilt))
        end
        local coast=run({steps=900,speed=1.5,controls=function(step) return {steer=step>30 and -1 or 0} end})
        check(coast.tilt<8 and coast.refused==0 and tilt_of(coast.body)<2 and speed_of(coast.body)<.1,
            string.format("a full-lock coast from 1.5 m/s stops upright: peak %.1f, end %.1f degrees at %.2f m/s",coast.tilt,tilt_of(coast.body),speed_of(coast.body)))
        -- The walk's lock stays inside the bars the drawn rider takes (mounted_pose's .9 rad), and its speeds in order.
        for _,bad in ipairs({{walk_lock=.85},{walk_lock_end_speed=1},{walk_lock_full_speed=3.5},{walk_lock_end_speed=6}}) do
            local lock,issue=lock_at(1,bad)
            check(lock==nil and issue=="invalid_sample","a walk lock outside its bounds is refused")
        end
    end)
    case(function() -- A stopped bike holds on a street grade, and a stall on a ramp still rolls back.
        for _,grade in ipairs({-.14,-.1,-.05,-.02,.02,.05,.1,.14}) do
            local ground=Ground.plane(0,grade)
            local from
            local peak=run({steps=600,ground=ground,each=function(step,body) if step==60 then from=M.copy(body.center_of_mass) end end})
            check(M.length(M.sub(peak.body.center_of_mass,from))<.005,"holds on a grade of "..grade)
        end
        local bank=Ground.plane(0,math.tan(math.rad(20)))
        local stall=run({steps=300,speed=.1,ground=bank})
        check(stall.body.linear_velocity[3]< -1,"a 20 degree ramp is too steep to hold")
        for _,grade in ipairs({-.17,.17}) do
            local ramp=run({steps=300,ground=Ground.plane(0,grade)})
            check(M.length(ramp.body.linear_velocity)>1,"past the limit a stall rolls, up or down: "..grade)
        end
        local hop=run({steps=120,controls=function(step) return {hop=step==60} end})
        check(hop.height>.55,"a full hop leaves from a held stop, about .6 m: "..hop.height)
        local away=run({steps=60,ground=Ground.plane(0,.08),controls=function(step) return {pedal=step>30 and 1 or 0} end})
        check(M.length(away.body.linear_velocity)>.7,"the pedal lets go of the hold at once")
    end)
    case(function() -- Pedalling is a rider's power: a steep climb slows to what the rider can push, the flat rides as before.
        local t=Forces.tuning()
        local rider=1200 -- forces.lua rider_power, in watts
        local weight=Forces.proposed_body().mass*M.length(t.gravity)
        local last=math.huge
        for _,grade in ipairs({.17,.2,.24}) do
            local sum,count=0,0
            run({steps=600,speed=6,ground=Ground.plane(0,grade),controls=function() return {pedal=1} end,each=function(step,body)
                if step>540 then sum+=M.length(body.linear_velocity);count+=1 end
            end})
            local speed=sum/count
            local sine,cosine=grade/math.sqrt(1+grade*grade),1/math.sqrt(1+grade*grade)
            local watts=speed*(weight*(sine+t.rolling_resistance*cosine)+t.air_drag*speed*speed)
            -- A constant torque held 6.6, 6.4 and 6.1 m/s here, 1300 to 1620 W.
            check(watts<=rider*1.02 and watts>=rider*.97,string.format("up %d%% the rider holds %.0f W at %.2f m/s",grade*100,watts,speed))
            check(speed<last-.5,"each steeper grade is clearly slower")
            last=speed
        end
        local street
        run({steps=600,speed=6,ground=Ground.plane(0,.13),controls=function() return {pedal=1} end,each=function(step,body)
            if step==600 then street=M.length(body.linear_velocity) end
        end})
        check(street>6.8,"the city's 13% hills still climb near full speed: "..street)
        local marks,reached={5,7.4,7.69},{}
        run({steps=420,controls=function() return {pedal=1} end,each=function(step,body)
            local speed=M.length(body.linear_velocity)
            for _,mark in ipairs(marks) do if not reached[mark] and speed>=mark then reached[mark]=step*h end end
        end})
        -- With the fade still from 6 m/s the power limit left the bike at 7.64 m/s, pedalling forever under the band.
        check(reached[5] and reached[5]<2.2,"from rest to 5 m/s as briskly as before: "..tostring(reached[5]))
        check(reached[7.4] and reached[7.4]<4,"and to 7.4 m/s inside 4 s: "..tostring(reached[7.4]))
        check(reached[7.69]~=nil,"the flat still reaches the top of the band, where the rider coasts")
    end)
    case(function() -- A turn leans in, reverses and settles again when the stick comes back.
        for _,side in ipairs({-1,1}) do
            for _,stick in ipairs({.5,1}) do
                local lean={}
                local ride=run({steps=330,speed=7,controls=function(j)
                    return {steer=side*stick*(j<=30 and 0 or j<=150 and 1 or j<=240 and -1 or 0)}
                end,each=function(j,b)
                    local q=M.normalized(b.orientation)
                    lean[j]=side*math.deg(math.atan2(M.turn(q,{1,0,0})[2],M.turn(q,{0,1,0})[2]))
                end})
                check(ride.refused==0 and lean[45]>3 and lean[150]>15,"a quarter second into a corner it leans in")
                check(lean[180]<0 and lean[225]<-10,"half a second after reversing the bike leans the other way")
                check(math.abs(lean[300])<3 and math.abs(lean[330])<2,"let go and the bike comes back upright")
            end
        end
    end)
    case(function() -- Lean into an uphill turn even at a modest roll-in speed.
        for _,side in ipairs({-1,1}) do
            for _,speed in ipairs({4,5}) do
                for _,stick in ipairs({.5,1}) do
                    local early,returned,missed=0,0,0
                    local ride=run({steps=180,speed=speed,ground=Ground.plane(-side*math.tan(math.rad(15)),0),controls=function(j)
                        return {steer=j>60 and j<=120 and side*stick or 0}
                    end,each=function(j,b,out)
                        if j<=60 then return end
                        if out.balance_support_mask~=3 then missed+=1 end
                        local lean=side*math.deg(math.asin(M.turn(b.orientation,{1,0,0})[2]))
                        if j==75 then early=lean end
                        if j==180 then returned=lean end
                    end})
                    check(early>0,"a quarter second into uphill steer the bike leans uphill")
                    check(ride.refused==0 and missed==0 and math.abs(returned)<3,"both tyres stay down through the return to plumb")
                end
            end
        end
    end)
    case(function() -- Reverse a carve on a steep bank and let the bike run out for two seconds.
        for _,side in ipairs({-1,1}) do
            for _,test in ipairs({{4,25},{8,20},{8,-20},{12,-25}}) do
                local speed,bank=test[1],test[2]
                local peak,missed,entry,returned=0,0,0,0
                local ride=run({steps=300,speed=speed,ground=Ground.plane(side*math.tan(math.rad(bank)),0),controls=function(j)
                    return {steer=j>60 and j<=120 and side or j>120 and j<=180 and -side or 0}
                end,each=function(j,b,out)
                    if j<=60 then return end
                    if out.balance_support_mask~=3 then missed+=1 end
                    local lean=side*math.deg(math.asin(M.turn(b.orientation,{1,0,0})[2]))
                    if j==75 then entry=lean end
                    if j==240 then returned=lean end
                    peak=math.max(peak,math.abs(lean))
                end})
                check(ride.refused==0 and missed==0,"the bars reverse without losing a tyre on the bank")
                check(entry>0 and math.abs(returned)<4 and peak<26,"lean into the turn and recover without a delayed roll")
            end
        end
    end)
    case(function() -- Watch for alternate steps fighting the tyre across a bank.
        for _,side in ipairs({-1,1}) do
            for _,ground in ipairs({Ground.plane(side*math.tan(math.rad(15)),0),Ground.twist(side*math.rad(30),14,2)}) do
                local changes,last,peak,lean=0,0,0,0
                local ride=run({steps=180,speed=7,ground=ground,controls=function(j)
                    return {steer=j>120 and -side or 0}
                end,each=function(j,b)
                    if j<=120 then return end
                    local rate=M.dot(M.turn(b.orientation,{0,0,1}),b.angular_velocity)
                    if math.abs(rate)>.02 then
                        if last*rate<0 then changes+=1 end
                        last=rate
                    end
                    peak=math.max(peak,math.abs(rate))
                    lean=-side*M.turn(b.orientation,{1,0,0})[2]
                end})
                check(ride.refused==0 and lean>.15,"the turn up the bank leans uphill")
                check(changes<=3 and peak<1,string.format("bank roll settles: %d reversals, %.2f rad/s peak",changes,peak))
            end
        end
    end)
    case(function() -- Ordinary riding still produces a repeatable sequence of forces.
        -- The digest was taken on the kernel before the manual law went in: every force and torque of a 900 step ride
        -- with pedal, steering, brake and two hops, and where the bike ends. It was taken again when the walk's wider
        -- lock and brake_lateral_cut .25 went in, which this ride meets: it starts at 2 m/s and brakes while it steers,
        -- and again when the full hop came down from 1 m to .61 m (hop_delta_speed 4.5 to 3.55), which changes both
        -- hops and all that follows them, and again when the balance couple's work on the lean came to be paid
        -- from the speed, which this ride's weave does on two wheels, and again when brake_lateral_cut came to .2, and
        -- again when the lean came to give back only what the couple put into it while it still moves. For a while the
        -- bars came back straight in every flight the rider hopped, which this ride's two hops do while it steers, and
        -- the digest was a144f63d. Now they come back only while the air turn has the bike (forces.lua
        -- requested_front_steer_angle), and this ride sends no air turn, so its bars steer through the hops as before
        -- The new roll spring and steering lead affect the weave. Re-pin that ride including both hops.
        local hash=2166136261
        local function mix(x)
            local text=string.format("%.17g",x)
            for i=1,#text do
                hash=bit32.bxor(hash,string.byte(text,i))
                hash=(bit32.lshift(hash,24)+hash*403)%4294967296
            end
        end
        local sent=0
        local ride=run({steps=900,speed=2,controls=function(step)
            return {pedal=step%300<200 and 1 or 0,steer=math.sin(step/40)*.6,brake=step%300>260 and 1 or 0,hop=step==400 or step==700}
        end,each=function(step,body,out)
            if out.valid then sent+=1;for i=1,3 do mix(out.force[i]);mix(out.torque[i]) end end
        end})
        for i=1,3 do mix(ride.body.center_of_mass[i]) end
        check(sent==900 and ride.refused==0,"every step of the ordinary ride is sent: "..sent)
        check(hash==0x90aeeca4,string.format("ordinary riding is unchanged: digest %08x",hash))
    end)
    -- Manuals. The pitch is the body's own, nose up positive, from the surface under the bike when one is given.
    local function pitch_of(body,ground)
        local f=M.turn(M.normalized(body.orientation),{0,0,1})
        local n={0,1,0}
        if ground then local dx,dz=ground.grad(body.center_of_mass[1],body.center_of_mass[3]);n=M.unit({-dx,1,-dz}) end
        return math.deg(math.asin(math.clamp(M.dot(f,n),-1,1)))
    end
    local function gap(sample) return sample.contact.status=="hit" and sample.separation or math.huge end
    -- o.m held from step o.before+1 for o.hold steps, then let go for o.after steps. o.during(t) and o.release(t) add
    -- controls, t counting steps from the start of the hold or of the release. Returns the ride and a row a step.
    local function manual(o)
        local before,hold=o.before or 15,o.hold or 120
        local rows={}
        local ride=run({steps=before+hold+(o.after or 60),speed=o.speed or 4,ground=o.ground,pitch=o.pitch,controls=function(step)
            if step<=before then return {pedal=o.pedal_before} end
            if step<=before+hold then
                local c=o.during and o.during(step-before) or {}
                if c.manual==nil then c.manual=o.m end
                return c
            end
            local c=o.release and o.release(step-before-hold) or {}
            if c.manual==nil then c.manual=0 end
            return c
        end,each=function(step,body,out,wheels,samples)
            rows[step]={hold=step>before and step<=before+hold,released=step>before+hold,t=step-before,
                pitch=pitch_of(body,o.ground),front=gap(samples[1]),rear=gap(samples[2]),out=out,body=body,samples=samples}
        end})
        return ride,rows
    end
    case(function() -- The stage passes the manual and refuses a malformed one; a manual coasts.
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,4)
        local samples=contacts(flat,body,0)
        local out=Stage.new():preview(h,body,wheels,samples,{manual=.5})
        check(out.valid and out.manual_active==true and out.manual_couple>0 and out.balance_torque[1]<0,
            "a manual on a level bike lifts the nose: "..tostring(out.manual_couple).." "..tostring(out.balance_torque[1]))
        check(Stage.new():preview(h,body,wheels,samples,{pedal=1}).pedaling==true,"A pedals the same bike on two wheels")
        local pedalled=Stage.new():preview(h,body,wheels,samples,{pedal=1,manual=.5})
        check(pedalled.valid and pedalled.pedaling==false,"and not in a manual")
        local function same(a,b)
            if type(a)~="table" or type(b)~="table" then return a==b end
            for k,v in a do if not same(v,b[k]) then return false end end
            for k in b do if a[k]==nil then return false end end
            return true
        end
        check(same(Stage.new():preview(h,body,wheels,samples,{manual=0}),Stage.new():preview(h,body,wheels,samples,{})),
            "a manual of 0 is no manual")
        for _,bad in ipairs({-.1,1.2,0/0,"half"}) do
            local refused=Stage.new():preview(h,body,wheels,samples,{manual=bad})
            check(not refused.valid and refused.issue=="invalid_manual","the stage refuses a manual of "..tostring(bad))
        end
        check(same(Stage.new():preview(h,body,wheels,samples,{manual_held=true}),Stage.new():preview(h,body,wheels,samples,{})),
            "a stick that holds a manual sends none by itself")
        local refused=Stage.new():preview(h,body,wheels,samples,{manual=.5,manual_held=1})
        check(not refused.valid and refused.issue=="invalid_manual","the stage refuses a manual_held that is not true or false")
    end)
    case(function() -- Without the assist, moving the pivot cannot make the bike correct its own pitch.
        for _,nose in ipairs({false,true}) do
            local function lever(pitch,free)
                local shift
                run({steps=1,speed=4,pitch=nose and -pitch or pitch,
                    controls=function() return {manual_unassisted=free,manual=not nose and .565 or 0,nose=nose and .565 or 0} end,
                    each=function(_,_,out) shift=out.manual_shift end})
                return shift
            end
            local at20,at30=lever(20,true),lever(30,true)
            check(math.abs(at20-at30)<1e-8 and (nose and -at20 or at20)>.04,"the same stick gives the same weight shift")
            check(math.abs(lever(20,false)-lever(30,false))>.3 and lever(20,nil)==lever(20,false),
                "the default assist still corrects toward the angle the stick asks for")
        end
        local flat=Ground.plane(0,0)
        local b,w=place(flat,4)
        local refused=Stage.new():preview(h,b,w,contacts(flat,b,0),{manual=.7,manual_unassisted=1})
        check(not refused.valid and refused.issue=="invalid_manual","only a boolean can turn off the assist")
    end)
    case(function() -- The rider can balance either wheel with small corrections and then drop or hop out.
        for _,nose in ipairs({false,true}) do
            local sign=nose and -1 or 1
            local function trial(amount,hold,exit)
                local pitch,hop,started,up={},false,0,false
                local ride=run({steps=15+hold+(exit and 95 or 0),speed=4,controls=function(step)
                    local i=step-15
                    local m=i>0 and i<=hold and amount(i) or 0
                    return {manual_unassisted=true,manual=not nose and m or 0,nose=nose and m or 0,
                        hop=exit=="pop" and i==hold+1}
                end,each=function(step,b,out)
                    pitch[step-15]=sign*pitch_of(b)
                    local active=out.nose_manual_active or out.manual_active
                    if active and not up then started+=1 end
                    up=active
                    if out.hop_applied then hop=true end
                end})
                check(ride.refused==0,"all free manual steps are accepted")
                return pitch,hop,started
            end
            local function hold(i) return .565 end
            local flat,_,lifts=trial(hold,135,"release")
            check(lifts==1 and flat[60]>28 and flat[135]>25 and flat[135]<36 and math.abs(flat[210])<1,
                "one lift, time to respond near the balance point, then both wheels down")
            local eased,pop=trial(function(i) return math.min(.565,.025*i) end,90,"pop")
            check(eased[10]<1 and eased[90]>28 and pop and math.abs(eased[180])<1,"a gradual push can still lift and hop")
            local low,_,tries=trial(function() return .5 end,180)
            local high=trial(function() return .75 end,78)
            check(tries==1 and low[45]>25 and low[180]<1 and high[78]>40,
                "too little drops the wheel once and too much keeps tipping")
            for _,way in ipairs({-1,1}) do
                local function push(i) return i>=42 and i<=49 and .565+way*.185 or .565 end
                local missed=trial(push,135)
                local saved=trial(function(i) return i>=55 and i<=62 and .565-way*.255 or push(i) end,135)
                check((missed[135]-flat[135])*way>8 and math.abs(saved[135]-flat[135])<1,
                    "counter-pressure arrests the drift before it runs away")
            end
        end
    end)
    case(function() -- R3 on the rising wheel should land like a pop from a steady manual.
        for _,nose in {false,true} do
            for _,free in {false,true} do
                for _,grade in {-.08,0,.08} do
                    local ground=Ground.plane(0,grade)
                    local held=nose and 24 or 18
                    local sign=nose and -1 or 1
                    local function launch(kind,duration)
                        local pop,touch,air,peak,rising=false,nil,0,0,0
                        local ride=run({ground=ground,steps=15+duration+95,speed=4,controls=function(step)
                            local i=step-15
                            local m=i>0 and i<=duration and (free and .565 or 1) or 0
                            return {manual_unassisted=free,manual=not nose and m or 0,nose=nose and m or 0,
                                hop=i==duration+1,hop_kind=kind}
                        end,each=function(_,body,out)
                            if out.hop_applied then pop=true;rising=-sign*body.angular_velocity[1]
                            elseif pop and not touch and not out.grounded then
                                air+=1
                                if air<=17 then peak=math.max(peak,math.abs(out.torque[1])) end
                            elseif pop and not touch and air>0 then touch=sign*pitch_of(body,ground) end
                        end})
                        check(ride.refused==0 and air>=41 and touch and math.abs(pitch_of(ride.body,ground))<1,
                            "full hop followed by both tyres settling")
                        return touch,rising,peak
                    end
                    local touch,rising,peak=launch("quick",held)
                    check(rising>.5 and touch>0 and touch<9,
                        string.format("a rising manual lands on its supporting wheel at %.1f degrees",touch))
                    check(peak<=Forces.tuning().air_pitch_torque+1e-6,"the follow-through shares the air pitch cap: "..peak)
                    if grade==0 and free then
                        local flick=launch("flick",held)
                        check(flick>25,"a flick preserves the pitch the rider put into it")
                        local quick=launch("quick",60)
                        local steady=launch("flick",60)
                        check(math.abs(quick-steady)<1e-6,"popping from a steady manual needs no follow-through")
                    end
                end
            end
        end
    end)
    case(function() -- A held manual: the front lifts at once, holds where the stick puts it on the rear wheel alone, coasts, and touches down again.
        -- The low end of the band, the middle and the top: 20 degrees, 28.2, and 36.4 just past the balance at 33.1.
        for _,speed in ipairs({4,7}) do
            for _,row in ipairs({{m=.01,pitch=20.0},{m=.5,pitch=28.2},{m=1,pitch=36.4},{m=.5,pitch=28.2,pedal=true}}) do
                local what=string.format("m=%.2f at %d m/s%s",row.m,speed,row.pedal and " with A held" or "")
                local ride,rows=manual({m=row.m,speed=speed,pedal_before=row.pedal and 1 or nil,
                    during=row.pedal and function() return {pedal=1} end or nil})
                local lifted,pedalled,held,low,high,bottom=nil,false,true,math.huge,-math.huge,math.huge
                local down,closing,before,fastest,caught,rear_caught,bounced=nil,nil,nil,0,0,false,false
                local function front_closing(r)
                    return r.samples[1].contact.status=="hit" and -M.point_velocity(r.body,r.samples[1].contact.point)[2] or 0
                end
                for step,r in rows do
                    if r.hold then
                        if not lifted and r.front>.02 then lifted=r.t*h end
                        if r.out.pedaling then pedalled=true end
                        if r.t*h>=1 and r.t*h<=2 then
                            if r.rear>.005 then held=false end
                            low,high,bottom=math.min(low,r.pitch),math.max(high,r.pitch),math.min(bottom,r.front)
                        end
                    elseif r.released then
                        if not down then fastest=math.max(fastest,front_closing(r)) end
                        if not down and r.front<=.005 then
                            down=(r.t-120)*h
                            closing,before=front_closing(r),front_closing(rows[step-1])
                        end
                        if down and r.front>.01 then bounced=true end
                        -- Over the whole release: the kernel meets the front on the forecast sample, a step before the
                        -- measured one shows it down.
                        if bit32.band(r.out.landing_recovery_mask,1)~=0 then caught+=1 end
                        if bit32.band(r.out.landing_recovery_mask,2)~=0 then rear_caught=true end
                    end
                end
                check(ride.refused==0 and ride.torque<2000,what..": every step sent under the caps: "..ride.refused.." "..ride.torque)
                check(lifted and lifted<=.2,what..": the front is up within .2 s: "..tostring(lifted))
                check(held,what..": on the rear wheel alone from 1 s to 2 s")
                check(bottom>=.2,what..": the front tyre at least .2 m up: "..bottom)
                check(math.abs(low-row.pitch)<=1.5 and math.abs(high-row.pitch)<=1.5,
                    string.format("%s: holds %.1f to %.1f degrees",what,low,high))
                check(not pedalled,what..": the rider coasts in a manual")
                check(down and down<=.6,what..": let go, the front is down within .6 s: "..tostring(down))
                -- Let go, the front falls about as fast as gravity alone drops it (1.6 m/s from 28 degrees), and the
                -- landing approach slows it to half a metre a second. The kernel meets that as it meets any touchdown:
                -- at m=.01 and m=1 its catch holds the front alone for one step. Looked for only from the measured
                -- touchdown on, a step after that catch, the check read none.
                check(fastest>1 and before<.6 and closing<.5,
                    string.format("%s: slowed from %.2f m/s to %.2f, then %.2f on the ground",what,fastest,before,closing))
                check(caught<=1 and not rear_caught and not bounced,
                    what..": an ordinary touchdown, caught at most one step on the front, and no bounce: "..caught)
            end
        end
    end)
    case(function() -- On a slope the manual holds the same angle to the surface, uphill and down.
        for _,row in ipairs({{grade=.08,m=.5,pitch=28.2},{grade=.08,m=1,pitch=36.4},{grade=-.15,m=.5,pitch=28.2},{grade=-.15,m=1,pitch=36.4}}) do
            local ground=Ground.plane(0,row.grade)
            local ride,rows=manual({m=row.m,ground=ground,hold=150})
            local low,high=math.huge,-math.huge
            for _,r in rows do if r.hold and r.t*h>=1.5 and r.t*h<=2.5 then low,high=math.min(low,r.pitch),math.max(high,r.pitch) end end
            check(ride.refused==0 and math.abs(low-row.pitch)<=1.5 and math.abs(high-row.pitch)<=1.5,
                string.format("a grade of %.2f at m=%.1f holds %.1f to %.1f degrees to the surface",row.grade,row.m,low,high))
        end
    end)
    case(function() -- Bumps under the rear wheel: the manual rides over them and is still held a second later.
        for _,bump in ipairs({.05,.08,.12}) do
            for _,row in ipairs({{m=.75,pitch=32.3},{m=1,pitch=36.4}}) do
                -- The rear wheel reaches it about 1.2 s into the manual, and leaves it 1.3 s before the end.
                local ground=Ground.bump(4.5,bump,.6)
                local most,last=-math.huge,nil
                local over=run({steps=215,speed=4,ground=ground,controls=function(step) return {manual=step>15 and row.m or 0} end,
                    each=function(step,body,out)
                        local p=pitch_of(body)
                        most=math.max(most,p)
                        if step==215 then last={pitch=p,active=out.manual_active} end
                    end})
                check(over.refused==0 and most<65,string.format("a %d cm bump at m=%.2f: %.1f degrees, %d refused packets (first %s)",
                    bump*100,row.m,most,over.refused,tostring(over.first_issue)))
                check(last.active==true and math.abs(last.pitch-row.pitch)<=1.5,
                    string.format("and the manual is still held a second after it: %.1f degrees",last.pitch))
            end
        end
    end)
    case(function() -- A held manual rides over a bump or a kicker at a jog: the throw above 17.9 degrees is the lift's alone.
        -- The offset is measured along the surface under the rear wheel, so a rising face reads a bike at 34 degrees
        -- to level as about 17 to its ground. With the throw allowed there in a held manual, it threw the bike up
        -- the face at 450 to 630 N*m, and over the crest the bike went past its balance and over backwards (89 to
        -- 90 degrees). With the throw ending at 17.9 it rode on at 34 to 38.
        for _,row in ipairs({
            {what="an 8 cm bump .6 m long at 2 m/s",ground=Ground.bump(4.5,.08,.6),speed=2,m=1,pitch=36.4},
            {what="an 8 cm bump .8 m long at 2.5 m/s",ground=Ground.bump(4.5,.08,.8),speed=2.5,m=.88,pitch=34.4},
            {what="an 8 cm bump .8 m long at 3 m/s",ground=Ground.bump(4.5,.08,.8),speed=3,m=1,pitch=36.4},
            {what="a 16 degree kicker onto a 20 cm deck at 4 m/s",ground=Ground.kicker(6,math.rad(16),.3,.2),speed=4,m=.88,pitch=34.4},
        }) do
            local most,last=-math.huge,nil
            local ride=run({steps=215,speed=row.speed,ground=row.ground,controls=function(step) return {manual=step>15 and row.m or 0} end,
                each=function(step,body,out)
                    local p=pitch_of(body)
                    most=math.max(most,p)
                    if step==215 then last={pitch=p,active=out.manual_active} end
                end})
            check(ride.refused==0 and most<45,string.format("%s at m=%.2f: no fall, at most %.1f degrees",row.what,row.m,most))
            check(last.active==true and math.abs(last.pitch-row.pitch)<=1.5,
                string.format("%s: the manual is still held after it at %.1f degrees",row.what,last.pitch))
        end
    end)
    case(function() -- A bump or a kicker met in the last half second of the lift does not throw the bike over.
        -- Until the front first came up to the stick's offset, the wide throw was judged along the surface under the
        -- rear wheel, and the front reads as up only within a centimetre or two of that offset. A face met while the
        -- law crept up the last degree read a bike at 33 degrees to the road as about 17 to the face, kept the throw
        -- on at up to 800 N*m, and the bike went over backwards at the crest (88 to 90 degrees). Each row puts the
        -- bump where the rear hub is `after` seconds after the stick on a flat ride.
        local t=Forces.tuning()
        local stick=16
        local function rear_z(body)
            return M.add(body.center_of_mass,M.turn(M.normalized(body.orientation),M.sub(G.rear_axle,G.com)))[3]
        end
        local function controls(m) return function(step) return {manual=step>=stick and m or 0} end end
        for _,row in ipairs({
            {what="an 8 cm bump .8 m long at 2 m/s",ground=function(at) return Ground.bump(at,.08,.8) end,speed=2,m=1,after={.45,.52,.58}},
            {what="an 8 cm bump .8 m long at 2.5 m/s",ground=function(at) return Ground.bump(at,.08,.8) end,speed=2.5,m=1,after={.45}},
            {what="a 12 cm bump 1.2 m long at 3 m/s",ground=function(at) return Ground.bump(at,.12,1.2) end,speed=3,m=.75,after={.5}},
            {what="a 16 degree kicker onto a 20 cm deck at 4 m/s",ground=function(at) return Ground.kicker(at,math.rad(16),.3,.2) end,
                speed=4,m=.88,after={.5}},
            {what="a 16 degree kicker onto a 20 cm deck at 4 m/s",ground=function(at) return Ground.kicker(at,math.rad(16),.3,.2) end,
                speed=4,m=1,after={.55}},
            {what="a 16 degree kicker onto a 20 cm deck at 5 m/s",ground=function(at) return Ground.kicker(at,math.rad(16),.3,.2) end,
                speed=5,m=1,after={.5}},
        }) do
            local target=t.manual_low+(t.manual_high-t.manual_low)*row.m
            local hold=math.deg(math.acos(target/math.sqrt(.4158^2+.637^2))-math.atan2(.637,.4158))
            for _,after in ipairs(row.after) do
                local meet=stick+math.floor(after/h+.5)
                local at
                run({steps=meet,speed=row.speed,controls=controls(row.m),each=function(step,body) if step==meet-1 then at=rear_z(body) end end})
                local steps=meet+math.floor(2.4/h)
                local most,last=-math.huge,nil
                local ride=run({steps=steps,speed=row.speed,ground=row.ground(at),controls=controls(row.m),each=function(step,body,out)
                    local p=pitch_of(body)
                    most=math.max(most,p)
                    if step==steps then last={pitch=p,active=out.manual_active} end
                end})
                local what=string.format("%s at m=%.2f, met %.2f s after the stick",row.what,row.m,after)
                check(ride.refused==0 and most<45,string.format("%s: no fall, at most %.1f degrees",what,most))
                check(last.active==true and math.abs(last.pitch-hold)<=1.5,
                    string.format("%s: the manual is still held after it at %.1f degrees against %.1f",what,last.pitch,hold))
            end
        end
    end)
    case(function() -- Too far back: past where the rider can hold it the bike goes over, B saves it, and inside the window it comes back.
        local over
        run({steps=60,speed=4,pitch=46,controls=function() return {manual=1} end,each=function(step,body)
            if not over and pitch_of(body)>65 then over=step*h end
        end})
        check(over and over<=.75,"at 46 degrees on full stick the bike goes over: "..tostring(over))
        local most,last=-math.huge,0
        run({steps=120,speed=4,pitch=46,controls=function(step) return {manual=1,brake=step>12 and step<=27 and 1 or 0} end,
            each=function(step,body) most=math.max(most,pitch_of(body));last=pitch_of(body) end})
        check(most<50 and math.abs(last-36.4)<=1.5,string.format("a quarter second of B from .2 s saves it: at most %.1f, back to %.1f",most,last))
        most,last=-math.huge,0
        run({steps=120,speed=4,pitch=44,controls=function() return {manual=1} end,
            each=function(step,body) most=math.max(most,pitch_of(body));last=pitch_of(body) end})
        check(most<46 and math.abs(last-36.4)<=1.5,string.format("at 44 degrees it comes back by itself: at most %.1f, back to %.1f",most,last))
    end)
    case(function() -- A manual slowing to a walk: the rider puts the front down.
        local slow,front=nil,nil
        local ride=run({steps=420,speed=1.6,controls=function(step) return {manual=step>15 and .5 or 0} end,each=function(step,body,out,wheels,samples)
            local speed=M.length(body.linear_velocity)
            if not slow and step>15 and speed<1 then slow=step end
            if slow and step>=slow+36 then
                check(gap(samples[1])<=.005 and out.manual_active==false,"under 1 m/s the front is down: "..step.." "..gap(samples[1]))
            end
            front=front or gap(samples[1])>.1 and step
        end})
        check(ride.refused==0 and front and slow,"the manual lifts at 1.6 m/s and slows below 1 m/s: "..tostring(front).." "..tostring(slow))
    end)
    case(function() -- Steering a manual carves the bike round on its back wheel, the way the bars turn it on two, more gently.
        local function yawed(m)
            local first,last,lean,count
            lean,count=0,0
            run({steps=165,speed=4,controls=function(step) return {manual=m and step>15 and m or nil,steer=step>60 and 1 or 0} end,
                each=function(step,body,out)
                    local yaw,_,leaned=World.attitude(body)
                    if step==105 then first=yaw end
                    if step==165 then last=yaw end
                    if step>105 then lean+=leaned;count+=1 end
                    if m and step>=60 then check(out.manual_active==true,"still in the manual while it carves") end
                end})
            return (last-first)/(60*h),lean/count
        end
        local rate,lean=yawed(.5)
        local two,two_lean=yawed(nil)
        check(rate*two>0 and math.abs(rate)>=.3 and math.abs(rate)<=.6,string.format("it carves at %.2f rad/s, the way steering turns at %.2f",rate,two))
        check(lean*two_lean>0,string.format("leaning into the carve as into a turn: %.3f and %.3f",lean,two_lean))
    end)
    case(function() -- In a manual the bars are drawn along the carve's path, not at the stick's lock: the lifted front steers nothing.
        local wb,most_seen,least_seen=Forces.tuning().wheelbase,0,math.huge
        for _,row in ipairs({{1.6,1},{2,1},{2.5,1},{2,.5},{4,1},{6,-1}}) do
            local speed,steer=row[1],row[2]
            local what=string.format("steer %.1f at %.1f m/s",steer,speed)
            local carved=0
            run({steps=165,speed=speed,controls=function(step) return {manual=step>15 and .5 or nil,steer=step>60 and steer or 0} end,
                each=function(step,body,out)
                    if step>120 and out.manual_active==true then
                        local v=math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2)
                        local path=math.atan(math.abs(out.manual_carve_rate)*wb/math.max(v,.5))
                        local share=math.abs(out.front_steer_angle)/path
                        -- The bars' steer angle, which gives a little less heading than itself on the raked and leaned fork.
                        check(share<=1.15 and share>=.8,string.format("%s, step %d: the bars %.3f rad, the carve's path %.3f",what,step,out.front_steer_angle,path))
                        check(out.front_steer_angle*steer<0,what..": turned the way the stick carves")
                        most_seen,least_seen=math.max(most_seen,share),math.min(least_seen,share)
                        carved+=1
                    end
                end})
            check(carved==45,what..": a manual carving through the steps measured: "..carved)
        end
        print(string.format("MEASURE manual bars: %.2f to %.2f of the carve's path",least_seen,most_seen))
    end)
    case(function() -- A hop from a manual pops off the back wheel and lands near level; holding the manual after landing lifts it again.
        local hop_step,air,landed,landing,lifted
        local ride=run({steps=330,speed=4,controls=function(step)
            if step<=15 then return {} end
            if step<=75 then return {manual=.5} end
            if step==76 then return {manual=0,hop=true} end
            if step>=150 then return {manual=.5} end
            return {manual=0}
        end,each=function(step,body,out,wheels,samples)
            if step==76 then hop_step=out.hop_applied end
            local any=gap(samples[1])<=.005 or gap(samples[2])<=.005
            if step>76 then
                if not any and not landed then air=(air or 0)+1 elseif air and not landed then landed=step;landing=pitch_of(body) end
            end
            if step>=150 and gap(samples[1])>.2 and not lifted then lifted=step end
        end})
        check(hop_step==true and ride.refused==0,"the hop leaves from the manual")
        -- A full hop is 45 steps in the air (it was 58 when it rose 1 m).
        check(air and air>=43,"a full hop: "..tostring(air).." steps in the air")
        check(landing and math.abs(landing)<15,"landing near level: "..tostring(landing))
        check(landed and landed<150 and lifted and lifted<=180,"and the manual lifts again after it: "..tostring(lifted))
    end)
    case(function() -- B in a manual brings the front down and keeps it down: the rider has no throw against the brake.
        -- The throw lifts the bike from the front wheel to 17.9 degrees, where the weight shift holds it. Allowed again
        -- whenever the bike was lower, it held a braked manual at 12 to 15 degrees on up to 800 N*m until the bike
        -- slowed to a walk, about 2 s, with the drawn rider at the .20 m it can shift.
        local limit=Forces.proposed_body().mass*9.8*Forces.tuning().manual_hold_back+1e-6
        for _,row in ipairs({{m=.01,within=1},{m=.5,within=1},{m=1,within=2.5}}) do
            -- B from 1.5 s into the manual, and B from .2 s, while the front is still going up; the stick held.
            for _,from in ipairs({90,12}) do
                local most,down,relift=-math.huge,nil,false
                local ride=run({steps=15+from+240,speed=4,controls=function(step)
                    return {manual=step>15 and row.m or 0,brake=step>15+from and 1 or 0}
                end,each=function(step,body,out,wheels,samples)
                    if step<=15+from then return end
                    most=math.max(most,out.manual_couple)
                    if not down and gap(samples[1])<=.005 then down=(step-15-from)*h end
                    if down and gap(samples[1])>.03 then relift=true end
                end})
                local what=string.format("m=%.2f, B from %.2f s",row.m,from*h)
                check(ride.refused==0 and most<=limit,string.format("%s: the rider lifts with no more than the shift, %.0f N*m",what,most))
                check(down and down<=row.within,what..": the front comes down: "..tostring(down))
                check(not relift,what..": and stays down while B is held")
            end
        end
        local lifted=false
        run({steps=120,speed=4,controls=function() return {manual=.5,brake=1} end,each=function(step,body,out,wheels,samples)
            if out.manual_active or gap(samples[1])>.02 then lifted=true end
        end})
        check(not lifted,"with B held on both wheels the stick does not lift the front")
    end)
    case(function() -- A throw is one movement: held below 17.9 degrees for over a second, the rider has no more of it.
        local t=Forces.tuning()
        local limit=Forces.proposed_body().mass*9.8*t.manual_hold_back+1e-6
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,4)
        local a=-math.rad(12)
        body.orientation={math.sin(a/2),0,0,math.cos(a/2)}
        body.center_of_mass={0,R-M.turn(body.orientation,M.sub(G.rear_axle,G.com))[2]-.005,0}
        -- The same pitched body every step, so nothing but the rider's throw can lift it.
        local stage,thrown,late=Stage.new(),0,0
        for step=1,90 do
            local out,candidate=stage:preview(h,body,wheels,contacts(flat,body,0),{manual=.01})
            check(out.valid and out.manual_active,"the manual is on at step "..step..": "..tostring(out.issue))
            stage:_adopt(candidate);wheels=out.wheels
            if out.manual_couple>limit then thrown+=1;if step>62 then late+=1 end end
        end
        check(thrown>=55 and thrown<=61 and late==0,"a second of throw, then the weight shift alone: "..thrown.." "..late)
        -- A rider pulls a low manual back up after a small bump without putting the front down.
        for _,m in ipairs({.01,.5,.75}) do
            local touched=false
            local ride=run({steps=215,speed=4,ground=Ground.bump(4.5,.05,.6),controls=function(step) return {manual=step>15 and m or 0} end,
                each=function(step,body,out,wheels,samples) if step>60 and gap(samples[1])<=.005 then touched=true end end})
            check(ride.refused==0 and not touched,string.format("a 5 cm bump at m=%.2f is ridden with the front up",m))
        end
    end)
    case(function() -- A and the stick held from a stop: the bike pedals up to the start speed, lifts once, and coasts down to a walk.
        -- With one speed for starting and ending a manual, the bike never got past 1.05 m/s: the front lifted 14 to 16
        -- times in 10 s and the pedal stopped and started 37 to 41 times.
        local t=Forces.tuning()
        for _,m in ipairs({.01,.5,1}) do
            local lifts,up,switches,last,lift_speed,down_speed=0,false,0,nil,nil,nil
            local ride=run({steps=600,controls=function() return {pedal=1,manual=m} end,each=function(step,body,out,wheels,samples)
                local speed=math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2)
                local front=gap(samples[1])
                if front>.05 and not up then up=true;lifts+=1;lift_speed=lift_speed or speed
                elseif front<=.005 and up then up=false;down_speed=down_speed or speed end
                if last~=nil and last~=out.pedaling then switches+=1 end
                last=out.pedaling
            end})
            local what=string.format("m=%.2f",m)
            check(ride.refused==0 and lifts>=1 and lifts<=2,what..": the front lifts once a cycle, not every quarter second: "..lifts)
            check(lift_speed and lift_speed>=t.manual_start_speed-.1,what..": from the start speed: "..tostring(lift_speed))
            check(switches<=4,what..": the cranks stop and start "..switches.." times in 10 s")
            -- The speed along the surface, not along the pitched body: a 28 degree manual came down at 1.13 m/s.
            check(down_speed and down_speed<=t.manual_min_speed+.05,what..": the manual coasts down to a walk: "..tostring(down_speed))
        end
    end)
    case(function() -- Up a street grade with A and the stick held from a stop: one lift, then the rider pedals on up.
        -- Trial mn5, up a 10 degree grade: pedalled to the start speed, the front lifted, the bike fell below a walk
        -- in .4 s, the front came down and the rider pedalled again, every 1.6 s. Here, before the manual waited for
        -- the stick to be let go, it lifted seven times in 10 s up 8% and 10% and five up 17.6%, and the cranks
        -- started and stopped 10 to 14 times.
        for _,grade in ipairs({.08,.1,.176}) do
            local lifts,up,switches,last=0,false,0,nil
            local ride=run({steps=600,ground=Ground.plane(0,grade),controls=function() return {pedal=1,manual=.5} end,
                each=function(step,body,out,wheels,samples)
                    local front=gap(samples[1])
                    if front>.05 and not up then up=true;lifts+=1 elseif front<=.005 and up then up=false end
                    if last~=nil and last~=out.pedaling then switches+=1 end
                    last=out.pedaling
                end})
            local what=string.format("up %.1f%%",grade*100)
            check(ride.refused==0 and lifts==1,what..": the front lifts once in 10 s: "..lifts)
            check(switches<=3,what..": the cranks stop and start "..switches.." times")
            check(last==true,what..": and the rider is pedalling up the hill at the end")
        end
    end)
    case(function() -- Up a bumpy street grade with A and the stick held from a stop: still one manual.
        -- Mapping sends no manual on a step with neither wheel on the ground, and the manual that slowed to a walk took
        -- that zero for the stick let go: over a 2 to 5 cm bump every 3 m the bike went into 8 or 9 manuals in 20 s.
        local function bumpy(grade,height)
            local function s(z) return z<2 and -1 or ((z-2)%3)/.5 end
            return {height=function(x,z) local u=s(z) return z*grade+((u>=0 and u<1) and height*.5*(1-math.cos(2*math.pi*u)) or 0) end,
                grad=function(x,z) local u=s(z) return 0,grade+((u>=0 and u<1) and height*math.pi*math.sin(2*math.pi*u)/.5 or 0) end}
        end
        for _,row in ipairs({{grade=.08,height=.02},{grade=.1,height=.035},{grade=.176,height=.05}}) do
            local starts,manual,air=0,false,0
            local ride=run({steps=1200,ground=bumpy(row.grade,row.height),controls=function() return {pedal=1,manual=.5} end,
                each=function(step,body,out,wheels,samples)
                    if out.manual_active and not manual then starts+=1 end
                    manual=out.manual_active
                    local grounded=false
                    for i=1,2 do grounded=grounded or samples[i].contact.status=="hit" and Forces.eligible_support(body,samples[i],.005,.10) end
                    if not grounded then air+=1 end
                end})
            local what=string.format("up %.1f%% over %.1f cm bumps",row.grade*100,row.height*100)
            check(ride.refused==0 and air>0,what..": the bumps take both wheels off the ground on "..air.." steps")
            check(starts==1,what..": one manual in 20 s with the stick held: "..starts)
        end
    end)
    case(function() -- A manual that slowed to a walk starts again once the stick has been let go; one B put down, once B is.
        local t=Forces.tuning()
        -- On the flat from a stop with A held: up at the start speed, coasting down to a walk, pedalled on with the
        -- stick still held and no second lift at the start speed. Let go for half a second and pulled again, it lifts.
        local lifts,up,down_speed,pedalled={},false,nil,false
        local ride=run({steps=720,controls=function(step)
            return {pedal=1,manual=(step<=480 or step>510) and .5 or 0}
        end,each=function(step,body,out,wheels,samples)
            local front=gap(samples[1])
            if front>.05 and not up then up=true;lifts[#lifts+1]=step
            elseif front<=.005 and up then up=false;down_speed=down_speed or M.length(body.linear_velocity) end
            if step>420 and step<=480 and out.pedaling then pedalled=true end
        end})
        check(ride.refused==0 and lifts[1] and lifts[1]*h<1,"the front lifts from a stop: "..tostring(lifts[1]))
        check(down_speed and down_speed<=t.manual_min_speed+.05,"and comes down at a walk: "..tostring(down_speed))
        check(pedalled and not (lifts[2] and lifts[2]<=510),"the rider pedals on with the stick held, and it does not lift: "..tostring(lifts[2]))
        check(#lifts==2 and lifts[2]>510 and (lifts[2]-510)*h<=.3,"let go and pulled again, it lifts: "..tostring(lifts[2]))
        -- B puts a manual down and stops the bike, the stick held: let go of B, A pedals it to the start speed and the
        -- front lifts, as it did before the manual waited for the stick.
        local braked,relift=false,nil
        run({steps=420,speed=4,controls=function(step)
            if step<=15 then return {} end
            return {manual=.5,brake=step>105 and step<=225 and 1 or 0,pedal=step>225 and 1 or 0}
        end,each=function(step,body,out,wheels,samples)
            if step>105 and step<=225 and gap(samples[1])<=.005 then braked=true end
            if step>225 and not relift and gap(samples[1])>.05 then relift=step end
        end})
        check(braked and relift and (relift-225)*h<1.5,"after B the held stick lifts the front again: "..tostring(relift))
    end)
    case(function() -- Up a kerb ramp onto the sidewalk, a manual started on the ramp still reaches its angle.
        -- Trial mn4: the stick held at .88 from 2.4 degrees up a kerb ramp. The rear wheel went light over the ramp's
        -- crest, struck the 5 cm lip onto the sidewalk and landed from it, each a push up under the rear wheel that
        -- took the front's rise at 20 to 25 degrees, and the bike crawled at 19 to 21 degrees for 1.4 s instead of
        -- going on to 35. The throw ended at 17.9 degrees, where the weight shift alone only just holds the bike. The
        -- ramp is mn4's, as its rear hub measured it, from the rear hub's start.
        local points={{2.40,0},{2.55,.020},{3.40,.068},{4.80,.110},{5.93,.144},{6.55,.145},{7.10,.196}}
        local back=G.rear_axle[3]-G.com[3]
        local function piece(z)
            z-=back
            if z<=points[1][1] then return nil,points[1][2] end
            if z>=points[#points][1] then return nil,points[#points][2] end
            for i=1,#points-1 do
                local a,b=points[i],points[i+1]
                if z<b[1] then local k=(b[2]-a[2])/(b[1]-a[1]);return k,a[2]+k*(z-a[1]) end
            end
        end
        local kerb={height=function(x,z) local _,y=piece(z);return y end,grad=function(x,z) return 0,piece(z) or 0 end}
        local function reaches(ground)
            local at
            local ride=run({steps=170,speed=5.75,ground=ground,controls=function(step)
                return {pedal=step<33 and 1 or 0,manual=step>=36 and .88 or nil}
            end,each=function(step,body) if not at and pitch_of(body)>=30 then at=step*h end end})
            return ride,at
        end
        local over,reached=reaches(kerb)
        local flat,flat_reached=reaches(Ground.plane(0,0))
        check(over.refused==0 and flat.refused==0,"every step of both rides is sent")
        check(reached and flat_reached and reached-flat_reached<=.25,
            string.format("over the kerb the manual reaches 30 degrees within .25 s of the flat road: %s against %s",
                tostring(reached),tostring(flat_reached)))
    end)
    case(function() -- Up a street grade, a lip met while the front comes up does not stall the lift.
        -- Judged against level, a lift up a grade read as up to the stick's angle 7 to 10 degrees short of it, and
        -- the wide throw ended there. A 5 cm lip over .55 m then knocked the bike back to 16 or 17 degrees, where the
        -- weight shift alone barely holds it, and it crawled for a second or more, as mn4 did over its kerb ramp.
        local t=Forces.tuning()
        local stick=36
        local function rear_z(body)
            return M.add(body.center_of_mass,M.turn(M.normalized(body.orientation),M.sub(G.rear_axle,G.com)))[3]
        end
        local function lipped(grade,at)
            local function rise(z) return at and math.clamp((z-at)/.55,0,1)*.05 or 0 end
            return {height=function(x,z) return z*grade+rise(z) end,
                grad=function(x,z) return 0,grade+((at and z>at and z<at+.55) and .05/.55 or 0) end}
        end
        local function ride(row,at,each)
            return run({steps=stick+120,speed=row.speed,ground=lipped(row.grade,at),controls=function(step)
                return {pedal=step<stick and 1 or 0,manual=step>=stick and row.m or nil}
            end,each=each})
        end
        for _,row in ipairs({{grade=.08,speed=5,m=.5,after=.5},{grade=.1,speed=5,m=.5,after=.6},{grade=.12,speed=6,m=.5,after=.5}}) do
            -- The lip starts where the rear hub is `after` seconds after the stick on the plain grade.
            local at
            ride(row,nil,function(step,body) if step==stick+math.floor(row.after/h+.5) then at=rear_z(body) end end)
            local grade=math.deg(math.atan(row.grade))
            local reach=t.manual_low+(t.manual_high-t.manual_low)*row.m
            local want=math.deg(math.acos(reach/math.sqrt(.4158^2+.637^2))-math.atan2(.637,.4158))
            local reached,low=nil,math.huge
            local over=ride(row,at,function(step,body)
                local p=pitch_of(body)-grade
                if step>=stick and not reached and p>=want-2.5 then reached=(step-stick)*h end
                if (step-stick)*h>row.after and not reached then low=math.min(low,p) end
            end)
            local what=string.format("up %d%% at %d m/s, m=%.1f, the lip met %.1f s into the lift",row.grade*100,row.speed,row.m,row.after)
            check(over.refused==0 and reached and reached<=1,string.format("%s: within 2.5 degrees of %.1f in %s s",what,want,tostring(reached)))
            check(low>=21,string.format("%s: knocked back no lower than %.1f degrees",what,low))
        end
    end)
    case(function() -- A hop from any manual pops level: the rider pushes the bars forward on either side of the balance.
        -- With the law past the balance the pop was a 156 N*m nudge: m=.85 landed at 9 degrees and m=.9 at 33, on the
        -- back wheel, near where it goes over.
        -- The pop step alone goes past balance_torque_limit, the arms' shove: by at most a fifth (1430 N*m from m=1).
        local previous
        local limit=Forces.tuning().balance_torque_limit
        for _,m in ipairs({.3,.5,.75,.85,.9,1}) do
            local couple,landing,air,landed,over=nil,nil,0,false,0
            local ride=run({steps=240,speed=4,controls=function(step)
                if step<=15 then return {} end
                if step<76 then return {manual=m} end
                if step==76 then return {manual=0,hop=true} end
                return {manual=0}
            end,each=function(step,body,out,wheels,samples)
                if step==76 then couple=out.hop_applied and out.manual_couple end
                if step~=76 and out.valid then over=math.max(over,M.length(out.balance_torque)-limit) end
                local any=gap(samples[1])<=.005 or gap(samples[2])<=.005
                if step>76 and not landed then
                    if not any then air+=1 elseif air>0 then landed=true;landing=pitch_of(body) end
                end
            end})
            local what=string.format("m=%.2f",m)
            check(ride.refused==0 and air>=43 and landed,what..": a full hop from the manual: "..air)
            check(couple and couple< -500 and couple>=-1.2*limit,what..": the pop pushes the nose down: "..tostring(couple))
            check(over<=1e-6,what..": and no other step goes past the limit: "..over)
            check(landing>=0 and landing<15,what..": lands near level: "..tostring(landing))
            if previous then check(math.abs(landing-previous)<4,string.format("%s: a little higher lands a little higher, %.1f after %.1f",what,landing,previous)) end
            previous=landing
        end
    end)
    -- Nose manuals: the bike on its front wheel with the rear up. The weight the rider shifts is measured against W.
    local W=Forces.proposed_body().mass*M.length(Forces.tuning().gravity)
    -- The angle the nose manual holds to the surface at the low end of the stick's band, the middle and the top.
    local NOSE_HOLD={[.01]=23.05,[.5]=26.6,[1]=30.1}
    local function level_pitch(body) return math.deg(math.asin(math.clamp(M.turn(M.normalized(body.orientation),{0,0,1})[2],-1,1))) end
    -- o.m held forward from step o.before+1 for o.hold steps, then let go for o.after steps, as manual(o) does; o.during
    -- (t,body,folded,forecast) and o.release(t) may also set nose and nose_held. A row a step adds the nose-down pitch
    -- to the surface (nd) and to level (lnd), the speed along the ground and the tilt from world up.
    local function nose(o)
        local before,hold=o.before or 15,o.hold or 120
        local rows={}
        local ride=run({steps=before+hold+(o.after or 60),speed=o.speed or 4,ground=o.ground,pitch=o.pitch,lift=o.lift,push=o.push,
            controls=function(step,body,folded,forecast)
                if step<=before then return {pedal=o.pedal_before} end
                if step<=before+hold then
                    local c=o.during and o.during(step-before,body,folded,forecast) or {}
                    if c.nose==nil then c.nose=o.m end
                    return c
                end
                local c=o.release and o.release(step-before-hold,body) or {}
                if c.nose==nil then c.nose=0 end
                return c
            end,each=function(step,body,out,wheels,samples)
                rows[step]={hold=step>before and step<=before+hold,released=step>before+hold,t=step-before,
                    nd=-pitch_of(body,o.ground),lnd=-level_pitch(body),front=gap(samples[1]),rear=gap(samples[2]),out=out,body=body,
                    speed=math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2),tilt=tilt_of(body)}
            end})
        return ride,rows
    end
    -- Ride's fall: tilted more than 65 degrees from world up for 18 steps in a row.
    local function fell(rows)
        local run_of=0
        for _,r in rows do
            if r.tilt>65 then run_of+=1;if run_of>=18 then return true end else run_of=0 end
        end
        return false
    end
    case(function() -- The nose manual's tuning: its defaults, and a step refused on tuning outside its limits.
        local t=Forces.tuning()
        local defaults={nose_hold_forward=.26,nose_hold_back=.20,nose_low=.23,nose_high=.13,nose_carve_rate=.6,
            nose_carve_lateral=2.5,nose_yaw_damping=300,nose_yaw_torque=300,nose_roll_gain=1.6,
            nose_catch_torque=800,nose_catch_rate=.6,nose_catch_span=.25,nose_catch_seconds=.4,nose_air_seconds=.5,
            nose_brake_fade=.05}
        for name,value in defaults do check(t[name]==value,"the nose manual's "..name.." is "..tostring(t[name])) end
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,4)
        local samples=contacts(flat,body,0)
        local function valid(overrides)
            return Forces.new(Forces.tuning(overrides)):preview(h,body,wheels,samples,Forces.controls({nose_manual=.5})).valid
        end
        check(valid(nil),"the defaults are valid")
        for _,bad in ipairs({{nose_hold_forward=.31},{nose_hold_back=.31},{nose_high=.23},{nose_low=.27},{nose_carve_rate=5},
            {nose_carve_lateral=11},{nose_yaw_torque=1201},{nose_roll_gain=.9},{nose_roll_gain=3.1},
            {nose_catch_torque=1201},{nose_catch_span=0},{nose_catch_seconds=1.1},{nose_air_seconds=1.1},
            {nose_brake_fade=0},{nose_brake_fade=.31}}) do
            local name,value=next(bad)
            check(not valid(bad),"a step is refused on "..name.."="..value)
        end
        for name in defaults do
            for _,value in ipairs({-1,0/0}) do check(not valid({[name]=value}),"a step is refused on "..name.."="..value) end
        end
    end)
    case(function() -- The stage passes the nose manual and refuses a malformed one; the rear manual comes first.
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,4)
        local samples=contacts(flat,body,0)
        local out=Stage.new():preview(h,body,wheels,samples,{nose_manual=.5,nose_manual_held=true})
        check(out.valid and out.nose_manual_active==true and out.manual_active==false and out.manual_couple<0 and out.balance_torque[1]>0,
            "a nose manual on a level bike lifts the rear: "..tostring(out.nose_manual_active).." "..out.manual_couple.." "..out.balance_torque[1])
        local pedalled=Stage.new():preview(h,body,wheels,samples,{pedal=1,nose_manual=.5})
        check(pedalled.valid and pedalled.pedaling==false,"the rider does not pedal in a nose manual")
        local function same(a,b)
            if type(a)~="table" or type(b)~="table" then return a==b end
            for k,v in a do if not same(v,b[k]) then return false end end
            for k in b do if a[k]==nil then return false end end
            return true
        end
        local plain=Stage.new():preview(h,body,wheels,samples,{})
        check(same(Stage.new():preview(h,body,wheels,samples,{nose_manual=0}),plain),"a nose manual of 0 is none")
        check(same(Stage.new():preview(h,body,wheels,samples,{nose_manual_held=true}),plain),"a stick that holds a nose manual sends none by itself")
        for _,bad in ipairs({-.1,1.2,0/0,"half"}) do
            local refused=Stage.new():preview(h,body,wheels,samples,{nose_manual=bad})
            check(not refused.valid and refused.issue=="invalid_manual","the stage refuses a nose manual of "..tostring(bad))
        end
        local refused=Stage.new():preview(h,body,wheels,samples,{nose_manual=.5,nose_manual_held=1})
        check(not refused.valid and refused.issue=="invalid_manual","the stage refuses a nose_manual_held that is not true or false")
        local both=Stage.new():preview(h,body,wheels,samples,{manual=.5,nose_manual=.5,manual_held=true,nose_manual_held=true})
        check(both.valid and both.manual_active==true and both.nose_manual_active==false,"with both asked, it is the manual")
        local slow,slow_wheels=place(flat,1.2)
        check(Stage.new():preview(h,slow,slow_wheels,contacts(flat,slow,0),{nose_manual=.5}).nose_manual_active==false,
            "at 1.2 m/s on both wheels it does not start")
        check(Stage.new():preview(h,body,wheels,samples,{nose_manual=.5,brake=1}).nose_manual_active==false,"nor with B held")
    end)
    case(function() -- A held nose manual: the rear lifts at once, holds where the stick puts it, coasts, and comes down again.
        for _,speed in ipairs({2,4,7}) do
            for _,row in ipairs({{m=.01,shift=-.215},{m=.5,shift=-.166},{m=1,shift=-.116},speed==4 and {m=.5,shift=-.166,pedal=true} or nil}) do
                local what=string.format("m=%.2f at %d m/s%s",row.m,speed,row.pedal and " with A held" or "")
                local hold=NOSE_HOLD[row.m]
                local ride,rows=nose({m=row.m,speed=speed,hold=180,after=60,pedal_before=row.pedal and 1 or nil,
                    during=row.pedal and function() return {pedal=1} end or nil})
                local lifted,engaged,front,low,high,peak,shift,target,pedalled=nil,true,0,math.huge,-math.huge,-math.huge,0,0,false
                local first,last,down,after,ended,again=nil,nil,nil,0,nil,false
                for _,r in rows do
                    if r.hold then
                        if not lifted and r.rear>.02 then lifted=r.t*h end
                        peak=math.max(peak,r.nd)
                        if r.out.nose_manual_active and r.out.pedaling then pedalled=true end
                        if r.t*h>=.25 then
                            engaged=engaged and r.out.nose_manual_active==true and r.out.manual_active==false
                            front=math.max(front,r.front)
                        end
                        if r.t*h>=1.5 and r.t*h<=3 then
                            low,high=math.min(low,r.nd),math.max(high,r.nd)
                            shift=math.max(shift,math.abs(r.out.manual_shift-row.shift))
                            target=math.max(target,math.abs(r.out.manual_target_offset-(.23-.1*row.m)))
                        end
                        if r.t==60 then first=r.speed end
                        if r.t==180 then last=r.speed end
                    elseif r.released then
                        if not down and r.rear<=.02 then down=(r.t-180)*h end
                        if down then after=math.max(after,r.rear) end
                        if not ended and not r.out.nose_manual_active then ended=r.t-180 end
                        if ended and r.out.nose_manual_active then again=true end
                    end
                end
                check(ride.refused==0,what..": every step is sent: "..ride.refused)
                check(lifted and lifted<=.25,what..": the rear is up within .25 s: "..tostring(lifted))
                check(engaged,what..": in the nose manual, not the manual, from .25 s")
                check(front<=.005,what..": the front tyre stays on the ground: "..front)
                check(math.abs(low-hold)<=.6 and math.abs(high-hold)<=.6 and peak<=hold+.5,
                    string.format("%s: holds %.1f to %.1f degrees, at most %.1f",what,low,high,peak))
                check(shift<=.01 and target<1e-6,string.format("%s: the shift within %.4f of %.3f, the target its offset",what,shift,row.shift))
                check(last-first<=0 and last-first>=-.6,string.format("%s: it coasts, %.2f m/s from 1 s to 3 s",what,last-first))
                check(not pedalled,what..": the rider does not pedal in it")
                check(down and down<=.5 and after<=.03,string.format("%s: let go, the rear is down in %s s and stays within %.3f",what,tostring(down),after))
                check(ended and ended*h<=1 and not again,what..": and the nose manual is over by 1 s: "..tostring(ended))
            end
        end
    end)
    case(function() -- The throw lifts the rear: one movement, gone after a second, and the weight shift alone after it.
        local first,reached,later=0,nil,math.huge
        local ride,rows=nose({m=.5,speed=4,hold=120,after=0})
        for _,r in rows do
            if r.t*h<=.1 then first=math.min(first,r.out.manual_couple) end
            if not reached and math.abs(r.nd-NOSE_HOLD[.5])<=1.5 then reached=r.t*h end
            if r.t*h>=1 then later=math.min(later,r.out.manual_couple) end
        end
        check(ride.refused==0 and first<=-790,"the rider throws the front down to lift the rear: "..first)
        check(reached and reached<=1.1,"and the bike is within 1.5 degrees of its hold by 1.1 s: "..tostring(reached))
        check(later>=-(W*.26)-1,"from 1 s the rider holds it with no more than the weight shift: "..later)
        -- The same pitched body every step, 12 degrees nose down with the rear up, so nothing but the throw can lift it.
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,4)
        local a=math.rad(12)
        body.orientation={math.sin(a/2),0,0,math.cos(a/2)}
        body.center_of_mass={0,R-M.turn(body.orientation,M.sub(G.front_axle,G.com))[2]-.005,0}
        local stage,thrown,late=Stage.new(),0,0
        for step=1,90 do
            local out,candidate=stage:preview(h,body,wheels,contacts(flat,body,0),{nose_manual=.01,nose_manual_held=true})
            check(out.valid and out.nose_manual_active,"the nose manual is on at step "..step..": "..tostring(out.issue))
            stage:_adopt(candidate);wheels=out.wheels
            if -out.manual_couple>W*.26 then thrown+=1;if step>62 then late+=1 end end
        end
        check(thrown>=55 and thrown<=61 and late==0,"a second of throw, then the weight shift alone: "..thrown.." "..late)
    end)
    case(function() -- The stick slammed between the ends of the band and the middle does not throw the bike over the bars.
        for _,speed in ipairs({2,4,7}) do
            for _,pattern in ipairs({{.01,1},{1,0},{0,1,.01,1,0}}) do
                local engaged,worst=false,-math.huge
                local ride,rows=nose({m=1,speed=speed,hold=240,after=0,during=function(t) return {nose=pattern[math.floor(t*h/.25)%#pattern+1]} end})
                for _,r in rows do
                    if r.hold then worst=math.max(worst,r.nd);engaged=engaged or r.out.nose_manual_active end
                end
                local what=string.format("at %d m/s through %s",speed,table.concat(pattern,","))
                check(ride.refused==0 and engaged and not fell(rows),what..": in the nose manual and no fall")
                check(worst<=31,string.format("%s: at most %.1f degrees",what,worst))
            end
        end
    end)
    case(function() -- On a street grade a nose manual holds its angle to the surface, uphill and down, and up a hill it slows to a walk.
        for _,row in ipairs({{grade=-.13,speed=3},{grade=-.13,speed=5},{grade=-.08,speed=3},{grade=-.08,speed=5},
            {grade=.08,speed=5},{grade=.13,speed=5},{grade=.08,speed=3,ends={2,2.8}},{grade=.13,speed=3,ends={1.3,1.9}}}) do
            local ground=Ground.plane(0,row.grade)
            local ride,rows=nose({m=.5,speed=row.speed,ground=ground,hold=180,after=0})
            local low,high,ended=math.huge,-math.huge,nil
            for _,r in rows do
                if r.hold and r.t*h>=1.2 and r.t*h<=2 then low,high=math.min(low,r.nd),math.max(high,r.nd) end
                if r.hold and r.t>30 and not ended and not r.out.nose_manual_active then ended=r.t*h end
            end
            local what=string.format("a grade of %.2f at %d m/s",row.grade,row.speed)
            check(ride.refused==0,what..": every step is sent")
            if row.ends then
                check(ended and ended>=row.ends[1] and ended<=row.ends[2],what..": the nose manual ends at a walk at "..tostring(ended))
            else
                check(not ended and math.abs(low-NOSE_HOLD[.5])<=.7 and math.abs(high-NOSE_HOLD[.5])<=.7,
                    string.format("%s: holds %.1f to %.1f degrees to the surface, still held at 2 s: %s",what,low,high,tostring(ended)))
            end
        end
        -- Slowed to a walk up 13% with the stick held, it does not start again; with A held the rider pedals on up.
        for _,pedal in ipairs({0,1}) do
            local ended,again,pedalled,later=nil,false,false,false
            local ride,rows=nose({m=.5,speed=3,ground=Ground.plane(0,.13),hold=360,after=0,during=function() return {pedal=pedal} end})
            for _,r in rows do
                if r.hold then
                    if r.t>30 and not ended and not r.out.nose_manual_active then ended=r.t*h end
                    if ended and r.out.nose_manual_active then again=true end
                    if r.out.nose_manual_active and r.out.pedaling then pedalled=true end
                    if ended and r.out.pedaling then later=true end
                end
            end
            local what="up 13% from 3 m/s with pedal "..pedal
            check(ride.refused==0 and ended and ended>=1.3 and ended<=1.9,what..": it ends at a walk at "..tostring(ended))
            check(not again,what..": and does not start again with the stick held")
            check(not pedalled and (pedal==0 or later),what..": the rider pedals only once the rear is down")
        end
        -- A and the stick held from a stop: the bike pedals to the start speed, lifts once, and coasts down to a walk.
        local lifts,up,lift_speed,down_speed,pedalled=0,false,nil,nil,false
        local ride=run({steps=720,controls=function() return {pedal=1,nose=.5} end,each=function(step,body,out,wheels,samples)
            local speed=math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2)
            local rear=gap(samples[2])
            if rear>.05 and not up then up=true;lifts+=1;lift_speed=lift_speed or speed
            elseif rear<=.005 and up then up=false;down_speed=down_speed or speed end
            if down_speed and out.pedaling then pedalled=true end
        end})
        check(ride.refused==0 and lifts==1,"from a stop the rear lifts once in 12 s: "..lifts)
        check(lift_speed and lift_speed>=1.45 and lift_speed<=1.6,"at the start speed: "..tostring(lift_speed))
        check(down_speed and down_speed>=.95 and down_speed<=1.1,"and comes down at a walk: "..tostring(down_speed))
        check(pedalled,"after which the rider pedals on")
    end)
    case(function() -- B in a nose manual puts the rear down and keeps it down; B held first, the stick lifts nothing.
        for _,speed in ipairs({2,4,7}) do
            for _,m in ipairs({.01,1}) do
                local what=string.format("m=%.2f at %d m/s",m,speed)
                local pressed,down,worst,relift=nil,nil,-math.huge,false
                local ride,rows=nose({m=m,speed=speed,hold=240,after=0,during=function(t) return {brake=t>=90 and 1 or 0} end})
                for _,r in rows do
                    if r.hold and r.t>=90 then
                        if r.t==90 then pressed=r.nd end
                        worst=math.max(worst,r.nd)
                        if not down and r.rear<=.02 then down=(r.t-90)*h end
                        if down and r.rear>.02 then relift=true end
                    end
                end
                check(ride.refused==0 and down and down<=.5,what..": B puts the rear down in "..tostring(down).." s")
                check(worst<=pressed+.1,string.format("%s: tipping no further, at most %.2f from %.2f",what,worst,pressed))
                check(not relift,what..": and it stays down while B is held")
                local rose,engaged=0,false
                local _,first=nose({m=m,speed=speed,hold=120,after=0,during=function() return {brake=1} end})
                for _,r in first do if r.hold then rose=math.max(rose,r.rear);engaged=engaged or r.out.nose_manual_active end end
                check(rose<=.005 and not engaged,string.format("%s: with B held first the rear stays down, %.4f",what,rose))
            end
        end
    end)
    case(function() -- Too far over the bars: placed past the balance, the rider pulls it back as far as 51 degrees, not from 52.
        for _,deg in ipairs({44,48,50,51,52,54,56}) do
            local _,rows=nose({m=1,speed=4,pitch=-deg,before=0,hold=150,after=0})
            if deg<=51 then
                check(not fell(rows) and math.abs(rows[150].nd-30.2)<=.5,string.format("placed at %d, the held stick brings it back to %.1f",deg,rows[150].nd))
            else check(fell(rows),"placed at "..deg..", it goes over the bars") end
        end
        -- Let go after one step, the rear comes down from 50 degrees, and from 52 nothing holds it.
        for _,deg in ipairs({50,52,54}) do
            local _,rows=nose({m=1,speed=4,pitch=-deg,before=0,hold=150,after=0,during=function(t) return {nose=t==1 and 1 or 0,nose_held=false} end})
            if deg==50 then check(not fell(rows) and rows[150].rear<=.02,"let go at 50 degrees the rear comes down: "..rows[150].rear)
            else check(fell(rows),"let go at "..deg..", it goes over the bars") end
        end
    end)
    case(function() -- B past the balance does not throw the bike over the bars: the rider holds the front brake off there.
        -- The front brake's pull at the contact pitches the bike on round it. Whole there, B and the held stick took
        -- a bike placed at 44, 46 and 48 degrees over the bars.
        for _,deg in ipairs({44,46,48}) do
            local _,rows=nose({m=1,speed=4,pitch=-deg,before=0,hold=150,after=0,during=function() return {brake=1} end})
            local over=fell(rows)
            check(rows[1].out.nose_manual_active==true and not over and rows[150].rear<=.02,
                string.format("placed at %d with B held, the rear comes down: over the bars %s, the rear %.3f up",deg,tostring(over),rows[150].rear))
        end
    end)
    case(function() -- Steering a nose manual swings the rear round the front wheel, the way the bars turn the bike on two.
        local rates={}
        for _,speed in ipairs({2.5,4,7}) do
            local two,two_count=0,0
            run({steps=315,speed=speed,controls=function(step) return {steer=step>90 and step<=270 and 1 or 0} end,each=function(step,body)
                if step>150 and step<=270 then two+=body.angular_velocity[2];two_count+=1 end
            end})
            two/=two_count
            for _,steer in ipairs({1,-1,.3}) do
                local what=string.format("steer %.1f at %.1f m/s",steer,speed)
                local yaw,count,most,engaged,low,high,bars,slip=0,0,0,true,math.huge,-math.huge,0,0
                local ride,rows=nose({m=.5,speed=speed,hold=300,after=0,during=function(t) return {steer=t>75 and t<=255 and steer or 0} end})
                for _,r in rows do
                    if r.hold and r.t*h>=.25 then engaged=engaged and r.out.nose_manual_active==true end
                    if r.hold and r.t>75 and r.t<=255 then bars=math.max(bars,math.abs(r.out.front_steer_angle)) end
                    if r.hold and r.t>135 and r.t<=255 then
                        yaw+=r.body.angular_velocity[2];count+=1;most=math.max(most,math.abs(r.body.angular_velocity[2]))
                        low,high=math.min(low,r.nd),math.max(high,r.nd)
                        -- The heading against the travel, both along the ground: the rear swung out round the front.
                        local f,v=M.turn(M.normalized(r.body.orientation),{0,0,1}),r.body.linear_velocity
                        local cross=(f[1]*v[3]-f[3]*v[1])/(math.sqrt(f[1]^2+f[3]^2)*math.sqrt(v[1]^2+v[3]^2))
                        slip=math.max(slip,math.abs(math.deg(math.asin(math.clamp(cross,-1,1)))))
                    end
                end
                yaw/=count
                rates[speed..":"..steer]=yaw
                check(ride.refused==0 and engaged,what..": in the nose manual throughout")
                check(most<=1.15*math.abs(yaw),string.format("%s: a steady carve, at most %.3f against %.3f",what,most,yaw))
                check(math.abs(low-26.9)<=.6 and math.abs(high-26.9)<=.6,string.format("%s: holds %.1f to %.1f degrees",what,low,high))
                check(bars<=.06,string.format("%s: the bars turn no more than %.3f",what,bars))
                check(slip<=2,string.format("%s: once carving, the bike points along its travel within %.1f degrees",what,slip))
                if steer==1 then
                    local band=({[2.5]={-.6,-.5},[4]={-.65,-.55},[7]={-.5,-.4}})[speed]
                    check(yaw>=band[1] and yaw<=band[2] and yaw*two>0,string.format("%s: carves at %.3f rad/s, the way steering turns at %.3f",what,yaw,two))
                end
            end
            local full=rates[speed..":1"]
            check(math.abs(rates[speed..":-1"]+full)<=.01,string.format("at %.1f m/s the other way mirrors it: %.3f against %.3f",speed,rates[speed..":-1"],full))
            local part=rates[speed..":0.3"]/full
            check(part>=.25 and part<=.35,string.format("at %.1f m/s a third of the stick carves %.2f as fast",speed,part))
        end
    end)
    case(function() -- Carved into from a turn on both wheels, the bars come back to the front wheel's path in a few steps.
        -- Cut to that path in one step, they snapped .17 to .18 rad at full lock and .09 at half as the rear came up.
        -- The slowest is 2 m/s. From 1.8 the second at the walk's full lock (walk_lock) before the stick, its turn-in paid
        -- from the speed, left the bike at 1.53 m/s, its speed along its heading under manual_start_speed, so the nose
        -- manual rightly did not lift; 1.57 with the wider lock alone.
        for _,speed in ipairs({2,2.5,4,7}) do
            for _,steer in ipairs({1,.5,-1}) do
                local what=string.format("steer %.1f at %.1f m/s",steer,speed)
                local last,worst,engaged=nil,0,0
                local ride=run({steps=180,speed=speed,controls=function(step) return {steer=steer,nose=step>60 and .5 or nil} end,
                    each=function(step,body,out)
                        if not out.valid then return end
                        if last then worst=math.max(worst,math.abs(out.front_steer_angle-last)) end
                        last=out.front_steer_angle
                        if out.nose_manual_active then engaged+=1 end
                    end})
                check(ride.refused==0 and engaged==120,what..": in the nose manual from the first step of the stick: "..engaged)
                check(worst<=.06,string.format("%s: the bars turn at most %.3f rad in a step",what,worst))
            end
        end
    end)
    case(function() -- Carving on its front wheel at full lock over an 8 cm bump downhill, the bike does not spin round.
        -- Off the bump the bike is in the air for a moment and the nose manual begins again as it lands. The bars were
        -- brought back to the front wheel's path from there at twice the stick's rate, as on the way in, and were left past
        -- it for several steps: yaw 2.2 rad/s at 4 m/s, and at 5 m/s the bike spun round, 89 degrees off its travel. Once
        -- on that path they now keep to it for the rest of the nose manual.
        local FRONT=G.front_axle[3]-G.com[3]
        for _,row in ipairs({{grade=-.08,speed=4,m=.01},{grade=-.08,speed=5,m=.5}}) do
            local what=string.format("an 8 cm bump from %.1f m/s down %d%% at full lock, m=%.2f",row.speed,math.floor(-row.grade*100+.5),row.m)
            local at=FRONT+row.speed*3.2
            local plane,bump=Ground.plane(0,row.grade),Ground.bump(at,.08,.4)
            local ground={height=function(x,z) return plane.height(x,z)+bump.height(x,z) end,
                grad=function(x,z) local px,pz=plane.grad(x,z);local bx,bz=bump.grad(x,z);return px+bx,pz+bz end}
            local ride,rows=nose({m=row.m,speed=row.speed,ground=ground,hold=330,after=0,during=function(t) return {steer=t>60 and 1 or 0} end})
            local met,carving,yaw,slip=nil,false,0,0
            for _,r in rows do
                if not met and r.body.center_of_mass[3]+FRONT>=at then met=r.speed;carving=r.out.nose_manual_active==true end
                yaw=math.max(yaw,math.abs(r.body.angular_velocity[2]))
                local f,v=M.turn(M.normalized(r.body.orientation),{0,0,1}),r.body.linear_velocity
                local fl,vl=math.sqrt(f[1]^2+f[3]^2),math.sqrt(v[1]^2+v[3]^2)
                if vl>=.5 and fl>1e-6 then slip=math.max(slip,math.abs(math.deg(math.asin(math.clamp((f[1]*v[3]-f[3]*v[1])/(fl*vl),-1,1))))) end
            end
            -- Kept on the front wheel, the tyre meets the bump's face pressed down, and on two steps it goes past the
            -- penetration limit, which the kernel refuses.
            check(ride.refused<=2 and met~=nil and carving,string.format("%s: met at %.2f m/s in the nose manual, %d steps refused",
                what,met or -1,ride.refused))
            check(not fell(rows) and yaw<=2 and slip<=30,string.format("%s: no spin, at most %.2f rad/s and %.1f degrees off its travel",what,yaw,slip))
        end
    end)
    case(function() -- Carving on its front wheel into a small bump at pedalling speed, the bike keeps carving and stays up.
        -- With the lean following whatever yaw the bump gave and the twist rolling the pitched body, all three spun
        -- round at 3 to 3.8 rad/s, 89 degrees off their travel, and the two downhill fell. On both wheels the same rides
        -- reach .8 to 1.5 rad/s and 5 to 6 degrees.
        local FRONT=G.front_axle[3]-G.com[3]
        for _,row in ipairs({{grade=0,speed=7.6,steer=1,m=.5},{grade=-.13,speed=4,steer=.5,m=.01},{grade=-.08,speed=6,steer=.5,m=.01}}) do
            local what=string.format("a 5 cm bump from %.1f m/s down %d%%, steer %.1f, m=%.2f",row.speed,math.floor(-row.grade*100+.5),row.steer,row.m)
            -- The front tyre meets the bump about 3.2 s into the ride, carving by then.
            local at=FRONT+row.speed*3.2
            local plane,bump=Ground.plane(0,row.grade),Ground.bump(at,.05,.4)
            local ground={height=function(x,z) return plane.height(x,z)+bump.height(x,z) end,
                grad=function(x,z) local px,pz=plane.grad(x,z);local bx,bz=bump.grad(x,z);return px+bx,pz+bz end}
            local ride,rows=nose({m=row.m,speed=row.speed,ground=ground,hold=330,after=0,during=function(t) return {steer=t>60 and row.steer or 0} end})
            local met,carving,yaw,slip=nil,false,0,0
            for _,r in rows do
                if not met and r.body.center_of_mass[3]+FRONT>=at then met=r.speed;carving=r.out.nose_manual_active==true end
                yaw=math.max(yaw,math.abs(r.body.angular_velocity[2]))
                local f,v=M.turn(M.normalized(r.body.orientation),{0,0,1}),r.body.linear_velocity
                local fl,vl=math.sqrt(f[1]^2+f[3]^2),math.sqrt(v[1]^2+v[3]^2)
                if vl>=.5 and fl>1e-6 then slip=math.max(slip,math.abs(math.deg(math.asin(math.clamp((f[1]*v[3]-f[3]*v[1])/(fl*vl),-1,1))))) end
            end
            check(ride.refused==0 and met~=nil and met>=5 and carving,string.format("%s: met at %.2f m/s in the nose manual",what,met or -1))
            check(not fell(rows),what..": no fall")
            check(yaw<=1.2 and slip<=8,string.format("%s: no spin, at most %.2f rad/s and %.1f degrees off its travel",what,yaw,slip))
        end
    end)
    case(function() -- Carving on its front wheel down a hill at 10 m/s, the steer stick let go or eased: the lean follows the yaw up.
        -- With the lean target held between none and the carve the bars ask for, the stick let go pinned it upright while
        -- the bike still yawed: the lean swung through upright to the other side, the nose manual ended and the bike fell,
        -- 88 degrees over from 7 and 7.6 m/s down 13%, and with the stick eased to .3 it went 84 to 88 degrees over.
        local n=M.unit({0,1,.13})
        for _,row in ipairs({{speed=7,steer=1,m=1,eased=0},{speed=7.6,steer=1,m=1,eased=0},{speed=7.6,steer=1,m=1,eased=.3},
            {speed=7.6,steer=1,m=.5,eased=0},{speed=7.6,steer=.5,m=1,eased=0}}) do
            local what=string.format("from %.1f m/s down 13%%, steer %.1f eased to %.1f, m=%.2f",row.speed,row.steer,row.eased,row.m)
            local ride,rows=nose({m=row.m,speed=row.speed,ground=Ground.plane(0,-.13),hold=330,after=0,
                during=function(t) return {steer=t>60 and (t<=210 and row.steer or row.steer*row.eased) or 0} end})
            local before,after,engaged,speed=0,0,true,0
            for _,r in rows do
                local left=M.turn(M.normalized(r.body.orientation),{1,0,0})
                local lean=math.abs(math.deg(math.asin(math.clamp(M.dot(left,n),-1,1))))
                if r.hold and r.t>150 and r.t<=210 then before=math.max(before,lean) speed=r.speed end
                if r.hold and r.t>210 then after=math.max(after,lean) engaged=engaged and r.out.nose_manual_active==true end
            end
            check(ride.refused==0 and speed>=9.5 and not fell(rows),string.format("%s: at %.1f m/s at the let-go, and no fall",what,speed))
            check(engaged,what..": still in the nose manual")
            check(after<=1.5*before,string.format("%s: leans at most %.1f degrees after, against %.1f carving",what,after,before))
        end
    end)
    case(function() -- Dropped front first with the stick held, the bike lands into the nose manual; with it let go, onto both wheels.
        for _,deg in ipairs({8,18,28,36}) do
            for _,m in ipairs({0,.5,1}) do
                local what=string.format("dropped at %d degrees with m=%.1f",deg,m)
                local _,rows=nose({m=m,speed=4,pitch=-deg,lift=.3,before=0,hold=150,after=0,during=function() return {nose=m,nose_held=m>0} end})
                local touched,engaged,most,down,ever=nil,0,-math.huge,nil,false
                for _,r in rows do
                    if not touched and r.front<=.02 then touched=r.t end
                    ever=ever or r.out.nose_manual_active
                    if touched then
                        most=math.max(most,r.lnd)
                        if r.out.nose_manual_active then engaged+=1 end
                        if not down and r.rear<=.02 then down=(r.t-touched)*h end
                    end
                end
                if m>0 then
                    check(touched and engaged>=128,what..": in the nose manual on "..engaged.." steps after the touch")
                    check(most<=math.max(deg,NOSE_HOLD[m])+.5,string.format("%s: at most %.1f degrees",what,most))
                else
                    check(not ever and down and down<=.45,what..": no nose manual, and the rear is down in "..tostring(down).." s")
                end
            end
        end
    end)
    case(function() -- R3 from a nose manual: a full hop that lands front first and goes back into the nose manual.
        for _,speed in ipairs({3,4,7}) do
            for _,m in ipairs({.01,1}) do
                local what=string.format("m=%.2f at %d m/s",m,speed)
                -- As input sends it: the pop step sends no nose manual, and the stick still holds one.
                local ride,rows=nose({m=m,speed=speed,hold=200,after=0,during=function(t)
                    if t==90 then return {hop=true,nose=0,nose_held=true} end
                    return {}
                end})
                local air,landed,first,landing,worst,back=0,nil,nil,nil,-math.huge,nil
                for _,r in rows do
                    if r.hold and r.t>90 then
                        local front,rear=r.front<=.02,r.rear<=.02
                        if not landed then
                            if not front and not rear then air+=1
                            elseif air>0 then landed=r.t;first=front and (rear and "both" or "front") or "rear";landing=r.lnd end
                        else
                            worst=math.max(worst,r.lnd)
                            if not back and r.out.nose_manual_active then back=(r.t-landed)*h end
                        end
                    end
                end
                -- .75 s for the .61 m full hop (.95 s when it rose 1 m).
                check(ride.refused==0 and air*h>=.70 and air*h<=.80,what..": a full hop, "..air*h.." s in the air")
                check(landed and first~="rear" and landing<=10,string.format("%s: lands %s first at %.1f degrees",what,tostring(first),landing or 0/0))
                check(worst<=NOSE_HOLD[m]+.5,string.format("%s: at most %.1f degrees after",what,worst))
                check(back and back<=.1,what..": and is in the nose manual again in "..tostring(back).." s")
            end
        end
    end)
    case(function() -- The car stop's push in a held nose manual stops the bike without tipping it over the bars.
        -- Ride's stop pushes back along the travel through the centre of mass, at most 5400 N, at the stop's deceleration.
        for _,speed in ipairs({2,4,7}) do
            for _,m in ipairs({.01,1}) do
                for _,decel in ipairs({10,25,45}) do
                    local what=string.format("m=%.2f at %d m/s stopped at %d m/s^2",m,speed,decel)
                    local from=15+72
                    local ride,rows=nose({m=m,speed=speed,hold=72+90,after=1,push=function(step,body)
                        if step<from then return nil end
                        local v=body.linear_velocity
                        local flat=math.sqrt(v[1]^2+v[3]^2)
                        if flat<.05 then return nil end
                        local f=math.min(5400,body.mass*decel)
                        return {-v[1]/flat*f,0,-v[3]/flat*f}
                    end})
                    local held,worst,ended,down=rows[from].lnd,-math.huge,nil,nil
                    check(rows[from].out.nose_manual_active==true and rows[from].rear>.1,what..": held in the nose manual when the push starts")
                    for step=from,from+90 do
                        local r=rows[step]
                        worst=math.max(worst,r.lnd)
                        if not ended and not r.out.nose_manual_active then ended=(step-from)*h end
                        if not down and r.rear<=.005 then down=(step-from)*h end
                    end
                    check(ride.refused==0 and not fell(rows) and worst<=held+.5,string.format("%s: no further over than %.1f from %.1f",what,worst,held))
                    check(ended and ended<=1 and down and down<=1,what..": the nose manual ends with the rear down: "..tostring(ended).." "..tostring(down))
                end
            end
        end
    end)
    -- Where the front axle is 1.2 s into a nose manual begun after 15 steps, and how long to hold it: over the shape, a
    -- metre more, and a second after.
    local FRONT_AXLE=G.front_axle[3]-G.com[3]
    local function met(row) return FRONT_AXLE+row.speed*(1.2+15*h),math.ceil((1.2+(row.length+1)/row.speed+1)/h) end
    case(function() -- A bump or a kerb ramp at walking pace in a nose manual: the rider snaps the weight back, briefly.
        -- Each tips the bike on over the bars faster than the law asks. With no more than the static pull back
        -- (nose_hold_back) every one of these went over the bars.
        for _,row in ipairs({
            {what="a 12 cm bump .4 m long",shape=function(at) return Ground.bump(at,.12,.4) end,length=.4,speed=1.6,m=.3},
            {what="a 12 cm bump .4 m long",shape=function(at) return Ground.bump(at,.12,.4) end,length=.4,speed=1.6,m=1},
            {what="a 12 cm bump .6 m long",shape=function(at) return Ground.bump(at,.12,.6) end,length=.6,speed=1.6,m=.3},
            {what="a 12 cm bump .6 m long",shape=function(at) return Ground.bump(at,.12,.6) end,length=.6,speed=2.5,m=1},
            {what="a 10 cm kerb ramp over .2 m",shape=function(at) return Ground.rise(at,.10,.2) end,length=.2,speed=1.6,m=.3},
            {what="a 10 cm kerb ramp over .2 m",shape=function(at) return Ground.rise(at,.10,.2) end,length=.2,speed=2.5,m=.3},
            {what="a 10 cm kerb ramp over .2 m",shape=function(at) return Ground.rise(at,.10,.2) end,length=.2,speed=2.5,m=1},
            {what="a 15 cm kerb ramp over .2 m",shape=function(at) return Ground.rise(at,.15,.2) end,length=.2,speed=1.6,m=.3},
        }) do
            local what=string.format("%s at %.1f m/s, m=%.1f",row.what,row.speed,row.m)
            local at,hold=met(row)
            local ride,rows=nose({m=row.m,speed=row.speed,ground=row.shape(at),hold=hold,after=0})
            local peak,pulled,most=0,0,0
            for _,r in rows do
                if r.hold then
                    peak=math.max(peak,r.tilt)
                    -- The steps of a lift the rider pulls back past the static limit: at most nose_catch_seconds.
                    if r.out.nose_manual_active and r.rear>.02 then
                        if r.out.manual_couple>W*.20+1 then pulled+=1 end
                    else pulled=0 end
                    most=math.max(most,pulled)
                end
            end
            check(ride.refused==0 and not fell(rows) and peak<=47,string.format("%s: no fall, at most %.1f degrees from world up",what,peak))
            check(most<=25,string.format("%s: the catch pulls past the static limit on %d steps of a lift",what,most))
        end
    end)
    case(function() -- Thrown off the front by a bump or a kerb's top with the stick held, the rider holds the bike's angle in the air.
        -- With no hold in the air every one of these went over the bars once the front left the ground.
        local most_air=Forces.tuning().air_pitch_torque
        for _,row in ipairs({
            {what="an 8 cm bump .4 m long",shape=function(at) return Ground.bump(at,.08,.4) end,length=.4,speed=4,m=.3},
            {what="an 8 cm bump .4 m long",shape=function(at) return Ground.bump(at,.08,.4) end,length=.4,speed=4,m=1},
            {what="a 12 cm bump .4 m long",shape=function(at) return Ground.bump(at,.12,.4) end,length=.4,speed=2.5,m=.3},
            {what="a 12 cm bump .6 m long",shape=function(at) return Ground.bump(at,.12,.6) end,length=.6,speed=4,m=1},
            {what="a 12 cm bump .6 m long",shape=function(at) return Ground.bump(at,.12,.6) end,length=.6,speed=7,m=1},
            {what="a 25 degree kicker onto a 30 cm deck",shape=function(at) return Ground.kicker(at,math.rad(25),.3,.3) end,length=2,speed=7,m=1,down=true},
            {what="a 15 cm kerb ramp over .5 m",shape=function(at) return Ground.rise(at,.15,.5) end,length=.5,speed=7,m=1},
        }) do
            local what=string.format("%s at %.1f m/s, m=%.1f",row.what,row.speed,row.m)
            local at,hold=met(row)
            local _,rows=nose({m=row.m,speed=row.speed,ground=row.shape(at),hold=hold,after=0})
            local held,most,late,supported=false,0,0,nil
            for _,r in rows do
                if r.out.balance_support_mask~=0 then supported=r.t end
                -- A refused step sends nothing, so it holds nothing either.
                local air=r.out.valid and r.out.nose_air_couple or 0
                if air~=0 then
                    held=true;most=math.max(most,type(air)=="number" and math.abs(air) or math.huge)
                    -- At most nose_air_seconds after the last step the kernel had the front on the ground.
                    if (r.t-supported)*h>.5+h+1e-6 then late+=1 end
                end
            end
            check(not fell(rows),what..": no fall")
            check(held and most<=most_air,string.format("%s: the rider holds it in the air, at most %.0f N*m",what,most))
            check(late==0,what..": for no more than half a second: "..late.." steps later")
            if row.down then check(rows[#rows].rear<=.02 and not rows[#rows].out.nose_manual_active,what..": and lands with the rear down") end
        end
        -- The hold is the held stick's: let go as the kernel first sees the bike in the air, there is none.
        local row={shape=function(at) return Ground.bump(at,.08,.4) end,length=.4,speed=4}
        local at,hold=met(row)
        local flying,held=false,false
        local _,rows=nose({m=1,speed=4,ground=row.shape(at),hold=hold,after=0,during=function(t,body,folded,forecast)
            flying=flying or not Forces.eligible_support(folded,forecast[1],.005,.10) and not Forces.eligible_support(folded,forecast[2],.005,.10)
            return flying and {nose_held=false} or {}
        end})
        for _,r in rows do held=held or r.out.valid and r.out.nose_air_couple~=0 end
        check(flying and not held,"with the stick let go in the air the rider holds nothing")
        -- A hop pops the bike off the front: no hold over R3's flight.
        for _,speed in ipairs({3,4,7}) do
            for _,m in ipairs({.01,1}) do
                local hopped=false
                local _,flight=nose({m=m,speed=speed,hold=200,after=0,during=function(t)
                    if t==90 then return {hop=true,nose=0,nose_held=true} end
                    return {}
                end})
                for _,r in flight do hopped=hopped or r.out.valid and r.out.nose_air_couple~=0 end
                check(not hopped,string.format("R3 at %d m/s, m=%.2f: no hold in the hop's flight",speed,m))
            end
        end
    end)
    -- A command that stands for two steps (command_steps). In a ride whose commands go every other step each
    -- command's force acts for one step in two, and Ride marks the command so; see ride_fall_tests for the ride.
    case(function() -- The stage passes the steps a command stands for, one unless it says two, and refuses anything else.
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,3)
        -- Leaned 5 degrees on both tyres, so the rider's couple is there to be counted.
        local a=math.rad(5)
        body.orientation={0,0,math.sin(a/2),math.cos(a/2)}
        local axle=M.turn(body.orientation,M.sub(G.rear_axle,G.com))
        body.center_of_mass={0,R-axle[2]-.005,0}
        local samples=contacts(flat,body,0)
        local function staged(controls) return Stage.new():preview(h,body,wheels,samples,controls) end
        local function same(a,b)
            if type(a)~="table" or type(b)~="table" then return a==b end
            for k,v in a do if not same(v,b[k]) then return false end end
            for k in b do if a[k]==nil then return false end end
            return true
        end
        local one,two=staged({command_steps=1}),staged({command_steps=2})
        check(one.valid and two.valid and one.balance_support_mask==3 and M.length(one.balance_torque)>100,
            "a leaned bike on both tyres has the rider's couple: "..tostring(one.issue).." "..tostring(two.issue))
        check(same(staged({}),one) and same(staged(nil),one),"a command that does not say stands for one step")
        local more=M.sub(two.pre_contact_prediction.angular_velocity,one.pre_contact_prediction.angular_velocity)
        check(M.length(M.sub(more,M.tensor(body,M.mul(one.balance_torque,h),true)))<1e-9,
            string.format("the stage passes two on, and the couple is taken once more: %.6f rad/s",M.length(more)))
        for _,bad in ipairs({0,3,1.5,-1,0/0,math.huge,"2",true}) do
            local refused=staged({command_steps=bad})
            check(not refused.valid and refused.issue=="invalid_command_steps",
                "the stage refuses a command that stands for "..tostring(bad).." steps: "..tostring(refused.issue))
        end
    end)
    case(function() -- Standing for two steps, the rider's couple counts twice on the ground and once in the air, A and B twice anywhere.
        -- One kernel is asked for the same step both ways. A preview adopts nothing.
        local flat=Ground.plane(0,0)
        local clear={{contact={status="clear"}},{contact={status="clear"}}}
        local function both(kernel,body,wheels,samples,controls)
            local out={}
            for steps=1,2 do
                local c=table.clone(controls);c.command_steps=steps
                out[steps]=kernel:preview(h,body,wheels,samples,Forces.controls(c))
                check(out[steps].valid,"a step that stands for "..steps..": "..tostring(out[steps].issue))
            end
            return out[1],out[2]
        end
        -- A kernel that has had `count` steps on the flat at this speed on these controls, the body left as placed.
        local function ridden(speed,controls,count)
            local body,wheels=place(flat,speed)
            local kernel=Forces.new()
            for _=1,count do
                local out=kernel:step(h,body,wheels,contacts(flat,body,0),Forces.controls(controls))
                check(out.valid,"the kernel rides in: "..tostring(out.issue))
                wheels=out.wheels
            end
            return kernel,body,wheels
        end
        -- What the second step adds to the body's turning before the tyres answer.
        local function more(one,two) return M.sub(two.pre_contact_prediction.angular_velocity,one.pre_contact_prediction.angular_velocity) end
        -- On the ground, hands off and leaned 5 degrees: the balance couple once more, and the work it does on the
        -- lean, charged from the speed, for both steps. A steady couple from no lean rate does four times the work
        -- in twice the time. What is left for the motor when the couple is taken off does not change.
        do
            local kernel,body,wheels=ridden(3,{},2)
            local a=math.rad(5)
            body.orientation={0,0,math.sin(a/2),math.cos(a/2)}
            local axle=M.turn(body.orientation,M.sub(G.rear_axle,G.com))
            body.center_of_mass={0,R-axle[2]-.005,0}
            local one,two=both(kernel,body,wheels,contacts(flat,body,0),{})
            local couple=one.balance_torque
            check(one.balance_support_mask==3 and two.balance_support_mask==3 and M.length(couple)>100
                and M.length(M.sub(two.balance_torque,couple))==0,string.format("the couple itself is the same: %.1f N*m",M.length(couple)))
            check(M.length(M.sub(more(one,two),M.tensor(body,M.mul(couple,h),true)))<1e-9,
                string.format("on the ground the couple is taken twice: %.6f rad/s more",M.length(more(one,two))))
            check(one.balance_work>0 and math.abs(two.balance_work-4*one.balance_work)<1e-9,
                string.format("its work on the lean is both steps': %.6f J against %.6f",two.balance_work,one.balance_work))
            check(M.length(M.sub(two.motor_torque,one.motor_torque))<1e-9,"the motor's share is what it was")
            local plain=kernel:preview(h,body,wheels,contacts(flat,body,0),Forces.controls())
            check(Forces.controls().command_steps==1 and plain.valid and M.length(more(one,plain))==0
                and M.length(M.sub(plain.torque,one.torque))==0,"a kernel command that does not say stands for one step")
        end
        -- In the air, in a hop's flight: the stick turning the bike, and then let go with the bike still turning,
        -- which the rider stops in one step. Taken twice that would turn the bike back.
        do
            local kernel,body,wheels=ridden(0,{},2)
            local pop=kernel:step(h,body,wheels,contacts(flat,body,0),Forces.controls({hop_event_id=1,hop_strength=1}))
            local rising=M.copy(body);rising.linear_velocity={0,4.5,0}
            local first=kernel:step(h,rising,wheels,clear,Forces.controls({air_yaw=1}))
            check(pop.valid and pop.hop_applied and first.valid and first.air_turn_active,"a hop pops and the stick turns it: "..tostring(first.issue))
            local turning=M.copy(rising);turning.angular_velocity={0,-5,0}
            for _,row in ipairs({{"held",{air_yaw=1},rising},{"let go",{},turning}}) do
                local one,two=both(kernel,row[3],wheels,clear,row[2])
                check(one.balance_support_mask==0 and one.air_turn_active and math.abs(one.air_turn_couple)>100
                    and M.length(M.sub(two.torque,one.torque))==0 and M.length(more(one,two))==0,
                    string.format("in the air, the stick %s, the turn's %.0f N*m is taken once: %.6f rad/s more",
                        row[1],one.air_turn_couple,M.length(more(one,two))))
            end
        end
        -- A's torque on the back wheel counts for both steps, in the air too. Rolling resistance does not: it reads
        -- the last load, and in a ride whose commands go every other step the load the kernel solves is already
        -- both steps' (2079 N for the 1039 N bike and rider, in ride_fall_tests' harness).
        do
            local kernel,body,wheels=ridden(3,{pedal=1},30)
            local up=M.copy(body);up.center_of_mass=M.add(body.center_of_mass,{0,2,0})
            local coast=kernel:preview(h,up,wheels,clear,Forces.controls({}))
            local one,two=both(kernel,up,wheels,clear,{pedal=1})
            local push=one.wheels[2].angular_speed-coast.wheels[2].angular_speed
            check(coast.valid and one.pedaling and push>1 and coast.wheels[2].angular_speed<wheels[2].angular_speed
                and math.abs(two.wheels[2].angular_speed-coast.wheels[2].angular_speed-2*push)<1e-9,
                string.format("A spins the back wheel up %.3f rad/s for one step and %.3f for two",push,two.wheels[2].angular_speed-coast.wheels[2].angular_speed))
            check(two.wheels[1].angular_speed==coast.wheels[1].angular_speed and one.wheels[1].angular_speed==coast.wheels[1].angular_speed,
                "the front wheel rolls on the same either way")
        end
        -- B's pull counts for both steps on both wheels in the air. On the ground the back tyre's grip limit, which
        -- reads the last load as well, holds the back brake where it was.
        do
            local kernel,body,wheels=ridden(5,{brake=1},30)
            local one,two=both(kernel,body,wheels,contacts(flat,body,0),{brake=1})
            local whole=Forces.tuning().rear_brake_torque*h
            check(one.brake_impulse[1]<-.5 and math.abs(two.brake_impulse[1]-2*one.brake_impulse[1])<1e-9,
                string.format("on the ground B pulls the front wheel %.4f N*m*s for one step and %.4f for two",one.brake_impulse[1],two.brake_impulse[1]))
            check(one.brake_impulse[2]<-.1 and -one.brake_impulse[2]<whole-.01 and math.abs(two.brake_impulse[2]-one.brake_impulse[2])<1e-9,
                string.format("and the back wheel as far as its tyre grips either way: %.4f and %.4f",one.brake_impulse[2],two.brake_impulse[2]))
            local up=M.copy(body);up.center_of_mass=M.add(body.center_of_mass,{0,2,0})
            one,two=both(kernel,up,wheels,clear,{brake=1})
            for i=1,2 do
                check(one.brake_impulse[i]<-.5 and math.abs(two.brake_impulse[i]-2*one.brake_impulse[i])<1e-9,
                    string.format("in the air B pulls wheel %d %.4f N*m*s for one step and %.4f for two",i,one.brake_impulse[i],two.brake_impulse[i]))
            end
        end
        -- On its front wheel near the balance the rider holds the front brake off (nose_brake_fade). That hold is
        -- for each step, so it counts twice as well.
        do
            local body,wheels=place(flat,4)
            local a=math.rad(36)
            body.orientation={math.sin(a/2),0,0,math.cos(a/2)}
            local axle=M.turn(body.orientation,M.sub(G.front_axle,G.com))
            body.center_of_mass={0,R-axle[2]-.005,0}
            local held={nose_manual=1,nose_manual_held=true,brake=1,contact_compliance_available=true,landing_contact_compliance_selected=true}
            local kernel=Forces.new()
            for _=1,12 do check(kernel:step(h,body,wheels,contacts(flat,body,0),Forces.controls(held)).valid,"the nose manual holds B") end
            local one,two=both(kernel,body,wheels,contacts(flat,body,0),held)
            local t=Forces.tuning()
            local hold=t.front_brake_torque*one.nose_manual_offset/t.nose_brake_fade
            check(one.nose_manual_active and one.balance_support_mask==1 and hold>0 and hold<t.front_brake_torque
                and math.abs(one.brake_impulse[1]+hold*h)<1e-9,
                string.format("near the balance the front brake is held to %.1f N*m: %.4f N*m*s",hold,one.brake_impulse[1]))
            check(math.abs(two.brake_impulse[1]-2*one.brake_impulse[1])<1e-9,
                string.format("and to that for both steps: %.4f N*m*s",two.brake_impulse[1]))
            -- One tyre on the ground is on the ground: the couple that holds the nose manual counts twice too.
            check(M.length(one.balance_torque)>100 and M.length(M.sub(more(one,two),M.tensor(body,M.mul(one.balance_torque,h),true)))<1e-9,
                string.format("on one wheel the rider's %.0f N*m is taken twice: %.6f rad/s more",M.length(one.balance_torque),M.length(more(one,two))))
        end
        -- The rear wheel alone, in a manual held below where the stick wants it: the couple that lifts the nose
        -- counts twice as well. Taken once there, a manual in a ride whose commands go every other step stops
        -- short of its angle (ride_fall_tests has the ride).
        do
            local body,wheels=place(flat,4)
            local a=-math.rad(15)
            body.orientation={math.sin(a/2),0,0,math.cos(a/2)}
            local axle=M.turn(body.orientation,M.sub(G.rear_axle,G.com))
            body.center_of_mass={0,R-axle[2]-.005,0}
            local held={manual=.53,manual_held=true,contact_compliance_available=true,landing_contact_compliance_selected=true}
            local kernel=Forces.new()
            for _=1,12 do check(kernel:step(h,body,wheels,contacts(flat,body,0),Forces.controls(held)).valid,"the manual holds") end
            local one,two=both(kernel,body,wheels,contacts(flat,body,0),held)
            check(one.manual_active and not one.nose_manual_active and one.balance_support_mask==2 and two.balance_support_mask==2
                and M.length(one.balance_torque)>100 and M.length(M.sub(two.balance_torque,one.balance_torque))==0,
                string.format("a manual on the rear wheel alone has the rider's couple: mask %d, %.0f N*m",one.balance_support_mask,M.length(one.balance_torque)))
            check(M.length(M.sub(more(one,two),M.tensor(body,M.mul(one.balance_torque,h),true)))<1e-9,
                string.format("on the rear wheel alone the rider's %.0f N*m is taken twice: %.6f rad/s more",M.length(one.balance_torque),M.length(more(one,two))))
        end
    end)
    -- Slice 2, item c, step 1: after a full hop from 4 m/s (R3 on step 40), a second hop made on the k-th step either
    -- wheel is on the ground again, through this file's delayed command path (a command acts on the step after it
    -- is made, as in the game) and through its immediate one. Returns the second flight's rise, from the measured
    -- centre of mass on the step its command was made, as full_hop measures it, or nil when it was not applied.
    local function second_hop(k,immediate)
        local flat=Ground.plane(0,0)
        local measured,pops,ground,air,start,top=nil,{},0,false,nil,-math.huge
        run({steps=200,speed=4,immediate=immediate,controls=function(step,body)
            measured=body
            if step==40 then return {hop=true} end
            if #pops~=1 then return {} end
            local samples=contacts(flat,body,0)
            local on=false
            for i=1,2 do on=on or samples[i].contact.status=="hit" and Forces.eligible_support(body,samples[i],.005,.10) end
            if not on then air=true elseif air then ground+=1 end
            return air and ground==k and {hop=true} or {}
        end,each=function(step,body,out)
            if out.valid and out.hop_applied then
                pops[#pops+1]=step
                if #pops==2 then start=measured.center_of_mass[2] end
            end
            if #pops==2 then top=math.max(top,body.center_of_mass[2]) end
        end})
        return start and top-start or nil
    end
    case(function() -- A second hop made on the first grounded step after a landing rises fully on the delayed path.
        -- Measured for slice 2's decision (input.lua hop_early_seconds sends on the first grounded update): this file's
        -- delayed path and two_hop_landing_tests' pipeline both integrate a command a step after it is made, and there
        -- the first grounded step rises fully. The brief's 3.5 cm on the first step came from sim_world's immediate
        -- integration, where the landing's downward speed cancels the pop before the contact solver adds anything.
        -- Here: delayed 0.521, 0.582 and 0.600 m on steps 1, 2 and 3; immediate 0.445, 0.525 and 0.583 m.
        local delayed,immediate={},{}
        for k=1,3 do delayed[k],immediate[k]=second_hop(k),second_hop(k,true) end
        local function show(t) return string.format("%s, %s, %s",tostring(t[1]),tostring(t[2]),tostring(t[3])) end
        check(delayed[1] and delayed[2] and delayed[3] and immediate[1] and immediate[2] and immediate[3],
            "every second hop is applied: "..show(delayed).."; "..show(immediate))
        check(delayed[1]>=.5 and delayed[2]>=delayed[1] and delayed[3]>=delayed[2] and delayed[3]<=.65,
            "on the delayed path the first grounded step's hop rises fully: "..show(delayed))
        check(immediate[1]<delayed[1],"integrated at once it rises less: "..show(immediate))
    end)
    -- Round 17, part P: an early or landing hop (Mapping's hop_give_back) gets back the speed the bike still has into
    -- the ground (forces.lua, the hop block). land_hop flies a quick hop on step 40 (unless first is false: then the
    -- bike falls from lift), and on the k-th step either wheel is on the ground after it makes a quick hop with give
    -- (true for the flag). Returns that hop's kernel output facts and the body's velocity three steps after it.
    local function land_hop(o)
        local ground=o.ground or Ground.plane(0,0)
        local measured,air,ground_steps,got,after,pops=nil,false,0,nil,nil,0
        run({steps=220,speed=o.speed or 3,lift=o.lift,ground=ground,controls=function(step,body)
            measured=body
            if o.first~=false and step==40 then return {hop=true,hop_kind="quick"} end
            if got then return {} end
            local samples=contacts(ground,body,0)
            local on=false
            for i=1,2 do on=on or samples[i].contact.status=="hit" and Forces.eligible_support(body,samples[i],.005,.10) end
            if not on and (o.first==false and step>2 or pops>=1) then air=true elseif air and on then ground_steps+=1 end
            return air and ground_steps==o.k and {hop=true,hop_kind="quick",give_back=o.give} or {}
        end,each=function(step,body,out)
            if out.valid and out.hop_applied then
                pops+=1
                if o.first==false and pops==1 or pops==2 then
                    got={back=out.hop_give_back,impulse=M.copy(out.hop_impulse),step=step,
                        packet=M.length(M.add(out.force,M.mul(out.hop_impulse,1/h)))}
                end
            end
            if got and step==got.step+3 then after=M.copy(body.linear_velocity) end
        end})
        return got,after
    end
    -- One kernel preview of a quick hop from a body with this velocity on the ground (both tyres touching), the
    -- samples' surface velocity set to surface when given.
    local function give_preview(ground,velocity,give,surface)
        local body,wheels=place(ground,0)
        body.linear_velocity=M.copy(velocity)
        local samples=contacts(ground,body,0)
        if surface then for i=1,2 do samples[i].contact.surface_velocity=M.copy(surface) end end
        local out=Forces.new():preview(h,body,wheels,samples,Forces.controls({hop_event_id=1,hop_strength=1,hop_kind="quick",
            hop_give_back=give,contact_compliance_available=true,landing_contact_compliance_selected=true}))
        return out,body
    end
    local pop=Forces.tuning().hop_delta_speed
    case(function() -- An early or landing hop gets back the speed into the ground: only with the flag, capped, gated.
        local flat=Ground.plane(0,0)
        local out,body=give_preview(flat,{0,0,0},true)
        check(out.valid and out.hop_applied and out.hop_give_back==0 and M.length(M.sub(out.hop_impulse,{0,body.mass*pop,0}))==0,
            "from rest, flagged, the pop is today's exactly: "..out.hop_give_back)
        out=give_preview(flat,{0,-.5,0},false)
        check(out.valid and out.hop_applied and out.hop_give_back==0 and M.length(M.sub(out.hop_impulse,{0,body.mass*pop,0}))==0,
            "falling at 0.5 m/s without the flag: nothing back")
        local none=Forces.new():preview(h,body,Forces.proposed_wheels(),contacts(flat,body,0),Forces.controls())
        check(none.valid and not none.hop_applied and none.hop_give_back==0,"a step with no hop reports 0 back")
        out=give_preview(flat,{0,-.3,2},true)
        check(out.valid and math.abs(out.hop_give_back-.3)<1e-9 and M.length(M.sub(out.hop_impulse,{0,body.mass*(pop+.3),0}))<1e-9,
            string.format("falling at 0.3 m/s, rolling at 2: 0.3 back, along the normal: %.6f",out.hop_give_back))
        -- The cap (forces.lua HOP_GIVE_BACK_LIMIT): never more than 1.0 m/s back, however fast the fall.
        for _,fall in ipairs({1.2,2.5,4}) do
            out=give_preview(flat,{0,-fall,0},true)
            check(out.valid and out.hop_give_back==1 and math.abs(M.length(out.hop_impulse)-body.mass*(pop+1))<1e-9,
                string.format("falling at %.1f m/s: 1.0 back, not %.4f",fall,out.hop_give_back))
        end
        -- The gate (forces.lua landing.floor_cosine, 0.95, about 18 degrees): a 20 degree bank gives nothing back,
        -- the quick pop keeping world up; a 15 degree one gives it back along its normal.
        for _,row in ipairs({{20,false},{15,true}}) do
            local ground=Ground.plane(math.tan(math.rad(row[1])),0)
            local normal=M.unit({-math.tan(math.rad(row[1])),1,0})
            local banked,b=give_preview(ground,M.mul(normal,-.5),true)
            local want=row[2] and M.add({0,b.mass*pop,0},M.mul(normal,b.mass*.5)) or {0,b.mass*pop,0}
            check(banked.valid and banked.hop_applied and math.abs(banked.hop_give_back-(row[2] and .5 or 0))<1e-9
                and M.length(M.sub(banked.hop_impulse,want))<1e-8,
                string.format("into a %d degree bank at 0.5 m/s: %.4f back",row[1],banked.hop_give_back))
        end
        -- Under the gate the give-back's sideways part is at most the cap times the gate's sine, 0.312 m/s: 0.309 on
        -- an 18 degree bank at the cap.
        local ground=Ground.plane(math.tan(math.rad(18)),0)
        local normal=M.unit({-math.tan(math.rad(18)),1,0})
        local side,b=give_preview(ground,M.mul(normal,-3),true)
        local sideways=math.abs(side.hop_impulse[1])/b.mass
        check(side.valid and side.hop_give_back==1 and sideways<=math.sqrt(1-.95^2)+1e-9,
            string.format("an 18 degree bank at the cap: %.4f m/s sideways",sideways))
        -- Each tyre is gated: the rear on flat, the front tyre's normal turned back by a kerb face's angle, the bike
        -- rolling at 4 m/s with no fall. With only the two tyres' mean gated, 20 degrees gave 0.69 back and 30 and 35
        -- the cap (round 17's physics review, probe_bp3).
        for _,face in ipairs({20,30,35}) do
            local body,wheels=place(flat,0)
            body.linear_velocity={0,0,4}
            local samples=contacts(flat,body,0)
            local s,a=samples[1],math.rad(face)
            local n={0,math.cos(a),-math.sin(a)}
            s.contact.point=M.sub(s.wheel_center,M.mul(n,s.separation+R))
            local basis=M.basis(n,{0,0,1})
            s.contact.normal,s.contact.forward=basis.normal,basis.forward
            local kerb=Forces.new():preview(h,body,wheels,samples,Forces.controls({hop_event_id=1,hop_strength=1,hop_kind="quick",
                hop_give_back=true,contact_compliance_available=true,landing_contact_compliance_selected=true}))
            check(kerb.valid and kerb.hop_applied and kerb.hop_give_back==0 and M.length(M.sub(kerb.hop_impulse,{0,body.mass*pop,0}))<1e-9,
                string.format("the front tyre on a %d degree face, no fall: %.4f back",face,kerb.hop_give_back))
        end
        -- Never negative: a flagged hop while the bike rises off the ground pops as today, it is not slowed. 0.04 m/s,
        -- because a tyre rising faster than 0.05 is no longer support (forces.lua eligible_support) and no hop is made.
        out=give_preview(flat,{0,.04,0},true)
        check(out.valid and out.hop_applied and out.hop_give_back==0 and M.length(M.sub(out.hop_impulse,{0,body.mass*pop,0}))<1e-9,
            string.format("rising at 0.04 m/s, flagged: nothing back, %.4f",out.hop_give_back))
        -- The kernel checks the flag's type itself (forces.lua CONTROL_FLAGS), not only Stage.
        local typed=Forces.new():preview(h,body,Forces.proposed_wheels(),contacts(flat,body,0),Forces.controls({hop_event_id=1,
            hop_strength=1,hop_kind="quick",hop_give_back=1,contact_compliance_available=true,landing_contact_compliance_selected=true}))
        check(not typed.valid and not typed.hop_applied,"the kernel refuses hop_give_back=1")
    end)
    case(function() -- Stage passes the give-back flag only as a boolean and only with a hop, and carries the m/s back.
        local flat=Ground.plane(0,0)
        local body,wheels=place(flat,0)
        body.linear_velocity={0,-.4,0}
        local samples=contacts(flat,body,0)
        local function staged(controls) return Stage.new():preview(h,body,wheels,samples,controls) end
        for _,bad in ipairs({{hop_event_id=1,hop_strength=1,hop_kind="quick",hop_give_back=1},
            {hop_event_id=1,hop_strength=1,hop_kind="quick",hop_give_back="yes"},{hop_give_back=true},
            {hop_event_id=0,hop_strength=0,hop_kind="none",hop_give_back=true}}) do
            local out=staged(bad)
            check(not out.valid and out.issue=="invalid_hop_give_back",
                string.format("refused: %s with hop %d, %s",tostring(bad.hop_give_back),bad.hop_event_id or 0,tostring(out.issue)))
        end
        for _,fine in ipairs({{},{hop_give_back=false},{hop_event_id=1,hop_strength=1,hop_kind="quick",hop_give_back=false}}) do
            local out=staged(fine)
            check(out.valid and out.hop_give_back==0,"admitted with nothing back: "..tostring(out.issue))
        end
        local out=staged({hop_event_id=1,hop_strength=1,hop_kind="quick",hop_give_back=true})
        check(out.valid and out.hop_applied and math.abs(out.hop_give_back-.4)<1e-9,
            "a flagged hop through Stage carries what it got back: "..tostring(out.hop_give_back))
    end)
    case(function() -- Ground moving under the bike is not a fall: the speed into it is taken against its own motion.
        local flat=Ground.plane(0,0)
        for _,v in ipairs({.4,-.4}) do
            local out=give_preview(flat,{0,v,0},true,{0,v,0})
            check(out.valid and out.hop_applied and out.hop_give_back==0,
                string.format("riding ground that moves at %.1f m/s: nothing back, not %.4f",v,out.hop_give_back))
        end
        local out=give_preview(flat,{0,-.7,0},true,{0,-.4,0})
        check(out.valid and math.abs(out.hop_give_back-.3)<1e-9,
            string.format("falling at 0.7 onto ground going down at 0.4: 0.3 back, %.4f",out.hop_give_back))
        -- Ground sliding along under the bike changes nothing.
        out=give_preview(flat,{0,-.3,0},true,{0,0,1.5})
        check(out.valid and math.abs(out.hop_give_back-.3)<1e-9,"ground sliding along: 0.3 back, "..out.hop_give_back)
        -- The two tyres' grounds are averaged: the front's going down at 0.4, the rear's still, falling at 0.5 gives
        -- 0.3 back (0.1 with the front's alone, 0.5 with the rear's).
        local body,wheels=place(flat,0)
        body.linear_velocity={0,-.5,0}
        local samples=contacts(flat,body,0)
        samples[1].contact.surface_velocity,samples[2].contact.surface_velocity={0,-.4,0},{0,0,0}
        out=Forces.new():preview(h,body,wheels,samples,Forces.controls({hop_event_id=1,hop_strength=1,hop_kind="quick",
            hop_give_back=true,contact_compliance_available=true,landing_contact_compliance_selected=true}))
        check(out.valid and math.abs(out.hop_give_back-.3)<1e-9,
            string.format("the front's ground going down at 0.4, the rear's still: 0.3 back, %.4f",out.hop_give_back))
    end)
    case(function() -- On the delayed path the give-back is what the landing owes, sideways bounded, the packet in limits.
        -- Numbers on this file's harness at 3 m/s: a second hop on grounded steps 1 to 4 gets 0.258, 0.083, 0.034 and
        -- 0.019 back; from a 1 m drop 0.131 on the first. Ride's packet (ride_runtime.lua packet) refuses a force with
        -- its hop impulse over h above 40000 N; Ride's car stop may add its push, AHEAD_FORCE (ride_runtime.lua) 5400
        -- N at most, and the impulse may be 600 N s at most.
        local AHEAD_FORCE=5400
        local last=math.huge
        for k=1,4 do
            local got=land_hop({k=k,give=true})
            check(got and got.back>0 and got.back<last and got.back<=.3,
                string.format("a second hop on grounded step %d gets back %s",k,got and string.format("%.4f",got.back) or "none"))
            last=got.back
            check(got.packet+AHEAD_FORCE<=40000 and M.length(got.impulse)<=600,string.format("step %d: the packet %.0f N",k,got.packet))
        end
        local without=land_hop({k=1,give=false})
        check(without.back==0,"without the flag nothing comes back on the delayed path")
        for _,lift in ipairs({1,2}) do
            local got=land_hop({first=false,lift=lift,k=1,give=true})
            check(got and got.back>0 and got.packet+AHEAD_FORCE<=40000 and M.length(got.impulse)<=600,
                string.format("off a %d m drop: %.4f back, the packet %.0f N",lift,got and got.back or -1,got and got.packet or -1))
        end
        -- The most there can be: the full pop and the cap, 482 N s.
        check(Forces.proposed_body().mass*(pop+1)<=600,"the largest give-back hop impulse is under Ride's 600 N s")
        -- On side slopes under the gate (17 and 18 degrees, rolling 3 m/s, and off a 1 m drop onto them): three steps
        -- after the pop the bike goes sideways no more than 0.11 m/s faster than the same hop without the give-back.
        for _,deg in ipairs({17,18}) do
            local ground=Ground.plane(math.tan(math.rad(deg)),0)
            for _,row in ipairs({{k=1},{first=false,lift=1,k=1}}) do
                row.ground=row.ground or ground
                row.give=true
                local got,after=land_hop(row)
                row.give=false
                local _,plain=land_hop(row)
                check(got and got.back>0 and after and plain and math.abs(after[1])-math.abs(plain[1])<=.11,
                    string.format("%d degrees%s: sideways %.3f against %.3f",deg,row.lift and " off a drop" or "",
                        after and after[1] or 0,plain and plain[1] or 0))
            end
        end
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
