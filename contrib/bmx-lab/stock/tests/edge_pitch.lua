-- A level ledge with the same approach and quick hop as the live run. Give
-- the frame a brief pitch impulse well below the lip, with neither tyre loaded.
local function ledge(a,b)
    if a.z<3 then return hit(a,b,9,{0,1,0}) end
    return flat(a,b)
end
function T.run()
    local count,bad,cases=0,0,0
    local function check(ok) count+=1;if not ok then bad+=1 end end
    for _,rate in ipairs({0,2,-2,3.5,-3.5,4,-4}) do
        local w=harness(ledge);w.prompt=true
        local b=World.place(World.terrain.flat(),{speed=0})
        b.center_of_mass[2]+=9
        local maxPitch,ground,atTouch,peak,stop,jumped=0,0,nil,0,nil,false
        local disturb,touchStep
        for i=1,360 do
            w.set({a=i>=20 and i<86,r3=i>=96 and i<103,b=i>=159 and i<243})
            if b.center_of_mass[2]<7.9 and not disturb then
                disturb=i
                b.angular_velocity[1]+=rate
            end
            local out
            out,b=w.ride_step(b)
            if out.stop_requested then stop=out.issue;break end
            if w.model and w.model.hop_applied then jumped=true end
            local nose=M.turn(M.normalized(b.orientation),{0,0,1})[2]
            local pitch=math.abs(math.deg(math.asin(math.clamp(nose,-1,1))))
            if disturb and not atTouch then
                maxPitch=math.max(maxPitch,pitch)
                if w.model and w.model.balance_support_mask~=0 then atTouch,touchStep=pitch,i end
                if i-disturb<20 then peak=math.max(peak,math.abs(w.by_serial[w.serial].torque.x)) end
            end
            if touchStep and i>touchStep+30 and w.model and w.model.balance_support_mask==3 then ground+=1 end
            if touchStep and i>=touchStep+60 then break end
        end
        print(string.format("Pitch kick %+.1f rad/s at %s, peak %.2f deg, touch %.2f deg, torque %.0f Nm, settled %d/30, stop %s",rate,tostring(disturb),maxPitch,atTouch or -1,peak,ground,tostring(stop)))
        cases+=1
        check(jumped and disturb and not stop)
        check(atTouch and atTouch<8)
        check(maxPitch<30 and peak<=800)
        check(ground>=28)
    end
    -- Isolate the pitch correction from the wheel brake and passive damping.
    -- Other rotation and balance owners must keep their existing authority.
    local function correction(options)
        local kernel=Forces.new()
        local flight=kernel.air_turn
        flight.flying,flight.armed,flight.seconds,flight.height=true,true,1,10
        flight.heading,flight.plane={0,0,1},{0,1,0}
        if options.ramp then flight.face={0,.8,-.6} end
        local body=Forces.proposed_body()
        body.center_of_mass[2]=options.height or 7
        body.linear_velocity={0,options.vy or -7,2}
        body.angular_velocity[1]=options.rate or 4
        body.orientation=pitch_of(options.pitch or .05)
        local c=Forces.controls(options.controls)
        c.contact_compliance_available,c.landing_contact_compliance_selected=true,true
        local result=kernel:step(h,body,Forces.proposed_wheels(),{{contact=clear()},{contact=clear()}},c)
        assert(result.valid,result.issue)
        cases+=1
        check(result.balance_support_mask==0 and not result.grounded)
        return result.torque[1]
    end
    local normal=correction({})
    check(normal < -500 and normal>=-640.001)
    for _,options in ipairs({{height=9.4},{height=8},{vy=4},{ramp=true},{pitch=1.1},{controls={air_yaw=1}},
        {controls={trick_rotation=true}},{controls={rotation_reserved=true}},{controls={manual_held=true}},
        {controls={nose_manual_held=true}},{controls={crash=true}}}) do
        check(math.abs(correction(options))<161)
    end

    -- On a level hop with both tyres clear, catch a growing dive early.
    -- Retain the passive damping limit when opposed, commanded or rising.
    local early={height=9.5,pitch=.4,vy=-3.2}
    local catch=correction(early)
    check(catch < -500 and catch>=-640.001)
    for _,overrides in ipairs({
        {pitch=-.4},{pitch=.1},{height=9.9},{vy=-1},{vy=3},{ramp=true},{rate=-4},
        {controls={steer=.5}},{controls={air_yaw=1}},{controls={air_turn_released=true}},
        {controls={trick_rotation=true}},{controls={rotation_reserved=true}},
        {controls={manual_held=true}},{controls={nose_manual_held=true}},{controls={crash=true}}
    }) do
        local options=table.clone(early)
        for key,value in overrides do options[key]=value end
        check(math.abs(correction(options))<161)
    end

    -- One wheel can touch down for a single tick. Keep the turn clock,
    -- but do not carry an earlier dive into a new descent after contact.
    do
        local kernel=Forces.new()
        local flight=kernel.air_turn
        flight.flying,flight.armed,flight.seconds,flight.height=true,false,1,10
        flight.heading,flight.plane,flight.rear_edge={0,0,1},{0,1,0},true
        local flat=World.terrain.flat()
        local body=World.place(flat,{speed=2})
        local c=Forces.controls({manual_held=true})
        c.contact_compliance_available,c.landing_contact_compliance_selected=true,true
        local samples=World.contacts(flat,body,Forces.tuning().gravity)
        samples[1]={contact=clear()}
        local result=kernel:step(h,body,Forces.proposed_wheels(),samples,c)
        check(result.valid and result.balance_support_mask==2)
        check(kernel.air_turn.touch==1 and not kernel.air_turn.rear_edge)
        body.center_of_mass[2]=7
        body.linear_velocity={0,-5,2}
        body.angular_velocity[1]=4
        body.orientation=pitch_of(.4)
        c.manual_held=false
        result=kernel:step(h,body,Forces.proposed_wheels(),{{contact=clear()},{contact=clear()}},c)
        check(result.valid and math.abs(result.torque[1])<161)
        cases+=1
    end
    assert(bad==0,tostring(bad).." pitch checks failed")
    return {cases=cases,assertions=count}
end
return T
