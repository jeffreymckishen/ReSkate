function T.run()
    local count,checks,interrupted=0,0,0
    local function check(ok,why) checks+=1;assert(ok,why) end
    local function run(deg,speed,turn)
        count+=1
        local angle=math.rad(deg)
        local n=vector.create(-math.sin(angle),math.cos(angle),0)
        local function bank(from,to)
            local a,b=vector.dot(from,n),vector.dot(to,n)
            if a<0 or b>0 or a<=b then return clear() end
            local f=a/(a-b)
            return {status="hit",fraction=f,position=from+(to-from)*f,normal=n,
                surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
        end
        local b=World.place(World.terrain.flat(),{speed=speed})
        b.orientation={0,0,math.sin(angle/2),math.cos(angle/2)}
        b.center_of_mass[2]/=math.cos(angle)
        local w=harness(bank,nil,true)
        w.prompt=true
        local held,missed,again,peak,last=0,false,false,0,0
        local first,second=0,0
        local out,stop
        -- Steer from the start of the lift and reverse after half a second.
        -- Keep the nose input held through the reversal, then give the rear time to settle.
        for i=1,345 do
            local k=i-35
            local along=M.dot(b.linear_velocity,M.turn(M.normalized(b.orientation),{0,0,1}))
            w.set(i<=6 and {} or {a=i<30 and along<speed,right_y=k>=0 and k<120 and .5622 or 0,
                left_x=k>=0 and k<30 and turn or k>=30 and k<60 and -turn or 0})
            out,b=w.ride_step(b)
            if out.stop_requested then stop=out.issue or "stop";break end
            local up=M.turn(M.normalized(b.orientation),{0,1,0})
            peak=math.max(peak,math.deg(math.acos(math.clamp(up[2],-1,1))))
            local m=w.model
            if k==27 then first=M.dot(b.angular_velocity,{n.x,n.y,n.z}) end
            if k==58 then second=M.dot(b.angular_velocity,{n.x,n.y,n.z}) end
            if m.nose_manual_active and m.balance_support_mask==1 then held+=1 end
            if held>0 and m.balance_support_mask==0 then missed=true end
            if missed and m.manual_couple< -500 then again=true end
            if m.nose_manual_active or m.balance_support_mask~=3 then last=i end
        end
        print(string.format("angle %d speed %.1f turn %+.2f held %d interrupted %s tilt %.2f last %d stop %s",
            deg,speed,turn,held,tostring(missed),peak,last,tostring(stop or "-")))
        if missed then interrupted+=1 end
        check(not stop and peak<65,"over-rotated or stopped on a bank")
        check(held>0 and not again,"failed to lift or threw a second time after contact loss")
        check(last<=325,"rear wheel did not settle after release")
        local min_hold=math.abs(turn)==.4 and 85 or 90
        check(not missed and held>=min_hold,"nose manual lost contact on a smooth bank")
        if turn~=0 then
            local threshold=.015*math.abs(turn)
            check(first*turn< -threshold and second*turn>threshold,"steered against the requested carve")
        end
        w.ride:stop("done")
    end
    for _,deg in {10,12,15,17,20,22,25} do
        for _,speed in {7.5,8,8.5,9,9.5,10,10.5} do
            for _,turn in {-1,1} do run(deg,speed,turn) end
        end
    end
    -- With light steering the front tyre used to steer uphill against
    -- the stick even while it stayed planted through the reversal.
    for _,deg in {20,25} do
        for _,speed in {4.5,5,5.5,6} do
            for _,turn in {-.4,.4} do run(deg,speed,turn) end
        end
    end
    -- These are the two smooth, straight holds previously expected to
    -- lose contact. The one-throw test now includes a drop of its own.
    for _,deg in {-20,20} do run(deg,8,0) end
    print("Interrupted reversals",interrupted)
    return {cases=count,assertions=checks,game_evidence=false}
end
return T
