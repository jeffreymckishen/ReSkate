function T.run()
    local checks,cases=0,0
    local function check(ok,why) checks+=1;assert(ok,why) end
    -- First ride straight for five seconds. The shorter runs reverse the
    -- steering either mid-manual or at the same time as braking on release.
    local function ride(angle,target,stick,turn,delay)
        cases+=1
        local roll,max_x,min_x,reach,rate1,rate2,at,settled=0,0,0,0,0,0,0,0
        local lost,held,late_yaw=0,0,0
        local hold=turn==0 and 300 or 150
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
        local w=harness(slope,nil,false)
        w.prompt=true
        local row,start,x,z,fail
        for i=-60,840 do
            if i>0 and not start and b.linear_velocity[3]>=target then start=i+8 end
            local t=start and i-start or -1
            local steer=t>=delay and t<delay+32 and turn or t>=delay+32 and t<delay+64 and -turn or 0
            w.set({a=i>0 and not start,b=delay==118 and t>=hold,right_y=t>=0 and t<hold and stick or 0,left_x=steer})
            row,b=w.ride_step(b)
            if row.stop_requested then fail=row.issue or 'stop';break end
            if t==0 then x=b.center_of_mass[1];z=b.center_of_mass[3];at=b.linear_velocity[3] end
            if t>=0 then
                local up=M.turn(M.normalized(b.orientation),{0,1,0})
                roll=math.max(roll,math.deg(math.acos(math.clamp(up[2],-1,1))))
                if t>=hold and w.model.balance_support_mask==0 then lost+=1 end
                if t<hold then
                    if t>=hold-72 then late_yaw=math.max(late_yaw,math.abs(M.dot(b.angular_velocity,normal))) end
                    max_x=math.max(max_x,b.center_of_mass[1]-x)
                    min_x=math.min(min_x,b.center_of_mass[1]-x)
                    reach=b.center_of_mass[3]-z
                    if w.model.balance_support_mask==0 then lost+=1 end
                    if w.model.manual_active and w.model.balance_support_mask==2 then held+=1 end
                end
                if t==delay+30 then rate1=M.dot(b.angular_velocity,normal) end
                if t==delay+62 then rate2=M.dot(b.angular_velocity,normal) end
                if t>=hold+55 and w.model.balance_support_mask==3 and not w.model.manual_active then settled+=1 end
                if t==hold+78 then break end
            end
        end
        print(string.format("%g %g %g %s %+.2f %.3f %.3f %.3f %.2f %.2f %d %d %d %+.3f %+.3f %.4f %s",
            angle,target,stick,"help",turn,at,min_x,max_x,reach,roll,lost,held,settled,rate1,rate2,late_yaw,tostring(fail or "-")))
        check(start and at>target-.08 and at<target+.15,"failed to reach test speed")
        check(not fail and settled==24,"expected two tyres down after release")
        check(lost==0 and held>=hold-15,"interrupted rear manual or release")
        check(roll<45,"excessive tilt during the manual")
        if turn==0 then
            check(math.max(-min_x,max_x)<.36,"uncommanded sideways drift")
            check(reach>target*3.6,"lost forward speed")
            check(late_yaw<.05,"persistent weave with centred steering")
        else
            check(rate1*turn<-.18,"steering input ignored")
            check(rate2*turn>.12,"failed to reverse the turn")
        end
        w.ride:stop("done")
    end
    for _,angle in {-25,-20,-15,15,20,25} do
        for _,v in {3,5,7} do
            for _,stick in {-.42,-.5622,-.70} do ride(angle,v,stick,0,48) end
            for _,turn in {1,-1} do
                ride(angle,v,-.5622,turn,48)
                ride(angle,v,-.5622,turn,118)
            end
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
