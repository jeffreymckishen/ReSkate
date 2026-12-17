-- Recreate the pose after a disturbance. No assumption about what struck the bike.
local function hub(b,i)
    local axle=i==1 and Geometry.front_axle or Geometry.rear_axle
    return M.add(b.center_of_mass,M.turn(M.normalized(b.orientation),M.sub(axle,Geometry.com)))
end

local function buried(i,speed,depth)
    local b=World.place(World.terrain.flat(),{speed=speed})
    local angle=depth and math.asin((depth-.0104)/Geometry.wheelbase) or math.rad(25.08)
    b.orientation=pitch_of(i==1 and angle or -angle)
    -- The one loaded tyre in the recording sat 10.4 mm into the road.
    b.center_of_mass[2]+=R-.0104-hub(b,3-i)[2]
    assert(math.abs(R-hub(b,i)[2]-(depth or .4053))<.0001,"unexpected starting depth")
    return b
end

-- Split the road midway between the hubs, with a stationary flat surface
-- only on the supporting side. A ray starting above the low hub can see
-- the other surface, but that alone must never turn it into road support.
local function road(i,b,kind)
    local edge=(hub(b,1)[3]+hub(b,2)[3])/2
    return function(a,z,n)
        if kind=="probe failed" and n==1 then error("optional wheel probe unavailable") end
        if z.y>=a.y then return clear() end
        local function plane(y,low)
            local u=(a.y-y)/(a.y-z.y)
            if u<0 or u>1 then return nil end
            local p=a+(z-a)*u
            if kind~="flat" and ((p.z>edge)==(i==1))~=low then return nil end
            local moving=low and kind=="moving" or not low and kind=="moving upper"
            local row={status="hit",fraction=u,position=p,normal=vector.create(0,1,0),
                normal_available=true,motion="measured",surface_velocity_available=true,
                surface_velocity=vector.create(moving and 1 or 0,0,0)}
            if low and kind=="unknown motion" then
                row.motion,row.surface_velocity_available,row.surface_velocity="unknown",false,nil
            elseif low and kind=="missing normal" then
                row.normal_available,row.normal=false,nil
            elseif low and kind=="cross slope" then
                -- Each normal passes the nearly-flat check, but the pair
                -- differs by 8 degrees across the bike at identical heights.
                local angle=math.rad(8)
                row.normal=vector.create(math.sin(angle),math.cos(angle),0)
            end
            return row
        end
        local top=plane(0,false)
        if kind=="flat" or kind=="ledge" then return top or clear() end
        return top or plane(kind=="offset" and -.08 or 0,true) or clear()
    end
end

-- The shared fixture calls ground once per ray, in batch order.
local function counted(surface)
    local q={batches=0,raised=0,peak=0}
    local w=harness(function(a,b,n,k)
        if k==1 then
            q.batches+=1
            q.peak=math.max(q.peak,q.batches)
            if n==1 then q.raised+=1 end
        end
        return surface(a,b,n)
    end)
    w.prompt=true
    return w,q
end

