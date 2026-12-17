-- One fresh VM per scenario. Supply the stock fixture with measured body
-- samples on a descent. The shipping plugin owns all contacts and commands.
local Fixture=require("./stock_ride_fixture")
local v=vector.create

local function run(mode)
    local w=Fixture.new()
    local checks=0
    local function check(ok,why)
        checks+=1
        if not ok then w.dump();error(mode..": "..why,0) end
    end
    -- Calls into the fixture run under pcall in the mod.
    local function expect(ok,why)
        if not ok then table.insert(w.violations,why) end
    end
    local skater,P=w.R.skater,w.R.world.physics
    local get,read,receipt,follow=skater.get,P.read,P.receipt,P.follow
    local path={}
    local paused,resumed,submissions,original_attachment
    local writes,attempts=0,0
    local function measured(sample)
        local step=path[tonumber(sample.serial)]
        if step then
            sample.position+=step.offset
            sample.velocity=step.velocity
        end
        return sample
    end
    function P.read(body) return measured(read(body)) end
    function P.receipt(body,id)
        local row=receipt(body,id)
        if row.successor then measured(row.successor) end
        return row
    end
    function skater.get()
        local row=get()
        if path[w.tick_n] then row.position+=path[w.tick_n].offset end
        return row
    end
    function skater.set_velocity(value,add)
        writes+=1
        local step=path[w.tick_n]
        expect(w.stopped==1 and not w.deadline and w.body,"velocity without suspending follow")
        expect(step and step.offset.y>.50 and step.offset.y<=1.25 and w.airborne,"reset outside landing window")
        local speed=step and step.velocity
        expect(speed and speed.y<0 and value==v(speed.x,math.max(speed.y,-1.7),speed.z) and add==false,
            "wrong velocity or additive impulse")
        paused,submissions=w.now,w.submitted
        if mode=="velocity" then return false,"velocity unavailable" end
        return true
    end
    function P.follow(body,attachment)
        original_attachment=original_attachment or attachment
        if paused and not resumed then
            attempts+=1
            expect(w.now>paused or mode=="velocity","reattached before the next physics step")
            expect(w.submitted==submissions and not w.deadline,"submitted during handoff")
            expect(attachment==original_attachment,"changed attachment while resuming")
            if mode=="rejected" then return false,"body_unavailable" end
            if mode=="busy" or mode=="waiting" and attempts<=2 then return false,"not_ready" end
            resumed=w.now
        end
        return follow(body,attachment)
    end

    w.tick(80)
    w.callbacks.action("bmx_mount_pad")
    for _=1,700 do
        w.tick()
        if w.entry:status().phase=="riding" then break end
    end
    w.tick(24)
    check(w.entry:status().phase=="riding" and w.submitted>0,"mount failed")
    check(w.stopped==0 and writes==0,"unexpected handoff on flat ground")

    -- The ordinary descent passes the same heights without the speed or
    -- distance of a long drop. Both trajectories settle onto the flat floor.
    local height=mode=="ordinary" and 1.5 or 9
    local speed,age,settled=0,0,0
    for _=1,210 do
        local dt=1/60
        speed=math.min(speed+9.81*dt,6.25,math.sqrt(1.25^2+24*math.max(0,height-.44)))
        height=math.max(0,height-speed*dt)
        if height==0 then speed=0;settled+=1 end
        age+=dt
        local velocity=v(.25,-speed,1.5)
        -- The stock spawn leaves 10 mm of clearance. Settle both tires
        -- with 5 mm of sag, including the last 24 samples on the road.
        path[w.tick_n+1]={offset=v(.25*age,height-.015,1.5*age),velocity=velocity}
        w.vertical,w.airborne=velocity.y,height>0
        w.tick()
        if paused and mode=="unload" then
            -- The host can finish already queued commands without another
            -- plugin tick. Unload while paused, before any attempt to resume.
            w.tick_n+=2;w.now+=32
            w.callbacks.unload()
            break
        end
        if w.entry:status().phase~="riding" or settled>=24 then break end
    end
    local failed=mode=="rejected" or mode=="busy"
    if mode=="ordinary" then
        check(writes==0 and w.stopped==0,"ordinary descent interrupted follow")
    else
        check(writes==1,"expected one velocity reset")
        if failed then
            check(not resumed and w.submitted==submissions,"force work resumed despite refusal")
            if mode=="busy" then
                check(attempts>1 and w.now-paused>=80 and w.now-paused<=112,"unbounded or missing readiness wait")
            else
                check(attempts==1 and w.now-paused<=32,"retried terminal refusal")
            end
        elseif mode=="unload" then
            check(w.entry:status().phase=="unloaded" and attempts==0 and not w.deadline,"resumed on unload")
            check(w.submitted==submissions,"submitted a new command on unload")
        else
            check(resumed and resumed-paused<=85,"did not resume in time")
            check(attempts==(mode=="waiting" and 3 or 1),"wrong number of resume attempts")
            check(w.stopped==1 and w.submitted>submissions,"ride did not continue")
        end
    end
    if mode~="unload" then
        if not failed then
            local samples=w.manager:status().ride.metrics.samples
            check(settled==24 and samples[#samples].grounded and w.entry:status().phase=="riding","did not land riding")
            check(writes==(mode=="ordinary" and 0 or 1),"repeated handoff on touchdown")
            w.callbacks.action("bmx_return")
        end
        for _=1,450 do
            w.tick()
            if w.released==1 and not w.handle and not w.capture then break end
        end
        check(not w.handle and not w.capture,"input not released")
        w.callbacks.unload()
    end
    check(w.created==1 and w.released==1 and not w.body and not w.deadline,"body or follow leak")
    check(w.submitted==w.tx_acked and next(w.tx)==nil,"outstanding force receipts")
    check(#w.violations==0,table.concat(w.violations,", "))
    return {cases=1,assertions=checks}
end
return {run=run}
