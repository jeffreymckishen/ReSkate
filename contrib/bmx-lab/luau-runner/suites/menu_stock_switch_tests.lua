-- Takes the place of the Host test bmx_lua_menu_switches_explicit_slots_and_retains_cleanup_duty
-- (Extension/Plugins/Test/plugin_tests.cpp:5305-5404 at cb1c246). That test loaded the whole plugin,
-- clicked "Switch skateboard / on foot: slot N" on its page and ticked it every 100 ms. Here the
-- lifecycle owner main.lua builds, bike_runtime.new, gets fake_host's reskate-shaped services, and this
-- suite does what main.lua's tick handler and page do: bike:step(100) for each tick, then while the
-- menu is open the page's bike:status(), and bike:request_stock_toggle(slot) for the click. The eight
-- scenarios are the Host's: four slots from both stock states, a refused report, focus loss before
-- the menu closes, no input.control permission, and an unload while the report is still owed.
-- Unlike the Host, which built a fresh Host and VM for each scenario, all eight share this one VM and
-- its module cache. Module-level state therefore carries from one to the next: bike_runtime.lua's
-- vm_attempt_used and cached Admission, and bike_runtime_core.lua's vm_attempt_used. Only mounting
-- sets either vm_attempt_used, and nothing here mounts, but scenarios 1-7 find bike_admission and the
-- stock modules already loaded, so only scenario 0 goes through their cold require. A scenario that
-- comes to depend on that state needs a package of its own or the Host.
local BikeRuntime=require("./bike_runtime")
local FakeHost=require("./fake_host")
local suite={}

-- What the stock switch may ask of the API. Anything else is another actuator or an unmodelled read.
local STOCK_CALLS={"time.now","level.current","json.encode","input.focus","input.allowed","menu.game","skater.get",
    "skater.telemetry","storage.get","storage.set","storage.keys","input.pulse","input.pulse_state","input.pulse_cancel",
    "input.pulse_acknowledge"}

function suite.run()
    local cases,assertions=0,0
    local function check(value,why) assertions+=1 assert(value,why) end
    -- The suite reads telemetry through the fake, so the fake must answer an unset one as the Host does.
    check(FakeHost.new().services.skater.telemetry()==nil,"fake_host answers nil for telemetry it was not given, as the Host does")
    for scenario=0,7 do
        local why="bmx-lua-runtime-menu-"..scenario..": "
        local permissions=FakeHost.plugin_permissions
        if scenario==6 then
            -- The complete package with only the tested permission taken away.
            permissions={}
            for _,permission in FakeHost.plugin_permissions do
                if permission~="input.control" then table.insert(permissions,permission) end
            end
        end
        local host=FakeHost.new({permissions=permissions})
        host.skater={position={0,0,0},heading=0,speed=0,vertical=0,airborne=false,air_time=0}
        host.focus={focused=true,interface_open=true,gameplay=true}
        host.input_allowed=true -- Constructed native-input readiness; the production guard is still required.
        host.telemetry=FakeHost.make_telemetry({skater=true,watch={valid=true,ragdoll_known=true,state=scenario%2==0 and 504 or 100}})
        local expected=host.telemetry.watch.state==504 and 100 or 504
        host.level="sanvan"
        local bike=BikeRuntime.new(host.services)
        local menu_open,click=true,nil
        local function step()
            host.now+=100
            bike:step(100)
            if menu_open then
                if click~=nil then
                    local slot=click
                    click=nil
                    bike:request_stock_toggle(slot)
                end
                bike:status()
            end
        end
        for _=1,10 do step() end
        check(host.game.input_pulse_requests==0 and host.game.input_pulse_reads==0 and host.game.input_pulse_cancels==0
            and host.game.input_pulse_acks==0,why.."load and menu rebuilds must remain inert with an otherwise usable baseline")
        local slot=scenario%4
        click=slot
        step()
        for _=1,10 do step() end
        check(host.game.input_pulse_requests==0,why.."an explicit menu request cannot publish while the menu remains open")
        if scenario==4 then host.input_pulse_available=false host.input_pulse_refusal="clock_unavailable" end
        if scenario==5 then host.focus.focused=false step() host.focus.focused=true end
        menu_open=false host.focus.interface_open=false
        for _=1,13 do step() end
        local requests=(scenario==5 or scenario==6) and 0 or 1
        check(host.game.input_pulse_requests==requests,why.."one menu intent requests exactly once in the chosen slot")
        local unloaded=false
        if scenario<4 or scenario==7 then
            local receipts=host:pulse_receipts()
            check(#receipts==1,why.."one opaque receipt remains owned")
            local receipt=receipts[1]
            check(receipt.user==slot and receipt.button==0x8000,why.."the actual menu forwards its explicit slot and only Y")
            if scenario==7 then
                receipt.status="pressing" receipt.report_debt=true
                bike:unload()
                -- The Host also saw its own VM cleanup keep the report duty (orphaned and quarantined);
                -- that is the SDK's part and needs the Host.
                check(host.game.input_pulse_requests==1 and host.game.input_pulse_cancels==1 and host.game.input_pulse_acks==0
                    and #host:pulse_receipts()==1 and receipt.report_debt and not receipt.claim_released,
                    why.."Lua unload cancels once and leaves the unresolved report duty to SDK cleanup")
                unloaded=true
            else
                receipt.status="revoked" receipt.reason="unavailable"
                receipt.first_rejection_mask=1280 receipt.first_rejection_stage="core_plan"
                receipt.press_candidates="7" receipt.press_publications="7" receipt.neutral_publications="1"
                receipt.claim_released=true receipt.observed_ms=FakeHost.add_u64(receipt.observed_ms,50)
                host.telemetry.watch.state=expected
            end
        end
        if not unloaded then
            for _=1,50 do step() end
            local outside=host:calls_outside(STOCK_CALLS)
            check(host.game.input_pulse_requests==requests and #outside==0,
                why.."observation must not retry or invoke another actuator: "..table.concat(outside,", "))
            check(host.game.input_pulse_acks==(scenario<4 and 1 or 0),why.."only a saved clean terminal receipt is acknowledged")
            bike:unload()
            local progress=host.storage.bmx_equipment_runtime_v1
            check(type(progress)=="table",why.."explicit requests retain their bounded progress ledger")
            if scenario<4 then
                local terminal=host.storage.bmx_equipment_terminal_v1
                check(progress.outcome=="target_observed" and progress.historical_transition==true and progress.acknowledged==true
                    and #host:pulse_receipts()==0,why.."the actual package independently qualifies the sampled target and releases the receipt")
                check(type(terminal)=="table" and terminal.receipt.status=="revoked" and terminal.receipt.first_rejection_mask==1280,
                    why.."the full saved receipt preserves revocation despite the observed target")
            else
                check(progress.outcome~="target_observed",why.."refusal or invalidation cannot become observed success")
            end
        end
        cases+=1
    end
    return {cases=cases,assertions=assertions,native_actions=0}
end

return suite
