-- Exercise the shipping mapper, delayed physics, contact, scoring and
-- score-line modules on flat ground. No fabricated trick or landing events.
local Ride=require("./ride_score_wiring_tests")
local Tests={}

function Tests.run()
    local n,cases=0,0
    local function check(ok,why)
        n+=1
        assert(ok,why)
    end
    local function start(speed)
        cases+=1
        local f=Ride.fixture({integrated_body=true,speed=speed or 0})
        for _=1,8 do f.tick() end
        return f
    end
    local function step(f,selection,press)
        local row=f.tick(nil,selection,press)
        check(not row.stop_requested and not row.mod_score.stopped,
            "ride or scoring stopped at "..f.frames..": "..tostring(row.mod_score_issue))
        return row
    end
    local function scored(f,total,base,channels)
        local view=f.latest.mod_score
        local closed=view.last_closed
        check(not view.active and not view.native_score and view.landed_combos==1
            and view.banked_total==total,"expected "..total..", got "..view.banked_total..
            " ("..tostring(f.latest.mod_score_issue)..")")
        check(closed and closed.outcome=="landed" and closed.score==total
            and closed.points==base and closed.tricks==#channels,"banked combo breakdown")
        local line=f.hud_latest
        check(line and not line.closed and line.line==base/10 and #line.tricks==#channels
            and #f.sdk.additions==#channels,"score HUD must publish each catch exactly once")
        local counts={}
        for i,r in ipairs(closed.rows) do
            check(r.state=="force_applied_observed" and line.tricks[i]==r.name
                and f.sdk.additions[i].name==r.name,"confirmed HUD name for "..r.channel)
            counts[r.channel]=(counts[r.channel] or 0)+1
            if r.channel=="frontflip" or r.channel=="backflip" then
                check(r.name==(r.channel=="frontflip" and "Frontflip" or "Backflip"),"flip label")
            end
        end
        for _,name in ipairs(channels) do
            check((counts[name] or 0)>0,"missing "..name)
            counts[name]-=1
        end
    end

    local right={deg=180,rb=true}
    local whip={deg=90,lt=true,rt=true}
    local function jump(pitch,pick,turn,caption,total,base,channels)
        local f=start(turn and 2 or 0)
        local flip=pitch==1 and "Frontflip" or pitch==-1 and "Backflip" or nil
        local row,landed,shown,angled
        for i=1,160 do
            f.pad.left_y=i<=25 and pitch or 0
            f.pad.left_x=turn and i<=41 and .70 or 0
            row=step(f,i>=8 and i<=13 and pick or nil,i==1)
            if row.mod_score.banked_total>0 and not landed then
                landed=i
                check(f.last_contact.grounded and f.last_landing.landed
                    and f.last_landing.quality.qualified,"score requires a measured landing")
            end
            if row.trick_notice==caption and (not flip or row.spin_notice==flip) then shown=true end
            if turn and row.spin_notice and row.trick_notice==caption then angled=true end
        end
        local flight=row.air_tricks.last_flight
        check(flight and flight.number==1 and flight.flip==flip,"flip recognition")
        check(shown and not row.trick_notice and not row.spin_notice,"readable, temporary name for "..(caption or flip))
        if turn then
            check(angled and flight.spin_degrees and math.abs(flight.spin_degrees-90)<3,
                "rolling quarter-turn with a named catch")
        end
        scored(f,total,base,channels)
        f.ride:stop("done")
    end
    jump(1,nil,false,nil,450,300,{"frontflip"})
    jump(-1,nil,false,nil,450,300,{"backflip"})
    jump(1,"bar",false,"Barspin Left",1200,500,{"frontflip","barspin"})
    jump(-1,whip,false,"Tailwhip Right",1560,650,{"backflip","tailwhip"})
    jump(0,"bar",false,"Barspin Left",300,200,{"barspin"})
    jump(0,whip,true,"Tailwhip Right",525,350,{"tailwhip"})

    jump(0,right,false,"Barspin Right",300,200,{"barspin"})
    jump(0,{deg=270,lt=true,rt=true},false,"Tailwhip Left",525,350,{"tailwhip"})
    jump(0,"crank",false,"Crankflip",300,200,{"crankflip"})
    jump(0,"hand",false,"One Hander Left",150,100,{"one_hander"})
    jump(0,{deg=90,rb=true},false,"One Hander Right",150,100,{"one_hander"})
    jump(0,"no_hand",false,"Suicide No Hander",300,200,{"no_hander"})
    jump(0,{deg=270,lt=true},false,"One Footer Left",150,100,{"one_footer"})
    jump(0,{deg=90,rt=true},false,"One Footer Right",150,100,{"one_footer"})
    jump(0,"invert",false,"Invert",300,200,{"invert"})
    jump(0,{deg=270,lb=true,rb=true},false,"Invert Left",300,200,{"invert"})

    -- A weaker pitch adjustment never completes a flip or opens a score line.
    for _,pitch in ipairs({-.65,.65}) do
        local f=start()
        for i=1,100 do
            f.pad.left_y=i<=25 and pitch or 0
            step(f,nil,i==1)
        end
        check(not f.latest.air_tricks.last_flight.flip and #f.sdk.additions==0
            and f.latest.mod_score.banked_total==0,"pitch adjustment earned a flip")
        f.ride:stop("done")
    end

    -- R3 just before touchdown leaves only two samples of support. Carry the
    -- first catch through the second hop and bank both on the final ride-out.
    for _,firstLeft in ipairs({true,false}) do
        local f=start()
        local lift,touch,flights={},{},{}
        local grounded=true
        for i=1,125 do
            local pick
            if i>=8 and i<=13 then pick=firstLeft and "bar" or right end
            if i>=56 and i<=61 then pick=firstLeft and right or "bar" end
            local row=step(f,pick,i==1 or i==46)
            if f.last_contact.grounded~=grounded then
                grounded=f.last_contact.grounded
                if grounded then
                    touch[#touch+1]=i
                    flights[#flights+1]=row.air_tricks.last_flight
                else lift[#lift+1]=i end
            end
            if #touch<2 then check(row.mod_score.banked_total==0,"premature first bank") end
        end
        check(#lift==2 and #touch==2 and lift[2]-touch[1]==2,"expected two contact samples")
        for i,flight in ipairs(flights) do
            local name=(i==1)==firstLeft and "Barspin Left" or "Barspin Right"
            check(flight.number==i and #flight.tricks==1 and flight.tricks[1].outcome=="caught"
                and flight.tricks[1].name==name,"expected "..name.." on hop "..i)
        end
        scored(f,525,350,{"barspin","barspin"})
        check(f.hud_latest.trick_ids[1]~=f.hud_latest.trick_ids[2],"repeated HUD identities")
        f.ride:stop("done")
    end
    -- Keep hopping past the 16-event capacity. The ledger must still bank
    -- its bounded combo and start a new one without a remount.
    do
        local f=start()
        for i=1,900 do
            local k=(i-1)%47
            local row=step(f,k>=8 and k<=13 and "bar" or nil,i==1 or (k==45 and i<810))
            if i==800 then
                check(row.mod_score.tricks==16 and row.mod_score.banked_total==0 and row.mod_score_issue=="combo_full",
                    "the seventeenth catch must leave the pending combo intact")
            end
        end
        local v=f.latest.mod_score
        check(v.banked_total==1110 and v.landed_combos==1 and v.last_closed.tricks==16,"bounded combo banks once")
        for i=1,90 do step(f,i>=8 and i<=13 and "bar" or nil,i==1) end
        check(f.latest.mod_score.banked_total==1410 and f.latest.mod_score.landed_combos==2,"next combo scores")
        f.ride:stop("done")
    end
    return {cases=cases,assertions=n,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
