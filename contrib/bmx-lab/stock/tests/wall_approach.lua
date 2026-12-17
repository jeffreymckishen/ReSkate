function T.run()
    local cases,checks=0,0
    local function check(ok,why) checks+=1;assert(ok,why) end
    local function run(speed,width,side,angle,prompt)
        cases+=1
        local post=width>0
        local nx,nz=math.sin(math.rad(angle)),-math.cos(math.rad(angle))
        local x=side*.14
        local z=(post and .36-Geometry.com[3] or NOSE)+1
        local vec=vector.create
        local rays,rechecks=0,0
        local function probe(a,b,n,i)
            if i==1 then
                rays+=n
                if n==21 or n==23 then rechecks+=1 end
            end
            local d=b-a
            local t,best=2,nil
            local function plane(normal,p,box)
                local denom=vector.dot(d,normal)
                if denom>=-1e-7 then return end
                local u=vector.dot(p-a,normal)/denom
                if u<0 or u>1 or u>=t then return end
                local r=a+u*d
                if box and (r.y<0 or r.y>1.0001 or math.abs(r.x-x)>width/2+.0001 or r.z<z-.0001 or r.z>z+width+.0001) then return end
                t,best=u,normal
            end
            plane(vec(0,1,0),vec(0,0,0),false)
            if post then
                plane(vec(0,0,-1),vec(x,0,z),true)
                plane(vec(0,0,1),vec(x,0,z+width),true)
                plane(vec(1,0,0),vec(x+width/2,0,z),true)
                plane(vec(-1,0,0),vec(x-width/2,0,z),true)
                plane(vec(0,1,0),vec(x,1,z),true)
            else
                plane(vec(nx,0,nz),vec(0,0,z),false)
            end
            if not best then return clear() end
            return {status="hit",position=a+t*d,normal=best,fraction=t,surface_velocity=vec(0,0,0),
                normal_available=true,surface_velocity_available=true,motion="measured"}
        end
        local w=harness(probe)
        w.prompt=prompt
        local b=World.place(World.terrain.flat(),{speed=speed})

        local deepest,drift,creep=-10,0,0
        local held,observed=nil,false
        local label=string.format("speed %.1f width %.2f x %+.2f angle %d prompt %s",speed,width,x,angle,tostring(prompt))
        local slide=math.abs(angle)>=55
        for i=1,170 do
            w.set_pad(0,0,i>95 and not slide)
            rays=0
            local row
            row,b=w.ride_step(b)
            assert(not row.stop_requested,label.." stopped "..tostring(row.issue))
            assert(rays*2+2<=64,label.." cast budget")
            -- Track the same point on the tyre or bar even when a sliding
            -- bike turns away and the travel rays stop reporting the face.
            local q=M.normalized(b.orientation)
            local p=M.add(b.center_of_mass,M.turn(q,M.sub({post and x or 0,.5,post and .36 or .73},Geometry.com)))
            local gap=(p[3]-z)*nz+p[1]*nx
            -- In a glancing hit the inside bar can lead the front tyre.
            if not post then
                for _,tip in {-.28,.28} do
                    local bar=M.add(b.center_of_mass,M.turn(q,M.sub({tip,.5,.36},Geometry.com)))
                    gap=math.min(gap,(bar[3]-z)*nz+bar[1]*nx)
                end
            end
            local samples=row.metrics.samples
            if samples[#samples].ahead_gap then observed=true end
            deepest=math.max(deepest,-gap)
            drift=math.max(drift,math.abs(b.center_of_mass[1]))
            if i==95 then held=gap end
            if held then creep=math.max(creep,held-gap) end
        end
        print(string.format("%s overlap %.4f creep %.4f drift %.4f rechecks %d",label,deepest,creep,drift,rechecks))
        check(observed,label.." no measured face")
        check(deepest<.01,label.." penetrated "..deepest)
        if slide then
            check(drift>.03 and rechecks>0,label.." did not slide along the surface")
        else
            check(creep<.004,label.." pedal creep "..creep)
            check(math.abs(held)<.02 and drift<.04,label.." stopped off line "..held)
        end
        w.ride:stop("done")
    end
    for _,prompt in {true,false} do
        for _,speed in {2,3.5} do
            for _,side in {-1,1} do
                for _,width in {.06,.08} do run(speed,width,side,0,prompt) end
                for _,angle in {20,35,40,55,70} do run(speed,0,side,side*angle,prompt) end
            end
        end
    end
    for _,prompt in {true,false} do
        for _,side in {-1,1} do
            for _,angle in {55,70} do run(4.4,0,side,side*angle,prompt) end
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
