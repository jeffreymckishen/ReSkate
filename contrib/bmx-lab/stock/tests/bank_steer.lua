local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local course=require("./runout").course
local Tests={}

function Tests.run()
    local cases,checks=0,0
    local function trial(angle,stick,frames,offset,begin,brake)
        cases+=1
        local tag=string.format("bank %d turn %d frames %d stick %.2f at %d",angle,stick,frames,offset,begin)
        local function check(ok,why)
            checks+=1
            assert(ok,tag.." "..why)
        end
        local terrain,edge=course(angle,0)
        local f=Ride.fixture({integrated_body=true,speed=brake and 3.39 or 5,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local row,land,yaw,exit
        local position,roll,gaps=0,0,0
        local finish=brake and 164 or 208
        for i=1,(brake and 422 or 355) do
            terrain.tick=i
            f.pad.left_x=i>=35 and i<35+frames and stick or 0
            if i>=begin and i<=finish then f.pad.left_x=offset end
            f.pad.buttons.b=brake and i>=162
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
            end
        end
        check(not row.stop_requested,"ride stopped")
        check(land and land>=135 and land<=150 and exit,"landing tick "..tostring(land))
        check(gaps==0,"lost support for "..gaps.." ticks")
        check(roll<20,"peak roll "..roll)
        local speed=M.length(f.last_frame.body.linear_velocity)
        if brake then
            check(position>0 and position<edge-.5 and speed<.1,"did not stop on bank "..position)
        else
            check(position>edge+2 and speed>3,"did not coast onto street "..position)
        end
        check(row.mod_score.banked_total==0 and row.mod_score.landed_combos==0,"sideways landing scored")
        f.ride:stop("done")
        return exit
    end

    -- Carry a correction through touchdown, then brake on the slope.
    for _,angle in {25,30} do
        for _,turn in {1,-1} do
            for _,frames in {19,21} do
                for _,x in {-.5,-.45,-.4,-.35,.35,.4,.45,.5} do
                    trial(angle,turn,frames,x,120,true)
                end
            end
        end
    end
    -- Face uphill, roll backwards and steer after contact. Check both
    -- signs of the bank and make sure input still changes the heading.
    for _,side in {-1,1} do
        for begin=156,160 do
            local function steer(x) return trial(30*side,-side,19,x*side,begin,false)*side end
            local negative,positive=steer(-.85),steer(.85)
            checks+=1
            assert(positive>negative+1,"reverse steering lost on bank "..side.." at "..begin)
            steer(.75)
            steer(1)
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return Tests
