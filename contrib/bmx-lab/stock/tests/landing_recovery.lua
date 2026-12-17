-- landing_recovery.py supplies the same frame, wheel and receipt constructors
-- as measured_landing_tests. All landing decisions come from the plugin.
function Tests.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function lift(contact)
        contact.samples[2].contact={status="clear"}
        contact.decoded.rays[2]={status="clear"}
    end
    -- Touch at 3, applied hop successor at 5. Simulate up to two extra
    -- supported steps, then a full 45-step flight as in the city recording.
    local function pair(mode,delay,carry)
        cases+=1
        local f=fixture()
        local takeoff=5+delay
        for i=0,takeoff+49 do
            local air=i==1 or i==2 or i>=takeoff and i<takeoff+45
            local frame,contact,proofs=f:at(i,air and .2 or 0)
            local p=proofs.applied_successors[1]
            if i==5 then
                p.request.hop_applied=mode~="bounce"
                if mode=="late" then
                    p.request.time-=H
                    p.request.serial="102"
                    p.receipt.requested_serial="102"
                    p.receipt.produced_serial="103"
                end
            end
            if mode=="one tyre" and i==4 then lift(contact) end
            if mode=="lost witness" and i==5 then proofs.applied_successors={} end
            if i==4 or carry and i==takeoff+4 then
                check(f.score:observe(frame,p.receipt),mode.." catch confirmed")
            end
            local result=f.producer:step(frame,contact,proofs)
            if i==2 or carry and i==takeoff+2 then
                local presentation=f:catch(frame)
                presentation.accepted_sequence=tostring(1000+i)
                presentation.authored_events[1].accepted_sequence=presentation.accepted_sequence
                check(result.accepting_catches and f.score:queue(frame,presentation),mode.." catch in air")
            end
            if i==takeoff then check(result.accepting_catches==carry,mode.." fresh air state") end
            if result.landed then
                local ok=f.score:land(frame,result.quality)
                if carry then
                    check(ok and i==takeoff+49,mode.." must bank only at final settlement")
                    local view=f.score:view()
                    check(view.banked_total==525 and view.landed_combos==1 and view.last_closed.tricks==2,
                        mode.." two confirmed barspins bank together")
                else
                    check(not ok and f.score:view().banked_total==0,mode.." invalid transfer credited")
                end
                return
            end
        end
        error(mode.." no landing decision")
    end
    for delay=0,2 do pair("applied +"..delay,delay,true) end
    for _,mode in ipairs({"bounce","late","one tyre","lost witness"}) do pair(mode,0,false) end

    local function skid(mode,expected)
        cases+=1
        local f=fixture()
        for i=0,40 do
            local speed=math.max(.2,2-.08*(i-3))
            if mode=="constant" then speed=.11 end
            if mode=="too fast" then speed=3.1 end
            if mode=="timeout" then speed=2*.97^i end
            local velocity={speed,0,0}
            if i>=23 and expected then velocity={0,0,mode=="quiet" and 0 or mode=="forward" and 1 or -1} end
            local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0,
                {tangent=velocity,angular={0,mode=="tumbling" and 3.1 or 0,0}})
            if mode=="one tyre" and i==3 then lift(contact) end
            if mode=="lost witness" and i==11 then proofs.applied_successors={} end
            local result=f.producer:step(frame,contact,proofs)
            if result.landed then
                if expected then
                    local q=result.quality
                    check(i==27 and q.qualified and q.settled_samples==5 and math.abs(q.settled_seconds-4*H)<1e-6,
                        mode.." skid supplied settlement samples")
                else
                    check(not result.quality.available,mode.." unsafe landing qualified")
                    if mode=="timeout" then check(result.issue=="landing_settle_window_expired","skid reset deadline") end
                end
                return
            end
        end
        error(mode.." no landing decision")
    end
    for _,mode in ipairs({"forward","backward","quiet"}) do skid(mode,true) end
    for _,mode in ipairs({"constant","too fast","timeout","one tyre","lost witness","tumbling"}) do skid(mode,false) end
    return {cases=cases,assertions=n,native_actions=0,game_evidence=false}
end
return table.freeze(Tests)
