-- A drop is a change in the ground below an actual R3 jump. The score
-- must survive the extended wheel probes without buying support in air.
local Ride=require("./ride_score_wiring_tests")
local Tests={}
function Tests.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function jump(height,speed,right)
        cases+=1
        local level=0
        local function cross(ray)
            local dy=ray.to.y-ray.from.y
            return math.abs(dy)>1e-8 and (level-ray.from.y)/dy or -1
        end
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=cross})
        for _=1,8 do f.tick() end
        local pick=right and {deg=180,rb=true} or "bar"
        local label=height.."m at "..speed.." m/s "
        local first,far,land,bank,corrected=0,0,0,0,0
        local row
        for i=1,275 do
            if i==16 then level=-height end
            row=f.tick(nil,i>=9 and i<=14 and pick or nil,i==1)
            check(not row.stop_requested and not row.mod_score.stopped,label.."stopped")
            local c=f.last_contact
            if not c.grounded and first==0 then first=i end
            if i>16 and c.grounded and land==0 then land=i end
            if row.rider_drop_serial and row.rider_drop_serial==row.last_serial then corrected+=1 end
            for j=1,2 do
                if c.samples[j].contact.status=="clear" and c.decoded.rays[j].status=="hit" then
                    far+=1
                    check(not c.grounded and row.mod_score.banked_total==0,label.."early contact")
                end
            end
            if bank==0 and row.mod_score.banked_total>0 then
                bank=i
                check(land>0 and i>=land+4 and f.last_landing.quality.qualified,label.."credit before settled")
            end
        end
        local flight=row.air_tricks.last_flight
        check(flight and #flight.tricks==1 and flight.tricks[1].outcome=="caught",label.."missing catch")
        check(first>0 and land-first>60 and far>0 and corrected==1,label.."unverified descent")
        check(row.mod_score.landed_combos==1 and row.mod_score.banked_total==300 and #f.sdk.additions==1,
            label.."caught barspin lost: "..tostring(row.mod_score_issue))
        check(bank>0 and not row.mod_score.active and row.mod_score.last_closed.tricks==1,label.."unfinished")
        f.ride:stop("drop complete")
    end
    for _,height in ipairs({9,4,6,9.61,12}) do
        for _,speed in ipairs({0,3.1,7}) do
            jump(height,speed,false)
            jump(height,speed,true)
        end
    end
    return {cases=cases,assertions=n,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
