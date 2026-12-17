function T.run()
    local checks,cases=0,0
    local function check(ok,why) checks+=1;assert(ok,why) end
    local function ride(angle,target,turn,pedal_ticks)
        -- On the measured ride the rider turns as the rear lifts, reverses at
        -- half a second, releases at 1.4 s, and brakes five ticks later.
        local stick,delay=.5622,pedal_ticks and 0 or 48
        local half=pedal_ticks and 30 or 32
        local hold=pedal_ticks and 84 or 150
        local brake=pedal_ticks~=nil or turn==0 and target==3
        local brake_at=hold+(pedal_ticks and 5 or 22)
        local last=pedal_ticks and 390 or brake and 713 or 228
        local stop_z
        cases+=1
        local roll,max_x,min_x,reach,rate1,rate2,at,settled=0,0,0,0,0,0,0,0
        local lost,held,gaps,across=0,0,0,0
        local theta=math.rad(angle)
        local normal={-math.sin(theta),math.cos(theta),0}
        local function slope(from,to)
            local v=from.y*normal[2]+from.x*normal[1]
            local denom=(to.y-from.y)*normal[2]+(to.x-from.x)*normal[1]
            if denom>=-1e-6 or v<0 or v+denom>0 then return clear() end
            local r=-v/denom
            return {status="hit",position=from+(to-from)*r,normal=vector.create(normal[1],normal[2],0),fraction=r,
                surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
        end
        local b=World.place(World.terrain.flat(),{speed=0})
        b.center_of_mass[2]+=R*(1/math.cos(theta)-1)
        local w=harness(slope,nil,true)
        w.prompt=true
        local row,start,x,z,fail
        for i=-60,960 do
            if pedal_ticks then
                if i==pedal_ticks+1 then start=i+6 end
            elseif i>0 and not start and b.linear_velocity[3]>=target then start=i+8 end
            local t=start and i-start or -1
            local steer=t>=delay and t<delay+half and turn or t>=delay+half and t<delay+2*half and -turn or 0
            w.set({a=i>0 and not start,b=brake and t>=brake_at and t<(pedal_ticks and brake_at+162 or 310),right_y=t>=0 and t<hold and stick or 0,left_x=steer})
            row,b=w.ride_step(b)
            if row.stop_requested then fail=row.issue or "stop";break end
            if t==0 then x=b.center_of_mass[1];z=b.center_of_mass[3];at=b.linear_velocity[3] end
            if t>=0 then
                local up=M.turn(M.normalized(b.orientation),{0,1,0})
                roll=math.max(roll,math.deg(math.acos(math.clamp(up[2],-1,1))))
                local mask=w.model.balance_support_mask
                if mask==0 then lost+=1 end
                -- The balance controller may carry a tyre for a few steps
                -- while the ride reports a gap. Check both when braking.
                if not w.model.grounded then gaps+=1 end
                across=math.max(across,math.abs(b.center_of_mass[1]-x))
                if t==(pedal_ticks and brake_at+165 or 330) then stop_z=b.center_of_mass[3] end
                if t<hold then
                    max_x=math.max(max_x,b.center_of_mass[1]-x)
                    min_x=math.min(min_x,b.center_of_mass[1]-x)
                    reach=b.center_of_mass[3]-z
                    if w.model.nose_manual_active and mask==1 then held+=1 end
                end
                if t==delay+half-2 then rate1=M.dot(b.angular_velocity,normal) end
                if t==delay+2*half-2 then rate2=M.dot(b.angular_velocity,normal) end
                if t>=last-23 and mask==3 and not w.model.nose_manual_active then settled+=1 end
                if t==last then break end
            end
        end
        print(string.format("%g %g %g free %+.2f %.3f %.3f %.3f %.2f %.2f %d %d %d %+.3f %+.3f %s",
            angle,target,stick,turn,at,min_x,max_x,reach,roll,lost,held,settled,rate1,rate2,tostring(fail or "-")))
        if pedal_ticks then
            check(start and at>5.4 and at<6.1,"approach outside the fast braking range")
        else
            check(start and at>target-.08 and at<target+.15,"failed to reach test speed")
        end
        check(not fail and settled==24,"failed to settle back on both tyres")
        check(lost==0 and held>=(pedal_ticks and 65 or 90),"front tyre unloaded or rear dropped early")
        check(roll<42 and reach>target*(pedal_ticks and 1.1 or 1.9),"tipped over or stopped")
        if turn==0 then
            check(math.max(-min_x,max_x)<.65,"turned uphill with centered stick")
        else
            check(rate1*turn<-.01 and rate2*turn>.01,"steering reversal lost")
        end
        if pedal_ticks then
            check(gaps==0,"front tyre unloaded as the rear came down under braking")
            check(across<1.5,"braking carried the bike too far across the bank")
        end
        if brake then check(stop_z and math.abs(b.center_of_mass[3]-stop_z)<.02,"rolled after brake release") end
        w.ride:stop("done")
    end
    for _,angle in {-25,-20,-15,15,20,25} do
        for _,v in {3,5,7} do
            for _,turn in {0,.6,-.6,1,-1} do
                ride(angle,v,turn)
            end
        end
    end
    for _,angle in {-20,20} do
        for _,ticks in {146,150,154,158} do
            for _,turn in {-1,1} do ride(angle,5.7,turn,ticks) end
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
