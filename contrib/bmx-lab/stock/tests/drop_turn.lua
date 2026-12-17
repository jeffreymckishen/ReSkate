local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local Tests={}
local function suite(slides,hills,downhill)
    local count,checks=0,0
    local function check(ok,why) checks+=1;assert(ok,why) end

    -- Reproduce the ride off the nine metre deck. Turn after catching
    -- the barspin, release, and brake just after first contact.
    local function run(angle,stick,frames,free,restart_speed,whole,mode,lip)
        count+=1
        local normal=vector.create(0,1,0)
        local h=0
        local raised=lip and lip>0
        local fixed,corrections,slide_speed=0,0,0
        local function cross(ray)
            local den=vector.dot(normal,ray.to-ray.from)
            return den< -1e-8 and (h*normal.y-vector.dot(normal,ray.from))/den or -1
        end
        local f=Ride.fixture({integrated_body=true,speed=restart_speed or 3.39,free=free,cross=cross,normal_at=function()return normal end})
        for _=1,8 do f.tick() end
        local land,credit,yaw,roll,gaps,off=0,0,0,0,0,0
        local row
        local drift,along,slowest=0,0,math.huge
        local hill=mode=="hill" or mode=="downhill"
        local retry=hill and frames==20
        local held,coast,fastest=0,0,0
        local last=retry and 620 or hill and 394 or lip and 252 or mode=="coast" and 245 or mode=="early" and 226 or restart_speed and 334 or 274
        -- Start half and full spins earlier so the yaw settles before touchdown.
        local start=whole and 35 or 76
        local total,previous=0,0
        for i=1,last do
            if i==16 then
                h=raised and -9.6 or -9
            end
            -- The wheel rays see the street, then the 60 cm higher
            -- bank at its lip. The regular rider window can be skipped.
            if i==(raised and lip or 16) then
                h=-9
                normal=vector.create(-math.sin(math.rad(angle)),math.cos(math.rad(angle)),0)
            end
            f.pad.left_x=i>=start and i<start+frames and stick or 0
            if mode=="slide" and i>=184 and i<210 or mode=="steer" and i>=270 and i<308 or mode=="early" and i>=166 and i<190 then
                f.pad.left_x=stick*.7
            end
            f.pad.buttons.b=mode~="coast" and i>=162 and (hill or not restart_speed or i<255)
                and (not retry or i<395 or i>=440)
            f.pad.buttons.a=not hill and restart_speed~=nil and i>=255
            row=f.tick(nil,i>=9 and i<=14 and "bar" or nil,i==1)
            if row.stop_requested then break end
            if row.rider_drop_serial and row.rider_drop_serial==row.last_serial then
                fixed=i
                corrections+=1
            end
            local body=f.last_frame.body
            local q=M.normalized(body.orientation)
            local front=M.turn(q,{0,0,1})
            local heading=math.deg(math.atan2(front[1],front[3]))
            total+=(heading-previous+180)%360-180
            previous=heading
            if i>16 and f.last_contact.grounded and land==0 then
                land=i
                yaw=total
                slide_speed=math.abs(M.dot(body.linear_velocity,M.turn(q,{1,0,0})))
            end
            if land>0 then
                if restart_speed then
                    drift=math.max(drift,math.abs(total-yaw))
                    along=M.dot(body.linear_velocity,front)
                    slowest=math.min(slowest,along)
                    fastest=math.max(fastest,along)
                    if i==394 then held=M.length(body.linear_velocity) end
                    if i==440 then coast=along end
                end
                local side=M.turn(q,{1,0,0})
                local up=M.turn(q,{0,1,0})
                roll=math.max(roll,math.abs(math.deg(math.atan2(side[2],up[2]))))
                if not f.last_contact.grounded then gaps+=1 end
                off=math.max(off,math.abs(body.center_of_mass[1]))
            end
            if row.mod_score.banked_total>0 and credit==0 then credit=i end
        end
        local tag=string.format("bank %d stick %.2f for %d steps, free %s",angle,stick,frames,tostring(free))
        if restart_speed then tag..=" speed "..restart_speed end
        if mode then tag..=" "..mode end
        if hill then
            tag..=" lip "..lip
            check(not row.stop_requested and land>=135 and land<=160,tag.." touchdown "..land)
            check(corrections==1 and fixed<land-1,tag.." rider corrections "..corrections)
            local target=frames==19 and 83 or frames==20 and 89 or 95
            check(math.abs(yaw+math.sign(stick)*target)<2 and slide_speed>2,tag.." spin "..yaw)
            check(gaps==0 and roll<14,tag.." roll "..roll.." gaps "..gaps)
            local runout=downhill and fastest or -slowest
            check(drift<10 and runout>.4,tag.." drift "..drift.." downhill speed "..runout)
            check(held<.1,tag.." still moving under brake "..held)
            if retry then
                -- Let gravity start the bike again after the initial slide
                -- has settled, then stop on the slope a second time.
                check((downhill and coast or -coast)>1,tag.." brake release "..coast)
                local final=M.length(f.last_frame.body.linear_velocity)
                check(final<.1,tag.." second stop "..final)
            end
            check(credit==0 and row.mod_score.banked_total==0 and row.mod_score.last_closed.outcome=="lost",
                tag.." skid scored")
            f.ride:stop("done")
            return
        end
        if lip then
            tag..=" lip "..lip
            check(not row.stop_requested and land>=140 and land<=160,tag.." touchdown "..land)
            check(corrections==1 and fixed<land-1 and (not raised or fixed==lip),
                tag.." rider corrections "..corrections.." at "..fixed)
            check(math.abs(yaw+math.sign(stick)*(frames==19 and 83 or frames==20 and 89 or 95))<2
                and slide_speed>2,tag.." rotation "..yaw.." slide "..slide_speed)
            check(roll<20 and gaps==0,tag.." roll "..roll.." gaps "..gaps)
            check(drift<28 and (mode~="slide" or drift>12),tag.." turn "..drift)
            check(credit==0 and row.mod_score.banked_total==0 and row.mod_score.landed_combos==0
                and row.mod_score.last_closed.outcome=="lost" and #f.sdk.additions==1,tag.." sideways trick scored")
            f.ride:stop("done")
            return
        end
        check(not row.stop_requested and land>=150 and land<=160,tag.." touchdown")
        if mode then
            -- Land rolling backwards. A straight stop must not turn into
            -- a slide downhill, and intentional steering must still work.
            local target=frames==35 and 177.6 or 183.3
            check(math.abs(yaw+math.sign(stick)*target)<1,tag.." half spin "..yaw)
            check(slowest< -2 and roll<(mode=="early" and 8 or 4) and gaps==0,
                tag.." reverse "..slowest.." peak roll "..roll.." gaps "..gaps)
            check(credit>=land+4 and credit<=land+18 and row.mod_score.banked_total==300
                and row.mod_score.landed_combos==1 and #f.sdk.additions==1,tag.." barspin "..credit)
            if mode=="coast" then
                check(drift<2 and along< -2,tag.." coast "..drift.." exit "..along)
            elseif mode=="early" then
                check((total-yaw)*stick>3,tag.." steering in reverse "..(total-yaw))
            elseif mode=="steer" then
                check(drift>10 and along>2,tag.." steering "..drift.." exit "..along)
            else
                check(drift<(restart_speed==5 and 7 or 2) and along>2,
                    tag.." brake drift "..drift.." exit "..along)
            end
            f.ride:stop("done")
            return
        end
        if whole then
            -- A full rotation with a few degrees to spare should ride out
            -- like the same heading after a small correction. No snap to 360.
            local tilted=frames==63 or frames==70
            local target=({[63]=340,[66]=357,[67]=363,[70]=380})[frames]
            check(math.abs(yaw+math.sign(stick)*target)<1,tag.." spin "..yaw)
            check(drift<(tilted and 6 or 1),tag.." unwanted yaw "..drift)
            check(gaps<=(tilted and restart_speed==5 and 1 or 0) and roll<(tilted and 14 or 4),
                tag.." gaps "..gaps.." peak roll "..roll)
            check(slowest>-.1 and along>.5,tag.." rolled back "..slowest.." exit "..along)
            check(credit>=land+4 and credit<=land+24 and row.mod_score.banked_total==300
                and row.mod_score.landed_combos==1 and #f.sdk.additions==1,tag.." barspin "..credit)
            f.ride:stop("done")
            return
        end
        local sharp=math.abs(stick)>.6
        local target=sharp and 70 or math.abs(stick)==.5 and 24 or math.abs(stick)>.45 and (frames==30 and 20 or 12) or (frames==30 and 13 or 8)
        check(math.abs(yaw+math.sign(stick)*target)<1,tag.." yaw "..yaw)
        if restart_speed then
            check(drift<10,tag.." continued turning "..drift)
            check(along>.1 and slowest>-.1,tag.." rollback "..slowest.." final "..along)
            check(gaps<=(restart_speed==5 and 1 or 0) and roll<17,tag.." gaps "..gaps.." roll "..roll)
            check(credit>=land+4 and credit<=land+30 and row.mod_score.banked_total==300,tag.." restart barspin "..credit)
        elseif sharp then
            check(credit==0 and row.mod_score.banked_total==0,tag.." sideways landing scored")
        else
            check(gaps==0 and roll<9,tag.." gaps "..gaps.." roll "..roll)
            check(off<(angle*stick<0 and .4 or 1.5),tag.." drift "..off)
            check(credit>=land+4 and credit<=land+20 and row.mod_score.banked_total==300,tag.." barspin "..credit)
        end
        f.ride:stop("done")
    end
    if hills then
        -- Land facing either direction. Hold B with the stick centred
        -- through the slide and check the bike stops on the bank.
        -- Include a late transition from the lower street to the ramp.
        for _,angle in {-30,-25,-20,20,25,30} do
            for _,frames in {19,20,21} do
                for _,speed in {3.39,5} do
                    for _,lip in {0,129} do
                        local direction=downhill and math.sign(angle) or -math.sign(angle)
                        run(angle,direction,frames,speed==5,speed,true,downhill and "downhill" or "hill",lip)
                    end
                end
            end
        end
        return {cases=count,assertions=checks,game_evidence=false}
    end
    if slides then
        for _,angle in {-25,25} do
            for _,stick in {-1,1} do
                for _,free in {false,true} do
                    for _,step in {126,127,128,129} do run(angle,stick,20,free,3.39,true,"brake",step) end
                    for _,frames in {19,20,21} do
                        for _,speed in {3.39,5} do
                            run(angle,stick,frames,free,speed,true,"brake",0)
                            run(angle,stick,frames,free,speed,true,"coast",0)
                        end
                        run(angle,stick,frames,free,3.39,true,"slide",0)
                    end
                end
            end
        end
        return {cases=count,assertions=checks,game_evidence=false}
    end
    for _,free in {false,true} do
        for _,angle in {-25,25} do
            for _,frames in {19,30} do
                for _,stick in {-.48,-.42,.42,.48} do run(angle,stick,frames,free) end
            end
            -- Release the brake and pedal back up the bank. Spinning
            -- farther uphill under braking can make even full drive roll back.
            for _,speed in {3.39,5} do
                for _,stick in {.48,.5} do run(angle,-math.sign(angle)*stick,30,free,speed) end
                for _,frames in {35,36} do
                    for _,stick in {-1,1} do
                        run(angle,stick,frames,free,speed,true,"brake")
                        run(angle,stick,frames,free,speed,true,"coast")
                        if speed==3.39 then run(angle,stick,frames,free,speed,true,"steer") end
                        if free then run(angle,stick,frames,free,speed,true,"early") end
                    end
                end
                for _,frames in {63,66,67,70} do
                    -- Approach uphill as the shorter spin finishes and
                    -- from the other direction when the turn goes long.
                    local side=(frames<=66 and 1 or -1)*math.sign(angle)
                    run(angle,side,frames,free,speed,true)
                end
            end
            for _,stick in {-.7,.7} do run(angle,stick,30,free) end
        end
    end
    return {cases=count,assertions=checks,game_evidence=false}
end
function Tests.run() return suite(false) end
function Tests.slides() return suite(true) end
function Tests.hills() return suite(false,true) end
function Tests.grades() return suite(false,true,true) end
return Tests
