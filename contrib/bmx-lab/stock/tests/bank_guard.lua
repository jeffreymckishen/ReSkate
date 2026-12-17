-- A single projected tyre, two separate steps or a moving object
-- must not cushion a fall. Neither ray is ground or rider support.
function T.run()
    local checks,cases=0,0
    local function exercise(mode,dir)
        local function query(a,b,n,i)
            if n~=16 or mode=="clear" or (mode=="single" and i<=8) then return clear() end
            local normal=vector.create(0,math.sqrt(.75),.5)
            if mode=="steep" then normal=vector.create(0,.5,math.sqrt(.75)) end
            if mode=="split" and i>8 then normal=vector.create(0,1,0) end
            local den=vector.dot(b-a,normal)
            if den>=-1e-6 then return clear() end
            local u=((mode=="step" and i>8 and .3 or 0)-vector.dot(a,normal))/den
            if u<0 or u>1 then return clear() end
            local v=mode=="moving" and vector.create(0,0,.2) or vector.create(0,0,0)
            return {status="hit",fraction=u,position=a+(b-a)*u,normal=normal,motion="measured",
                normal_available=true,surface_velocity_available=true,surface_velocity=v}
        end
        local w=harness(query)
        w.prompt=true
        local p=level()
        p.position[2]+=6.7
        p.velocity={3*dir,-11,0}
        w.step(p)
        p.position[2]-=5
        local out=w.step(p)
        assert(not out.stop_requested and #w.submits==2 and not out.rider_drop_serial,mode)
        cases+=1;checks+=1
        return w.submits[2].force
    end
    for _,dir in {-1,1} do
        local air=exercise("clear",dir)
        for _,mode in {"single","steep","split","step","moving","bank"} do
            local v=exercise(mode,dir)
            assert(math.abs(v.x-air.x)<.01 and math.abs(v.z-air.z)<.01,mode)
            if mode=="bank" then assert(v.y>air.y+500 and v.y<=10000,mode)
            else assert(math.abs(v.y-air.y)<.01,mode) end
            checks+=2
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
