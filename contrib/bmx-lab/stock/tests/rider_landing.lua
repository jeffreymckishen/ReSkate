-- Exercise the shipping callbacks with the stock ride fixture. The trainer
-- restores the pre-ride value when its owner releases a key with nil.
local Fixture=require("./stock_ride_fixture")
local bands={"Low","Normal","High"}
local stock={10,12,15}
local targets={30,36,45}

local function run(scenario)
    local checks,cases=0,0
    local function trial(mode)
        cases+=1
        local w=Fixture.new({log=function() end})
        local function check(ok,why)
            checks+=1
            if not ok then w.dump();error(mode..": "..why,0) end
        end
        local initial=table.clone(stock)
        if mode=="custom" then initial={34,21,45} end
        local keys,held={},{}
        for i,band in ipairs(bands) do
            keys["wipeoutfallspeed."..band.."HorizontalSpeed_OffboardLanding"]=i
        end
        local owner=mode=="owned" and 2 or nil
        local writes,releases,refused=0,0,0
        local function invalid(why)
            -- Shipping callbacks catch errors. Record bad calls outside pcall.
            table.insert(w.violations,why)
            return false,why
        end
        local p={}
        w.R.physics=p
        function p.tuning(id)
            local i=keys[id]
            if not i then return invalid("unexpected read "..tostring(id)) end
            return {id=id,stock=stock[i],value=held[i] or initial[i],
                tuner=i==owner and "other" or held[i] and "BMX" or nil}
        end
        function p.tune(id,value)
            local i=keys[id]
            if not i or i==owner then return invalid("unexpected write "..tostring(id)) end
            if value==nil then
                if not held[i] then return invalid("released unowned "..id) end
                releases+=1
                held[i]=nil
                return true
            end
            if w.entry:status().phase~="riding" or held[i] or value~=targets[i] or value<=initial[i] then
                return invalid("invalid acquisition "..id)
            end
            if mode=="locked" and i==3 then refused+=1;return false,"locked" end
            writes+=1
            held[i]=value
            return true
        end

        w.tick(80)
        check(writes==0,"changed landing limits on foot")
        w.callbacks.action("bmx_mount_pad")
        for _=1,700 do
            w.tick()
            if w.entry:status().phase=="riding" then break end
        end
        w.tick(24)
        check(w.entry:status().phase=="riding","ride failed")
        if mode=="locked" or mode=="owned" then
            check(next(held)==nil and releases==writes,"partial acquisition survived refusal")
            if mode=="locked" then
                check(writes==2 and refused==1,"expected one locked attempt after two writes")
            end
        else
            for i,target in ipairs(targets) do
                check((held[i] or initial[i])==math.max(initial[i],target),"wrong "..bands[i].." limit")
            end
            check(writes==(mode=="custom" and 1 or 3) and releases==0,"unexpected tuning churn")
        end
        if mode=="level_unloading" or mode=="unload" then
            w.callbacks[mode]()
        else
            if mode=="follow" then w.refuse_follow=true else w.callbacks.action("bmx_return") end
            for _=1,450 do
                w.tick()
                if w.released==1 and not w.handle and not w.capture then break end
            end
            check(w.released==1 and not w.handle and not w.capture,"ride did not end")
        end
        check(next(held)==nil and releases==writes,"leaked landing limits")
        if mode~="unload" then w.callbacks.unload() end
        check(#w.violations==0,table.concat(w.violations,", "))
    end
    trial(scenario)
    return {cases=cases,assertions=checks}
end
return {run=run}
