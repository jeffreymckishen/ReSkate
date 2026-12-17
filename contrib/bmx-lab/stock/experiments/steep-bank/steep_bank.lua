local Ride=require("./ride_score_wiring_tests")
local Forces=require("./forces")
local M=require("./force_math")
local course=require("./runout").course
local Tests={}

function Tests.run()
    local cases,checks=0,0
    -- Release the stick in the air, then hold the brake across the bank.
    -- Measure the actual change in heading from first contact, including
    -- when a spin crosses the -180/180 boundary.
    local function brake_across(angle,speed,steps,steer,at)
        cases+=1
        local terrain=course(angle,0,7.099,1.3)
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local row,heading
        local drift,roll,gaps=0,0,0
        for i=1,(steer and 240 or 385) do
            terrain.tick=i
            f.pad.left_x=i>=35 and i<35+math.abs(steps) and math.sign(steps) or 0
            if steer and i>=at then f.pad.left_x=steer end
            f.pad.buttons.b=i>=156
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            if i>16 and (heading or f.last_contact.grounded) then
                local q=M.normalized(f.last_frame.body.orientation)
                local forward=M.turn(q,{0,0,1})
                local side,up=M.turn(q,{1,0,0}),M.turn(q,{0,1,0})
                local yaw=math.deg(math.atan2(forward[1],forward[3]))
                heading=heading or yaw
                drift=math.max(drift,math.abs((yaw-heading+180)%360-180))
                roll=math.max(roll,math.abs(math.deg(math.atan2(side[2],up[2]))))
                if not f.last_contact.grounded then gaps+=1 end
            end
        end
        local tag=string.format("braking on bank %d speed %.2f spin %d ",angle,speed,steps)
        if steer then tag..=string.format("input %.2f at %d ",steer,at) end
        local function check(ok,why)
            checks+=1
            assert(ok,tag..why)
        end
        check(not row.stop_requested and heading,"ride interrupted")
        check(steps==0 and math.abs(heading)<(steer and 5 or 1) or steps~=0 and math.abs(heading)>170,"wrong approach")
        check(gaps==0,"lost support for "..gaps.." ticks")
        if steer then
            check(drift>3,"no steering response")
            check(roll<16,"rolled "..roll)
        else
            local near=math.abs(steps)==35 or math.abs(steps)==36
            check(drift<(steps==0 and 2 or near and 4 or 12),"turned "..drift)
            check(roll<10,"rolled "..roll)
        end
        check(row.mod_score.banked_total==300,"barspin credit changed")
        f.ride:stop("done")
    end
    -- Brake with the bars turned just after touching down, and start
    -- the same carve a few steps before touching the shallower bank.
    for _,sign in {-1,1} do
        for _,speed in {3.39,2.84,5} do
            for _,input in {-.45,-1,.45,1} do
                brake_across(34*sign,speed,0,input*sign,150)
                brake_across(30*sign,speed,0,input*sign,142)
            end
        end
    end
    -- Roll moves the ray hit faster or slower than the hub. Check both
    -- directions and keep real lift, moving surfaces and bad geometry out.
    do
        cases+=1
        local a=math.rad(34)
        local normal={-math.sin(a),math.cos(a),0}
        local body={mass=106,inertia_body={10,10,10},orientation={0,0,0,1},center_of_mass={0,0,0},
            angular_velocity={0,0,-.3},linear_velocity=M.add({0,0,3.39},M.mul(normal,.14))}
        local contact={status="hit",normal=normal,point={0,-.287/normal[2],0},forward={0,0,1},surface_velocity={0,0,0}}
        local sample={separation=-.013,wheel_center={0,0,0},wheel_radius=.3,contact=contact}
        local function supported()
            checks+=1
            return Forces.eligible_support(body,sample,.005,.10)
        end
        assert(supported(),"compressed hub was misread as lifting")
        contact.surface_velocity={0,0,.1}
        assert(not supported(),"moving contact used the stationary bank model")
        contact.surface_velocity={0,0,0}
        sample.wheel_radius=.31
        assert(not supported(),"inconsistent hub geometry changed support")
        sample.wheel_radius=.3
        body.angular_velocity={0,0,.3}
        body.linear_velocity=M.add({0,0,3.39},M.mul(normal,.22))
        assert(not supported(),"roll masked an opening wheel")
        sample.separation=.006
        assert(not supported(),"a clear wheel counted as support")
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return Tests
