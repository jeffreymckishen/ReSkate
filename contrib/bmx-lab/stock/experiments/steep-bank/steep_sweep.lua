local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local course=require("./runout").course
local Tests={}
function Tests.run()
    local count=0
    local function run(angle,speed,at,stick,press)
        local terrain=course(angle,0,7.099,1.3)
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local t,settle,credit,dir,full,old,roll,gaps,lift,depth,turn,dx=0,0,0,0,0,0,0,0,0,0,0,0
        local sx,sz,fd,rd,velocity,heading,close=0,0,0,0,0,0,0
        local row,issue
        local normal={-math.sin(math.rad(angle)),math.cos(math.rad(angle)),0}
        for i=1,240 do
            terrain.tick=i
            f.pad.left_x=i>=at and stick or 0
            f.pad.buttons.b=i>=press
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            local body=f.last_frame.body
            local q=M.normalized(body.orientation)
            local a,b=f.last_contact.samples[1],f.last_contact.samples[2]
            local fore=M.turn(q,{0,0,1})
            local side,up=M.turn(q,{1,0,0}),M.turn(q,{0,1,0})
            local yaw=math.deg(math.atan2(fore[1],fore[3]))
            full+=(yaw-old+180)%360-180
            old=yaw
            if i>16 and f.last_contact.grounded and t==0 then
                t=i;dir=full;sx=body.center_of_mass[1];sz=body.center_of_mass[3]
                fd=a.separation or 1;rd=b.separation or 1
                local v=body.linear_velocity
                local tangent=M.sub(v,M.mul(normal,M.dot(v,normal)))
                local facing=M.sub(fore,M.mul(normal,M.dot(fore,normal)))
                velocity=M.length(tangent);close=-M.dot(v,normal)
                heading=math.deg(math.acos(math.clamp(math.abs(M.dot(M.unit(tangent),M.unit(facing))),0,1)))
            end
            if t>0 then
                if not f.last_contact.grounded then gaps+=1 end
                roll=math.max(roll,math.abs(math.deg(math.atan2(side[2],up[2]))))
                lift=math.max(lift,math.min(a.separation or 1,b.separation or 1))
                depth=math.max(depth,-(a.separation or 1),-(b.separation or 1))
                turn=math.max(turn,math.abs(full-dir))
                dx=math.max(dx,math.abs(body.center_of_mass[1]-sx))
                if settle==0 and (a.separation or 1)<.005 and (b.separation or 1)<.005 then settle=i end
                if credit==0 and row.mod_score.banked_total>0 then credit=i end
                if not issue and row.mod_score_issue~="none" then issue=row.mod_score_issue end
            end
        end
        print(string.format("trial %d %.2f %d %.3f %d %d %.3f %.3f %.3f %.2f %.2f %.2f %.2f %d %.3f %.3f %.2f %.3f %d %d %d %s %s",
            angle,speed,at,stick,press,t,dir,fd,rd,velocity,heading,close,roll,gaps,lift,depth,turn,dx,settle-t,credit-t,row.mod_score.banked_total,
            tostring(row.stop_requested),tostring(issue)))
        count+=1
        assert(row.last_serial)
        f.ride:stop("done")
    end
    for _,angle in {30,32,34,35} do
        for _,v in {2.84,3.39,5} do
            for _,u in {-.45,-.80,-1,.45,1} do
                for _,wait in {1,9,13} do run(angle,v,141+wait,u,156) end
            end
        end
    end
    return {cases=count,assertions=count,game_evidence=false}
end
return Tests
