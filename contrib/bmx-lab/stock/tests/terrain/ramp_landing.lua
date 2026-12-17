-- Feed the normal delayed Stage both wheel samples through takeoff, landing and recovery.
-- The plane starts while the bicycle is clear of the ground. Its join is not an obstacle.
local function bank(rise,grade)
    return {height=function(x,z)
        if z<2 then return 0 end
        return x*rise+grade*(z-4)
    end, grad=function(x,z)
        if z<2 then return 0,0 end
        return rise,grade
    end}
end

-- Add camber only on the far side of the kicker so the launch is symmetric.
local function kicker(degrees,rise)
    local ramp=Ground.kicker(3,math.rad(degrees),.45,.5)
    local slope=Ground.twist(math.atan(rise),3+.5/math.tan(math.rad(degrees))+.45,.65)
    return {height=function(x,z) return ramp.height(x,z)+slope.height(x,z) end,
        grad=function(x,z)
            local a,b=ramp.grad(x,z)
            local c,d=slope.grad(x,z)
            return a+c,b+d
        end}
end

function T.run()
    local n,cases,failed=0,0,0
    local function check(ok,why)
        n+=1
        if not ok then failed+=1;print("FAIL "..why) end
    end
    local function try(label,ground,speed,hop,lift,roll,limit)
        local peak_roll,late_roll,grounded,air,landing,peak_rate=0,0,0,0,nil,0
        local peak=run({steps=165,speed=speed,ground=ground,lift=lift,roll=roll,controls=function(i)
            return {hop=i==hop,hop_kind=i==hop and "quick" or nil}
        end,each=function(step,body,out)
            local up=M.turn(body.orientation,{0,1,0})
            local forward=M.turn(body.orientation,{0,0,1})
            local angle=math.abs(math.deg(math.atan2(-up[1],up[2])))
            peak_roll=math.max(peak_roll,angle)
            peak_rate=math.max(peak_rate,math.abs(M.dot(forward,body.angular_velocity)))
            if out.balance_support_mask==0 then air+=1 end
            if not landing and out.grounded and air>6 then landing=step end
            if step>=135 then
                if out.balance_support_mask==3 then grounded+=1 end
                late_roll=math.max(late_roll,angle)
            end
        end})
        cases+=1
        print(string.format("%s  tilt %.1f deg  roll %.1f deg  peak %.1f rad/s  late %.2f deg  air %d  touchdown %s  settled %d",
            label,peak.tilt,peak_roll,peak_rate,late_roll,air,tostring(landing),grounded))
        check(landing~=nil and peak.refused==0,label.." missed contact or rejected a command")
        check(peak_roll<limit,label.." excessive sideways roll")
        check(grounded>=29 and late_roll<5,label.." unstable final half second")
        return peak_roll
    end
    for _,angle in ipairs({15,22,28,33}) do
        local rise=math.tan(math.rad(angle))
        for _,grade in ipairs({0,.15,-.15}) do
            local function jump(side)
                local label=string.format("R3 at 5 m/s on %+d deg with %.0f%% grade",side*angle,100*grade)
                return try(label,bank(side*rise,grade),5,5,nil,nil,grade==0 and 8 or 16)
            end
            check(math.abs(jump(-1)-jump(1))<.2,"Mirrored jumps agree")
        end
    end
    for _,height in ipairs({.75,1.5,2.5,4}) do
        for _,angle in ipairs({-33,-25,25,33}) do
            -- Start plumb, not already tilted into the slope.
            try(string.format("Drop %.2f m onto %+d deg",height,angle),
                Ground.plane(math.tan(math.rad(angle)),0),5,nil,height,0,8)
        end
    end
    for _,speed in ipairs({5,6}) do
        for _,angle in ipairs({25,35}) do
            for _,cross in ipairs({-.30,0,.30}) do
                try(string.format("Kicker %d deg at %.1f m/s, camber %+.2f",angle,speed,cross),
                    kicker(angle,cross),speed,nil,nil,nil,16)
            end
        end
    end
    print(string.format("Terrain cases %d, assertions %d, failed %d",cases,n,failed))
    assert(failed==0,"Landing regressions")
    return {cases=cases,assertions=n,game_evidence=false}
end
return table.freeze(T)
