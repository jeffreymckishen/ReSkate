-- The flight adapter and flip can finish on exactly the same accepted step.
function Tests.run()
    local cases,assertions=0,0
    local function check(result,detail)
        assertions+=1
        assert(result,detail)
    end
    for _,channel in ipairs({"frontflip","backflip"}) do
        for _,test in ipairs({"pair","triple","alone","missing","invalid","interrupted","unqualified","spoof"}) do
            cases+=1
            local f=fixture()
            local frame=f:at(0)
            local names=test=="pair" and {"barspin"} or test=="triple" and {"barspin","tailwhip"} or {}
            if test=="spoof" then names={channel} end
            local p=f:presentation(frame,"1",names)
            if test=="alone" then p.authored_events=nil end
            local accepted,reason=f.score:queue(frame,p,test=="invalid" and "spin" or channel)
            if test=="invalid" or test=="spoof" then
                check(not accepted and reason==(test=="invalid" and "invalid_flip" or "invalid_catch_event"),test)
                check(not f.score:view().active and f.score:view().banked_total==0,"malformed batch rejected")
                continue
            end
            check(accepted and f.score:view().tricks==1+#names,"single accepted batch")
            check(not f.score:queue(frame,p,channel) and f.score:view().tricks==1+#names,"duplicate completion refused")
            check(f.score:view().eligible_pending_score==0 and f.score:view().banked_total==0,"no predicted credit")
            if test~="missing" then
                check(f.score:observe(f:at(2),f:receipt(0,"1")),"observed")
                check(f.score:view().observed_command_tricks==1+#names,"one receipt for whole batch")
            end
            if test=="interrupted" then f.score:cancel("rider crashed") end
            local landing=f:at(7)
            local ok,closed=f.score:land(landing,test=="unqualified" and {available=false} or f:quality(landing))
            if test=="missing" or test=="interrupted" or test=="unqualified" then
                check(not ok and f.score:view().banked_total==0,"unconfirmed landing or flip")
            else
                local base=test=="pair" and 500 or test=="triple" and 850 or 300
                check(ok and closed.points==base and closed.rows[#names+1].channel==channel,"landed batch")
                check(not f.score:land(landing,f:quality(landing)) and f.score:view().landed_combos==1,"no double bank")
            end
        end
    end
    return {cases=cases,assertions=assertions,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
