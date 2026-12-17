-- Accelerate on the actual bank before lifting. The left stick stays
-- centered, reverses during the hold, or turns until the rear comes down.
function T.run()
    local checks,cases=0,0
    local function check(ok,why) checks+=1;assert(ok,why) end
    local function ride(angle,target,stick,free,turn,reverse,delay)
        cases+=1
        local roll,max_x,min_x,reach,rate1,rate2,at,settled=0,0,0,0,0,0,0,0
        local lost,held=0,0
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
        local w=harness(slope,nil,free)
        w.prompt=true
        local row,start,x,z,fail
        -- In the exit cases the steering change coincides with the stick
        -- release. Either coast straight or reverse and brake together.
        local exit_turn=delay+32==150
        local brake=exit_turn and reverse
        for i=-60,540 do
            if i>0 and not start and b.linear_velocity[3]>=target then start=i+8 end
            local t=start and i-start or -1
            local steer=t>=delay and t<delay+32 and turn or t>=delay+32 and t<delay+64 and reverse and -turn or 0
            w.set({a=i>0 and not start,b=brake and t>=150,right_y=t>=0 and t<150 and stick or 0,left_x=steer})
            row,b=w.ride_step(b)
            if row.stop_requested then fail=row.issue or "stop";break end
            if t==0 then x=b.center_of_mass[1];z=b.center_of_mass[3];at=b.linear_velocity[3] end
            if t>=0 then
                local up=M.turn(M.normalized(b.orientation),{0,1,0})
                roll=math.max(roll,math.deg(math.acos(math.clamp(up[2],-1,1))))
                if w.model.balance_support_mask==0 then lost+=1 end
                if t<150 then
                    max_x=math.max(max_x,b.center_of_mass[1]-x)
                    min_x=math.min(min_x,b.center_of_mass[1]-x)
                    reach=b.center_of_mass[3]-z
                    if (stick>0 and w.model.nose_manual_active and w.model.balance_support_mask==1) or (stick<0 and w.model.manual_active and w.model.balance_support_mask==2) then held+=1 end
                end
                if t==delay+30 then rate1=M.dot(b.angular_velocity,normal) end
                if t==delay+62 then rate2=M.dot(b.angular_velocity,normal) end
                if t>=205 and w.model.balance_support_mask==3 and not w.model.nose_manual_active and not w.model.manual_active then settled+=1 end
                if t==228 then break end
            end
        end
        print(string.format("%g %g %g %s %+.2f %.3f %.3f %.3f %.2f %.2f %d %d %d %+.3f %+.3f %s",
            angle,target,stick,free and "free" or "help",turn,at,min_x,max_x,reach,roll,lost,held,settled,rate1,rate2,tostring(fail or "-")))
        check(start and at>target-.08 and at<target+.15,"failed to reach test speed")
        check(not fail and settled==24,"expected normal riding after release")
        if not free and stick>0 then
            check(lost==0 and held>=135,"interrupted assisted nose manual or release")
            check(roll<38,"excessive tilt")
            if turn==0 then
                check(math.max(-min_x,max_x)<.28,"uncommanded sideways drift")
                check(reach>target*2.2,"lost forward speed")
            else
                check(rate1*turn<-.18,"steering input ignored")
                if not exit_turn then check(rate2*turn>.18,"failed to reverse") end
            end
        elseif angle==0 then
            check(lost==0 and held>=135 and math.max(-min_x,max_x)<.01,"flat manual regression")
        else
            check(held>10 and reach>target*1.5,"expected a rolling manual")
        end
        w.ride:stop("done")
    end
    for _,angle in {-25,-20,-15,15,20,25} do
        for _,v in {3,5,7} do
            for _,turn in {0,-1,1} do ride(angle,v,.5622,false,turn,true,48) end
        end
    end
    for _,angle in {-25,-20,20,25} do
        for _,v in {6,7} do
            for _,turn in {-1,1} do
                for _,brake in {true,false} do ride(angle,v,.5622,false,turn,brake,118) end
            end
        end
    end
    for _,angle in {-20,0,20} do
        for _,stick in {-.5622,.5622} do
            for _,free in {false,true} do
                if stick<0 or free or angle==0 then ride(angle,5,stick,free,0,true,48) end
            end
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
