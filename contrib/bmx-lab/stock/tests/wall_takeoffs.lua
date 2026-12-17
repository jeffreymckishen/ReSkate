-- Keep the original late takeoffs as collision tests. The front wheel
-- reaches the face before the player presses R3 on frame 30.
local timing=require("./time_to_touch_walk_tests")
local function run()
    local n=0
    local function check(ok,why) n+=1;assert(ok,why) end
    timing.faces={walks=0,steps=0,runs={}}
    for _,case in ipairs({{1.50,.4,2},{1.53,.4,2},{1.60,.3,2},{3.90,.4,6},{3.70,.3,6,.12}}) do
        local at,h,speed,width=unpack(case)
        local terrain=timing.true_kerb(at,h)
        if width then terrain.steps[2]={at+.03+width,-h} end
        local out=timing.walk({name="obstacle before takeoff",terrain=terrain,speed=speed,hop=30,trace=false})
        print(string.format("Face %.2f m at %.2f m, %.1f m/s, stop %s, front hub z %.3f",h,at,speed,tostring(out.stop),out.touch_hubs and out.touch_hubs[1][3] or -1))
        if speed==2 then
            check(not out.stop and out.touch_hubs,"moderate contact must leave the rider in control")
            check(out.touch_hubs[1][3]<at+.03,"front wheel passed through the wall")
        else
            check(out.stop and out.stop:find("^hit something at "),"fast crash missing")
        end
    end
    return {cases=5,assertions=n}
end
return {run=run}
