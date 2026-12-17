-- Replay a one-hander into the opposite barspin through the production
-- controller mapper, delayed forces, trick adapter, landing check and HUD.
local Ride=require("./ride_score_wiring_tests")
local Tests={}

function Tests.run()
    local cases,n=0,0
    local function run(speed,mirror,at,mode)
        cases+=1
        local label=string.format("%d m/s %s frame %d %s",speed,mirror and "right" or "left",at,mode or "link")
        local function check(ok,why) n+=1;assert(ok,label.." "..why) end
        local f=Ride.fixture({integrated_body=true,speed=speed})
        for _=1,8 do f.tick() end
        local hand=mirror and {deg=90,rb=true} or "hand"
        local bar=mirror and "bar" or {deg=180,rb=true}
        if mode=="stick alone" then bar="back" end
        if mode=="bumper alone" then bar={lb=mirror,rb=not mirror} end
        local hand_end=mode=="hand still out" and 14 or 9
        local bar_end=mode=="short tap" and at or at+6
        local row
        for i=1,70 do
            local pick=i>=4 and i<=hand_end and hand or i>=at and i<=bar_end and bar or nil
            row=f.tick(nil,pick,i==1)
            check(not row.stop_requested and not row.mod_score.stopped,"ride or scoring stopped")
        end
        local flight=row.air_tricks.last_flight
        local score=row.mod_score
        check(flight and flight.number==1 and flight.tricks[1].outcome=="done","hand must recover")
        check(flight.tricks[1].id==(mirror and 42 or 36),"wrong hand")
        check(score.landed_combos==1 and not score.active,"one settled landing")
        if not mode and at>=15 and at<=25 then
            local second=flight.tricks[2]
            check(#flight.tricks==2 and second.id==(mirror and 34 or 44) and second.outcome=="caught","bar catch")
            check(flight.busy==0 and flight.too_late==0,"clean link")
            check(math.abs(second.at*60-(at==25 and 24 or 20))<.001,"bar started before recovery or drifted")
            check(score.banked_total==720 and #f.sdk.additions==2,"two scored moves")
        else
            check(#flight.tricks==1 and score.banked_total==150 and #f.sdk.additions==1,"unearned second move")
            if at==26 then check(flight.too_late==1,"late pick")
            elseif mode=="stick alone" then check(flight.no_modifier==1,"missing bumper")
            elseif mode~="bumper alone" then check(flight.busy==1,"busy pick") end
        end
        f.ride:stop("done")
    end
    for _,mirror in ipairs({false,true}) do
        for _,speed in ipairs({0,4,7}) do
            for _,at in ipairs({14,15,16,17,25,26}) do run(speed,mirror,at) end
        end
        for _,mode in ipairs({"hand still out","short tap","stick alone","bumper alone"}) do
            run(0,mirror,15,mode)
        end
    end
    return {cases=cases,assertions=n,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
