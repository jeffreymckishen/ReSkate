-- Constructed ray and body samples. These checks do not qualify native grinds.
local Probe=require("./grind_probe")
local Grind=require("./grind_runtime")
local Pegs=require("./peg_geometry")
local Contact=require("./contact_runtime")
local Visual=require("./bike_visual")
local M=require("./force_math")
local G=require("./bike_geometry")
local InFlight=require("./ride_inflight")
local World=require("./sim_world")
local Tests={}
local function fixture()
    local owner,lease=newproxy(),newproxy()
    local object={}
    function object:frame(n,physical)
        local epoch=newproxy()
        local body={mass=106,inertia_body={26,32,10},center_of_mass={0,.9,n/30},orientation={0,0,0,1},
            linear_velocity={0,0,2},angular_velocity={0,0,0}}
        body=physical and M.copy(physical) or body
        local source={lease_handle=lease,generation=1,user=0,sequence="7",source_epoch="8",context_generation="9",
            observation_serial=tostring(500+n),observed_ms=tostring(1000+n),packet=n}
        local sample={epoch=epoch,serial=tostring(100+n),time=10+n/60,seconds=1/60,mass=106,inertia={x=26,y=32,z=10},
            position={x=0,y=.9,z=n/30},velocity={x=0,y=0,z=2},angular_velocity={x=0,y=0,z=0},rotation={0,0,0,1}}
        for key,field in pairs({position="center_of_mass",velocity="linear_velocity",angular_velocity="angular_velocity",inertia="inertia_body"}) do
            local v=body[field];sample[key]={x=v[1],y=v[2],z=v[3]}
        end
        sample.rotation=M.copy(body.orientation)
        return {valid=true,fresh=true,body_handle=owner,physics_epoch=epoch,serial=sample.serial,time=sample.time,seconds=1/60,
            sample=sample,body=body,source=source,owner={body_handle=owner,lease_handle=lease},gates={focused=true,menu_open=false}}
    end
    function object:batch(frame,plan,kind,side)
        local rows={}
        local x=(Pegs.inner+Pegs.outer)*.5*(side=="right" and -1 or 1)
        local y=G.front_axle[2]-Pegs.radius
        for i,ray in ipairs(plan.rays) do
            local hit
            if kind=="floor" then hit=true
            elseif kind=="ledge" then hit=ray.from.x*(side=="right" and -1 or 1)>.07
            elseif kind=="rotated_ledge" then hit=ray.from.x>.07+.7*ray.from.z
            elseif kind=="platform" then hit=math.abs(ray.from.x)<.4 and math.abs(ray.from.z)<2
            else hit=math.abs(ray.from.x-x)<.021 end
            if hit then
                local fraction=(y-ray.from.y)/(ray.to.y-ray.from.y)
                rows[i]=fraction>=0 and fraction<=1 and {status="hit",position=ray.from+(ray.to-ray.from)*fraction,fraction=fraction,
                    normal_available=true,normal=vector.create(0,1,0),surface_velocity_available=true,
                    surface_velocity=vector.create(0,0,0),motion="measured"} or {status="clear"}
            else rows[i]={status="clear"} end
        end
        return {status="available",epoch=frame.physics_epoch,rays=rows,native_casts=20,budget_exhausted=false,
            owned_bodies_excluded=true,local_actor_excluded=true}
    end
    function object:facts(n,kind,side,pose)
        local frame=self:frame(n)
        local plan=assert(Probe.plan(frame,pose or Visual.neutral()))
        local batch=self:batch(frame,plan,kind,side)
        local decoded=Contact.decode(frame,plan.rays,batch)
        return frame,Probe.decode(plan,decoded),plan,batch
    end
    return object
