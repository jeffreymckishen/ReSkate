local Wiring=require("./ride_score_wiring_tests")

function T.run()
    -- Ramp fixture
    local cases,checks=0,0
    local function check(ok,label)
        checks+=1
        assert(ok,label)
    end
    local function compare(previous,angle)
        return math.abs((angle-previous+180)%360-180)
    end

    -- On a brief front-wheel brush, wait for a real landing before scoring.
    -- At higher speed the probe sees the lip momentarily and then clears it.
    local function lip(angle,speed,lead,side,offset,complete,points)
        local b=World.place(World.terrain.flat(),{speed=speed})
        local ground,edge=kicker(angle,.5)
        local press,last,flight
        local hops,peak,step,previous=0,0,0,0
        local early=false
        local st=ride(ground,b,185,function(i,body)
            if not press and body.center_of_mass[3]+NOSE>=edge-speed*lead then press=i end
            local k=press and i-press or -100
            return {a=k<0 and along(body)<speed,r3=k>=0 and k<8,left_y=k>=offset and k<offset+20 and side or 0}
        end,function(i,body,out,w)
            local command=w.by_serial[w.serial]
            if command and command.impulse then hops+=1 end
            local p=math.deg(out.presentation_pose and out.presentation_pose.trick_pitch or 0)
            step=math.max(step,compare(previous,p))
            peak=math.max(peak,p*side)
            previous=p
            if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
            if out.mod_score.banked_total>0 and (not press or i-press<40) then early=true end
            last=out
        end,true)
        local label=string.format("lip %d deg speed %.1f lead %.3f side %d",angle,speed,lead,side)
        local name=complete and (side>0 and "Frontflip" or "Backflip") or nil
        check(not st.stop and st.landed and hops==1,label.." ride")
        check(step<21,label.." sudden rotation "..step)
        check(complete and peak>350 or not complete and peak<21,label.." peak "..peak)
        check(flight and flight.flip==name,label.." flip")
        check(not early and last.mod_score.banked_total==points,label.." score "..last.mod_score.banked_total)
        cases+=1
    end

    -- Change the plane after takeoff. A deck appearing one tick from
    -- contact must never turn a partial roll into a completed flip.
    local function jump(height,edge,bank,side,bar,points)
        local h=0
        local normal=vector.create(0,1,0)
        local function cross(ray)
            local den=vector.dot(normal,ray.to-ray.from)
            return den< -1e-8 and (h*normal.y-vector.dot(normal,ray.from))/den or -1
        end
        local f=Wiring.fixture({integrated_body=true,speed=height<0 and 3.39 or 4,
            cross=cross,normal_at=function() return normal end})
        for _=1,8 do f.tick() end
        local row,land,credit
        local peak,previous,step=0,0,0
        for i=1,(height<0 and 201 or 90) do
            if i==edge then
                h=height
                normal=vector.create(-math.sin(math.rad(bank)),math.cos(math.rad(bank)),0)
            end
            f.pad.left_y=i<14 and side or 0
            f.pad.buttons.b=height<0 and i>=162
            row=f.tick(nil,bar and i>=bar and i<bar+6 and "bar" or nil,i==1)
            assert(not row.stop_requested,row.issue or "ride stopped")
            local p=math.deg(row.presentation_pose and row.presentation_pose.trick_pitch or 0)
            if not f.last_contact.grounded then step=math.max(step,compare(previous,p)) end
            previous=p
            peak=math.max(peak,p*side)
            if i>8 and f.last_contact.grounded and not land then land=i end
            if row.mod_score.banked_total>0 and not credit then credit=i end
        end
        local flight=row.air_tricks.last_flight
        local label=string.format("jump %.2f edge %d bank %d side %d",height,edge,bank,side)
        local name=points>0 and (side>0 and "Frontflip" or "Backflip") or nil
        check(land and (height>=0 or land>140) and f.last_contact.grounded,label.." contact")
        check(step<21,label.." sudden air rotation "..step)
        check(points>0 and peak>350 or points==0 and peak<340,label.." peak "..peak)
        check(flight and flight.flip==name,label.." flip")
        check(row.mod_score.banked_total==points and (not credit or credit>=land+4),label.." credit")
        f.ride:stop("done")
        cases+=1
    end
    for _,side in {1,-1} do
        lip(25,6,.15,side,side==1 and 6 or 0,true,450)
        lip(35,6,.15,side,0,true,450)
        lip(35,6,.10,side,0,true,450)
        lip(25,8,.183333,side,0,true,450)
        lip(35,7,.183333,side,0,true,450)
        lip(25,6,.183333,side,0,false,0)
        -- The rear tyre alone stays down too long for a clean landing.
        lip(35,6,.11666667,side,0,true,0)
        jump(.60,23,0,side,nil,0)
        jump(.43,34,0,side,nil,0)
        jump(.54,10,0,side,nil,0)
        jump(.35,23,0,side,nil,450)
        jump(.43,16,0,side,nil,450)
        for _,bank in {-25,25} do
            jump(-9,16,bank,side,nil,450)
            jump(-9,16,bank,side,10,1200)
            jump(-9,16,bank,side,64,1200)
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
