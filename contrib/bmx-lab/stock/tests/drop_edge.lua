-- The front wheel sees the high bank while the rear still sees the street or empty space.
local function plane(angle)
    local a=math.rad(angle)
    return vector.create(-math.sin(a),math.cos(a),0)
end

local function course(edge,bank,street,depth,seen)
    local function intersect(a,b,n,y,after)
        local d=vector.dot(n,b-a)
        if d>=-1e-7 then return nil end
        local u=(n.y*y-vector.dot(n,a))/d
        if u<0 or u>1 then return nil end
        local p=a+(b-a)*u
        if (p.z>=edge)~=after then return nil end
        return {status="hit",fraction=u,position=p,normal=n,motion="measured",
            normal_available=true,surface_velocity_available=true,surface_velocity=vector.create(0,0,0)}
    end
    return function(a,b,count,i)
        local top=intersect(a,b,bank,0,true)
        local lower=street and intersect(a,b,street,-depth,false)
        local row=top
        if lower and (not top or lower.fraction<top.fraction) then row=lower end
        if count==16 and row==top and top then seen.arc=true end
        if count==2 then
            if i==1 then seen.front=top~=nil and row==top
            elseif seen.front and (not row or row==lower) then seen.split=true end
        end
        return row or clear()
    end
end

function T.run()
    assert(Contact.CATEGORY_WHEEL_LANE_QUALIFIED==true)
    local stats={cases=0,assertions=0}
    local errors={}
    for _,angle in ipairs({-25,25}) do
        for _,road in ipairs({{false,0},{0,.6},{10,.8},{-10,1}}) do
            local seen={}
            local edge=7.27-2.1
            local w=harness(course(edge,plane(angle),road[1] and plane(road[1]),road[2],seen))
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=3.04})
            -- The initial upward velocity already supplies the roughly 0.61 m hop.
            b.center_of_mass[2]+=9
            b.linear_velocity[2]=3.39
            local corrections,peak,late,ground,missed=0,0,0,0,0
            local stop,touch
            for step=1,240 do
                local out
                out,b=w.ride_step(b)
                if out.stop_requested then stop=out.issue or "stopped";break end
                if not w.by_serial[w.serial] then missed+=1 end
                if out.rider_drop_serial and out.rider_drop_serial==out.last_serial then corrections+=1 end
                local up=M.turn(M.normalized(b.orientation),{0,1,0})
                local tilt=math.deg(math.acos(math.clamp(up[2],-1,1)))
                peak=math.max(peak,tilt)
                local both=w.model and w.model.balance_support_mask==3
                if both and not touch then touch=b.center_of_mass[3]-edge end
                if step>210 then
                    late=math.max(late,tilt)
                    if both then ground+=1 end
                end
            end
            local label=string.format("bank %+d street %s depth %.1f",angle,tostring(road[1]),road[2])
            print(string.format("%s touch %.3f peak %.2f late %.2f ground %d/30 corrections %d missed %d stop %s",
                label,touch or -99,peak,late,ground,corrections,missed,tostring(stop)))
            local function check(ok,why)
                stats.assertions+=1
                if not ok then table.insert(errors,label.." "..why) end
            end
            check(seen.arc and seen.split,"missing arc or split contact")
            check(not stop and missed==0,"ride interrupted")
            check(corrections==1,"drop correction")
            check(touch and touch>0 and ground>=28,"lost support")
            check(peak<10 and late<5,"excessive tilt")
            stats.cases+=1
        end
    end
    -- A long ray alone must never arrest the fall. The current hub and the
    -- first hit on its flight path have to agree, including in reverse.
    local function probe(kind,dir)
        local lead=dir>0 and 1 or 2
        local w=harness(function(a,b,count,i)
            local wheel=count==2 and i==lead
            local arc=count==16 and math.ceil(i/8)==lead
            if (not wheel and not arc) or kind=="clear" or arc and kind=="missing" then return clear() end
            local y=(kind=="step" and arc) and .3 or 0
            local row=hit(a,b,y,kind=="tilted" and arc and {.6,.8,0} or {0,1,0})
            if row.status=="hit" then
                row.position=a+(b-a)*row.fraction
                if kind=="moving" and arc or kind=="conveyor" and wheel then
                    row.surface_velocity=vector.create(.25,0,0)
                end
            end
            return row
        end)
        w.prompt=true
        local p=level()
        p.position[2]+=1.65
        p.velocity={0,-10,dir*3}
        w.step(p) -- The first step reserves the landing batch for the rider check.
        local status=w.step(p)
        assert(not status.stop_requested and #w.submits==2,tostring(status.issue).." probe unavailable "..#w.submits)
        stats.cases+=1
        return w.submits[2].force
    end
    for _,dir in ipairs({-1,1}) do
        local air=probe("clear",dir)
        for _,kind in ipairs({"missing","step","tilted","moving","conveyor","valid"}) do
            local v=probe(kind,dir)
            stats.assertions+=2
            assert(math.abs(v.x-air.x)<.01 and math.abs(v.z-air.z)<.01,"lateral force")
            if kind=="valid" then assert(v.y>air.y+2500 and v.y<=10000,"missed confirmed ramp")
            else assert(math.abs(v.y-air.y)<.01,"unexpected cushion on "..kind) end
        end
    end
    -- Losing a ray at the lip cannot pay for any force. When both
    -- wheels see the ramp again the earlier braking must not have
    -- turned a nine metre fall into an apparently shallow landing.
    for _,frames in ipairs({1,3,5}) do
        local lost,left,corrections=false,0,0
        local w=harness(function(a,b,n,i)
            if n==2 and i==1 and left>0 then return clear() end
            if n~=2 then return clear() end
            return flat(a,b)
        end)
        w.prompt=true
        local b=World.place(World.terrain.flat(),{speed=3})
        b.center_of_mass[2]+=9
        local out
        for i=1,200 do
            if not lost and b.center_of_mass[2]-level().position[2]<1.47 then lost,left=true,frames end
            out,b=w.ride_step(b)
            assert(not out.stop_requested,"gap interrupted ride")
            if left>0 then
                assert(not out.rider_drop_serial and math.abs(w.by_serial[w.serial].force.y-w.model.force[2])<.01,"stale ramp correction")
                left-=1
            end
            if out.rider_drop_serial==out.last_serial then corrections+=1 end
        end
        assert(lost and corrections==1 and w.model.balance_support_mask==3,"lost rider correction at ramp seam")
        stats.cases+=1
        stats.assertions+=201+frames
    end
    -- A tilted box has a steep end face below the lip. The rear ray
    -- crosses it before it can see the 15 degree downhill riding surface.
    for _,speed in ipairs({2.95,2.97,2.99,3,3.01,3.02,3.03,3.04,3.05,3.06,3.07,3.08,3.09,3.10,3.12,3.13,3.15,3.2,3.3,3.35}) do
        local angle=math.rad(15)
        local c,s=math.cos(angle),math.sin(angle)
        local edge=4.90
        local split=false
        local function ramp(a,b,count,i)
            local best
            for _,n in ipairs({vector.create(0,c,s),vector.create(0,s,-c)}) do
                local rate=vector.dot(n,b-a)
                if rate>=-1e-6 then continue end
                local t=(n.z*edge-vector.dot(n,a))/rate
                if t<0 or t>1 or best and best.fraction<=t then continue end
                local p=a+t*(b-a)
                if (p.z>=edge)~=(n.y>.8) or n.y<.8 and p.y< -2.3 then continue end
                best={status="hit",fraction=t,position=p,normal=n,motion="measured",
                    normal_available=true,surface_velocity_available=true,surface_velocity=vector.create(0,0,0)}
            end
            if count==2 and i==2 and best and best.normal.y<.8 then split=true end
            return best or clear()
        end
        local w=harness(ramp)
        w.prompt=true
        local b=World.place(World.terrain.flat(),{speed=speed})
        b.center_of_mass[2]+=9-2.975*math.tan(angle)
        b.linear_velocity[2]=3.39
        local corrections,first,ground,stop=0,nil,0,nil
        for i=1,185 do
            local out
            out,b=w.ride_step(b)
            if out.stop_requested then stop=out.issue;break end
            if out.rider_drop_serial and out.rider_drop_serial==out.last_serial then corrections+=1 end
            if w.model.balance_support_mask~=0 and not first then first=b.linear_velocity[2] end
            if i>155 and w.model.balance_support_mask==3 then ground+=1 end
        end
        print("Downhill",speed,"first vy",first,"ground",ground,"corrections",corrections,"stop",stop)
        if not (split and corrections==1 and first and first> -3.5 and ground>=26 and not stop) then
            table.insert(errors,"downhill lip at "..speed)
        end
        stats.cases+=1;stats.assertions+=1
    end
    if #errors>0 then error(table.concat(errors,", "),0) end
    return stats
end
return T