function T.run()
    local stats={cases=0,assertions=0}
    local errors={}
    local function check(ok,msg)
        stats.assertions+=1
        if not ok then table.insert(errors,msg) end
    end
    local cases={
        {kind="flat",speed=1.73},{kind="flat",speed=0},
        -- 25 cm exceeds the normal held depth, yet the hub is still
        -- above the ground. The ordinary ray hits but cannot support it.
        {kind="flat",speed=1.73,depth=.25},{kind="flat",speed=0,depth=.25},
        {kind="ledge"},{kind="offset"},{kind="moving"},{kind="moving upper",skip=true},
        {kind="unknown motion"},{kind="missing normal"},{kind="probe failed"},{kind="cross slope"},
        {kind="too deep",depth=.49},{kind="too fast",speed=5.1,skip=true},
    }
    for i,name in ipairs({"front","rear"}) do
        for _,case in ipairs(cases) do
            local recovery=case.kind=="flat"
            local b=buried(i,case.speed or 0,case.depth)
            local w,q=counted(road(i,b,case.kind))
            local label=string.format("%s %s %.3fm %.2fm/s",name,case.kind,R-hub(b,i)[2],case.speed or 0)
            local supported,other,late,tilt,depth,missed=0,0,0,0,0,0
            local measuredOther=0
            local stop
            local peakLoad=0
            local length=recovery and 240 or 60
            for step=1,length do
                q.batches=0
                local out
                if recovery then
                    out,b=w.ride_step(b)
                else
                    -- Hold the measured pose on the edge for one second. Free
                    -- motion would move a hub onto the opposite side of the lip.
                    out=w.step({position=b.center_of_mass,rotation=b.orientation,velocity=b.linear_velocity})
                end
                if out.stop_requested then stop=out.issue or "stopped";break end
                if not w.by_serial[w.serial] then missed+=1 end
                local mask=w.model.balance_support_mask
                local samples=out.metrics.samples
                local measured=samples[#samples]
                if measured.serial==out.last_serial and measured.grounded
                    and measured[(i==1 and "rear" or "front").."_hit"]==true then measuredOther+=1 end
                if recovery and step==1 then
                    check(q.raised==1 and w.model.normal_load[i]>0,label.." no initial recovery force")
                    check(measuredOther==1 and measured[name.."_hit"]==false and measured[name.."_separation"]==nil,
                        label.." recovery changed measured wheel contact")
                    check(not w.model.hop_applied and not w.by_serial[w.serial].impulse,label.." unexpected hop")
                end
                peakLoad=math.max(peakLoad,w.model.normal_load[i])
                if bit32.band(mask,2^(i-1))~=0 then supported+=1 end
                if bit32.band(mask,2^(2-i))~=0 then other+=1 end
                if step>length-30 then
                    if mask==3 then late+=1 end
                    local up=M.turn(M.normalized(b.orientation),{0,1,0})
                    tilt=math.max(tilt,math.deg(math.acos(math.clamp(up[2],-1,1))))
                    -- Measure the actual hubs, independent of any clipped solver depths or visual lift.
                    depth=math.max(depth,R-hub(b,1)[2],R-hub(b,2)[2])
                end
            end
            print(string.format("%s low %d other %d late both %d/30 tilt %.2f depth %.3f raised %d peak batches %d stop %s",
                label,supported,other,late,tilt,depth,q.raised,q.peak,tostring(stop)))
            check(not stop and missed==0,label.." interrupted ride")
            check(q.peak<=4,label.." query budget exceeded")
            if recovery then
                check(late>=28,label.." lost support")
                check(tilt<5 and depth<.02,label.." still buried")
            else
                check(case.skip and q.raised==0 or not case.skip and q.raised>0,label.." unexpected query path")
                check(supported==0 and peakLoad==0,label.." false support or load")
                check(measuredOther==length,label.." lost measured opposite tyre")
                -- A frozen pose cannot follow a moving platform. Only the
                -- measured support above is meaningful for that control.
                if case.kind~="moving upper" then
                    check(other>=length-(case.depth and 2 or 1),label.." lost supporting tyre")
                end
            end
            stats.cases+=1
        end
    end
    local b=World.place(World.terrain.flat(),{speed=3})
    local w,q=counted(road(1,b,"flat"))
    local ordinary=0
    for step=1,120 do
        q.batches=0
        local out
        out,b=w.ride_step(b)
        if out.stop_requested then break end
        if w.model.balance_support_mask==3 and w.by_serial[w.serial] then ordinary+=1 end
    end
    print(string.format("rolling both %d/120 raised %d peak batches %d",ordinary,q.raised,q.peak))
    check(ordinary==120,"rolling lost support")
    check(q.raised==0 and q.peak<=3,"rolling used extra queries")
    stats.cases+=1
    if #errors>0 then error(table.concat(errors,", "),0) end
    return stats
end
return T
