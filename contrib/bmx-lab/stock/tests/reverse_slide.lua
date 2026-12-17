local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local course=require("./runout").course
local Tests={}

function Tests.run()
    local cases,checks=0,0
    local function trial(angle,stick,frames,offset,begin,speed)
        cases+=1
        local tag=string.format("bank %d turn %d frames %d stick %.2f at %d speed %.2f",angle,stick,frames,offset,begin,speed)
        local function check(ok,why)
            checks+=1
            assert(ok,tag.." "..why)
        end
        local terrain,edge=course(angle,0)
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local row,land,yaw,exit,settled
        local position,roll,gaps=0,0,0
        local finish=begin+50
        local drift=0
        for i=1,325 do
            terrain.tick=i
            f.pad.left_x=i>=35 and i<35+frames and stick or 0
            if i>=begin and i<=finish then f.pad.left_x=offset end
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            local body=f.last_frame.body
            local q=M.normalized(body.orientation)
            local front=M.turn(q,{0,0,1})
            local heading=math.deg(math.atan2(front[1],front[3]))
            position=-math.sign(angle)*body.center_of_mass[1]
            if i>16 and f.last_contact.grounded and not land then land,yaw=i,heading end
            if land then
                local side,up=M.turn(q,{1,0,0}),M.turn(q,{0,1,0})
                roll=math.max(roll,math.abs(math.deg(math.atan2(side[2],up[2]))))
                if not f.last_contact.grounded then gaps+=1 end
                if i==finish then exit=(heading-yaw+180)%360-180 end
                -- Give the bars a quarter second to return to centre.
                if i==finish+15 then settled=heading end
                if settled then drift=math.max(drift,math.abs((heading-settled+180)%360-180)) end
            end
        end
        check(not row.stop_requested,"ride stopped")
        check(land and land>=135 and land<=150 and exit,"landing tick "..tostring(land))
        check(gaps==0,"lost support for "..gaps.." ticks")
        check(roll<20,"peak roll "..roll)
        check(settled and drift<2.5,"kept turning after release "..drift)
        check(position>edge+2 and M.length(f.last_frame.body.linear_velocity)>3,"did not coast onto street "..position)
        check(row.mod_score.banked_total==0 and row.mod_score.landed_combos==0,"sideways landing scored")
        f.ride:stop("done")
        return exit
    end

    -- Roll down the slope backwards. The front tyre must regain
    -- grip without a bounce, with the bars still pointing into the turn.
    for _,side in {-1,1} do
        for _,speed in {2.8,2.84,3.39} do
            for _,begin in {155,159,162} do
                local function steer(x)
                    return trial(30*side,-side,21,x*side,begin,speed)*side
                end
                local left,right=steer(-.85),steer(.85)
                checks+=1
                assert(right>left+10,"reverse steering lost at "..begin.." speed "..speed)
                steer(1)
            end
        end
        for _,frames in {19,20,21} do
            for _,begin in {154,157,161} do
                trial(25*side,-side,frames,.75*side,begin,2.85)
            end
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return Tests
