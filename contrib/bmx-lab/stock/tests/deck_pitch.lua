-- The rear tyre can be a few centimetres above the upper deck when the
-- front is already over the gap. Include both misses and actual touches.
local Wiring=require("./ride_score_wiring_tests")
local Tests={}

function Tests.run()
    local cases,checks=0,0
    local function run(speed,lip,angle)
        local up=vector.create(0,1,0)
        local bank=vector.create(-math.sin(math.rad(angle)),math.cos(math.rad(angle)),0)
        local function cross(ray)
            local delta=ray.to-ray.from
            if delta.y>=-1e-8 then return -1 end
            local t=-ray.from.y/delta.y
            if t>=0 and t<=1 and ray.from.z+delta.z*t<=lip then return t end
            local den=vector.dot(bank,delta)
            return den< -1e-8 and (-9*bank.y-vector.dot(bank,ray.from))/den or -1
        end
        local f=Wiring.fixture({integrated_body=true,speed=speed,cross=cross,normal_at=function(ray,t)
            return ray.from.y+(ray.to.y-ray.from.y)*t> -1 and up or bank
        end})
        local label=string.format("speed %.2f lip %.3f bank %d ",speed,lip,angle)
        local function check(ok,why)
            checks+=1
            assert(ok,label..why)
        end
        for _=1,8 do f.tick() end
        local split,land,tilt,row
        local peak,settled=0,0
        local finish=lip>2.7 and 240 or 201
        for i=1,finish do
            f.pad.buttons.b=i>=162
            row=f.tick(nil,nil,i==1)
            if row.stop_requested then break end
            local sample=row.metrics.samples[#row.metrics.samples]
            if sample.rear_hit and not sample.front_hit and i<48 then split=true end
            peak=math.max(peak,sample.tilt)
            if sample.grounded and f.body_model.center_of_mass[2]<-6 and not land then
                land,tilt=i,sample.tilt
            end
            if i>finish-20 and sample.grounded and sample.front_hit and sample.rear_hit then settled+=1 end
        end
        check(not row.stop_requested,tostring(row.issue))
        check(split,"missed the deck edge")
        check(land and land>140,"lower ramp touchdown")
        check(peak<45 and tilt<8,string.format("peak %.2f touch %.2f",peak,tilt or -1))
        check(settled>=18,"continued wheel contact")
        check(row.mod_score.banked_total==0,"uncommanded trick credit")
        cases+=1
        f.ride:stop("done")
    end

    for _,speed in {2.61,2.67,2.72,3.39,4.4} do
        for index=-6,9 do
            -- Shift the lip in 22 mm increments around the rear wheel's
            -- approach to the deck at this speed in the delayed solver.
            local lip=.88*speed-.675+index*.022
            run(speed,lip,index%2==0 and 25 or -25)
        end
    end
    for _,bank in {-25,0,25} do
        run(2.67,1.72,bank)
        run(3.39,2.30,bank)
        run(3.39,2.50,bank)
        run(3.39,2.60,bank)
        run(3.39,2.90,bank)
        run(3.39,3.00,bank)
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return Tests
