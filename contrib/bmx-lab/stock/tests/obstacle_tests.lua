-- Appended to the real ride_fall fixture header by obstacle_runner.py.
function T.run()
    local checks,cases=0,0
    local function check(ok,why) checks+=1;assert(ok,why) end

    -- Use measured support under the wheels and a bounded vertical face.
    local function scene(z,height,x,width,normal,velocity)
        local plane=moving_face(z,velocity or {0,0,0},normal)
        return function(from,to)
            if math.abs(to.z-from.z)>math.abs(to.x-from.x) and math.abs(to.z-from.z)>4*math.abs(to.y-from.y) then
                local row=plane(from,to)
                if row.status=="hit" and (row.position.y>height or math.abs(row.position.x-x)>width/2) then
                    return clear()
                end
                return row
            end
            return flat(from,to)
        end
    end
    local function push(probe,speed,air)
        cases+=1
        local count,requests=0,0
        local w=harness(function(from,to,n,i)
            if i==1 then count+=n end
            if (n==4 or n==9 or n==17 or n==21 or n==18 or n==23) and i==1 then requests+=1 end
            return probe(from,to)
        end)
        local pose=level()
        if air then pose.position[2]+=air end
        pose.velocity={0,0,speed}
        local out=w.step(pose)
        check(not out.stop_requested and #w.submits==1,"missing ride step "..tostring(out.issue))
        check(requests==1,"expected one obstruction batch")
        check(count<=64,"logical ray budget")
        if not air then check(count*2+2<=64,"grounded native casts including camera") end
        return w.submits[1].force
    end

    -- On the street past the bank, the axle sees a downward bevel.
    -- The vertical edge overhangs the base and ends just below knee height.
    local function ledge(z,dir,velocity)
        local lip=moving_face(z,velocity,{0,0,-dir})
        local base=face(z+dir*.13,M.unit({0,-.10,-dir}))
        local bevel=face(z+dir*.065,M.unit({0,-.95,-.32*dir}))
        return function(a,b)
            if math.abs(b.z-a.z)<=4*math.abs(b.y-a.y) then return flat(a,b) end
            if a.y>.49 then return clear() end
            if a.y>=.30 then return lip(a,b) end
            if a.y>=.255 then return bevel(a,b) end
            return base(a,b)
        end
    end
    for _,dir in {-1,1} do
        local end_z=dir>0 and NOSE or Geometry.rear_axle[3]-R-Geometry.com[3]
        local speed=dir*3.6
        local street=push(flat,speed)
        local fixed=push(ledge(end_z+dir*.08,dir,{0,0,0}),speed)
        check((street.z-fixed.z)*dir>2000,"missed overhanging ledge, direction "..dir)
        local match=push(ledge(end_z+dir*.08,dir,{0,0,speed}),speed)
        check(math.abs(match.z-street.z)<1,"matching ledge speed should not brake the tyre")
        for _,prompt in {true,false} do
            cases+=1
            local w=harness(ledge(end_z+dir,dir,{0,0,0}))
            w.prompt=prompt
            local b=World.place(World.terrain.flat(),{speed=speed})
            local seen,closest=false,1
            for i=1,120 do
                local out
                out,b=w.ride_step(b)
                local samples=out.metrics.samples
                local last=samples[#samples]
                seen=seen or last.ahead_gap~=nil
                local axle=dir>0 and Geometry.front_axle or Geometry.rear_axle
                local hub=M.add(b.center_of_mass,M.turn(M.normalized(b.orientation),M.sub(axle,Geometry.com)))
                closest=math.min(closest,dir*(end_z+dir-hub[3])-R)
                check(not out.stop_requested and last.grounded,"lost support on the approach")
            end
            check(seen and closest>=-.006 and closest<=.05,"ledge clearance "..closest)
            check(math.abs(b.linear_velocity[3])<.15,"did not come to rest")
            w.ride:stop("done")
        end
    end

    -- Keep checking behind as a reverse stop slows to walking pace.
    -- Tiny rebounds at a front wall must still guard the next pedal stroke.
    local reverse=push(flat,-.2)
    local tail=Geometry.rear_axle[3]-R-Geometry.com[3]
    local slow_lip=push(ledge(tail-.001,-1,{0,0,0}),-.2)
    check(slow_lip.z>reverse.z+300,"lost sight of the ledge at the end of a reverse stop")

    local open=push(flat,2)
    local curb=push(scene(NOSE+.015,.20,0,1),2)
    check(math.abs(curb.z-open.z)<1,"a 20 cm curb remains rollable below the tyre axle")
    for _,height in ipairs({.28,.35,.49}) do
        local wall=push(scene(NOSE+.015,height,0,.20),2)
        check(wall.z<open.z-2000,"wall at "..height.." m passed the wheel")
    end
    for _,x in ipairs({-.235,-.14,-.05,.05,.14,.235}) do
        local post=push(scene(.36-Geometry.com[3]+.01,1,x,.10),2)
        check(post.z<open.z-2000,"narrow post escaped at "..x)
    end
    local outside=push(scene(.36-Geometry.com[3]+.01,1,.36,.10),2)
    check(math.abs(outside.z-open.z)<1,"object outside the bars stopped the bike")
    local along=push(scene(NOSE+.01,.35,0,1,M.unit({.99,0,-.1})),2)
    check(math.abs(along.z-open.z)<1,"glancing surface should remain rideable")
    local moving=push(scene(NOSE+.01,.35,0,1,nil,{0,0,2}),2)
    check(math.abs(moving.z-open.z)<1,"same-speed moving surface cannot brake the bike")
    local ramp=push(scene(NOSE+.01,.35,0,1,M.unit({0,.7,-.71})),2)
    check(math.abs(ramp.z-open.z)<1,"incline misclassified as a wall")
    local quarter=push(function(from,to)
        if from.y<.20 then return face(NOSE+.01,M.unit({0,.7,-.71}))(from,to) end
        return face(NOSE+.03)(from,to)
    end,2)
    check(math.abs(quarter.z-open.z)<1,"quarter pipe must keep its ramp guard")
    local airborne=push(scene(NOSE+.015,.63,0,1),2,.32)
    local free_air=push(flat,2,.32)
    check(math.abs(airborne.z-free_air.z)<1,"low peg approach cannot use the grounded stop")
    local touch=push(scene(NOSE-.01,.35,0,1),.4)
    local slow=push(flat,.4)
    local rebound=.4+(touch.z-slow.z)*h/Geometry.mass
    check(rebound<=.001 and rebound>=-.03,"wall rebound at walking speed "..rebound)

    -- Move the rider to the wall with two steps of command latency.
    for _,speed in ipairs({1.5,3,4.5}) do
        cases+=1
        local gap=.9
        local w=harness(scene(NOSE+gap,.35,0,1))
        w.prompt=true
        local pose=level()
        pose.velocity={0,0,speed}
        local sent,deepest={},-gap
        for i=1,70 do
            if sent[i-2] then pose.velocity[3]+=sent[i-2]*h/Geometry.mass end
            pose.position[3]+=pose.velocity[3]*h
            deepest=math.max(deepest,pose.position[3]-gap)
            local before=#w.submits
            local out=w.step(pose)
            check(not out.stop_requested,"premature crash at "..speed.." m/s, "..tostring(out.issue))
            sent[i]=#w.submits>before and w.submits[#w.submits].force.z or 0
        end
        check(deepest>=-.05 and deepest<=.03,"tyre penetration at "..speed.." m/s was "..deepest)
    end
    -- Replay two 95-tick pedal holds at the front tyre's measured ~3 mm
    -- clearance. Retain the normal two-step delay and full wheel dynamics.
    for _,height in ipairs({.35,.55}) do
        cases+=1
        local w=harness(scene(NOSE+.0042,height,0,1))
        w.prompt=true
        local b=World.place(World.terrain.flat())
        local start,out
        for i=-119,245 do
            w.set_pad(0,0,i>0 and (i<=95 or i>150))
            out,b=w.ride_step(b)
            check(not out.stop_requested,"ride stopped against wall")
            if i==0 then
                start=b.center_of_mass[3]
                local samples=out.metrics.samples
                local gap=samples[#samples].ahead_gap
                check(gap and gap>.002 and gap<.005,"missing close wall")
            elseif i>0 then
                check(math.abs(b.center_of_mass[3]-start)<.0001,"pedalling crept through wall")
            end
        end
        w.ground=flat
        for _=1,30 do out,b=w.ride_step(b) end
        check(not out.stop_requested and b.center_of_mass[3]-start>.1,"pedal stayed blocked on clear road")
        w.ride:stop("done")
    end

    for _,moving in ipairs({false,true}) do
        cases+=1
        local w=harness(scene(NOSE+.0042,.55,0,1,nil,moving and {0,0,.01} or nil))
        w.prompt=true
        local pose=level()
        pose.velocity={0,0,moving and 0 or -.05}
        w.set_pad(0,0,false)
        w.step(pose)
        w.set_pad(0,0,true)
        w.step(pose)
        w.step(pose)
        check(w.controls.pedal>0,moving and "moving wall blocked pedal" or "rolling away blocked pedal")
        w.ride:stop("done")
    end

    -- Test the first pedal stroke without depending on a particular
    -- history of wheel rotation or rebound.
    local function drive(label,probe,speed,expected)
        cases+=1
        local w=harness(probe)
        local pose=level()
        pose.velocity={0,0,speed}
        w.prompt=true
        w.set({})
        for _=1,4 do w.step(pose) end
        w.set({a=true})
        local row=w.step(pose)
        check(not row.stop_requested,label.." stopped")
        check((w.controls.pedal>0)==expected,label.." pedal="..tostring(w.controls.pedal))
        w.ride:stop("done")
    end
    local near=NOSE+.0045
    drive("almost stationary",scene(near,.55,0,1),-.00001,false)
    drive("tiny rebound",scene(near,.55,0,1),-.0083,false)
    drive("rebound within pedal hold",scene(near,.55,0,1),-.028,false)
    drive("stopped at post",scene(.36-Geometry.com[3]+.003,.6,.14,.1),-.005,false)
    drive("clearance",scene(NOSE+.05,.55,0,1),-.001,true)
    drive("rolling curb",scene(near,.2,0,1),0,true)
    drive("open",flat,0,true)
    drive("ramp",scene(near,.55,0,1,M.unit({0,.7,-.71})),0,true)
    drive("glance",scene(near,.55,0,1,M.unit({.99,0,-.1})),0,true)
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
