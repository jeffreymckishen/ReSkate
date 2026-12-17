local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local Tests={}

-- Each hub can still be short of the leading edge while the bike is
-- travelling across its frame. Check both trajectories against a finite
-- bank and the street below it, including the last few cm of overlap.
function Tests.run()
    local cases,checks=0,0
    local function ride(angle,stick,frames,span,road)
        local flat=vector.create(0,1,0)
        local normal=vector.create(-math.sin(math.rad(angle)),math.cos(math.rad(angle)),0)
        local start
        local function cross(ray)
            local v=ray.to-ray.from
            if v.y>=-1e-8 then return -1 end
            local deck=-ray.from.y/v.y
            if not start or deck>=0 and deck<=1 and ray.from.z+v.z*deck<=start+1.35 then return deck end
            local den=vector.dot(normal,v)
            if den< -1e-8 then
                local t=(-9*normal.y-vector.dot(normal,ray.from))/den
                if t>=0 and t<=1 and ray.from.z+v.z*t>=start+span then return t end
            end
            return road and (-13.6-ray.from.y)/v.y or -1
        end
        local function face(ray,t)
            local p=ray.from+(ray.to-ray.from)*t
            return p.y< -1 and p.y> -12 and normal or flat
        end
        local f=Ride.fixture({integrated_body=true,speed=2.89,cross=cross,normal_at=face})
        for _=1,8 do f.tick() end
        start=f.last_frame.body.center_of_mass[3]
        local row,land,where,vy
        local adjusted,when,gaps,roll=0,0,0,0
        for i=1,270 do
            f.pad.left_x=i>=35 and i<35+frames and stick or 0
            f.pad.buttons.b=i>=162
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            local body=f.last_frame.body
            if row.rider_drop_serial and row.rider_drop_serial==row.last_serial then adjusted+=1;when=i end
            if i>16 and f.last_contact.grounded and not land then
                land,where,vy=i,body.center_of_mass[3]-start-span,body.linear_velocity[2]
            end
            if land then
                local q=M.normalized(body.orientation)
                roll=math.max(roll,math.abs(math.deg(math.atan2(M.turn(q,{1,0,0})[2],M.turn(q,{0,1,0})[2]))))
                if not f.last_contact.grounded then gaps+=1 end
            end
        end
        local tag=string.format("angle %d stick %d frames %d span %.2f land %d at %.3f vy %.2f adjusted %d when %d roll %.2f gap %d stop %s",angle,stick,frames,span,land or 0,where or -99,vy or -99,adjusted,when,roll,gaps,tostring(row.stop_requested))
        f.ride:stop("done")
        assert(not row.stop_requested and land and land>120 and where>.5 and vy> -2,tag)
        assert(adjusted==1 and when<land-1,tag)
        assert(gaps==0 and roll<14,tag)
        assert(row.mod_score.banked_total==0,tag)
        checks+=4; cases+=1
    end
    for _,stick in {-1,1} do
        for _,angle in {-30,-25,25,30} do
            for _,frames in {19,20,21} do
                ride(angle,stick,frames,4.62,false)
                ride(angle,stick,frames,4.96,true)
            end
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return Tests
