-- The runner supplies the measured_landing_tests constructors. The ride
-- fixture below applies real pedal, trick, tyre and score modules.
local Ride=require("./ride_score_wiring_tests")
function Tests.run()
    local n,cases=0,0
    local function check(ok,why) n+=1;assert(ok,why) end

    local function pair(speed,turn,side,second)
        cases+=1
        local label=string.format("%.1f m/s %.2f turn %d %d",speed,turn,side,second)
        local f=Ride.fixture({integrated_body=true,speed=speed})
        for _=1,8 do f.tick() end
        local whip={lt=true,rt=true,deg=side==1 and 90 or 270}
        local bar=side==1 and {rb=true,deg=180} or "bar"
        local first,last,bank,shown
        for i=1,135 do
            f.pad.left_x=i<=41 and side*turn or i>=50 and i<=89 and second*turn or 0
            local row=f.tick(nil,i>=8 and i<=13 and whip or i>=56 and i<=61 and bar or nil,i==1 or i==46)
            check(not row.stop_requested and not row.mod_score.stopped,label.." ride stopped")
            if i==48 or i==49 then
                check(f.last_contact.grounded and f.last_landing.phase=="settling",label.." missing pivot")
                first=row.air_tricks.last_flight
            elseif i==50 then
                check(not f.last_contact.grounded and f.last_landing.accepting_catches,label.." missed second flight")
            end
            if i<95 then check(row.mod_score.banked_total==0,label.." credited in the air") end
            if row.mod_score.banked_total>0 and not bank then
                bank=i
                local q=f.last_landing.quality
                check(f.last_landing.landed and q.qualified and q.settled_seconds>=.06 and q.settled_samples>=4,
                    label.." missing settled ride-out")
            end
            if row.trick_notice and row.trick_notice:find(" + ",1,true) then shown=row.trick_notice end
            last=row.air_tricks.last_flight
        end
        local score=f.latest.mod_score
        local dir=side==1 and "Right" or "Left"
        check(first.number==1 and last.number==2 and first.tricks[1].outcome=="caught"
            and last.tricks[1].outcome=="caught",label.." missed catches")
        check(first.spin_degrees*side>35 and last.spin_degrees*second>35,label.." wrong heading")
        check(bank and score.banked_total==1320 and score.landed_combos==1
            and score.last_closed.tricks==2,label.." both catches should bank together")
        check(shown=="Tailwhip "..dir.." + Barspin "..dir,label.." missing names")
        f.ride:stop("done")
    end
    for _,side in ipairs({1,-1}) do
        pair(2,.7,side,-side)
        pair(2,.7,side,side)
        pair(.5,.7,side,-side)
        pair(2,.52,side,-side)
    end

    -- Touch on step 3. An applied wheel hop requested at 3 has its
    -- immediate successor at 5. Additional compression can delay release.
    local function link(mode,delay,transfer,bank)
        cases+=1
        local f=fixture()
        local takeoff=5+delay
        for i=0,takeoff+54 do
            local flying=i==1 or i==2 or i>=takeoff and i<takeoff+45
            local speed=2*.9^(i-3)
            if mode=="coast" then speed=2 end
            if mode=="accelerate" then speed=2+.2*(i-3) end
            if mode=="too fast" then speed=4.1 end
            local skid=i>=3 and i<takeoff
            local lateral=skid and speed or 0
            if mode=="unsafe finish" and i>=takeoff+45 then lateral=4 end
            local tangent={lateral,0,lateral==0 and 2 or 0}
            local angular={0,0,0}
            if i==4 then
                if mode=="aligned" then tangent={0,0,2} end
                if mode=="fast alignment" then tangent={0,0,4} end
                if mode=="spinning" then tangent={0,0,2};angular={0,3.1,0} end
            end
            local frame,contact,proofs=f:at(i,flying and .2 or 0,0,{tangent=tangent,angular=angular})
            local p=proofs.applied_successors[1]
            if mode=="one tyre" and i==4 then
                contact.samples[1].contact={status="clear"}
                contact.decoded.rays[1]={status="clear"}
            end
            if i==5 then
                p.request.hop_applied=mode~="bounce"
                if mode=="late" then
                    p.request.time-=H
                    p.request.serial="102"
                    p.receipt.requested_serial="102"
                    p.receipt.produced_serial="103"
                elseif mode=="missing" then proofs.applied_successors={} end
            end
            if i==4 and f.score:view().active then check(f.score:observe(frame,p.receipt),mode.." proof") end
            local result=f.producer:step(frame,contact,proofs)
            if i==2 then check(result.accepting_catches and f.score:queue(frame,f:catch(frame)),mode.." queue") end
            -- An already rejected landing may allow new catches without
            -- carrying points from the rejected flight.
            if i==takeoff then
                check((result.accepting_catches and f.score:view().active)==transfer,mode.." re-hop decision")
            end
            if result.landed and f.score:view().active then
                local ok=f.score:land(frame,result.quality)
                check(ok==bank,mode.." wrong landing verdict")
                if bank then check(i==takeoff+49,mode.." expected five final ground samples") end
            end
            if i<takeoff+49 then check(f.score:view().banked_total==0,mode.." premature score") end
        end
        check(f.score:view().banked_total==(bank and 300 or 0),mode.." wrong total")
    end
    for delay=0,2 do link("compression "..delay,delay,true,true) end
    for _,mode in ipairs({"coast","accelerate","too fast","bounce","one tyre","late","missing"}) do
        link(mode,0,false,false)
    end
    link("aligned",0,true,true)
    link("fast alignment",0,false,false)
    link("spinning",0,false,false)
    link("expired proof",3,false,false)
    link("unsafe finish",0,true,false)
    return {cases=cases,assertions=n,native_actions=0,game_evidence=false}
end
return table.freeze(Tests)
