-- The constructors come from measured_landing_tests.lua, as in landing_recovery.lua.
function Tests.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    -- The hop leaves a flat deck, then the trailing tyre touches the same
    -- surface 45 ticks later. The lower landing is beyond the settle timeout.
    local function clear(c,wheel)
        c.decoded.rays[wheel]={status="clear"}
        c.samples[wheel].contact={status="clear"}
    end
    local function plane(c,wheel,height,bank)
        local ray,s=c.decoded.rays[wheel],c.samples[wheel]
        ray.position[2]=height
        if bank then
            ray.normal={.2,math.sqrt(.96),0}
            s.contact.normal=ray.normal
        end
        s.separation=M.dot(M.sub(s.wheel_center,ray.position),ray.normal)-G.wheel_radius
    end
    local function deck(mode,duration,carry)
        cases+=1
        local f=fixture()
        local touch=mode=="early" and 15 or mode=="late" and 60 or 46
        local release=touch+duration
        local landing=release+(mode=="no new flight" and 1 or 45)
        local repeated=mode=="repeat" and release+12 or nil
        local normal=mode=="normal landing"
        local second=carry and mode~="no new flight"
        local function guard(ok,reason) check(ok,"deck "..mode.." "..reason) end
        for i=0,landing+4 do
            local on_lip=(i>=touch and i<release) or i==repeated
            local air=i>0 and not on_lip and i<landing
            local vy=i==1 and 3.4 or on_lip and -1.2 or i>=release and air and -2 or 0
            if mode=="rebound" and i==release then vy=1 end
            if mode=="fast contact" and on_lip then vy=-2.1 end
            if mode=="hard landing" and i==landing then vy=-8 end
            local moving=mode=="moving deck" and on_lip or mode=="moving launch" and i==1
            local vz=on_lip and (mode=="backward" and -2 or mode=="slow" and .8) or 2
            local height=i>=landing and -9 or air and .2 or on_lip and mode=="other deck" and .04 or 0
            local frame,c,proofs=f:at(i,height,0,{tangent={0,vy,vz},surface=moving and {0,0,.2} or nil})
            local p=proofs.applied_successors[1]
            if i==1 then
                p.request.hop_applied=mode~="no hop"
                if mode=="late witness" then
                    p.request.time-=H
                    p.request.serial="98"
                    p.receipt.requested_serial="98"
                    p.receipt.produced_serial="99"
                end
                if mode=="missing deck" then clear(c,2) end
                if mode=="bank launch" then plane(c,2,0,true) end
            elseif on_lip and not normal and mode~="two wheels" then
                if mode=="front ray hit" then plane(c,1,-.2,false) else clear(c,1) end
                plane(c,2,height,mode=="bank")
                if mode=="manual" then p.request.manual_wheel=2 end
            elseif i>=landing then
                for w=1,2 do plane(c,w,-9,false) end
            elseif i>=release then
                clear(c,1)
                if i~=release or mode~="rear ray hit" then clear(c,2) end
            end
            if i==release and mode=="manual on release" then p.request.manual_wheel=2 end
            if i==release and mode=="new hop" then p.request.hop_applied=true end
            local supported=false
            for _,s in ipairs(c.samples) do
                supported=supported or Forces.eligible_support(frame.body,s,.005,.10)
            end
            assert(supported==(not air),mode.." fixture support "..i)
            c.grounded,c.support.grounded=supported,supported
            if i==touch and mode=="missing touch proof" or i==release and mode=="missing release proof" then
                proofs.applied_successors={}
            end
            if i==12 or second and i==release+10 then
                guard(f.score:observe(frame,p.receipt),"confirm catch")
            end
            local result=f.producer:step(frame,c,proofs)
            if i==10 or second and i==release+8 then
                local view=f:catch(frame)
                view.accepted_sequence=tostring(1000+i)
                view.authored_events[1].accepted_sequence=view.accepted_sequence
                guard(result.accepting_catches and f.score:queue(frame,view),"airborne catch "..i)
            end
            if on_lip then guard(not result.accepting_catches,"caught on support") end
            if i==release then
                guard(result.accepting_catches==carry,"release state "..result.phase.." "..result.issue)
            end
            if repeated and i==repeated+1 then guard(not result.accepting_catches,"second bridge") end
            if result.landed then
                local bank=f.score:land(frame,result.quality)
                local score=f.score:view()
                if normal or second and mode~="hard landing" and not repeated then
                    guard(bank and i==(normal and touch+4 or landing+4),"bank tick "..i.." "..result.issue)
                    guard(score.landed_combos==1 and score.banked_total==(normal and 300 or 525),"wrong total")
                    guard(result.quality.settled_samples==5 and result.quality.closing_normal_speed==(normal and 1.2 or 0),
                        "reused lip measurements")
                else
                    guard(not bank and score.banked_total==0 and not score.active,"invalid transfer banked")
                    if mode=="no new flight" then
                        guard(i==landing and result.issue=="measured_air_interval_too_short","shared air samples")
                    elseif mode=="hard landing" then
                        guard(i==landing and result.quality.cause=="hard_impact","missed hard impact")
                    elseif mode=="missing touch proof" or mode=="missing release proof" then
                        guard(i==(mode=="missing touch proof" and touch or release)
                            and result.issue=="current_applied_successor_unavailable","missing witness")
                    else
                        guard(result.issue=="landing_settle_window_expired","wrong rejection "..result.issue)
                    end
                end
                return
            end
        end
        error("deck "..mode.." no decision")
    end
    deck("single",1,true)
    deck("short",6,true)
    deck("repeat",1,true)
    deck("hard landing",1,true)
    deck("no new flight",1,true)
    deck("normal landing",5,false)
    deck("sustained",18,false)
    for _,mode in {"missing touch proof","missing release proof","moving launch","moving deck","manual",
        "no hop","late witness","missing deck","bank","other deck","rebound","rear ray hit",
        "backward","slow","fast contact","early","late","two wheels",
        "bank launch","manual on release","new hop","front ray hit"} do
        deck(mode,1,false)
    end
    return {cases=cases,assertions=n,native_actions=0,game_evidence=false}
end
return table.freeze(Tests)
