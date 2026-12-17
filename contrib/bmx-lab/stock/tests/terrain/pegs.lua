-- The real Ride, input and receipt paths on a stationary artificial rail. The payload is delayed.
function T.run()
    local result = {cases=0,assertions=0,game_evidence=false}
    local function check(ok,message)
        result.assertions += 1
        assert(ok,message)
    end
    for _,side in ipairs({"left","right"}) do
        for _,speed in ipairs({0.10,2.8}) do
            for _,brake in ipairs({false,true}) do
                local w = harness(rail(side))
                local body = {mass=G.mass,inertia_body={26,32,10},center_of_mass={0,G.com[2]+.12,0},
                    orientation={0,0,0,1},linear_velocity={0,-2,speed},angular_velocity={0,0,0}}
                local count,held = 0,0
                local target = speed<.3 and "peg_stall" or "double_peg"
                local label = speed<.3 and "Double Peg Stall" or "Double Peg Grind"
                local phase_seen,brake_speed = false,nil
                for step=1,33 do
                    w.brake = brake and step>26
                    local out
                    out,body = w.integrate(body)
                    check(not out.stop_requested,"The peg landing and hold continued")
                    if out.grind.active and out.grind.side==side and out.grind.reason=="measured_double_peg_support" then
                        count += 1
                        if out.grind.phase==target then phase_seen=true end
                    end
                    if w.ride:status().held_score.kind_name==label then held+=1 end
                    if step==26 then brake_speed=body.linear_velocity[3] end
                end
                local exit_speed = body.linear_velocity[3]
                print(string.format("%s %s at %.2f m/s, brake %s, support %d ticks, held %d, %.4f to %.4f m/s in 7 ticks",
                    side,label,speed,tostring(brake),count,held,brake_speed,exit_speed))
                check(count>=20 and phase_seen and held>0,"Both pegs settled and joined the held score")
                if brake and speed>.3 then
                    check(exit_speed<brake_speed-.15,"B increased drag on the sliding pegs")
                end
                local popped
                popped,body = w.integrate(body,true)
                check(popped.grind.hop_applied and popped.grind.phase=="hop_out","R3 popped from both pegs")
                for _=1,6 do
                    local out
                    out,body=w.integrate(body,true)
                    check(not out.grind.active and not out.stop_requested,"R3 left the measured rail")
                end
                local impulses=0
                for _,command in ipairs(w.submits) do if command.impulse then impulses+=1 end end
                check(impulses==1 and body.linear_velocity[2]>1,"Holding R3 produced one upward impulse")
                result.cases+=1
            end
        end
    end
    -- A finite flat ledge sits 8 cm off the tire line with its leading edge ~0.77 m
    -- ahead at takeoff. Cast against its top and the floor. The fixture omits
    -- the side face since the tires pass beside it, and has no native collision.
    for _,side in ipairs({"left","right"}) do
        local sign = side=="left" and 1 or -1
        local height,near,far = .50,1.08,4.08
        local function ledge(from,to)
            local hit = plane(from,to,height)
            if hit.status=="hit" and hit.position.x*sign>=.08
                and hit.position.z>=near and hit.position.z<=far then return hit end
            return plane(from,to,0)
        end
        local w = harness(ledge)
        local body={mass=G.mass,inertia_body={26,32,10},
            center_of_mass={0,ground_pose().position[2],0},orientation={0,0,0,1},
            linear_velocity={0,0,2.8},angular_velocity={0,0,0}}
        local first,last,contact,shown,returned = nil,nil,0,false,false
        local previous = ""
        for tick=1,158 do
            local out
            out,body = w.integrate(body,tick==8)
            check(not out.stop_requested, "The approach and landing run end to end")
            if out.grind.phase~=previous or tick==8 then
                print(string.format("step %d ledge %s x %.3f gap %.3f y %.3f speed %.3f reason %s",tick,out.grind.phase,
                    body.center_of_mass[1],near-body.center_of_mass[3],body.center_of_mass[2],body.linear_velocity[3],out.grind.reason.."/"..tostring(out.issue)))
                previous = out.grind.phase
            end
            if out.grind.active and out.grind.phase=="double_peg" and out.grind.side==side then
                first = first or tick
                last = tick
                contact += 1
            end
            shown = shown or w.ride:status().held_score.kind_name=="Double Peg Grind"
            returned = returned or (shown and w.model.grounded)
        end
        local score = w.ride:status().held_score
        print(string.format("%s finite ledge grind ticks %d, first %s last %s, entered HUD %s, landed %s, banked %d",
            side, contact, tostring(first), tostring(last), tostring(shown), tostring(returned), score.banked_total))
        check(contact>=16 and shown, "A scored double peg glide followed an R3 pop from the road")
        check(returned and score.banked_total>0,"Leaving the end returned to wheels and banked the grind")
        result.cases+=1
    end
    return result
end
return table.freeze(T)
