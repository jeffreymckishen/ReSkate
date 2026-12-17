-- Recreate a 9 m drop with the rear tyre still over the launch surface
-- on descent. Preserve real wheel contacts, catch receipts and HUD rows.
local Ride=require("./ride_score_wiring_tests")
local Tests={}

function Tests.run()
    local n,cases=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function jump(edge,angle,turn,before,after,points,moves)
        local up=vector.create(0,1,0)
        local bank=vector.create(-math.sin(math.rad(angle)),math.cos(math.rad(angle)),0)
        local function cross(ray)
            local delta=ray.to-ray.from
            if delta.y>=-1e-8 then return -1 end
            local t=-ray.from.y/delta.y
            if t>=0 and t<=1 and ray.from.z+delta.z*t<=edge then return t end
            local den=vector.dot(bank,delta)
            return den< -1e-8 and (-9*bank.y-vector.dot(bank,ray.from))/den or -1
        end
        local f=Ride.fixture({integrated_body=true,speed=3.39,cross=cross,normal_at=function(ray,t)
            return ray.from.y+(ray.to.y-ray.from.y)*t> -1 and up or bank
        end})
        for _=1,8 do f.tick() end
        local label=string.format("edge %.2f bank %d flip %d start %d after %s ",edge,angle,turn,before,tostring(after))
        local touches,depart,landing,credit,linked=0,nil,nil,nil,nil
        local row
        for i=1,211 do
            f.pad.left_y=i<=13 and turn or 0
            f.pad.buttons.b=i>=162
            local pick=before>0 and i>=before and i<before+6 and "bar" or i>=66 and i<72 and after or nil
            row=f.tick(nil,pick,i==1)
            assert(not row.stop_requested and not row.mod_score.stopped,label.."stopped")
            local c=f.last_contact
            local result=f.last_landing
            if i>8 and c.grounded and f.body_model.center_of_mass[2]>-1 then
                touches+=1
                assert(c.decoded.rays[1].status=="clear" and c.samples[2].contact.status=="hit",label.."wrong tyre")
                assert(result.phase=="settling" and not result.accepting_catches and not result.landed,label.."credited lip")
            elseif touches>0 and not depart then
                depart=i
                check(not c.grounded and result.accepting_catches and not result.landed,label.."did not resume")
            elseif depart and c.grounded and not landing then
                landing=i
            end
            if not credit and row.mod_score.banked_total>0 then
                credit=i
                check(landing and i>=landing+4 and result.landed and result.quality.qualified,label.."early credit")
            end
            if row.trick_notice and row.trick_notice:find(" + ",1,true) then linked=row.trick_notice end
        end
        local s=row.mod_score
        check(touches>=1 and touches<=16 and (edge~=2.38 or touches==1),label.."no rear contact")
        check(landing and landing>150 and credit and not s.active,label.."missing settlement")
        check(s.banked_total==points and s.landed_combos==1 and s.last_closed.tricks==moves,label.."wrong points "..s.banked_total)
        check(#f.sdk.additions==moves,label.."wrong HUD count "..#f.sdk.additions)
        if before==12 and after then check(linked=="Barspin Left + Barspin Left",label.."names "..tostring(linked)) end
        cases+=1
        f.ride:stop("done")
    end
    for _,edge in {2.38,2.40,2.45,2.50,2.60,2.90,3.00} do
        for _,angle in {-25,25} do
            jump(edge,angle,1,12,nil,1200,2)
            jump(edge,angle,1,0,"bar",1200,2)
            jump(edge,angle,-1,12,nil,1200,2)
            jump(edge,angle,0,12,"bar",525,2)
            -- The deck is too close to start this turn. Only the
            -- completed frontflip should count.
            jump(edge,angle,1,35,nil,450,1)
        end
    end
    return {cases=cases,assertions=n,game_evidence=false}
end
return Tests
