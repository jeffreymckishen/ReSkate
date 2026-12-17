function T.run()
    local stats={cases=0,assertions=0}
    local errors={}
    local function check(ok,msg)
        stats.assertions+=1
        if not ok then table.insert(errors,msg) end
    end
    for _,height in ipairs({.61,1.5,2.5,4,6,9,12,16,24,36,48,55}) do
        local w=harness(flat)
        w.prompt=true
        local b=World.place(World.terrain.flat(),{speed=4.5})
        b.center_of_mass[2]+=height
        local maxForce,depth,stopped,missing,maxPitch,first=0,0,false,0,0,nil
        local pos=level().position[2]
        for step=1,275 do
            local out
            out,b=w.ride_step(b)
            if out.stop_requested then stopped=out.issue;break end
            local q=M.normalized(b.orientation)
            local f=M.turn(q,{0,0,1})
            maxPitch=math.max(maxPitch,math.abs(math.deg(math.asin(math.clamp(f[2],-1,1)))))
            for _,a in ipairs({Geometry.front_axle,Geometry.rear_axle}) do
                local hub=M.add(b.center_of_mass,M.turn(q,M.sub(a,Geometry.com)))
                depth=math.max(depth,R-hub[2])
            end
            local sent=w.by_serial[w.serial]
            if sent then
                if sent.force.y>1000 and not first then first=b.center_of_mass[2]-pos end
                maxForce=math.max(maxForce,sent.force.y)
            else missing+=1 end
            if depth>.3 then break end
        end
        print(string.format("Drop %.2f m: force %.0f N, first cushion %.2f m, sink %.3f m, pitch %.1f deg, final %.3f m, missed %d, stop %s",height,maxForce,first or -1,depth,maxPitch,b.center_of_mass[2]-pos,missing,tostring(stopped)))
        check(not stopped and missing==0,"rejected steps at "..height)
        check(depth<.08 and math.abs(b.center_of_mass[2]-pos)<.02,"lost support at "..height)
        check(maxPitch<6,"uncommanded pitch at "..height)
        check(maxForce<12000,"impact spike at "..height)
        stats.cases+=1
    end
    -- Observe one packet while descending over a matched floor or an
    -- ambiguous pair. Nothing in the long span can be treated as a wheel load.
    local function probe(kind,vy,roll)
        local floor=function(from,to,n,i)
            if n~=2 or kind=="clear" or kind=="ledge" and i==2 then return clear() end
            local normal=kind=="steep" and {.8,.6,0} or {0,1,0}
            local row=hit(from,to,kind=="step" and i==2 and .3 or 0,normal)
            if row.status=="hit" and kind=="moving" then row.surface_velocity=vector.create(1,0,0) end
            return row
        end
        local w=harness(floor)
        local p=level()
        p.position[2]+=1.65
        p.velocity={0,vy or -12,2}
        p.rotation=roll_of(roll or 0)
        local out=w.step(p)
        stats.cases+=1
        check(not out.stop_requested and #w.submits==1,"missing packet "..kind)
        return w.submits[1].force
    end
    local air=probe("clear")
    local assisted=probe("floor")
    check(assisted.y>air.y+2500 and assisted.y<10001,"no bounded approach force")
    check(math.abs(assisted.x-air.x)<.01 and math.abs(assisted.z-air.z)<.01,"approach kicked sideways")
    for _,kind in ipairs({"ledge","moving","step","steep"}) do
        check(math.abs(probe(kind).y-air.y)<.01,"braked on "..kind)
    end
    for _,vy in ipairs({-4,0,8}) do
        check(math.abs(probe("floor",vy).y-probe("clear",vy).y)<.01,"braked on normal hop")
    end
    check(math.abs(probe("floor",-12,1.05).y-probe("clear",-12,1.05).y)<.01,"braked while overturned")
    if #errors>0 then error(table.concat(errors,", "),0) end
    return stats
end
return T
