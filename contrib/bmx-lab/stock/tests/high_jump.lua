-- Both live failures happened while the tyres were still clear. A test
-- that only inspects the final wheel sink misses this part of the descent.
function T.run()
    local stats={cases=0,assertions=0}
    local errors={}
    local function check(ok,what)
        stats.assertions+=1
        if not ok then table.insert(errors,what) end
    end
    for _,speed in ipairs({0,3.1,7}) do
        for _,h in ipairs({4,6,9,9.61,12}) do
            local w=harness(flat)
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            b.center_of_mass[2]+=h
            local base=level().position[2]
            local peak,near,samples,late,first=0,0,0,0,nil
            local stopped,missed=false,0
            local corrections=0
            for i=1,220 do
                local out
                out,b=w.ride_step(b)
                if out.stop_requested then stopped=out.issue;break end
                if not w.by_serial[w.serial] then missed+=1 end
                if out.rider_drop_serial and out.rider_drop_serial==out.last_serial then corrections+=1 end
                local clearance=b.center_of_mass[2]-base
                local speedDown=-b.linear_velocity[2]
                peak=math.max(peak,speedDown)
                if clearance>.12 and clearance<.4 then
                    samples+=1
                    near=math.max(near,speedDown)
                end
                if not first and clearance<=.005 then first=i end
                if i>190 and w.model and w.model.balance_support_mask==3 then late+=1 end
            end
            local name=string.format("%.2fm at %.1fm/s",h,speed)
            print(string.format("%s peak %.2f near %.2f readings %d touch %d stable %d",name,peak,near,samples,first or -1,late))
            check(not stopped and missed==0,name.." command delivery")
            check(corrections==1,name.." rider corrections "..corrections)
            check(h>10 or peak<7,name.." peak descent")
            check(samples>=5 and near<=2,name.." high speed before contact")
            check(first and first<185 and late==30,name.." failed to settle")
            stats.cases+=1
        end
    end
    -- Change the floor after the assistance has already begun. No force
    -- from an earlier hit may carry the rider across a gap or a moving prop.
    for _,kind in ipairs({"clear","rear","moving","step"}) do
        local changed=false
        local function floor(a,b,n,i)
            if n~=2 then return clear() end
            if changed and (kind=="clear" or kind=="rear" and i==2) then return clear() end
            local row=hit(a,b,changed and kind=="step" and i==2 and -.15 or 0,{0,1,0})
            if changed and kind=="moving" and row.status=="hit" then row.surface_velocity=vector.create(1,0,0) end
            return row
        end
        local w=harness(floor);w.prompt=true
        local b=World.place(World.terrain.flat(),{speed=3})
        b.center_of_mass[2]+=9
        local seen,force,velocity=false,nil,nil
        for i=1,165 do
            local gap=b.center_of_mass[2]-level().position[2]
            if gap<1.55 then changed=true end
            local out
            out,b=w.ride_step(b)
            if out.stop_requested then break end
            local cmd=w.by_serial[w.serial]
            if changed then
                if cmd then force=cmd.force.y-w.model.force[2] end
                velocity=out.rider_drop_serial
                break
            end
            if cmd and cmd.force.y>1000 then seen=true end
        end
        check(seen,"no approach before losing "..kind)
        check(not velocity,"rider correction without support after "..kind)
        check(force and math.abs(force)<.01,"stale assistance after "..kind)
        stats.cases+=1
    end
    -- A raised bank can appear with less than 55 cm of clearance.
    -- Approach it uphill, down and straight across. The rider needs two
    -- steps before the tyres reach it, measured along the floor normal.
    local c,s=math.cos(math.rad(25)),math.sin(math.rad(25))
    for _,vx in ipairs({0,5,-5}) do
        for _,gap in ipairs({.18,.25,.30}) do
            local reached=false
            local w=harness(function(a,b,count)
                if count~=2 then return clear() end
                if not reached then return flat(a,b) end
                return hit(a,b,a.x*s/c,{-s,c,0})
            end)
            w.prompt=true
            for _,y in ipairs({7,6,5,4,3,2.3}) do
                local p=level()
                p.position[2]+=y
                p.velocity={vx,-4,0}
                local row=w.step(p)
                check(not row.stop_requested and not row.rider_drop_serial,"rider armed above the bank")
            end
            reached=true
            local p=level()
            p.position[2]+=(R+gap)/c-R
            p.velocity={vx,-4,0}
            local row=w.step(p)
            local observed=row.metrics.samples[#row.metrics.samples].drop_gap
            local label=string.format("bank lip vx %d gap %.2f",vx,gap)
            check(not row.stop_requested and observed and observed>0 and observed<.55,label.." missing gap")
            -- The forecast includes the queued step. At +5 the .25 m
            -- sample leaves .152 m, less than two steps into the slope.
            local safe=gap==.30 or gap==.25 and vx<=0 or gap==.18 and vx<0
            check((row.rider_drop_serial==row.last_serial)==safe,label.." mistimed rider correction")
            stats.cases+=1
        end
    end
    if #errors>0 then error(table.concat(errors,", "),0) end
    return stats
end
return T
