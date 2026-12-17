-- Test actual delayed wheel forces and landing results without a game.
local Ride=require("./ride_score_wiring_tests")
local M=require("./force_math")
local Tests={}
function Tests.run()
    local cases,n=0,0
    local function check(ok,message)
        n+=1
        assert(ok,message)
    end
    local function start(speed)
        cases+=1
        local f=Ride.fixture({integrated_body=true,speed=speed})
        for _=1,8 do f.tick() end
        return f
    end
    local function quarter(speed,side)
        local f=start(speed)
        local label=tostring(speed).." m/s "..side
        local whip={deg=side>0 and 90 or 270,lt=true,rt=true}
        local touchdown,verdict,notice,loss,peak=nil,nil,nil,0,0
        local row
        for i=1,185 do
            f.pad.left_x=i<=41 and side*.70 or 0
            row=f.tick(nil,i>=8 and i<=13 and whip or nil,i==1)
            check(not row.stop_requested and not row.mod_score.stopped,label.." unexpected stop")
            if i>20 and f.last_contact.grounded and not touchdown then touchdown=i end
            if touchdown and i<=touchdown+38 then
                local up=M.turn(f.last_frame.body.orientation,{0,1,0})
                peak=math.max(peak,math.deg(math.acos(math.clamp(up[2],-1,1))))
                if not f.last_contact.grounded then loss+=1 end
            end
            if row.landing_notice then notice=row.landing_notice end
            if not verdict and row.mod_score.landed_combos>0 then
                verdict=i
                local q=f.last_landing.quality
                check(f.last_landing.landed and q.qualified and q.settled_samples>=4
                    and q.settled_seconds>=.06 and q.grounded,label.." unqualified credit")
                check(not q.heading_available or math.abs(q.heading_cos)>=math.cos(math.rad(35)),
                    label.." banked before tyre alignment")
            end
        end
        local flight=row.air_tricks.last_flight
        check(flight and math.abs(flight.spin_degrees-side*90)<4 and flight.tricks[1].outcome=="caught",
            label.." wrong move")
        check(not row.trick_notice and not row.landing_notice,label.." stale readout")
        if speed<=3.8 then
            check(verdict and touchdown and verdict-touchdown>=4 and verdict-touchdown<=36
                and not notice and row.mod_score.banked_total==525,label.." controlled slide lost")
            check(peak<20 and loss==0,label.." peak tilt "..peak)
        else
            check(not verdict and row.mod_score.banked_total==0 and notice=="No score - sideways landing",
                label.." unsafe slide credited or not explained")
        end
        if speed==3.5 then print(label,"peak tilt",peak,"frames to settle",verdict-touchdown) end
        f.ride:stop("done")
    end
    for _,side in ipairs({-1,1}) do
        for i=25,40 do quarter(i/10,side) end
        quarter(4.3,side)
        quarter(5,side)
        local f=start(0)
        local shown,expired=false,false
        local first=side==1 and "Barspin Right" or "Barspin Left"
        local second=side==1 and "Barspin Left" or "Barspin Right"
        local right={deg=180,rb=true}
        for i=1,185 do
            local pick=i>=8 and i<=13 and (side==1 and right or "bar")
                or i>=56 and i<=61 and (side==1 and "bar" or right) or nil
            local row=f.tick(nil,pick,i==1 or i==46)
            if row.trick_notice==first.." + "..second then shown=true end
            if shown and row.trick_notice==nil then expired=true end
        end
        check(shown and expired and f.latest.mod_score.banked_total==525,"linked name and timed expiry")
        for i=1,70 do f.tick(nil,i>=8 and i<=13 and "bar" or nil,i==1) end
        check(f.latest.trick_notice=="Barspin Left","previous names must not leak into the next combo")
        f.ride:stop("done")
    end
    return {cases=cases,assertions=n,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
