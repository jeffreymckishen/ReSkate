local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local course=require("./runout").course
local Tests={}

function Tests.run()
    local cases,checks=0,0
    -- Catch the first wheel after a broadside barspin. Check support
    -- against the actual wheel readings before reaching the runout.
    local function touchdown(angle,frames,speed,delay,correction)
        cases+=1
        local terrain=course(angle,0)
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local row,land
        local roll,depth,gaps,lift=0,0,0,0
        for i=1,205 do
            terrain.tick=i
            f.pad.left_x=i>=35 and i<35+frames and -math.sign(angle) or 0
            if delay and land and i-land>=delay then f.pad.left_x=correction*math.sign(angle) end
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            if i>16 and f.last_contact.grounded and not land then land=i end
            if land then
                local q=M.normalized(f.last_frame.body.orientation)
                local side,up=M.turn(q,{1,0,0}),M.turn(q,{0,1,0})
                roll=math.max(roll,math.abs(math.deg(math.atan2(side[2],up[2]))))
                if not f.last_contact.grounded then gaps+=1 end
                local a,b=f.last_contact.samples[1],f.last_contact.samples[2]
                local front=a.ray_separation or a.separation or .5
                local rear=b.ray_separation or b.separation or .5
                depth=math.max(depth,-rear,-front)
                lift=math.max(lift,math.min(front,rear))
            end
        end
        local tag=string.format("bank %d spin %d speed %.2f ",angle,frames,speed)
        if delay then tag..=string.format("steer %.2f after %d steps ",correction,delay) end
        local function check(ok,why)
            checks+=1
            assert(ok,tag..why)
        end
        check(not row.stop_requested and land and land>=130 and land<=150,"ride interrupted")
        check(gaps==0,"lost support for "..gaps.." ticks after landing")
        check(lift<=.005,"both tyres clear "..lift)
        check(depth<.03,"compressed too far "..depth)
        check(roll<12,"rolled "..roll)
        check(row.mod_score.banked_total==0,"sideways landing scored")
        f.ride:stop("done")
    end
    for angle=31,35 do
        for _,frames in {20,21,19} do
            for _,speed in {2.84,3.39} do
                touchdown(angle,frames,speed)
                touchdown(-angle,frames,speed)
            end
        end
    end
    -- Start steering out of the slide while the rear wheel still
    -- has a small gap to the bank. Mirror the turn in both directions.
    for _,delay in {16,19,20} do
        for _,speed in {2.84,3.39} do
            for _,steer in {.65,.85} do
                touchdown(34,21,speed,delay,steer)
                touchdown(-34,21,speed,delay,steer)
            end
        end
    end
    local function trial(angle,frames,speed,extra,correction,drop,brake,hold,crest)
        cases+=1
        local tag=string.format("bank %d spin %d v %.2f edge %.3f stick %.2f step %.2f",angle,frames,speed,extra,correction,drop)
        local function check(ok,why)
            checks+=1
            assert(ok,tag.." "..why)
        end
        if brake then tag..=" brake "..brake end
        if crest then tag..=" crest "..crest end
        local steep=math.abs(angle)==30
        local terrain,edge=course(angle,drop,(brake and 7.099 or steep and 7.416 or 7.761)+extra,crest)
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local row,land,exit
        local position,gaps,depth,held,lift,clearance=0,0,0,0,0,0
        local rad=math.rad(math.abs(angle))
        for i=1,brake and 590 or 325 do
            terrain.tick=i
            f.pad.left_x=i>=35 and i<35+frames and -math.sign(angle) or 0
            if brake then
                f.pad.buttons.b=i>=brake and i<brake+(hold or 228)
            elseif i>=159 and i<=209 then
                f.pad.left_x=correction*math.sign(angle)
            end
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            local body=f.last_frame.body
            position=-math.sign(angle)*body.center_of_mass[1]
            if i>16 and f.last_contact.grounded and not land then land=i end
            if land then
                if not f.last_contact.grounded then gaps+=1 end
                if position>edge-1.45 and position<edge+2.75 then
                    -- Held rows cap the spring input. Measure the ray itself
                    -- so an increase in compression cannot pass unnoticed.
                    local a,b=f.last_contact.samples[1],f.last_contact.samples[2]
                    local front=a.ray_separation or a.separation or .5
                    local rear=b.ray_separation or b.separation or .5
                    depth=math.max(depth,-rear,-front)
                    if rear<-.10 or front<-.10 then held+=1 end
                    lift=math.max(lift,front,rear)
                    if drop==0 then
                        -- A single ray switches faces at the join. The closer
                        -- plane gives the continuous gap under the front tyre.
                        local hub=a.wheel_center
                        local x=math.sign(angle)*hub[1]+edge
                        local y=hub[2]+9+edge*math.tan(rad)
                        clearance=math.max(clearance,math.min(y,y*math.cos(rad)-x*math.sin(rad))-a.wheel_radius)
                    end
                    if not exit and position>=edge then exit=M.length(body.linear_velocity) end
                end
            end
            if brake and position>edge+2.4 then break end
        end
        check(not row.stop_requested and land and land>=(crest and 134 or 135) and land<=150,"ride interrupted")
        if brake then
            -- Under braking the bike may stop just past the join.
            check(position>edge+.4 and exit and exit>.8 and exit<(hold and 6 or 4.5) and f.last_contact.grounded,
                "braked exit "..position.." speed "..tostring(exit))
        else
            check(position>edge+2 and exit and exit>7 and exit<9,"exit speed "..tostring(exit))
        end
        check(row.mod_score.banked_total==0,"sideways landing scored")
        if crest then
            check(gaps==0,"lost support where the street levels out for "..gaps.." ticks")
            check(exit>4 and exit<5.2,"missed the fast exit "..exit)
            check(depth<.075 and held==0,"compression "..depth)
            check(lift<.23,"wheel lifted "..lift)
        elseif drop==0 then
            check(gaps==0,"lost support for "..gaps.." ticks")
            check(depth<(brake and .075 or steep and .165 or .115),"depth "..depth)
            check(held<=(brake and 0 or steep and 15 or 4),"deep compression for "..held.." ticks")
            check(clearance<(brake and .17 or steep and .155 or .13),"front wheel clearance "..clearance)
            check(lift<(brake and .23 or steep and .20 or .13),"wheel lifted "..lift)
        elseif hold then
            -- These staggered impacts keep at least one tyre under
            -- load. Excess pitch assistance can launch both together.
            check(gaps==0,"rebound lifted both wheels for "..gaps.." ticks")
            check(depth<.09 and lift<.38,"impact depth "..depth.." lift "..lift)
        else
            check(gaps>=2 and gaps<=6,"real step lost support for "..gaps.." ticks")
            check(f.last_contact.grounded,"did not recover")
        end
        f.ride:stop("done")
    end
    -- Vary where the seam falls between successive wheel readings.
    for _,angle in {30,25} do
        for _,frames in {20,21,19} do
            for _,speed in {2.84,3.39} do
                for _,extra in {0,.03,.06,.09} do
                    trial(angle,frames,speed,extra,.85,0)
                end
                trial(-angle,frames,speed,.015,-.85,0)
                trial(-angle,frames,speed,.055,1,.16)
            end
        end
    end
    -- Brake early after the spin and let the bike roll backwards
    -- across the seam. Vary the release so the street reaches the
    -- rear wheel both under braking and after the brakes let go.
    for _,angle in {-34,34} do
        for _,frames in {20,21,22} do
            for _,speed in {2.84,3.39} do
                for _,brake in {158,161,155} do
                    trial(angle,frames,speed,0,0,0,brake)
                end
            end
        end
    end
    for _,angle in {-34,34} do
        trial(angle,22,2.84,0,0,.10,161,110)
        trial(angle,21,2.84,0,0,.18,155,228)
    end
    -- The rear wheel reaches the end of the slight uphill grade while
    -- the front is still in the air. It should stay loaded as it rebounds.
    for _,angle in {-34,34} do
        for _,frames in {22,23} do
            for _,speed in {2.86,3.39} do
                for _,crest in {1.16,1.25} do
                    trial(angle,frames,speed,0,0,.0013,151,228,crest)
                end
            end
        end
    end
    -- Release the stick in the air, then hold the brake across the bank.
    -- Measure the actual change in heading from first contact, including
    -- when a spin crosses the -180/180 boundary.
    local function brake_across(angle,speed,steps)
        cases+=1
        local terrain=course(angle,0,7.099,1.3)
        local f=Ride.fixture({integrated_body=true,speed=speed,cross=terrain.cross,normal_at=terrain.normal_at})
        for _=1,8 do f.tick() end
        local row,heading
        local drift,roll,gaps=0,0,0
        for i=1,385 do
            terrain.tick=i
            f.pad.left_x=i>=35 and i<35+math.abs(steps) and math.sign(steps) or 0
            f.pad.buttons.b=i>=156
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            if i>16 and (heading or f.last_contact.grounded) then
                local q=M.normalized(f.last_frame.body.orientation)
                local forward=M.turn(q,{0,0,1})
                local side,up=M.turn(q,{1,0,0}),M.turn(q,{0,1,0})
                local yaw=math.deg(math.atan2(forward[1],forward[3]))
                heading=heading or yaw
                drift=math.max(drift,math.abs((yaw-heading+180)%360-180))
                roll=math.max(roll,math.abs(math.deg(math.atan2(side[2],up[2]))))
                if not f.last_contact.grounded then gaps+=1 end
            end
        end
        local tag=string.format("braking on bank %d speed %.2f spin %d ",angle,speed,steps)
        local function check(ok,why)
            checks+=1
            assert(ok,tag..why)
        end
        check(not row.stop_requested and heading,"ride interrupted")
        check(steps==0 and math.abs(heading)<1 or steps~=0 and math.abs(heading)>170,"wrong approach")
        check(gaps==0,"lost support for "..gaps.." ticks")
        local near=math.abs(steps)==35 or math.abs(steps)==36
        check(drift<(steps==0 and 2 or near and 4 or 12),"turned "..drift)
        check(roll<10,"rolled "..roll)
        check(row.mod_score.banked_total==300,"barspin credit changed")
        f.ride:stop("done")
    end
    for _,angle in {-34,34} do
        for _,speed in {2.84,3.39,5} do
            for _,steps in {0,-34,-35,-36,-37,34,35,36,37} do brake_across(angle,speed,steps) end
        end
    end
    return {cases=cases,assertions=checks,game_evidence=false}
end
return Tests
