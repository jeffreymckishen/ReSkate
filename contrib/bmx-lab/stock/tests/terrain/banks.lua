-- Cross a rising bank, ride on it, and let the steering return to center before the flat.
-- The height and its derivative match across each transition.
local function berm(degrees)
    local entry = Ground.twist(math.rad(degrees), 2, 5)
    local exit = Ground.twist(math.rad(degrees), 12, 5)
    return {
        height = function(x, z) return entry.height(x,z) - exit.height(x,z) end,
        grad = function(x, z)
            local a,b = entry.grad(x,z)
            local c,d = exit.grad(x,z)
            return a-c,b-d
        end
    }
end

function T.run()
    local result = {cases=0,assertions=0,game_evidence=false}
    local function check(ok, message)
        result.assertions += 1
        assert(ok, message)
    end
    for _,grade in ipairs({22, 31.45, 33}) do
        for _,side in ipairs({-1, 1}) do
            for _,direction in ipairs({0, -1, 1}) do
                local corner,settled,ticks,flat_ticks,pressure = 0,0,0,0,0
                local lean_min,lean_max = 180,-180
                local transition = 0
                local peak = run({
                    steps = 285, speed = 6, ground = berm(side*grade),
                    controls = function(step, body)
                        local z = body.center_of_mass[3]
                        if z >= 7.5 and z < 9 then
                            pressure += 1
                            return {steer=direction*.35}
                        end
                        return {}
                    end,
                    each = function(step,body,out)
                        local z = body.center_of_mass[3]
                        local up = M.turn(M.normalized(body.orientation),{0,1,0})
                        local roll = math.deg(math.atan2(-up[1],up[2]))
                        if z >= 7 and z <= 12 then
                            ticks += 1
                            corner = math.max(corner,math.abs(roll))
                            lean_min = math.min(lean_min,roll)
                            lean_max = math.max(lean_max,roll)
                        elseif z >= 18 then
                            flat_ticks += 1
                            transition = math.max(transition,math.abs(roll))
                            if flat_ticks > 30 then settled = math.max(settled,math.abs(roll)) end
                        end
                    end
                })
                result.cases += 1
                print(string.format("Bank %+.2f deg, steer %+.2f, on-bank roll %.3f to %.3f deg, transition %.3f deg, flat after 0.5 s %.3f deg, flat ticks %d, refused %d",
                    grade*side,direction*.35,lean_min,lean_max,transition,settled,flat_ticks,peak.refused))
                check(peak.refused==0,"All commands remain within limits")
                check(ticks>30 and pressure>8 and flat_ticks>=60,"The bike crossed the full bank and reached flat ground")
                check(peak.tilt<18,"The bank did not pull the rider over")
                if direction==0 then
                    check(corner < 5,"Neutral sticks stay upright on a steep bank")
                else
                    check((direction>0 and lean_max>1) or (direction<0 and lean_min< -1),"The bike leaned into steering")
                end
                check(transition<5 and settled<1,"The rider recovered on flat ground after release")
                result.max_flat_roll_deg = math.max(result.max_flat_roll_deg or 0,settled)
            end
        end
    end
    return result
end
return table.freeze(T)