end
function Tests.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    cases+=1 do
        local f=fixture()
        local frame,seen,plan=f:facts(0,"rail","left")
        check(#plan.rays==20,"four pegs use one twenty-ray batch")
        check(Probe.supported(seen,frame) and seen.pair.side=="left","fresh rail supports the left pair")
        check(seen.pair.class=="narrow_rail" and seen.native_grind==false,"rail estimate is not native grind evidence")
        local next_frame=f:frame(1)
        check(not Probe.supported(seen,next_frame),"a previous epoch cannot support the next body")
    end
    cases+=1 do
        local f=fixture()
        local frame,seen=f:facts(0,"rail","right")
        check(Probe.supported(seen,frame) and seen.pair.side=="right","right pair is mirrored")
        local ground,floor=f:facts(1,"floor")
        check(floor.available and not Probe.supported(floor,ground),"a wide floor is not four peg rails")
        local edge,ledge=f:facts(2,"ledge")
        check(Probe.supported(ledge,edge) and ledge.pair.class=="ledge","a ledge has a measured drop beside both pegs")
    end
    cases+=1 do
        local f=fixture()
        local frame,_,plan,batch=f:facts(0,"rail")
        batch.rays[4]={status="clear"}
        local seen=Probe.decode(plan,Contact.decode(frame,plan.rays,batch))
        check(not Probe.supported(seen,frame),"a rail end is not bridged by old contact")
        batch.rays[4]={status="unavailable"}
        seen=Probe.decode(plan,Contact.decode(frame,plan.rays,batch))
        check(not seen.available,"unknown ray cannot prove a rail end or support")
    end
    cases+=1 do
        local f=fixture()
        local frame,_,plan,batch=f:facts(0,"rail")
        batch.rays[4].surface_velocity=vector.create(1,0,0)
        check(not Probe.decode(plan,Contact.decode(frame,plan.rays,batch)).available,"moving or mixed surfaces remain unavailable")
        batch.epoch=newproxy()
        check(not Probe.decode(plan,Contact.decode(frame,plan.rays,batch)).available,"foreign epoch refused")
    end
    cases+=1 do
        local f=fixture()
        local frame=f:frame(0)
        local pose=Visual.neutral();pose.steer=.4
        local world=Pegs.world(frame.body,pose)
        local neutral=Pegs.world(frame.body,Visual.neutral())
        check(M.length(M.sub(world.front_left.center,neutral.front_left.center))>.01,"front pegs follow the accepted fork steer")
        check(M.length(M.sub(world.rear_left.center,neutral.rear_left.center))<1e-9,"steering leaves the rear pegs on the frame")
        pose.movement_bike_lift=.03
        local lifted=Pegs.world(frame.body,pose)
        check(math.abs(lifted.front_left.center[2]-world.front_left.center[2]-.03)<1e-9,"contact pegs share the visible corrective lift")
        pose.barspin=.2
        check(Probe.plan(frame,pose)==nil,"an unfinished front-end trick cannot claim peg contact")
    end
    -- Part I: a bike drawn rolled over (the Invert's pose.trick_roll) is not a stable peg contact either. A peg
    -- candidate in the middle of the roll would cut the trick and stand the drawing up in mid air.
    cases+=1 do
        local f=fixture()
        local frame=f:frame(0)
        local base=assert(Probe.plan(frame,Visual.neutral()))
        for _,roll in ipairs({math.pi/2,-math.pi/2,.5,-.0011,.0011,0/0,math.huge}) do
            local pose=Visual.neutral();pose.trick_roll=roll
            local plan,why=Probe.plan(frame,pose)
            check(plan==nil and why=="trick_active","a drawn roll of "..tostring(roll).." answers trick_active: "..tostring(why))
        end
        for _,roll in ipairs({.001,-.001,.0005,0,-0}) do
            local pose=Visual.neutral();pose.trick_roll=roll
            local plan=Probe.plan(frame,pose)
            check(plan~=nil and #plan.rays==#base.rays,"a roll of "..tostring(roll).." is no trick, as a barspin within .001")
            for i,ray in ipairs(plan.rays) do
                check(ray.from==base.rays[i].from and ray.to==base.rays[i].to,"and its peg rays are the upright ones")
            end
        end
    end
    cases+=1 do
        local f=fixture()
        local frame,seen=f:facts(0,"rail")
        local body=M.copy(frame.body);body.center_of_mass[3]+=.5
        check(Probe.project(seen,frame,body)==nil,"forecast cannot run past the measured length of rail")
        body=M.copy(frame.body);body.center_of_mass[2]-=.006
        check(Probe.project(seen,frame,body)==nil,"deep peg penetration never doubles the native frame contact")
    end
    cases+=1 do
        local f=fixture();local grind=Grind.new()
        for i=0,2 do
            local frame,seen=f:facts(i,"rail")
            local out,token=grind:preview(frame,seen,frame.body,{enabled=true,brake=0},false)
            check(out.active,"two fresh pegs produce support: "..out.reason)
            check(out.phase==(i<2 and "peg_contact" or "double_peg"),"named grind waits for three accepted support steps")
            check(not out.wheel_grounded and not out.native_grind,"peg force never claims a wheel landing")
            grind:adopt(token,tostring(1000+i))
        end
    end
    cases+=1 do
        local f=fixture();local grind=Grind.new()
        local frame,seen=f:facts(0,"rail")
        local a,old=grind:preview(frame,seen,frame.body,{enabled=true},false)
        local b,current=grind:preview(frame,seen,frame.body,{enabled=true},false)
        check(a.active and b.active and b.support_steps==1,"refused previews do not advance support history")
        check(not pcall(grind.adopt,grind,old,"1"),"replaced candidate is stale")
        grind:adopt(current,"1")
        check(not pcall(grind.adopt,grind,current,"2"),"an accepted candidate cannot be replayed")
        check(not grind:preview(frame,seen,frame.body,{enabled=true},false).valid,"duplicate measured frame cannot apply a second grind force")
    end
    cases+=1 do
        local f=fixture();local grind=Grind.new()
        local frame,seen=f:facts(0,"rail")
        local out,token=grind:preview(frame,seen,frame.body,{enabled=true,hop_event_id=7,hop_strength=.5},false)
        check(out.hop_applied and out.hop_event_id==7 and not out.active,"hop leaves peg support immediately")
        check(math.abs(M.length(out.hop_impulse)-106*3.55*.5)<1e-8,"peg hop keeps the ordinary charged-hop energy")
        grind:adopt(token,"1")
        frame,seen=f:facts(1,"rail")
        local repeated=grind:preview(frame,seen,frame.body,{enabled=true,hop_event_id=7,hop_strength=.5},false)
        check(not repeated.hop_applied and M.length(repeated.hop_impulse)==0,"same hop event cannot pop twice")
    end
    cases+=1 do
        local f=fixture();local frame,seen=f:facts(0,"rail")
        local coast=Grind.new():preview(frame,seen,frame.body,{enabled=true,brake=0},false)
        local brake=Grind.new():preview(frame,seen,frame.body,{enabled=true,brake=1},false)
        check(coast.active and brake.active,"both brake choices retain support")
        check(brake.force[3]<coast.force[3] and brake.force[3]<=0,"B increases dissipative sliding friction")
        local ground=Grind.new():preview(frame,seen,frame.body,{enabled=true},true)
        check(not ground.active and M.length(ground.force)==0,"wheel support leaves the contact to the tire solver")
    end
    cases+=1 do
        local f=fixture();local grind=Grind.new();local frame,seen=f:facts(0,"rail")
        local folded=M.copy(frame.body)
        folded.center_of_mass[2]+=.03;folded.linear_velocity[2]=1
        local projected=Probe.project(seen,frame,folded)
        check(Probe.supported(seen,frame),"the current measured peg pair still touches")
        check(projected~=nil and projected.contacts[1].separation>.005 and projected.contacts[2].separation>.005,
            "the command-time pair has left touch while remaining inside the approach band")
        local out,token=grind:preview(frame,seen,folded,{enabled=true,hop_event_id=1,hop_strength=1},false)
        check(out.valid and not out.active and not out.hop_applied and M.length(out.hop_impulse)==0,
            "measured touching cannot grant a new hop above an opening rail")
        grind:adopt(token,"1")
        frame,seen=f:facts(1,"rail")
        local supported=grind:preview(frame,seen,frame.body,{enabled=true,hop_event_id=1,hop_strength=1},false)
        check(supported.hop_applied and supported.hop_event_id==1,
            "denying a preview's hop does not spend the controller's event ID")
    end
    cases+=1 do
        for _,side in ipairs({"left","right"}) do
            for _,motion in ipairs({"linear","angular"}) do
                local f=fixture();local frame,seen=f:facts(0,"rail",side)
                local folded=M.copy(frame.body)
                if motion=="linear" then folded.linear_velocity[2]=1
                else folded.angular_velocity[1]=1 end
                local projected=Probe.project(seen,frame,folded)
                check(projected~=nil and math.abs(projected.contacts[1].separation)<1e-6
                    and math.abs(projected.contacts[2].separation)<1e-6,"the forecast can open without a geometric gap")
                local out=Grind.new():preview(frame,seen,folded,{enabled=true,hop_event_id=1,hop_strength=1},false)
                check(out.valid and not out.hop_applied and M.length(out.hop_impulse)==0,
                    "both forecast peg point velocities must qualify: "..side.." "..motion)
            end
        end
    end
    cases+=1 do
        local f=fixture();local physical=f:frame(0).body;physical.linear_velocity[2]=.1
        local frame=f:frame(0,physical);local plan=assert(Probe.plan(frame,Visual.neutral()))
        local seen=Probe.decode(plan,Contact.decode(frame,plan.rays,f:batch(frame,plan,"rail")))
        local folded=assert(InFlight.fold(1/60,{0,-9.8,0},{},physical,{}))
        check(Probe.supported(seen,frame) and folded.linear_velocity[2]<0,
            "a rising measured touch can forecast a closing peg under gravity")
        local out=Grind.new():preview(frame,seen,folded,{enabled=true,hop_event_id=1,hop_strength=1},false)
        check(out.valid and out.active and not out.hop_applied and M.length(out.hop_impulse)==0,
            "forecast support cannot replace actual support, and denied hopping still solves contact")
    end
    cases+=1 do
        local f=fixture();local physical=f:frame(0).body
        physical.center_of_mass[2]-=.0015;physical.linear_velocity[2]=.06
        local frame=f:frame(0,physical);local plan=assert(Probe.plan(frame,Visual.neutral()))
        local seen=Probe.decode(plan,Contact.decode(frame,plan.rays,f:batch(frame,plan,"rail")))
        local out=Grind.new():preview(frame,seen,frame.body,{enabled=true,hop_event_id=1,hop_strength=.5},false)
        check(out.hop_applied and math.abs(M.length(out.hop_impulse)-106*3.55*.5)<1e-8,
            "the existing bounded opening allowance preserves a shallow recovering peg hop")
    end
    cases+=1 do
        local f=fixture()
        local frame,seen=f:facts(0,"rotated_ledge")
        check(not Probe.supported(seen,frame),"a yawed ledge cannot invent the second peg's missing support")
        frame,seen=f:facts(1,"platform")
        check(not Probe.supported(seen,frame),"a broad platform without a drop is not a grind")
    end
    cases+=1 do
        local f=fixture();local physical=f:frame(0).body
        physical.center_of_mass[2]+=.025;physical.linear_velocity[2]=-3
        local frame=f:frame(0,physical)
        local plan=assert(Probe.plan(frame,Visual.neutral()))
        local seen=Probe.decode(plan,Contact.decode(frame,plan.rays,f:batch(frame,plan,"rail")))
        check(seen.approaching and not Probe.supported(seen,frame),"a nearby rail is approach evidence, never measured peg support")
        local out=Grind.new():preview(frame,seen,frame.body,{enabled=true,hop_event_id=1,hop_strength=1},false)
        check(out.active and out.phase=="peg_approach","closing toward a measured rail can brake before skipping its contact window: "..out.reason)
        check(not out.hop_applied and out.support_steps==0,"approach cannot hop or name a landed grind")
        check(out.force[2]>0 and out.force[3]<=0,"approach only resists closing and sliding")
    end
    cases+=1 do
        -- The accepted command acts one interval after this observation. The
        -- independent integrator applies only the previous command, while the
        -- real forecast supplies the body used to choose the next command.
        local preview_total,preview_max,preview_count=0,0,0
        for _,descent in ipairs({1,2,3}) do
            for _,kind in ipairs({"rail","ledge"}) do
              for _,side in ipairs({"left","right"}) do
               for _,speed in ipairs({-2,2}) do
                local f=fixture();local grind=Grind.new();local body=f:frame(0).body
                body.center_of_mass[2]+=.12;body.linear_velocity[2]=-descent
                body.linear_velocity[3]=speed
                local previous={force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
                local touched,named,minimum=false,false,math.huge
                local sliding_steps,slide_start,slide_distance=0,nil,0
                for step=0,89 do
                    local frame=f:frame(step,body)
                    local plan=assert(Probe.plan(frame,Visual.neutral()))
                    local seen=Probe.decode(plan,Contact.decode(frame,plan.rays,f:batch(frame,plan,kind,side)))
                    local folded=assert(InFlight.fold(1/60,{0,-9.8,0},
                        {{age=1,force=previous.force,torque=previous.torque}},body,{}))
                    local started=os.clock()
                    local out,token=grind:preview(frame,seen,folded,{enabled=true,brake=0},false)
                    local elapsed=os.clock()-started
                    preview_total+=elapsed;preview_max=math.max(preview_max,elapsed);preview_count+=1
                    check(out.valid,"delayed drop remains a valid observation")
                    check(M.length(out.force)<=Grind.force_limit and M.length(out.torque)<=Grind.torque_limit,
                        "capture and sliding stay within the declared command envelope")
                    touched=touched or Probe.supported(seen,frame)
                    named=named or out.phase=="double_peg"
                    if out.phase=="double_peg" then
                        sliding_steps+=1
                        slide_start=slide_start or body.center_of_mass[3]
                        slide_distance=math.abs(body.center_of_mass[3]-slide_start)
                    end
                    if step<35 then
                        local pegs=Pegs.world(body,Visual.neutral())
                        minimum=math.min(minimum,pegs["front_"..side].center[2]-G.front_axle[2],pegs["rear_"..side].center[2]-G.rear_axle[2])
                    end
                    grind:adopt(token,tostring(1000+step))
                    body=World.integrate(body,previous,{0,-9.8,0},1/60)
                    previous=out
                end
                check(touched and named,"delayed "..descent.." m/s descent catches and settles on "..side.." "..kind.." at "..speed)
                check(minimum>=-.0041,"delayed descent stays above the native frame contact band: "..tostring(minimum))
                check(sliding_steps>=30 and slide_distance>=.5,"a capture delivers a useful bounded slide before any measured edge release")
               end
              end
            end
        end
        print(string.format("grind_preview count=%d mean_ms=%.3f max_ms=%.3f",preview_count,1000*preview_total/preview_count,1000*preview_max))
    end
    cases+=1 do
        local f=fixture();local frame,_,plan,batch=f:facts(0,"rail")
        for i=1,5 do batch.rays[i]={status="clear"} end
        local seen=Probe.decode(plan,Contact.decode(frame,plan.rays,batch))
        local out=Grind.new():preview(frame,seen,frame.body,{enabled=true},false)
        check(not out.active and M.length(out.force)==0 and M.length(out.torque)==0,"one peg cannot borrow balance assistance")
        local body=M.copy(frame.body);body.center_of_mass[2]+=.03;body.linear_velocity[2]=-15
        frame=f:frame(1,body);plan=assert(Probe.plan(frame,Visual.neutral()))
        seen=Probe.decode(plan,Contact.decode(frame,plan.rays,f:batch(frame,plan,"rail")))
        out=Grind.new():preview(frame,seen,frame.body,{enabled=true},false)
        check(not out.active and M.length(out.force)==0 and M.length(out.torque)==0,"a descent beyond the force cap is not rescued")
        body=M.copy(frame.body);body.linear_velocity={5,0,2};body.angular_velocity={0,0,5}
        local projected=assert(InFlight.fold(1/60,{0,-9.8,0},{},body,{}))
        out=Grind.new():preview(frame,seen,projected,{enabled=true},false)
        check(not out.active,"a roll and lateral departure outside the measured peg cannot be recaptured by balance")
    end
    cases+=1 do
        local function slide(brake)
            local f=fixture();local grind=Grind.new();local body=f:frame(0).body
            local previous={force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
            local accepted=0
            for step=0,14 do
                local frame=f:frame(step,body)
                local plan=assert(Probe.plan(frame,Visual.neutral()))
                local seen=Probe.decode(plan,Contact.decode(frame,plan.rays,f:batch(frame,plan,"rail")))
                local folded=assert(InFlight.fold(1/60,{0,-9.8,0},{{age=1,force=previous.force,torque=previous.torque}},body,{}))
                local out,token=grind:preview(frame,seen,folded,{enabled=true,brake=brake},false)
                if out.active then accepted+=1 end
                grind:adopt(token,tostring(1000+step))
                body=World.integrate(body,previous,{0,-9.8,0},1/60);previous=out
            end
            return body,accepted
        end
        local coast,coast_count=slide(0)
        local brake,brake_count=slide(1)
        check(coast_count>=10 and brake_count>=10,"both brake choices first establish actual contact")
        check(brake.linear_velocity[3]<coast.linear_velocity[3]-.2,"B dissipates sliding speed before any edge loss")
        check(brake.center_of_mass[3]<coast.center_of_mass[3],"B reduces actual travel rather than changing a display speed")
    end
    return {cases=cases,assertions=n,native_actions=0,game_evidence=false,calibration="C0_UNRUN"}
end
return table.freeze(Tests)
