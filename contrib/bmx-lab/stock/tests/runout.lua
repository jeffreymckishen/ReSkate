local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local Tests={}

-- Reproduce the long bank at Blue Light Beach. After the turn, the
-- street starts a fixed horizontal distance downhill from the target.
-- Query both faces at each wheel so a real step can leave a gap.
local function course(angle,drop,length,crest)
    local rad=math.rad(angle)
    local edge=length or (math.abs(angle)==30 and 7.416 or 7.761)
    local sign=math.sign(angle)
    local low=-9-edge*math.tan(math.abs(rad))-drop
    local flat=vector.create(0,1,0)
    local normal=vector.create(-math.sin(rad),math.cos(rad),0)
    -- The high deck at Blue Light Beach looks down on a lower street
    -- before reaching the landing. Its pavement rises gently at the
    -- ramp exit, then levels out under the first wheel.
    local approach=crest and 100 or 129
    local grade=.013
    local incline=vector.normalize(vector.create(grade*sign,1,0))
    local terrain={tick=0}
    local function distance(ray,t)
        return -sign*(ray.from.x+(ray.to.x-ray.from.x)*t)-edge
    end
    function terrain.cross(ray)
        local v=ray.to-ray.from
        if terrain.tick<approach then
            local deck=terrain.tick<16 and 0 or (crest and low or -9.6)
            return v.y< -1e-8 and (deck-ray.from.y)/v.y or -1
        end
        local den=vector.dot(normal,v)
        local ramp=den< -1e-8 and (-9*normal.y-vector.dot(normal,ray.from))/den or -1
        if ramp>=0 and ramp<=1 and distance(ray,ramp)<=0 then return ramp end
        if crest then
            local slope=vector.dot(incline,v)
            if slope< -1e-8 then
                local start=vector.create(-edge*sign,low,0)
                local t=vector.dot(incline,start-ray.from)/slope
                if t>=0 and t<=1 and distance(ray,t)>0 and distance(ray,t)<=crest then return t end
            end
        end
        local road=v.y< -1e-8 and (low+grade*(crest or 0)-ray.from.y)/v.y or -1
        return road>=0 and road<=1 and distance(ray,road)>(crest or 0) and road or -1
    end
    function terrain.normal_at(ray,t)
        if terrain.tick<approach then return flat end
        local x=distance(ray,t)
        if x<=0 then return normal end
        return crest and x<=crest and incline or flat
    end
    return terrain,edge
end

function Tests.run()
    local count,checks=0,0
    local function ride(angle,stick,frames,drop,speed,press,length,correction)
        count+=1
        local tag=string.format("bank %d stick %d steps %d step %.2f speed %.2f brake %d",angle,stick,frames,drop,speed,press)
        if correction then tag..=" correction "..correction end
        if length then tag..=" edge "..length end
        local function check(ok,why)
            checks+=1
            assert(ok,tag.." "..why)
        end
        local terrain,edge=course(angle,drop,length)
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local land,yaw,drift,roll,gaps,stopped,position=0,0,0,0,0,math.huge,0
        local row,exit_turn
        local gap_away_from_edge=false
        for i=1,600 do
            terrain.tick=i
            f.pad.left_x=i>=35 and i<35+frames and stick or 0
            if correction and i>=120 and i<=164 then f.pad.left_x=correction end
            f.pad.buttons.b=i>=press and i<365
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            local body=f.last_frame.body
            local q=M.normalized(body.orientation)
            local front=M.turn(q,{0,0,1})
            local heading=math.deg(math.atan2(front[1],front[3]))
            position=-math.sign(angle)*body.center_of_mass[1]
            if i>16 and f.last_contact.grounded and land==0 then
                land,yaw=i,heading
            end
            if i==164 then exit_turn=(heading-yaw+180)%360-180 end
            if land>0 then
                local side,up=M.turn(q,{1,0,0}),M.turn(q,{0,1,0})
                roll=math.max(roll,math.abs(math.deg(math.atan2(side[2],up[2]))))
                drift=math.max(drift,math.abs((heading-yaw+180)%360-180))
                if not f.last_contact.grounded then
                    if position<edge-.5 or position>edge+1 then gap_away_from_edge=true end
                    gaps+=1
                end
                if i==364 then
                    stopped=position
                    check(M.length(body.linear_velocity)<.1,"still moving under brake at "..position)
                end
            end
        end
        check(not row.stop_requested and land>=135 and land<=160,"touchdown "..land)
        check(math.abs(yaw+stick*({[19]=83,[20]=89,[21]=95})[frames])<2,"heading "..yaw)
        -- Leave room for the leading wheel. A later brake input naturally
        -- takes more of the bank but should still stop before the edge.
        check(stopped>0 and stopped<(length and 6.9 or press>162 and edge-.5 or 4.8),"stopped at "..stopped)
        check(position>edge+2 and f.last_contact.grounded,"failed to roll onto street "..position)
        check(roll<14 and drift<12,"roll "..roll.." drift "..drift)
        check(not gap_away_from_edge and gaps<=(drop==0 and 0 or drop==.08 and 4 or 8),"contact gaps "..gaps)
        check(drop<.16 or gaps>0,"hidden step")
        check(row.mod_score.banked_total==0 and row.mod_score.landed_combos==0,"sideways landing scored")
        f.ride:stop("done")
        return exit_turn
    end

    for _,angle in {25,30} do
        for _,frames in {19,20,21} do
            for _,stick in {-1,1} do
                for _,drop in {0,.08,.16,.24} do ride(angle,stick,frames,drop,3.39,162) end
            end
        end
    end
    -- Face downhill on the steep bank, including its mirror image.
    for _,angle in {-30,30} do
        for _,speed in {3.39,5} do
            for _,frames in {19,20,21} do
                for _,press in {155,174} do ride(angle,math.sign(angle),frames,0,speed,press) end
            end
        end
    end
    -- Vary when the front wheel reaches the flat. A deeper first
    -- compression used to rebound while the rear was still above the bank.
    for _,frames in {19,20,21} do
        for i=1,12 do ride(30,1,frames,0,5,174,7.1+.1*i) end
    end
    -- A hair past the steering deadzone used to cancel the slide and
    -- tip the bike. Light corrections still turn it in either direction.
    for _,angle in {-30,-25,25,30} do
        local function adjust(x) return ride(angle,math.sign(angle),20,0,3.39,162,nil,x) end
        local middle=adjust(.1001)
        local left,right=adjust(-.21),adjust(.21)
        checks+=1
        assert(left>middle+.01 and right<middle-.01,"steering lost on bank "..angle)
    end
    return {cases=count,assertions=checks,game_evidence=false}
end
Tests.course=course
return Tests
