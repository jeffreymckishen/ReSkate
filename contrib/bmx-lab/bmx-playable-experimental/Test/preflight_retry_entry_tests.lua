-- Pure source proposal tests. Root must run with the exact pinned Runtime and
-- Survey beside this file and the proposed Entry. No native API or HID exists.
local Entry=require("./bmx_playable_entry")
local Survey=require("./ride_r1_record")
local Runtime=require("./bike_runtime")
local Tests={}
function Tests.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end
    local function copy(v) if type(v)~="table" then return v end;local out={};for k,x in pairs(v) do out[k]=copy(x) end;return out end
    local function logged(f,part) local n=0;for _,line in f.logs do if line:find(part,1,true) then n+=1 end end;return n end
    local function idle()
        -- This fixture starts from the ACTUAL pinned facade, not invented fields.
        return Runtime.new({}, {qualification_only=true}):status()
    end
    -- options.settings_key is main.lua's bike mode key, and options.keys and options.values what storage holds at load.
    local function fixture(options)
        options=options or {}
        local f={now=0,position=vector.create(0,.5,0),heading=0,slope=0,rough=true,overlay=false,
            focused=true,stock=504,keys=options.keys or {},values=options.values or {},latest=idle(),news=0,mounts=0,stops=0,stock_calls=0,
            prepares=0,probes=0,floor_probes=0,unloads=0,logs={}}
        local R={time={},input={},menu={},skater={},storage={},world={physics={}}}
        function R.time.now() return f.now end
        function R.log(line) f.logs[#f.logs+1]=line end
        function R.input.focus()return{focused=f.focused,gameplay=true,interface_open=f.overlay}end
        function R.menu.game()return{open=false}end
        function R.skater.get()return{position=f.position,heading=f.heading}end
        -- speed, vertical, airborne and the down fields are nil unless a case sets them, as before the wait for rest
        -- (cases 26 on); the pad is unreadable unless f.pad is set.
        function R.skater.telemetry()
            if f.on_telemetry then return f.on_telemetry() end
            return{skater=f.skater,watch={state=f.stock,ragdoll=f.ragdoll,valid=f.valid,ragdoll_known=f.ragdoll_known},
                speed=f.speed,vertical=f.vertical,airborne=f.airborne,teleport_pending=f.teleport_pending}
        end
        function R.input.gamepad() return f.pad end
        function R.storage.keys()if f.on_keys then return f.on_keys() end;return table.clone(f.keys) end
        function R.storage.get(key) return copy(f.values[key]) end
        function R.storage.set(key,value)
            f.values[key]=copy(value)
            local at=table.find(f.keys,key)
            if value==nil and at then table.remove(f.keys,at) elseif value~=nil and not at then f.keys[#f.keys+1]=key end
        end
        function R.world.physics.prepare()
            f.prepares+=1;if f.on_prepare then return f.on_prepare() end;return true
        end
        function R.world.probe(from,to)
            f.probes+=1
            if f.on_probe then local value=f.on_probe(from,to);if value then return value end end
            if from.y-to.y>1 then
                f.floor_probes+=1
                local y=math.tan(math.rad(f.slope))*from.x
                if f.rough and from.x>0 then y+=.405 end
                if f.change_floor and f.floor_probes>180 then y+=1 end
                return{status="hit",position=vector.create(from.x,y,from.z)}
            end
            return{status=f.obstacle or "clear"}
        end
        local owner={}
        function owner:status()
            if f.on_status then f.on_status() end
            return copy(f.latest)
        end
        function owner:step()if f.on_step then f.on_step() end;return copy(f.latest)end
        function owner:request_mount(slot)
            f.mounts+=1;check(slot==0,"same selected slot")
            if f.on_mount then return f.on_mount() end
            f.latest.used=true;f.latest.phase="following";f.latest.bike_authority=true
            f.latest.stock_toggle_blocked=true
            return true
        end
        function owner:request_stop()
            f.stops+=1;f.latest.phase="done";f.latest.used=true;return true
        end
        function owner:request_stock_toggle()f.stock_calls+=1;return false,"not exercised"end
        function owner:unload()f.unloads+=1;f.latest.unloaded=true;return copy(f.latest)end
        local Fake={}
        function Fake.new(services,options)
            f.news+=1;check(services==R and options.qualification_only==true,"private inert construction")
            return owner
        end
        Fake.new_experimental_two_cycle=Fake.new
        f.entry=Entry.new(R,Fake,Survey,{admitted=true,slot=0,experimental_two_cycle=true,settings_key=options.settings_key})
        function f.tick(n)for _=1,n or 1 do f.now+=16;f.entry:step(16)end end
        function f.await()
            for _=1,200 do
                f.tick();local s=f.entry:status()
                if s.phase=="preflight_refused" or s.phase=="blocked" or s.mount_requested then return s end
            end
            error("bounded survey did not reach terminal preflight or mount")
        end
        function f.refuse()
            check(f.entry:mount(),"first explicit intent")
            local s=f.await();check(s.phase=="preflight_refused","geometric refusal is recoverable")
            return s
        end
        return f
    end
    case("01 actual Runtime idle has every required proof field",function()
        local s=idle()
        check(s.schema==1 and s.kind=="bike-lifecycle-v1" and s.phase=="idle","actual facade identity")
        check(s.qualification_only==true and s.mount_enabled==false and s.used==false,"actual idle flags")
        check(s.bike_authority==false and s.cleanup_pending==false and s.cleanup_unknown==false,"actual no authority/duty")
        check(s.stock_toggle_blocked==false and s.unloaded==false,"actual availability")
        check(s.equipment.phase=="idle" and s.equipment.retained==false and s.equipment.unloaded==false,"actual equipment inert")
        check(s.startup.pending==false and s.startup.loaded==0 and s.startup.core_ready==false and s.startup.backend_ready==false,"actual startup absent")
        check(s.stop_latched==nil,"no fake-only stop_latched requirement")
    end)
    case("02 rough terrain retains charged attempt and no native call",function()
        local f=fixture();local s=f.refuse()
        check(s.attempts_used==1 and s.mount_intent_used and not s.mount_requested,"same reserved intent remains charged")
        check(f.news==1 and f.mounts==0 and f.stops==0 and f.stock_calls==0,"no owner admission/stop/equipment")
        check(s.terrain_refusal_count==1 and s.terrain_refusals[1].residual_mm>40,"numeric failure retained")
        check(s.detail:find("Move to a flat clear area",1,true)~=nil,"visible actionable retry")
        check(logged(f,"Mount refused by the ground: ")==1 and logged(f,"slope=")==1 and logged(f,"downhill=")==1
            and logged(f,"residual=")==1 and logged(f,"count=1")==1,"terrain reason and measured numbers are logged once")
        local help=f.entry:help_line()
        check(logged(f,"help: "..help)==1,"preflight help matches the HUD line")
        f.tick(5)
        check(logged(f,"Mount refused by the ground: ")==1 and logged(f,"help: "..help)==1,"unchanged refusal does not repeat either line")
    end)
    case("03 move then explicit retry performs full new survey on same owner",function()
        local f=fixture();f.refuse();local old_probes=f.probes
        f.position=vector.create(20,.5,0);f.rough=false
        check(f.entry:mount(),"explicit preflight retry")
        local s=f.await()
        check(f.news==1 and f.mounts==1 and f.prepares==2,"same owner, one native request, original prepare repeated")
        check(f.probes-old_probes>=1260,"full original floor and obstacle survey repeated")
        check(s.attempts_used==1 and s.terrain_refusal_count==1,"charged attempt/history never reset")
        check(not f.entry:mount() and f.mounts==1,"native request permanently closes preflight retry")
    end)
    case("04 repeated terrain refusals preserve immutable ordered history",function()
        local f=fixture();f.refuse()
        for n=2,3 do check(f.entry:mount(),"explicit terrain retry");local s=f.await();check(s.terrain_refusal_count==n,"history appends")end
        local s=f.entry:status()
        check(table.isfrozen(s.terrain_refusals) and table.isfrozen(s.terrain_refusals[1]),"history cannot mutate authority")
        check(s.terrain_refusals[1].index==1 and s.terrain_refusals[3].at>s.terrain_refusals[1].at,"prior reason/time retained")
        check(s.attempts_used==1 and f.news==1 and f.mounts==0 and f.stops==0,"no native rearm/reset")
    end)
    case("05 original displayed slope rule is still enforced",function()
        local f=fixture();f.rough=false;f.slope=.06
        f.refuse();check(f.mounts==0,"0.06 display still refuses")
        f.slope=.0525;check(f.entry:mount(),"new survey after turn/move")
        check(f.await().mount_requested and f.mounts==1,"historical0.05display threshold unchanged")
    end)
    case("06 survey geometric slope refusal can retry without relaxing limit",function()
        local f=fixture();f.rough=false;f.slope=.8
        f.refuse();check(f.mounts==0,"generic slope guard still refuses")
        f.slope=0;check(f.entry:mount(),"fresh flat survey intent")
        check(f.await().mount_requested,"only new passing terrain reaches owner")
    end)
    case("07 obstruction and unavailable rays can be walked away from",function()
        for _,kind in ipairs({"hit","unavailable"})do
            local f=fixture();f.rough=false;f.obstacle=kind
            check(f.entry:mount(),"first intent");local s=f.await()
            check(s.phase=="preflight_refused" and s.terrain_refusal_count==1 and f.mounts==0,"no bike requested, retry offered")
        end
    end)
    case("08 missing floor ray can be walked away from",function()
        local f=fixture();f.on_probe=function()return{status="unavailable"}end
        check(f.entry:mount(),"first intent");local s=f.await()
        check(s.phase=="preflight_refused" and s.terrain_refusal_count==1,"no bike requested, retry offered")
    end)
    -- Until t53 (2026-11-15) this case pinned the opposite: a floor that read differently at the survey's closing
    -- check ended the attempt and no later Mount could start, though nothing had been asked of the owner. It came in
    -- with the first terrain retry (2f500f19), which gave no reason for keeping it.
    case("09 changing floor can be walked away from",function()
        local f=fixture();f.rough=false;f.change_floor=true
        check(f.entry:mount(),"first intent");local s=f.await()
        check(s.phase=="preflight_refused" and s.preflight_retry_available and f.mounts==0 and f.stops==0
            and s.attempts_used==1,"a changed floor asks for no bike and keeps the retry: "..s.phase)
        check(f.entry:help_line()=="The ground here won't do for the bike. Move to open ground, then hold LB and press A."
            and s.terrain_refusal_count==0,"the HUD says to move; it is not a terrain verdict")
        -- Every floor ray now reads 1 m higher than before, so the new survey finds one floor and passes.
        check(f.entry:mount(),"the next Mount retries");s=f.await()
        check(s.mount_requested and f.mounts==1 and f.prepares==2 and s.attempts_used==1,
            "a new preparation and survey, then one mount")
    end)
    case("10 unknown preparation stays sticky; the original timeout asks for a new first-ride Mount",function()
        for _,answer in ipairs({function()return false,"unknown"end,function()return true,"extra"end,
            function()error("prepare failed")end})do
            local f=fixture();f.on_prepare=answer
            check(f.entry:mount(),"first intent")
            f.tick(200);check(f.entry:status().phase=="blocked" and not f.entry:mount() and f.mounts==0,"no preflight retry for prepare uncertainty")
            check(f.prepares<=20,"original20call bound")
        end
        -- Twenty answers not ready are the SDK not ready yet, and prepare keeps nothing: since t61 (2026-11-15) that ends
        -- as a refusal the next Mount retries, with its own twenty calls.
        local f=fixture();f.on_prepare=function()return false,"waiting for a fresh qualified 60 Hz physics step"end
        check(f.entry:mount(),"first intent")
        f.tick(200);local s=f.entry:status()
        check(s.phase=="preflight_refused" and f.prepares==20 and f.mounts==0
            and f.entry:help_line()=="The bike wasn't ready in time. Hold LB and press A to try again.","the timeout waits for the next Mount")
        f.on_prepare=nil;f.rough=false
        check(f.entry:mount(),"the next Mount retries");s=f.await()
        check(s.mount_requested and f.mounts==1 and f.prepares==21 and s.attempts_used==1,"with its own preparation, then one mount")
    end)
    -- What the HUD and the log say to a first ride's rider who is not where the Mount can start.
    local STEP_OFF="Step off your skateboard with Y, then hold LB and press A."
    local MOVED="Stand still while the bike gets ready. Hold LB and press A again."
    local function told(f,message)
        for _,line in ipairs(f.logs) do if line=="[BMX] told: "..message then return true end end
        return false
    end
    -- Until 2026-11-04 a rider who moved after a passing survey ended the launch's rides ('stuck: restart the game').
    case("11 freshness movement guard and a stale survey ask for a new first-ride Mount",function()
        local f=fixture();f.rough=false;f.overlay=true
        check(f.entry:mount(),"first intent");f.tick(100)
        check(f.entry:status().phase=="awaiting_mount","survey passes while overlay delays mount")
        f.position=vector.create(.3,.5,0);f.overlay=false;f.tick()
        local s=f.entry:status()
        check(s.phase=="preflight_refused" and s.preflight_retry_available and f.mounts==0 and f.stops==0,
            "no mount from a moved survey, and the retry stays open")
        check(s.detail:find("rider moved 0.30 m",1,true)~=nil and f.entry:help_line()==MOVED and told(f,MOVED),
            "the menu keeps the measured reason, and the HUD and log say to stand still and mount again")
        check(f.entry:mount(),"the next Mount retries");s=f.await()
        check(s.mount_requested and f.mounts==1 and f.prepares==2 and s.terrain_refusal_count==0,
            "a new preparation and survey where the rider now stands, then one mount")
        local t=fixture();t.rough=false;t.overlay=true
        check(t.entry:mount(),"first intent");t.tick(100)
        t.heading=math.rad(10);t.overlay=false;t.tick()
        check(t.entry:status().phase=="preflight_refused" and t.mounts==0 and t.entry:help_line()==MOVED,"turning away is the same")
        local g=fixture();g.rough=false;g.overlay=true
        check(g.entry:mount(),"first intent");g.tick(100)
        g.now+=46000;g.overlay=false;g.tick()
        -- A survey grows too old only while the Mount waits, here for the overlay: since t61 (2026-11-15) that ends as a
        -- refusal the next Mount retries with a new survey.
        check(g.entry:status().phase=="preflight_refused" and g.mounts==0
            and g.entry:help_line()=="The bike waited too long. Close menus and let go of the controls, then hold LB and press A.",
            "a survey too old to trust asks for a new Mount")
        check(g.entry:mount(),"the next Mount retries");s=g.await()
        check(s.mount_requested and g.mounts==1 and g.prepares==2,"a new preparation and survey, then one mount")
    end)
    case("12 malformed or non-inert proof never gains terrain retry",function()
        local mutations={function(s)s.used=nil end,function(s)s.used=true end,function(s)s.cleanup_unknown=true end,
            function(s)s.startup.loaded=1 end,function(s)s.startup.pending=true end,function(s)s.equipment.retained=true end,
            function(s)s.bike_authority=nil end,function(s)s.qualification_only=nil end}
        for _,mutate in ipairs(mutations)do
            local f=fixture();mutate(f.latest)
            check(f.entry:mount(),"first intent");local s=f.await()
            check(s.phase=="blocked" and s.terrain_refusal_count==0 and not f.entry:mount(),"exact positive proof required")
        end
    end)
    case("13 new storage or changed owner between refusal and retry stays sticky",function()
        for _,change in ipairs({function(f)f.keys={"retained_lifecycle"}end,
            function(f)f.latest.startup.pending=true end,function(f)f.on_status=function()error("status unavailable")end end})do
            local f=fixture();f.refuse();local prepares=f.prepares;change(f)
            check(not f.entry:mount() and f.entry:status().phase=="blocked","retry rechecks current owner/storage")
            check(f.prepares==prepares and f.mounts==0 and f.entry:status().terrain_refusal_count==1,"no work/history erasure after proof loss")
        end
    end)
    case("14 refused or throwing native mount is permanently consumed",function()
        for _,answer in ipairs({function()return false,"refused"end,function()error("uncertain mount")end})do
            local f=fixture();f.refuse();f.rough=false;f.on_mount=answer
            check(f.entry:mount(),"terrain retry only");local s=f.await()
            check(s.phase=="blocked" and s.mount_requested and not f.entry:mount() and f.mounts==1,"never retry after owner callback")
            check(s.attempts_used==1 and s.terrain_refusal_count==1,"native budget/history unchanged")
        end
    end)
    case("15 cancellation in fresh proof cannot race into retry",function()
        local f=fixture();f.refuse();f.on_status=function()f.on_status=nil;f.entry:cancel()end
        check(not f.entry:mount(),"reentrant cancellation wins")
        check(f.entry:status().cancelled and f.mounts==0 and f.stops==1,"one stop, no native request")
    end)
    case("16 bounded terrain history never drops earlier refusals",function()
        local f=fixture();f.refuse()
        for n=2,8 do check(f.entry:mount(),"explicit bounded retry");local s=f.await();check(s.terrain_refusal_count==n,"all refusals retained")end
        local s=f.entry:status()
        check(s.phase=="blocked" and not f.entry:mount() and #s.terrain_refusals==8,"eighth refusal of one intent is final; no eviction")
        check(s.terrain_refusals[1].index==1 and f.news==1 and f.mounts==0,"first failure and owner preserved")
    end)
    case("17 second-cycle or previously used owner cannot regain terrain retry",function()
        local f=fixture();f.latest.used=true;f.latest.phase="done";f.latest.bike_cleanup_complete=true
        check(f.entry:mount(),"first Entry intent does not itself grant proof")
        local s=f.await();check(s.phase=="blocked" and not f.entry:mount(),"used/done owner never returns to preflight path")
    end)
    case("18 clock reversal and cancellation remain sticky",function()
        local f=fixture();f.refuse();f.now=-1
        check(not f.entry:mount() and f.entry:status().phase=="blocked" and f.mounts==0,"monotonic clock never reset")
        local g=fixture();g.refuse();g.entry:cancel()
        check(not g.entry:mount() and g.entry:status().terrain_refusal_count==1,"cancel leaves retained history and no rearm")
    end)
    case("19 resource proof callback cancellation during refusal stays sticky",function()
        local f=fixture();f.on_status=function()f.on_status=nil;f.entry:cancel()end
        check(f.entry:mount(),"first intent");f.tick(100)
        check(f.entry:status().cancelled and f.mounts==0 and f.stops==1,"proof callback cannot overwrite cancel or duplicate stop")
    end)
    case("20 a first-ride retry from the skateboard says to step off and stays open",function()
        -- The refusal says to move: the rider rides the board somewhere better and presses LB + A there.
        local f=fixture();f.refuse();local prepares=f.prepares
        for _,stock in ipairs({100,300}) do
            f.stock=stock
            local mounted,why=f.entry:mount()
            check(not mounted and why==STEP_OFF,"Mount off foot ("..stock..") says to step off first")
            check(f.entry:status().phase=="preflight_refused" and f.entry:status().preflight_retry_available,"and the retry stays open")
        end
        check(f.entry:help_line()==STEP_OFF and told(f,STEP_OFF),"the HUD and the log say so")
        f.now+=5000;f.tick()
        check(f.entry:help_line()==STEP_OFF,"and the HUD keeps saying so after the notice, not 'No room here'")
        check(f.prepares==prepares and f.mounts==0 and f.stops==0,"nothing is prepared or asked for while on the board")
        f.stock=504;f.position=vector.create(20,.5,0);f.rough=false
        check(f.entry:mount(),"on foot the same retry goes")
        local s=f.await()
        check(s.mount_requested and f.mounts==1 and s.attempts_used==1 and s.terrain_refusal_count==1,
            "one mount, the same intent, and the refusal still recorded")
        -- Without the proof that nothing is held, the press still ends it.
        local g=fixture();g.refuse();g.stock=100;g.latest.startup.pending=true
        check(not g.entry:mount() and g.entry:status().phase=="blocked","a lost proof still blocks")
    end)
    case("21 a first ride's passing survey with the rider on the board waits for the next Mount",function()
        local f=fixture();f.rough=false;f.overlay=true
        check(f.entry:mount(),"first intent");f.tick(100)
        check(f.entry:status().phase=="awaiting_mount","survey passes while overlay delays mount")
        f.stock=100;f.overlay=false;f.tick()
        local s=f.entry:status()
        check(s.phase=="preflight_refused" and s.preflight_retry_available and f.mounts==0 and f.stops==0,
            "no bike asked for, and the retry stays open")
        check(f.entry:help_line()==STEP_OFF and told(f,STEP_OFF),"the HUD and the log say to step off")
        f.now+=5000;f.tick();check(f.entry:help_line()==STEP_OFF,"and the HUD keeps saying so")
        local mounted,why=f.entry:mount()
        check(not mounted and why==STEP_OFF and f.prepares==1,"still on the board, Mount says so again and does no work")
        f.stock=504;f.rough=true
        check(f.entry:mount(),"on foot the same Mount retries");s=f.await()
        f.now+=5000;f.tick()
        check(s.phase=="preflight_refused" and s.terrain_refusal_count==1
            and f.entry:help_line()=="No room here or too steep: move, then hold LB and press A.",
            "a terrain refusal on that retry says so, not to step off")
        f.rough=false
        check(f.entry:mount(),"and the next Mount goes");s=f.await()
        check(s.mount_requested and f.mounts==1 and f.prepares==3,"a new preparation and survey each time, then the bike")
        local g=fixture();g.rough=false;g.overlay=true
        check(g.entry:mount(),"first intent");g.tick(100)
        g.stock=100;g.overlay=false;g.latest.startup.loaded=1;g.tick()
        check(g.entry:status().phase=="blocked" and g.mounts==0,"without the proof that nothing is held, it still stops")
    end)
    case("22 after the notice a moved first-ride survey keeps saying stand still",function()
        local f=fixture();f.rough=false;f.overlay=true
        check(f.entry:mount(),"first intent");f.tick(100)
        f.position=vector.create(.3,.5,0);f.overlay=false;f.tick()
        check(f.entry:status().phase=="preflight_refused","retry open")
        f.now+=5000;f.tick()
        check(f.entry:help_line()==MOVED,"HUD after the notice: "..tostring(f.entry:help_line()))
    end)
    -- Before Core is made there is nothing a Mount can reopen: Mount answers that the bike is stuck. Until 2026-11-04
    -- the HUD said 'That didn't finish. Get on your skateboard, then hold LB and press A.' here, a Mount that only
    -- ever answered the same thing.
    case("23 a first ride that cannot go on says the bike is stuck, not to mount again",function()
        local STUCK="The bike is stuck: restart the game to ride again."
        -- A preparation the SDK refused outright (a timeout asks for a new Mount since t61, case 10).
        local f=fixture();f.on_prepare=function()return false,"native body ABI or producer hook unavailable; another producer may own it"end
        check(f.entry:mount(),"first intent");f.tick(200)
        check(f.entry:status().phase=="blocked" and f.mounts==0,"the preparation was refused")
        check(f.entry:help_line()==STUCK,"at once the HUD says what Mount would: "..tostring(f.entry:help_line()))
        f.stock=100
        local mounted,why=f.entry:mount()
        check(not mounted and why==STUCK,"which Mount does say, on the board too")
        f.now+=5000;f.tick()
        check(f.entry:help_line()==STUCK,"and after its notice: "..tostring(f.entry:help_line()))
        -- A preparation that raised blocks the same way (a stale survey asks for a new Mount since t61, case 11).
        local g=fixture();g.on_prepare=function()error("prepare raised")end
        check(g.entry:mount(),"first intent");g.tick(10)
        check(g.entry:status().phase=="blocked" and g.mounts==0 and g.entry:help_line()==STUCK,"a raised preparation says so too")
        -- A refusal that can be retried keeps its own line.
        local t=fixture();t.refuse();t.now+=5000;t.tick()
        check(t.entry:help_line()=="No room here or too steep: move, then hold LB and press A.","a terrain refusal still says to move")
    end)
    case("24 the bike mode setting is the one key a first ride's storage proof accepts",function()
        local KEY="bmx_settings_v1"
        local function kept(value) return fixture({settings_key=KEY,keys={KEY},values={[KEY]=value}}) end
        local f=kept({schema=1,bike_mode=true})
        check(#f.keys==1 and f.entry:status().phase=="idle","kept at load")
        check(f.entry:next_start_state()==504,"the first ride starts on foot")
        f.refuse()
        check(f.entry:next_start_state()==504,"and its terrain retry does too")
        f.stock=100;check(f.entry:next_start_state()==504,"from the board as well");f.stock=504
        f.position=vector.create(20,.5,0);f.rough=false
        check(f.entry:mount(),"the retry goes with the setting there")
        local s=f.await()
        check(s.mount_requested and f.mounts==1 and f.entry:next_start_state()==nil,"one mount, and no other can start")
        kept({schema=1,bike_mode=false}).refuse()
        -- Anything else in storage still refuses: beside the setting or in place of it, or a setting not main.lua's.
        local changes={function(x) x.keys[#x.keys+1]="retained_lifecycle" end,function(x) x.keys={"retained_lifecycle"} end,
            function(x) x.values[KEY]={schema=1,bike_mode="on"} end,function(x) x.values[KEY]=nil end}
        for i,change in ipairs(changes) do
            local g=kept({schema=1,bike_mode=true});g.refuse();change(g)
            check(not g.entry:mount() and g.entry:status().phase=="blocked" and g.mounts==0,"the retry refuses: "..i)
            check(g.entry:next_start_state()==nil,"and says no Mount can start: "..i)
            local h=kept({schema=1,bike_mode=true});change(h)
            check(h.entry:mount(),"a first Mount: "..i)
            check(h.await().phase=="blocked" and h.mounts==0,"whose terrain refusal blocks: "..i)
        end
        -- Without the option, or malformed, the key is cleared at load, and the refusal finds storage empty.
        local none=fixture({keys={KEY},values={[KEY]={schema=1,bike_mode=true}}})
        check(#none.keys==0 and none.values[KEY]==nil,"cleared without the option")
        none.refuse()
        local bad=kept({schema=1,bike_mode="on"})
        check(#bad.keys==0,"a malformed setting is cleared")
        bad.refuse()
    end)
    case("25 an accepted terrain retry clears a notice still up, so the HUD says the bike is getting ready at once",function()
        -- The notice said why an earlier Mount or retry did not start. Left up for its 4 s, it hid HELP.preparing while
        -- the retry got ready (bmx_playable_entry.lua, the terrain retry's notice=nil).
        local READY="Getting the bike ready: stand still."
        local f=fixture();f.refuse()
        -- On the board the retry says to step off, which is a notice for 4 s.
        f.stock=100
        local mounted,why=f.entry:mount()
        check(not mounted and why==STEP_OFF and f.entry:help_line()==STEP_OFF,"told to step off")
        f.now+=1000;f.tick()
        f.stock=504;f.position=vector.create(20,.5,0);f.rough=false
        check(f.entry:mount() and f.entry:status().phase=="preparing","on foot a second later, the retry is accepted")
        check(f.entry:help_line()==READY,"and the HUD says so at once: "..tostring(f.entry:help_line()))
        f.tick();check(f.entry:help_line()~=STEP_OFF,"and the old notice does not come back: "..tostring(f.entry:help_line()))
        -- The terrain refusal's own notice, still fresh, goes the same way.
        local g=fixture();g.refuse()
        check(g.entry:help_line()=="No room here or too steep: move, then hold LB and press A.","the refusal's line")
        g.position=vector.create(20,.5,0);g.rough=false
        check(g.entry:mount() and g.entry:status().phase=="preparing","an accepted retry straight away")
        check(g.entry:help_line()==READY,"says the bike is getting ready: "..tostring(g.entry:help_line()))
        check(g.await().mount_requested and g.mounts==1,"and the bike is asked for")
    end)
    -- A first ride's Mount pressed while the rider still walks waits for them to stop, before prepare (rest_step in
    -- bmx_playable_entry.lua). In t742 (2026-11-26) a chord pressed at 4.7 m/s was refused 233 ms after it with MOVED,
    -- and the standing chord 5 s later rode. Ticks are 16 ms: 300 ms at rest is the 20th still tick, 2.5 s is 157 ticks.
    local READY="Getting the bike ready: stand still."
    local GET_UP="Press A to get up, then hold LB and press A."
    local COLD="native body producer setup pending; call prepare again explicitly"
    local function stick(f,y) f.pad={left_x=0,left_y=y,right_x=0,right_y=0,left_trigger=0,right_trigger=0,buttons={}} end
    local function walker() local f=fixture();f.rough=false;f.speed=4.7;f.vertical=0;stick(f,1);return f end
    local function stop(f) f.speed=0;f.vertical=0;stick(f,0) end
    -- Ticks while the phase stays "preparing" and no mount is asked for, at most limit times; the last status.
    local function wait_out(f,limit)
        local s
        for _=1,limit do f.tick();s=f.entry:status();if s.phase~="preparing" or s.mount_requested then break end end
        return s
    end
    case("26 a first Mount pressed while walking waits for the rider to stop, then surveys where they stand",function()
        local f=walker()
        check(f.entry:mount(),"first intent");f.tick(30)
        local s=f.entry:status()
        check(s.phase=="preparing" and f.prepares==0 and f.probes==0 and f.mounts==0,
            "nothing prepared or probed while walking: "..s.phase.." prepares="..f.prepares)
        check(f.entry:help_line()==READY and logged(f,"Mount waits for the rider to stop: speed=4.7 vertical=0 stick=pushed")==1,
            "the HUD says to stand still and the wait is logged once")
        check(s.detail=="Waiting for the rider to stop; nothing requested yet.","the menu page says what it waits for")
        stop(f);f.position=vector.create(1,.5,0)
        s=f.await()
        check(s.mount_requested and f.mounts==1 and f.prepares==1 and not told(f,MOVED),
            "one Mount press rides from where the rider stopped, 1 m on")
        check(logged(f,"Rider at rest ")==1 and logged(f,"Mount waits again")==0,"the wait's end is logged once")
    end)
    case("27 a rider still moving 2.5 s into the wait is refused with today's words; the next press standing goes at once",function()
        local f=walker();f.pad=nil
        check(f.entry:mount(),"first intent");local first=f.now+16
        local s=wait_out(f,200)
        check(s.phase=="preflight_refused" and s.preflight_retry_available,"refused with the retry open: "..s.phase)
        local waited=f.now-first
        check(waited>=2500 and waited<2520,"at the bound: "..waited)
        check(f.prepares==0 and f.probes==0 and f.mounts==0 and f.stops==0,"nothing asked of the SDK")
        check(f.entry:help_line()==MOVED and logged(f,"told: "..MOVED)==1
            and s.detail:find("Rider still moving 2500 ms",1,true)~=nil,"today's words, told once, and the reason")
        -- The critic's 15: the retry starts the wait empty (rest={} at the terrain retry), so a standing press goes.
        stop(f);local waits=logged(f,"Mount waits for the rider to stop")
        check(f.entry:mount(),"the next Mount retries");f.tick()
        check(f.prepares==1,"prepared on its first tick")
        s=f.await()
        check(s.mount_requested and f.mounts==1 and logged(f,"Mount waits for the rider to stop")==waits,"rides with no new wait")
    end)
    case("28 a rider still at the first read goes on that tick, as before",function()
        local f=fixture();f.rough=false;f.speed=0;f.vertical=0;stick(f,0)
        local g=fixture();g.rough=false
        check(f.entry:mount() and g.entry:mount(),"first intents");f.tick();g.tick()
        check(f.prepares==1 and g.prepares==1,"prepare on the first tick")
        local nf,ng=0,0
        for _=1,200 do nf+=1;f.tick();if f.entry:status().mount_requested then break end end
        for _=1,200 do ng+=1;g.tick();if g.entry:status().mount_requested then break end end
        check(f.entry:status().mount_requested and nf==ng,"the bike is asked for on the same tick as without the reads")
        check(logged(f,"Mount waits")==0 and logged(f,"Rider at rest")==0,"no wait is logged")
    end)
    case("29 the stick pushed starts the wait though the speed still reads 0",function()
        -- The rows lag the stick by 280 to 370 ms (round nine's walks, t651 to t707).
        local f=fixture();f.rough=false;f.speed=0;f.vertical=0;stick(f,1)
        check(f.entry:mount(),"first intent");f.tick(13)
        check(f.prepares==0 and logged(f,"stick=pushed")==1,"waits while the stick is pushed")
        stick(f,0);f.tick(19)
        check(f.prepares==0,"not before 300 ms at rest")
        f.tick();check(f.prepares==1,"prepared once 300 ms and three reads are at rest")
        check(f.await().mount_requested and f.mounts==1,"then rides")
    end)
    case("30 once the wait has begun, a rise or fall, the air or another state is motion too",function()
        local f=walker();f.pad=nil
        check(f.entry:mount(),"first intent");f.tick()
        f.speed=0;f.vertical=1.9;f.tick(30)
        check(f.prepares==0,"the chord jump's size holds the wait")
        f.vertical=0;f.tick(19);check(f.prepares==0,"300 ms from the landing")
        f.tick();check(f.prepares==1,"then prepares")
        for _,hold in ipairs({"airborne","teleport","state"}) do
            local g=walker();g.pad=nil;check(g.entry:mount(),"first intent");g.tick()
            g.speed=0
            if hold=="airborne" then g.airborne=true elseif hold=="teleport" then g.teleport_pending=true else g.stock=103 end
            g.tick(30)
            check(g.prepares==0 and g.entry:status().phase=="preparing","held by "..hold)
            g.airborne=nil;g.teleport_pending=nil;g.stock=504;g.tick(20)
            check(g.prepares==1,"then prepares: "..hold)
        end
        local h=walker();h.pad=nil;check(h.entry:mount(),"first intent");h.tick()
        h.speed=0;h.vertical=-1.9;h.tick(30);check(h.prepares==0,"a fall holds the wait")
        h.vertical=0;h.tick(19);check(h.prepares==0,"300 ms from the fall's end")
        h.tick();check(h.prepares==1,"then prepares: a fall")
    end)
    case("31 a rider who goes down during the wait is told to get up, and nothing is asked",function()
        for _,down in ipairs({"ragdoll","state300"}) do
            local f=walker();f.skater=true;f.valid=true;f.ragdoll_known=true;f.ragdoll=false
            check(f.entry:mount(),"first intent");f.tick(5)
            if down=="ragdoll" then f.ragdoll=true else f.stock=300 end
            f.tick()
            local s=f.entry:status()
            check(s.phase=="preflight_refused" and f.prepares==0 and f.mounts==0,"refused on that tick: "..down.." "..s.phase)
            check(f.entry:help_line()==GET_UP and told(f,GET_UP),"told to get up: "..down)
            f.ragdoll=false;f.stock=504;stop(f)
            check(f.entry:mount(),"the next Mount: "..down)
            check(f.await().mount_requested and f.mounts==1,"rides: "..down)
        end
    end)
    case("32 a rider who gets on the board during the wait is told to step off, and nothing is asked",function()
        local f=walker();check(f.entry:mount(),"first intent");f.tick(5)
        f.stock=100;f.tick()
        check(f.entry:status().phase=="preflight_refused" and f.prepares==0 and f.mounts==0
            and f.entry:help_line()==STEP_OFF and told(f,STEP_OFF),"refused with the step-off words, no prepare")
    end)
    case("33 a menu pauses the bound: still under it goes 300 ms after it closes, moving gets the rest of its 2.5 s",function()
        -- The critic's 1 and 9: the design's sketch refused a rider standing still as the menu closed.
        local f=walker();check(f.entry:mount(),"first intent");f.tick(63)
        check(f.prepares==0,"waiting after 1 s of walking")
        f.focused=false;stop(f);f.tick(188)
        check(f.entry:status().phase=="preparing" and f.prepares==0
            and f.entry:help_line()=="Getting the bike ready once menus are closed.","the menu holds it")
        f.focused=true;f.tick()
        check(f.entry:status().phase=="preparing" and f.prepares==0,"not refused as the menu closes, 4 s after the press")
        f.tick(18);check(f.prepares==0,"the window starts again after the gap")
        f.tick();check(f.prepares==1,"300 ms after the menu closed")
        check(f.await().mount_requested and not told(f,MOVED),"then rides")
        local g=walker();check(g.entry:mount(),"first intent");g.tick(63)
        g.focused=false;g.tick(188);g.focused=true
        local back=g.now+16
        local s=wait_out(g,200)
        check(s.phase=="preflight_refused" and g.prepares==0 and told(g,MOVED),"still walking: refused")
        local left=g.now-back
        check(left>=1450 and left<=1550,"after the rest of its 2.5 s: "..left)
    end)
    case("34 in bike mode the wait keeps Y's state and its refusal says to press Y",function()
        local Y="Stand still while the bike gets ready. Press Y again."
        local f=walker();f.pad=nil;check(f.entry:set_controls("y"),"bike mode")
        check(f.entry:mount(),"first intent")
        local waiting,held=0,true
        for _=1,200 do
            f.tick();local s=f.entry:status()
            if s.phase~="preparing" then break end
            waiting+=1;held=held and s.hold_state==504
        end
        check(f.entry:status().phase=="preflight_refused" and told(f,Y) and f.entry:help_line()==Y,"the bike mode words")
        check(waiting>=150 and held,"hold_state 504 on every waiting tick: "..waiting)
    end)
    case("35 cancel or unload during the wait asks for nothing afterwards",function()
        for _,how in ipairs({"cancel","unload"}) do
            local f=walker();check(f.entry:mount(),"first intent");f.tick(10)
            check(f.prepares==0,"waiting: "..how)
            if how=="cancel" then f.entry:cancel() else f.entry:unload() end
            stop(f);f.tick(200)
            check(f.prepares==0 and f.mounts==0 and not told(f,MOVED) and logged(f,"Rider at rest")==0,"nothing after "..how)
        end
    end)
    case("36 a terrain retry pressed while walking waits too",function()
        local f=fixture();f.refuse()
        f.rough=false;f.speed=4.7;f.vertical=0;stick(f,1)
        check(f.entry:mount(),"terrain retry");f.tick(30)
        check(f.prepares==1 and f.entry:status().phase=="preparing" and logged(f,"Mount waits for the rider to stop")==1,
            "the retry waits, its prepare not yet called")
        stop(f);local s=f.await()
        check(s.mount_requested and f.mounts==1 and f.prepares==2,"then prepares and rides")
    end)
    case("37 at rest too late to fill 300 ms inside the 2.5 s is refused; at rest by 2.2 s goes",function()
        -- The critic's 10 (its P6): the bound is checked after the window, so the last moment to stop is 2.2 s.
        local f=walker();check(f.entry:mount(),"first intent");local first=f.now+16
        while f.now-first<2300 do f.tick() end
        stop(f);local s=wait_out(f,100)
        check(s.phase=="preflight_refused" and f.prepares==0 and told(f,MOVED),"stopped at 2.3 s: refused")
        local g=walker();check(g.entry:mount(),"first intent");first=g.now+16
        while g.now-first<2100 do g.tick() end
        stop(g)
        check(g.await().mount_requested and g.prepares==1 and not told(g,MOVED),"stopped at 2.1 s: rides")
    end)
    case("38 a walk that starts after a cold prepare is waited for before the next call",function()
        -- The critic's 11 (its P3): the gate reads the rider before every prepare call, not only the first.
        local f=fixture();f.rough=false;f.speed=0;f.vertical=0;stick(f,0)
        local cold=true;f.on_prepare=function() if cold then cold=false;return false,COLD end;return true end
        check(f.entry:mount(),"first intent");f.tick()
        check(f.prepares==1,"prepared at once: still at the first read")
        f.speed=4.7;stick(f,1);f.tick(30)
        check(f.prepares==1 and logged(f,"Mount waits for the rider to stop")==1,"the walk holds the next call")
        stop(f);local s=f.await()
        check(s.mount_requested and f.prepares==2 and f.mounts==1,"then prepares and rides")
    end)
    case("39 a rider who moves again after the wait ended waits again, and the log says so",function()
        -- The critic's 8th design change (its P8).
        local f=walker()
        local cold=true;f.on_prepare=function() if cold then cold=false;return false,COLD end;return true end
        check(f.entry:mount(),"first intent");f.tick(5);stop(f);f.tick(22)
        check(f.prepares==1 and logged(f,"Rider at rest ")==1,"at rest, and the first call answered cold")
        f.speed=3;stick(f,1);f.tick(10)
        check(f.prepares==1 and logged(f,"Mount waits again: the rider moved before the survey; speed=3")==1,"waits again, logged")
        stop(f);local s=f.await()
        check(s.mount_requested and f.prepares==2 and logged(f,"Rider at rest ")==2
            and logged(f,"Mount waits for the rider to stop")==1,"at rest again, logged, then rides")
    end)
    case("40 a jump without a walk starts no wait, though prepare answers cold three times",function()
        -- The critic's 12 (its P2 and P3): an A the game sees is a jump, which the old vertical rule would have waited out.
        local function run(jump)
            local f=fixture();f.rough=false;f.speed=0;f.vertical=0;stick(f,0)
            local calls=0;f.on_prepare=function() calls+=1;if calls<=3 then return false,COLD end;return true end
            check(f.entry:mount(),"first intent")
            local n=0
            for _=1,200 do
                n+=1;f.tick()
                if jump and n==8 then f.vertical=1.9;f.airborne=true end
                if f.entry:status().mount_requested then break end
            end
            return f,n
        end
        local f,nf=run(true);local _,ng=run(false)
        check(f.entry:status().mount_requested and f.prepares==4 and nf==ng and logged(f,"Mount waits")==0,
            "the same ticks to the bike as without the jump: "..nf.." "..ng)
    end)
    case("41 a frame gap over 250 ms restarts the window and does not count toward the bound",function()
        -- The critic's 13: without the pause the gap below would end the wait at 2.59 s.
        local f=walker();check(f.entry:mount(),"first intent");local first=f.now+16
        while f.now-first<2000 do f.tick() end
        check(f.prepares==0,"waiting")
        stop(f);f.tick(10)
        f.now+=400;f.tick()
        check(f.entry:status().phase=="preparing" and f.prepares==0,"the gap neither ends the wait nor counts as rest")
        f.tick(18);check(f.prepares==0,"the window starts again at the gap")
        f.tick();check(f.prepares==1,"300 ms after it")
        check(f.await().mount_requested and not told(f,MOVED),"and rides")
    end)
    case("42 a telemetry read that raises or gives no speed lets the gate pass, with one line; the stick still holds it",function()
        -- The critic's 14 (its P9).
        local f=fixture();f.rough=false
        check(f.entry:mount(),"first intent")
        f.on_telemetry=function() error("telemetry raised") end
        f.tick();f.on_telemetry=nil
        check(f.prepares==1 and logged(f,"Mount's rest check could not read the rider's speed")==1,"passes, logged")
        check(f.await().mount_requested and logged(f,"could not read the rider's")==1,"once, and rides")
        local g=fixture();g.rough=false;stick(g,1)
        check(g.entry:mount(),"first intent");g.tick(10)
        check(g.prepares==0 and logged(g,"could not read the rider's speed")==1
            and logged(g,"Mount waits for the rider to stop: speed=nil vertical=nil stick=pushed")==1,"no speed: the stick holds it")
        stick(g,0);check(g.await().mount_requested and g.prepares==1,"and rides once it is let go")
        local h=fixture();h.rough=false;h.speed=0
        check(h.entry:mount(),"first intent");h.tick()
        check(h.prepares==1 and logged(h,"could not read the rider's vertical speed")==1,"no vertical speed: said once")
    end)
    case("43 a moving read inside the window at rest starts its 300 ms again",function()
        local f=walker();f.pad=nil
        check(f.entry:mount(),"first intent");f.tick(3)
        stop(f);f.tick(10);check(f.prepares==0,"inside the window")
        f.speed=4.7;f.tick();stop(f)
        f.tick(19);check(f.prepares==0,"the window starts again after the moving read")
        f.tick();check(f.prepares==1,"300 ms after it")
        check(f.await().mount_requested and not told(f,MOVED),"and rides")
    end)
    return{cases=cases,assertions=assertions}
end
return Tests