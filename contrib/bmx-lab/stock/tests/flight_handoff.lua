-- Stock input.lease refuses a request if another controller owner is active.
-- Exercise both user actions through main.lua in the same VM. Each refusal
-- must end cleanly without acquiring any input or physics authority.
local Fixture=require("./stock_ride_fixture")

local function run()
    local w=Fixture.new({warmup=true})
    local checks=0
    local function check(ok,why)
        checks+=1
        if not ok then w.dump();error(why,0) end
    end
    local function wait_for(phase)
        for _=1,700 do
            w.tick()
            if w.entry:status().phase==phase then return true end
        end
        return false
    end
    local function press(y)
        w.pad.buttons.y=y
        w.pad.buttons.lb=not y
        w.pad.buttons.a=not y
        w.callbacks.action(y and "bmx_y" or "bmx_mount_pad")
        w.tick(3)
        w.pad.buttons.y,w.pad.buttons.lb,w.pad.buttons.a=false,false,false
    end
    local function blocked_mount(y)
        local action=y and "Y" or "LB+A"
        local requests,captures,leases=w.lease_requests,w.capture_calls,w.lease_n
        local bodies,follow=w.created,w.followed
        w.lease_refusal="interference"
        press(y)
        check(wait_for("dismounted"),action.." refusal did not settle")
        check(w.lease_requests==requests+1,action.." should request its controller only once")
        check(w.capture_calls==captures and w.lease_n==leases,action.." captured input after refusal")
        check(w.created==bodies and w.followed==follow and not w.body and not w.deadline,
            action.." acquired physics authority after refusal")
        local s=w.entry:status()
        check(not w.handle and not w.passive and not w.capture and not s.cleanup_unknown and not s.cleanup_pending,
            action.." left a pending controller handback")
        check(w.stock==504 and bit32.band(w.mask or 0,0x8000)==0,action.." did not return Y to the game on foot")
        local line=w.entry:help_line()
        check(type(line)=="string" and string.find(line,"Controller in use",1,true),
            action.." missing controller help after dismount: "..tostring(line))
        w.lease_refusal=nil
        w.tick(150)
        check(w.entry:status().phase=="dismounted" and w.lease_requests==requests+1 and w.created==bodies,
            action.." retried without a new request after the other owner released")

        -- With control free, one explicit request can mount. The first also
        -- sees a normal source warmup refusal, which must not show the warning.
        press(false)
        check(wait_for("riding"),action.." left the bike unable to remount")
        check(not string.find(w.entry:help_line() or "","Controller in use",1,true),"stale interference warning")
        w.tick(40)
        check(w.created==bodies+1 and w.followed>follow and w.capture_calls==captures+1,
            "fresh request did not mount and follow")
        w.callbacks.action("bmx_return")
        check(wait_for("dismounted"),"normal dismount did not settle")
        check(not w.body and not w.deadline and not w.capture and not w.handle and w.released==w.created,
            "normal exit left active state")
    end
    w.stock=504
    w.tick(80)
    blocked_mount(true)
    check(w.waited_for_input,"no warmup refusal exercised")
    w.tick(80)
    blocked_mount(false)
    w.callbacks.unload()
    return {cases=2,assertions=checks,requests=w.lease_requests,releases=w.released}
end
return {run=run}
