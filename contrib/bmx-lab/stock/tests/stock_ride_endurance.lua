local Fixture=require("./stock_ride_fixture")
local function run()
    local w=Fixture.new({warmup=true})
    local checks=0
    local function check(test,why)
        checks+=1
        if not test then w.dump();error(why,0) end
    end
    local function tick_until(fn,count)
        for _=1,count do w.tick();if fn() then return true end end
        return false
    end
    w.tick(80)
    w.callbacks.action("bmx_mount_pad")
    check(tick_until(function() return w.entry:status().phase=="riding" end,700),"mount failed")
    local start=w.now
    w.tick(4300)
    check(w.now-start>65000,"did not exercise long ride")
    check(w.entry:status().phase=="riding","a continuous follow ended too early")
    check(w.followed>=4200 and w.tx_acked>=4000 and w.posed>=4000,"follow, force or pose updates stalled")
    check(w.body and w.deadline and w.deadline>w.now,"the follow was lost")
    w.game_menu=true
    w.tick(315)
    check(not w.body and not w.deadline and w.stopped==1,"follow continued in the menu")
    -- The game cannot give a neutral controller report back while the menu owns it.
    check(w.handle and w.capture and w.capture.debt,"unobserved controller handback")
    w.game_menu=false
    check(tick_until(function() return w.released==1 and not w.handle and not w.capture end,450),"did not release after closing the menu")
    check(w.submitted==w.tx_acked and next(w.tx)==nil,"pending force at release")
    check(not w.body and not w.deadline and w.stopped==1,"unexpected automatic remount")
    w.callbacks.unload()
    return {cases=1,assertions=checks,commands=w.submitted,refreshes=w.followed,poses=w.posed}
end
return {run=run}
