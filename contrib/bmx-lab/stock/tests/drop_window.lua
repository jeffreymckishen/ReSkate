local Wiring=require("./ride_score_wiring_tests")
local Channels=require("./trick_adapter").channels
local Tests={}

function Tests.run()
    local cases,checks=0,0
    local function check(ok,label)
        checks+=1
        assert(ok,label)
    end
    local h=1/60

    -- A carried result covers one fewer step. A short bound, partial
    -- information or a wheel hit cannot extend the timer over the deck.
    local function timing(kind,source,steps)
        local rows={}
        for i=1,16 do rows[i]={hub=i<=8 and 1 or 2,hit=false} end
        local landing={rows=rows,radius=.27,status="available",T=1,reach=5,wheel_clear={true,true}}
        if kind=="carried" then landing.carried=true;landing.carried_seconds=h end
        if kind=="short" then landing.T=3*h end
        if kind=="close" then landing.T=10*h end
        if kind=="front" then landing.wheel_clear[1]=false end
        if kind=="rear" then landing.wheel_clear[2]=false end
        if kind=="missing" then landing.wheel_clear=nil end
        if kind=="unread" or kind=="refused" then landing.status=kind end
        if kind=="unknown" then rows[12]={hub=2,unknown=true} end
        if kind=="partial" then rows[16]=nil end
        if kind=="duplicate" then rows[10].hub=1 end
        if kind=="obstacle" then
            rows[2]={hub=1,hit=true,position={0,0,1},normal={0,0,-1},center={0,1,0},
                surface_velocity={0,0,0},t0=h,t1=3*h,fraction=.5}
        end
        local contact={landing=landing}
        local speed=4
        if string.sub(kind,1,4)=="lip-" then
            landing.wheel_clear[2]=false
            local rear={status="hit",normal={0,1,0},surface_velocity={0,0,0},forward={0,0,1}}
            contact.samples={{contact={status="clear"}},{contact=rear,separation=.35}}
            if kind=="lip-moving" then rear.surface_velocity={0,1,0} end
            if kind=="lip-unread" then rear.status="clear" end
            if kind=="lip-steep" then rear.normal={1,0,0} end
            if kind=="lip-reverse" then speed=-4 end
            if kind=="lip-still" then speed=0 end
            if kind=="lip-low" then contact.samples[2].separation=.04 end
            if kind=="lip-blocked" then rows[13]={hub=2,unknown=true} end
        end
        local refusal,safe,decided=Channels._touch_left(contact,{0,-2,speed},1,3.39,1.22,.6)
        local expected=steps and steps*h or Channels.time_left(1,3.39,1.22,.6)
        check(decided==source,kind.." timing from "..tostring(decided))
        check(math.abs(refusal-expected)<1e-6 and math.abs(safe-expected)<1e-6,kind.." timing")
        cases+=1
    end
    timing("clear","bound",60)
    timing("carried","bound",59)
    timing("obstacle","path",2)
    for _,kind in {"front","rear","missing","short","close","refused","unread","unknown","partial","duplicate"} do
        timing(kind,"flat")
    end

    timing("lip-clear","bound",60)
    for _,kind in {"moving","unread","steep","reverse","still","low","blocked"} do
        timing("lip-"..kind,"flat")
    end

    local function jump(height,bank,side,start,pick,name,points,edge)
        local normal=vector.create(0,1,0)
        local y=0
        -- In the live course the deck ends under the bike. Intersect
        -- the upper deck and lower bank independently for each tyre.
        local function cross(ray)
            local dy=ray.to.y-ray.from.y
            if edge and dy< -1e-8 then
                local t=-ray.from.y/dy
                if t>=0 and t<=1 and ray.from.z+(ray.to.z-ray.from.z)*t<=edge then return t end
            end
            local den=vector.dot(normal,ray.to-ray.from)
            return den< -1e-8 and (y*normal.y-vector.dot(normal,ray.from))/den or -1
        end
        local f=Wiring.fixture({integrated_body=true,speed=3.39,cross=cross,normal_at=function(ray,t)
                if edge and ray.from.y+(ray.to.y-ray.from.y)*t> -1 then return vector.create(0,1,0) end
                return normal
            end})
        for _=1,8 do f.tick() end
        local row,land,credit,shown,split
        local label=string.format("drop %.1f angle %d side %d pick %s at %d",height,bank,side,name or "late",start)
        for i=1,(height<0 and 195 or 85) do
            if i==(edge and 1 or 16) then
                y=height
                normal=vector.create(-math.sin(math.rad(bank)),math.cos(math.rad(bank)),0)
            end
            f.pad.left_y=i<=12 and side or 0
            f.pad.buttons.b=i>=162
            row=f.tick(nil,i>=start and i<start+7 and pick or nil,i<=8)
            assert(not row.stop_requested,label.." "..tostring(row.issue))
            if edge and i==start+2 then
                local sample=row.metrics.samples[#row.metrics.samples]
                split=not sample.front_hit and sample.rear_hit and sample.rear_separation>.1
            end
            if name and row.trick_notice==name then shown=true end
            if i>8 and f.last_contact.grounded and not land then land=i end
            if row.mod_score.banked_total>0 and not credit then credit=i end
        end
        local flight=row.air_tricks.last_flight
        local flip=side==1 and "Frontflip" or side==-1 and "Backflip" or nil
        if edge then check(split,label.." expected rear tyre over deck "..edge) end
        check(land and (height>=0 or land>140) and flight and flight.number==1,label.." landing")
        check(flight.flip==flip and flight.mid_turn==0,label.." rotation")
        check(flight.too_late==(name and 0 or 1),label.." timing")
        -- The gesture is named Whip in the flight log and Tailwhip on the HUD.
        local logged=name=="Tailwhip Right" and "Whip Right" or name
        check(#flight.tricks==(name and 1 or 0) and (not name or flight.tricks[1].name==logged),label.." recognition")
        check(not name or shown,label.." displayed trick")
        check(row.mod_score.banked_total==points and (not credit or credit>=land+4),label.." credit")
        cases+=1
        f.ride:stop("done")
    end

    -- Move the same input across every tick of the former refusal gap.
    for start=22,49 do
        jump(-9,25,1,start,"bar","Barspin Left",1200)
        jump(-9,-25,0,start,"bar","Barspin Left",300)
    end
    for _,bank in {-25,25} do
        for _,start in {28,35,41} do
            jump(-9,bank,-1,start,{deg=90,lt=true,rt=true},"Tailwhip Right",1560)
            jump(-9,bank,-1,start,"crank","Crankflip",1200)
            jump(-9,bank,0,start,"invert","Invert",300)
        end
        -- A real approach to the ramp still rejects a late turn.
        jump(-9,bank,1,145,"bar",nil,450)
        jump(-9,bank,0,145,"bar",nil,0)
    end
    for _,edge in {1.92,1.98,2.04,2.10,2.16} do
        for _,start in {27,35} do
            jump(-9,25,1,start,"bar","Barspin Left",1200,edge)
            jump(-9,-25,0,start,"bar","Barspin Left",300,edge)
            jump(-9,25,-1,start,{deg=90,lt=true,rt=true},"Tailwhip Right",1560,edge)
            jump(-9,-25,-1,start,"crank","Crankflip",1200,edge)
        end
    end
    jump(0,0,0,35,"bar",nil,0)
    jump(0,0,1,35,"bar",nil,450)
    return {cases=cases,assertions=checks,game_evidence=false}
end
return Tests
