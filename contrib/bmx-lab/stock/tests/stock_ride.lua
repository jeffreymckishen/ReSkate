local Fixture=require("./stock_ride_fixture")
local function run()
    local checks=0
    local w=Fixture.new({warmup=true})
    local function check(ok,message)
        checks+=1
        if not ok then w.dump();error(message,0) end
    end
    local function until_true(fn,limit)
        for _=1,limit do
            w.tick()
            if fn() then return true end
            if w.entry:status().phase=="blocked" then return false end
        end
        return false
    end
    local function mount(n,y)
        w.tick(80)
        if y then
            check(bit32.band(w.mask or 0,32768)==0,"Y withheld on skateboard")
            w.pad.buttons.y=true
            w.callbacks.action("bmx_y")
            w.tick(3)
            w.pad.buttons.y=false
            -- The game's own action changed state. The plugin must wait for it.
            check(w.created==n-1,"mount before on-foot observation")
            w.stock=504
        else
            w.callbacks.action("bmx_mount_pad")
        end
        check(until_true(function() return w.entry:status().phase=="riding" end,700),"mount "..n.." failed")
        w.tick(24)
        local old,pose_count=w.submitted,w.posed
        w.pad.buttons.a=true
        w.tick(90)
        w.pad.buttons.a=false
        w.tick(12)
        check(w.entry:status().phase=="riding","ride ended unexpectedly")
        check(w.submitted-old>=50,"ride did not submit force commands")
        check(w.tx_acked>old,"no force acknowledgments")
        check(w.posed>pose_count,"no rider pose update")
        check(w.created==n,"unexpected allocation count")
        check(w.captures_admitted==n,"capture count")
        check(w.deadline and w.deadline>w.now,"follow failed to stay current")
    end
    local function off(n,how)
        if how=="refusal" then w.refuse_follow=true
        else w.callbacks.action(how or "bmx_return") end
        check(until_true(function() return w.released==n and not w.handle and not w.capture end,450),"dismount incomplete")
        check(w.stopped==n,"unexpected stop count")
        check(w.submitted==w.tx_acked and next(w.tx)==nil,"pending command after release")
        check(not w.body and not w.deadline,"body/follow leak")
    end
    w.stock=100
    mount(1,true);off(1,"bmx_y")
    check(w.waited_for_input,"initial source refusal not exercised")
    w.tick(50)
    check(w.entry:status().phase=="dismounted","Y return did not settle")
    w.callbacks.action("bmx_y");w.tick(80)
    check(w.created==1,"Y remounted while getting on skateboard")
    check(w.bindings.F8=="bmx_return","missing F8 binding")
    mount(2);off(2,w.bindings.F8)
    w.tick(80)
    check(w.entry:status().phase=="dismounted","F8 action did not release the bike")
    check(not w.bad_mesh_request,"unexpected solid or unrelated mesh")
    for i=1,8 do
        check(w.active_parts[i]~=nil and w.parked_parts[i+8]==w.active_parts[i],"missing visual pair "..i)
    end
    mount(3);off(3)
    mount(4);off(4,"refusal")
    check(w.refused,"failed follow path untested")
    w.callbacks.unload()
    return {cases=4,assertions=checks,commands=w.submitted,releases=w.released,
        follow_calls=w.followed,pose_calls=w.posed}
end
return {run=run}
