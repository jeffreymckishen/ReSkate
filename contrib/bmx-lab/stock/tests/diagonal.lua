-- One continuous push can reach the side through a forward diagonal.
-- Compare it with a direct push and with a stick already held or spent.
local Ride=require("./ride_score_wiring_tests")
local Tests={}

function Tests.run()
    local cases,n,failed=0,0,0
    local function run(label,mirror,buttons,angle_at,id,points,missing)
        cases+=1
        local f=Ride.fixture({integrated_body=true,speed=4})
        local row
        for i=-24,70 do
            local a=angle_at(i)
            local pick
            if a then
                pick=table.clone(buttons)
                pick.deg=mirror and 360-a or a
            end
            row=f.tick(nil,pick,i==1)
            n+=1
            assert(not row.stop_requested and not row.mod_score.stopped,label.." ride or scoring stopped")
        end
        local flight=row.air_tricks.last_flight
        local counts=f.mapping:status().trick_counts
        local score=row.mod_score
        local expected=id and 1 or 0
        local actual=flight and flight.tricks[1] and flight.tricks[1].id
        -- A second press blocked as busy must still fail the jitter checks.
        n+=1
        if not (flight and flight.number==1 and flight.busy==0 and #flight.tricks==expected
            and actual==id and counts.fired==expected+(missing or 0) and counts.committed==expected
            and counts.no_modifier==(missing or 0) and #f.sdk.additions==expected
            and not score.active and score.banked_total==points) then
            failed+=1
            print(label,mirror and "left" or "right","id",actual,"points",score.banked_total,
                "opened",counts.fired,"committed",counts.committed,"missing",counts.no_modifier)
        end
        f.ride:stop("done")
    end
    local function flick(first,last)
        return function(i)
            if i>=7 and i<=14 then return i==7 and first or last end
        end
    end
    local function jitter(start,first,last)
        return function(i)
            if i>=start and i<=18 then return (i<=10 or i%2==0) and first or last end
        end
    end
    for _,mirror in ipairs({false,true}) do
        local rb={rb=true}
        local function curve(label,buttons,id,points)
            run(label.." direct",mirror,buttons,flick(70,70),id,points)
            for _,a in ipairs({60,66,68,70,75,76}) do
                local picks=a>=67.5
                run(label.." 65 to "..a,mirror,buttons,flick(65,a),picks and id or nil,picks and points or 0)
            end
        end
        curve("hand",rb,42,150)
        curve("whip",{lt=true,rt=true},mirror and 56 or 52,525)
        curve("invert",{lb=true,rb=true},22,300)
        curve("foot",{lt=true},66,150)
        run("spent forward edge",mirror,rb,jitter(7,70,65),42,150)
        run("spent rear edge",mirror,rb,jitter(7,110,115),42,150)
        run("held forward edge",mirror,rb,jitter(-16,65,70),nil,0)
        run("held rear edge",mirror,rb,jitter(-16,110,115),nil,0)
        run("stick alone",mirror,{},flick(70,70),nil,0,1)
        -- The rear edge is 112.5 degrees. Crossing it by more than 8
        -- degrees on purpose must still switch slots without recentering.
        run("roll",mirror,rb,function(i)
            if i>=-16 and i<=18 then return i<7 and 110 or 121 end
        end,44,300)
    end
    assert(failed==0,failed.." of "..cases.." diagonal cases failed")
    return {cases=cases,assertions=n,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
