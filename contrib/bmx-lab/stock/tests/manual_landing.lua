-- The runner supplies the measured_landing_tests fixture above this suite.
local Ride=require("./ride_score_wiring_tests")

function Tests.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end

    -- Real mapping, forces, two-step integration, measured contact, catch,
    -- landing and both mod ledgers on the fixture's flat plane.
    local function barspin(i,direction)
        return i>=8 and i<=12 and "bar" or i>=30 and i<=122 and direction*.59 or nil
    end
    for _,free in ipairs({false,true}) do
        for _,direction in ipairs({-1,1}) do
            local f=Ride.fixture({integrated_body=true,speed=4,free=free})
            local name=direction==-1 and "Manual" or "Nose Manual"
            local label=(free and "free " or "assisted ")..name
            cases+=1
            for _=1,8 do f.tick() end
            local row,bank,shown
            for i=1,190 do
                row=f.tick(nil,barspin(i,direction),i==1)
                check(not row.stop_requested,label.." stopped at "..i.." "..tostring(row.stop_reason))
                if row.mod_score.banked_total>0 and not bank then
                    bank=i
                    local samples=f.last_contact.samples
                    local lifted=direction==-1 and 1 or 2
                    local body=f.last_frame.body
                    check(not Forces.eligible_support(body,samples[lifted],.005,.10)
                        and Forces.eligible_support(body,samples[3-lifted],.005,.10),label.." bank on wrong support")
                    check(f.last_landing.quality.settled_seconds>=.10,label.." premature bank")
                end
                if row.held_score.active and not shown then
                    shown=i
                    check(row.held_score.kind_name==name,label.." incorrect manual")
                end
            end
            local flight=row.air_tricks.last_flight
            check(flight.land_manual==1 and #flight.tricks==1 and flight.tricks[1].outcome=="caught"
                and flight.tricks[1].name=="Barspin Left",label.." missing catch or manual")
            check(bank and shown and bank<shown,label.." air points must settle before the manual shows")
            check(row.mod_score.landed_combos==1 and row.mod_score.banked_total==300
                and not row.mod_score.native_score,label.." air score")
            check(row.held_score.banked_count==1 and row.held_score.banked_total>0
                and not row.held_score.native_score,label.." held score")
            f.ride:stop("done")
        end
    end

    -- Lose a pending catch on a measured speed drop during the settle.
    cases+=1 do
        local f=Ride.fixture({integrated_body=true,speed=6})
        for _=1,8 do f.tick() end
        local row
        for i=1,54 do
            row=f.tick(nil,barspin(i,-1),i==1)
        end
        check(row.mod_score.active and f.last_landing.phase=="settling","pending at impact")
        f.body_model.linear_velocity={0,0,0}
        row=f.tick(nil,-.59)
        local closed=row.mod_score.last_closed
        check(row.mod_score.stopped and closed and closed.outcome=="lost" and closed.reason=="rider crashed"
            and row.mod_score.banked_total==0,"crash loses the pending trick")
        f.ride:stop("done")
    end

    -- Run a caught barspin against controlled contacts, changing one gate
    -- at a time. Wheels are 1 front and 2 rear, as in Ride.
    local function contact_case(name,wheel,mode,expected,trace)
        cases+=1
        local f=fixture()
        local decision
        for i=0,45 do
            local side=mode=="sideways" and i>=3
            local code=trace and i>=3 and string.sub(trace,2*i-5,2*i-4)
            local frame,contact,proofs=f:at(i,(i==1 or i==2 or code and code:sub(1,1)=="-") and .2 or 0,0,
                {tangent=side and {2,0,0} or {0,0,2}})
            local p=proofs.applied_successors[1]
            if i==4 then check(f.score:observe(frame,p.receipt),name.." observed command") end
            if code then
                -- The captured trace is rear-first. Mirror both the measured
                -- support and applied command for the nose manual.
                local tyres,command=code:sub(1,1),code:sub(2,2)
                if tyres=="R" or tyres=="F" then
                    local lifted=tyres=="R" and 3-wheel or wheel
                    contact.samples[lifted].contact={status="clear"}
                    contact.decoded.rays[lifted]={status="clear"}
                end
                if command=="2" then p.request.manual_wheel=wheel end
            elseif i>=3 then
                local support=wheel
                if mode=="alternate" and i%2==1 then support=3-wheel end
                if mode~="both" and not (mode=="return" and i>=8) then
                    contact.samples[3-support].contact={status="clear"}
                    contact.decoded.rays[3-support]={status="clear"}
                end
                if mode~="uncommanded" and not (mode=="tap" and i>7) then
                    p.request.manual_wheel=mode=="wrong" and 3-support or support
                end
                if mode=="stale" and i>=5 then
                    p.request.time-=H
                    p.request.serial=tostring(100+i-3)
                    p.receipt.requested_serial=p.request.serial
                    p.receipt.produced_serial=tostring(100+i-2)
                elseif mode=="missing" and i==6 then
                    proofs.applied_successors={}
                elseif mode=="actor" and i==6 then
                    contact.decoded.query.local_actor_excluded=false
                elseif mode=="invalid" and i==6 then
                    contact.samples[support].contact.status="clear"
                end
            end
            local result=f.producer:step(frame,contact,proofs)
            if i==2 then check(result.accepting_catches and f.score:queue(frame,f:catch(frame)),name.." authored catch") end
            if result.landed then
                local ok,why=f.score:land(frame,result.quality)
                if expected then
                    check(ok and i==expected and f.score:view().banked_total==300,name.." at tick "..i.." "..result.issue)
                else
                    check(not ok and why=="landing_quality_unavailable" and f.score:view().banked_total==0,
                        name.." unexpected score at tick "..i)
                    if trace then
                        check(result.issue=="landing_settle_window_expired",name.." unexpected rejection "..result.issue)
                    end
                end
                decision=i
                break
            end
        end
        check(decision,name.." missing decision")
    end
    contact_case("ordinary landing",1,"both",7)
    -- results021/diag-one.json. The balancing tyre stays down through
    -- four two-wheel samples. The other tyre comes back up at tick 13.
    local live="R0R0R2R2R2R2B2B2B2B2R2R2-2-2-0-0-0F0F0F0F0F0F0F0F0F0F0B0R2R2R2R2"
    for wheel=1,2 do
        contact_case("live touchdown "..wheel,wheel,"trace",13,live)
        contact_case("support interrupted "..wheel,wheel,"trace",nil,(live:gsub("B2B2B2B2","B2F2B2B2")))
        contact_case("stick released "..wheel,wheel,"trace",nil,(live:gsub("B2B2B2B2","B2B0B2B2")))
        -- Count actual elapsed time, including float rounding in native_seconds.
        contact_case("held",wheel,"held",3+math.ceil(.10/H))
        contact_case("reset on return to two wheels",wheel,"return",12)
        for _,mode in ipairs({"wrong","uncommanded","tap","alternate","sideways","stale","missing","actor","invalid"}) do
            contact_case(mode,wheel,mode)
        end
    end
    return {cases=cases,assertions=n,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
