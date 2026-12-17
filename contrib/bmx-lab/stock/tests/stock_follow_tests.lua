-- Run beside copies of the packaged modules using the vendored Luau runner.
local Follow=require("./stock_follow")
local Core=require("./bike_runtime_core")
local function run()
    local checks,cases=0,0
    local function check(value)
        assert(value)
        checks+=1
    end
    local function case(f)
        local body=newproxy()
        local a={offset_from_com=vector.create(0,.95,-.065),root_in_body={0,0,0,1}}
        local calls={}
        local function follow(...)
            local b,t=...
            check(select("#",...)==2 and b==body and t==a)
            table.insert(calls,"follow")
            return true
        end
        local function stop(...)
            check(select("#",...)==1 and ...==body)
            table.insert(calls,"stop")
            return true
        end
        f(Follow.new(body,a),follow,stop,calls)
        cases+=1
    end

    case(function(s,follow)
        local function pitched(degrees,grounded,age,expected)
            local half=math.rad(degrees)*.5
            s:landing_pitch({-math.sin(half),0,0,math.cos(half)},grounded,age)
            local r=s.attachment.root_in_body
            check(math.abs(2*math.deg(math.atan2(r[1],r[4]))-expected)<.001)
            check(r[2]==0 and r[3]==0 and math.abs(r[1]^2+r[4]^2-1)<1e-6)
        end
        pitched(34,false,60,0)
        pitched(34,true,60,8)
        check(s:refresh(100,follow))
        pitched(34,true,165,4)
        pitched(34,true,180,0)
        pitched(34,true,nil,0)
        pitched(20,true,61,0)
        pitched(-34,true,61,0)
        pitched(38,true,61,10)
        pitched(34,false,62,0)
        check(s:refresh(116,follow))
    end)
    check(Core.ride_limits.base_lease_ms==500 and Core.ride_limits.lease_margin_ms==150)
    case(function(s,follow,stop,calls)
        check(not s:live(0))
        check(s:refresh(0,follow) and s.deadline==500 and s.started==0)
        for i=1,40 do
            check(s:refresh(i*250,follow) and s.deadline==i*250+500)
        end
        check(s:live(10349) and not s:live(10350))
        check(s:stop(stop) and s:stop(stop))
        check(not s:live(10001) and not s:refresh(10002,follow))
        check(#calls==42 and calls[42]=="stop")
    end)
    case(function(s,follow,stop,calls)
        check(s:refresh(100,follow))
        local ok,reason=s:refresh(116,function() return false,"not_on_foot" end)
        check(not ok and reason=="not_on_foot" and s.deadline==600)
        check(not s:live(117) and not s:refresh(118,follow))
        check(s:stop(stop) and #calls==2)
    end)
    for _,bad in {0/0,math.huge,-1,99,450,600,601} do
        case(function(s,follow,stop,calls)
            check(s:refresh(100,follow))
            check(not s:refresh(bad,follow))
            check(not s:live(101) and not s:refresh(102,follow))
            check(s:stop(stop) and #calls==2)
        end)
    end
    for _,reject in {
        function() return false,"busy" end,
        function() return true,"extra" end,
        function() return nil end,
        function() error("host failure") end,
    } do
        case(function(s,follow,stop,calls)
            check(not s:refresh(10,reject))
            check(s.deadline==nil and not s:live(11))
            check(not s:refresh(12,follow))
            check(s:stop(stop) and #calls==1 and calls[1]=="stop")
        end)
        case(function(s,follow,stop,calls)
            check(s:refresh(10,follow))
            check(not s:stop(reject) and not s:stop(stop))
            check(not s:live(11) and #calls==1)
        end)
    end
    case(function(s,follow,stop,calls)
        check(not s:refresh(100,function()
            check(not s:refresh(100,follow))
            check(not s:stop(stop))
            return true
        end))
        check(s:stop(stop) and #calls==1)
        check(not s:live(101))
    end)
    case(function(s,follow,stop,calls)
        check(not s:pause(50,stop))
        check(s:refresh(100,follow) and s:pause(110,stop))
        check(not s:live(111) and not s:pause(111,stop))
        check(not s:refresh(125,function() return false,"not_ready" end))
        check(not s:live(126) and s:refresh(195,follow))
        check(s:live(196) and s:stop(stop))
        check(table.concat(calls,",")=="follow,stop,follow,stop")
    end)
    for _,at in {109,196,0/0} do
        case(function(s,follow,stop,calls)
            check(s:refresh(100,follow) and s:pause(110,stop))
            check(not s:refresh(at,follow) and #calls==2)
            check(not s:live(150) and not s:refresh(152,follow))
            check(s:stop(stop) and #calls==3)
        end)
    end
    for _,reject in {
        function() return false,"not_ready" end,
        function() return true,nil end,
        function() error("pause refused") end,
    } do
        case(function(s,follow,stop,calls)
            check(s:refresh(100,follow) and not s:pause(110,reject))
            check(not s:refresh(111,follow) and not s:live(111))
            check(s:stop(stop) and #calls==2)
        end)
    end
    -- Seed the owner's shared state immediately after a successful follow.
    -- The production stop, force guard, release, cleanup and unload paths run.
    for _,mode in {"clean","unload","stop_refused","release_refused","force_unknown"} do
        case(function(s,follow,stop,calls)
            check(s:refresh(100,follow))
            local state={phase="following",used=true,active=true,spawn_requested=true,transferred=true,
                follow=s,body=s.body,now=100,publish_attempted=true,published_seen=true,publish_at=100,
                ride_unknown=mode=="force_unknown",generation=0,cancel_version=0,calls={},counts={},omitted_calls=0,
                remove_attempted={},remove_accepted={}}
            local now=100
            local services={time={now=function() now+=16;return now end},world={physics={
                stop_follow=function(...)
                    return stop(...) and mode~="stop_refused"
                end,
                release=function(...)
                    check(select("#",...)==1 and ...==s.body)
                    table.insert(calls,"release")
                    if mode=="release_refused" then return false,"quarantined" end
                    return true
                end,
            }}}
            local owner=Core.new(services,{qualification_only=true,session_renewable=true},state)
            if mode=="unload" then
                owner:unload()
                owner:unload()
                check(state.release_accepted and table.concat(calls,",")=="follow,stop,release")
                return
            end
            check(owner:request_stop("dismount"))
            check(table.concat(calls,",")=="follow,stop")
            owner:step(16)
            local status=owner:step(16)
            check(status.follow_stop_attempted and status.follow_stop_accepted==(mode~="stop_refused"))
            if mode=="force_unknown" or mode=="stop_refused" then
                check(table.concat(calls,",")=="follow,stop" and not status.ordinary_release_attempted)
                check(status.cleanup_unknown and not status.bike_cleanup_complete)
            else
                check(table.concat(calls,",")=="follow,stop,release")
                check(status.ordinary_release_accepted==(mode=="clean"))
                check(status.bike_cleanup_complete==(mode=="clean"))
                check(status.cleanup_unknown==(mode=="release_refused"))
            end
        end)
    end
    return {cases=cases,assertions=checks}
end
return {run=run}
