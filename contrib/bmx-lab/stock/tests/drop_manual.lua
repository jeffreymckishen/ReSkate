local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local Tests={}
function Tests.run()
    local count,checks=0,0
    local function check(ok,why) checks+=1;assert(ok,why) end
    -- Barspin off a ledge. Request a manual either in flight or just after touchdown.
    local function run(height,angle,speed,stick,free,turn,first,last)
        count+=1
        local normal=vector.create(0,1,0)
        local h=0
        local function cross(ray)
            local den=vector.dot(normal,ray.to-ray.from)
            return den< -1e-8 and (h*normal.y-vector.dot(normal,ray.from))/den or -1
        end
        local f=Ride.fixture({integrated_body=true,speed=speed,free=free,cross=cross,normal_at=function()return normal end})
        for _=1,8 do f.tick() end
        local peak,slip,off,bank,manual,land,held,ground=0,0,0,0,0,0,0,0
        local row,fail
        local issue
        local endtime=last+60
        for i=1,endtime do
            if i==16 then
                h=-height
                normal=vector.create(-math.sin(math.rad(angle)),math.cos(math.rad(angle)),0)
            end
            f.pad.left_x=i<=41 and turn or 0
            row=f.tick(nil,i>=8 and i<=13 and "bar" or i>=first and i<last and stick or nil,i==1)
            if row.stop_requested then fail=row.issue or "stop";break end
            if i>16 and f.last_contact.grounded and land==0 then land=i end
            local body=f.body_model
            local up=M.turn(M.normalized(body.orientation),{0,1,0})
            local roll=math.abs(math.deg(math.atan2(-up[1],up[2])))
            peak=math.max(roll,peak)
            if row.mod_score.banked_total>0 and bank==0 then bank=i end
            if row.landing_notice then issue=row.landing_notice end
            if row.held_score.active then manual+=1 end
            if land>0 and i<last then
                slip=math.max(slip,math.abs(body.linear_velocity[1]))
                off=math.max(off,math.abs(body.center_of_mass[1]))
                if f.last_contact.grounded then ground+=1 end
            end
            if i>=last and f.last_contact.grounded then held+=1 end
        end
        check(row,'expected ride output')
        print(string.format("h%.1f a%+d v%.1f y%+.3f %s turn%.2f touch%d bonus%d manual%d roll%.2f slip%.2f off%.2f lost%d late%d %s %s",height,angle,speed,stick,free and "free" or "help",turn,land,bank,manual,peak,slip,off,last-land-ground,held,tostring(fail or "-"),tostring(issue or "-")))
        check(not fail and land>0 and bank>land,"missing landing or premature score")
        if free then
            if stick==.53 then
                check(manual==0,"input below the deadzone lifted the rear")
            else
                check(manual>=65,"lost free nose manual after landing")
            end
        else
            check(manual>=100,"lost manual after landing")
        end
        check(ground==last-land and held==(endtime-last+1),"wheel contact interrupted")
        if stick>0 then
            check(peak<10 and off<.35,"excessive roll or lateral drift on the front tyre")
        else
            check(peak<23 and off<.6,"excessive roll or lateral drift on the rear tyre")
        end
        f.ride:stop("done")
    end
    for _,angle in {-25,-20,-15,15,20,25} do
        for _,speed in {3,6,9} do
            for _,first in {35,75} do
                for _,stick in {-.5622,.5622} do run(.62,angle,speed,stick,false,0,first,first+139) end
            end
        end
        -- A nine metre drop touches down around step 156. Push before
        -- and after it, just below and just above the manual threshold.
        for _,speed in {3,5,7} do
            for _,first in {125,165} do
                for _,stick in {.53,.5622} do run(9,angle,speed,stick,true,0,first,first+111) end
            end
        end
    end
    return {cases=count,assertions=checks,game_evidence=false}
end
return Tests
