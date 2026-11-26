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
        function R.skater.telemetry()return{watch={state=f.stock}}end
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
    return{cases=cases,assertions=assertions}
end
return Tests