-- Drive the packaged ride pipeline on a cross-slope with a one-step command delay.
local function bank(angle)
    local normal=vector.create(-math.sin(math.rad(angle)),math.cos(math.rad(angle)),0)
    return function(a,b)
        local denom=vector.dot(normal,b-a)
        if denom>=-1e-7 then return clear() end
        local u=-vector.dot(normal,a)/denom
        if u<0 or u>1 then return clear() end
        return {status="hit",fraction=u,position=a+(b-a)*u,normal=normal,motion="measured",
            normal_available=true,surface_velocity_available=true,surface_velocity=vector.create(0,0,0)}
    end
end
function T.run()
    local checks,failed,cases=0,0,0
    local function check(ok) checks+=1;if not ok then failed+=1 end end
    for _,height in ipairs({.61,2.5,6,9}) do
        for _,angle in ipairs({-33,-25,25,33}) do
            cases+=1
            local w=harness(bank(angle));w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=5})
            b.center_of_mass[2]+=height
            local peak,last,ground,missed=0,0,0,0
            local stop
            local corrections=0
            for step=1,205 do
                local out
                out,b=w.ride_step(b)
                if out.stop_requested then stop=out.issue;break end
                if not w.by_serial[w.serial] then missed+=1 end
                if out.rider_drop_serial and out.rider_drop_serial==out.last_serial then corrections+=1 end
                local up=M.turn(M.normalized(b.orientation),{0,1,0})
                local roll=math.abs(math.deg(math.atan2(-up[1],up[2])))
                peak=math.max(peak,roll)
                if step>175 then
                    last=math.max(last,roll)
                    if w.model and w.model.balance_support_mask==3 then ground+=1 end
                end
            end
            print(string.format("%.2fm %+ddeg peak %.2f late %.2f ground %d/30 missed %d stop %s",height,angle,peak,last,ground,missed,tostring(stop)))
            check(not stop and missed==0)
            check(peak<10)
            check(corrections==(height>=6 and 1 or 0))
            check(ground>=28 and last<5)
        end
    end
    assert(failed==0,"unstable bank landings: "..failed)
    return {cases=cases,assertions=checks}
end
return T
