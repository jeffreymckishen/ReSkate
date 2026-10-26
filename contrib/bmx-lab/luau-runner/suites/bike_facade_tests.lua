-- Takes the place of the Host test bmx_lua_public_bike_facade_denies_mount_before_service_access
-- (Extension/Plugins/Test/plugin_tests.cpp:4960-5000 at cb1c246), with the same Lua. The runner stages
-- bike_runtime.lua alone beside this suite, as that test packaged it, so the public facade has to deny
-- Mount with no other module there, and the services it is given raise on any read at all.
local BikeRuntime=require("./bike_runtime")
local suite={}

function suite.run()
    local cases,assertions=0,0
    local function check(value,why) assertions+=1 assert(value,why) end
    local reads=0
    local services=setmetatable({},{__index=function()
        reads+=1
        error("public denial must precede service lookup")
    end})
    local owner=BikeRuntime.new(services)
    for slot=0,3 do
        local accepted,why=owner:request_mount(slot)
        check(accepted==false and why=="Native bike lifecycle qualification unavailable","Mount in slot "..slot.." is denied as unqualified")
    end
    cases+=1
    for _,slot in {-1,4,0.5,"0",math.huge} do
        local accepted,why=owner:request_mount(slot)
        check(accepted==false and why=="Choose an XInput slot from0 to3","Mount in slot "..tostring(slot).." is denied as invalid")
    end
    cases+=1
    local state=owner:status()
    check(state.mount_enabled==false and state.bike_authority==false and state.used==false,"denial leaves no authority and no attempt")
    check(state.startup.loaded==0 and state.startup.pending==false,"denial loads no module")
    state.phase="external mutation" state.startup.loaded=99
    check(owner:status().phase=="idle" and owner:status().startup.loaded==0,"status is a copy the caller cannot write back")
    cases+=1
    check(owner:request_stop("pristine stop")==true,"a stop with nothing running is accepted")
    for _=1,60 do owner:step(16) end
    check(reads==0 and owner:status().used==false,"sixty ticks read no service")
    owner:unload()
    check(reads==0 and owner:status().unloaded==true,"unload reads no service")
    cases+=1
    return {cases=cases,assertions=assertions,native_actions=0}
end

return suite
