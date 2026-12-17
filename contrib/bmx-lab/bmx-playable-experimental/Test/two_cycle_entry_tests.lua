-- Constructed entry tests with the real pinned survey mathematics. No Host,
-- native physics, game, input injection or admission is exercised by this suite.
local Entry=require("./bmx_playable_entry")
local Survey=require("./ride_r1_record")
local Tests={}
function Tests.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end
    local function copy(v) if type(v)~="table" then return v end;local out={};for k,x in pairs(v) do out[k]=copy(x) end;return out end
    local function cleaned()
        return {phase="done",bike_cleanup_complete=true,bike_authority=false,cleanup_pending=false,
            cleanup_unknown=false,stock_toggle_blocked=false,unloaded=false,stop_latched=true}
    end
    local function fixture(options)
        options=options or {}
        local f={now=0,slot=0,focused=true,gameplay=true,overlay=true,game_menu=false,stock=504,
            position=vector.create(0,.5,0),heading=0,slope=0,airborne=false,new_calls=0,steps=0,mounts=0,stops=0,toggles=0,
            unloads=0,prepares=0,probes=0,probe_tick=0,probe_peak=0,events={},keys=options.keys or {},latest=cleaned()}
        f.latest.phase="idle";f.latest.stop_latched=false
        local R={time={},input={},menu={},skater={},storage={},world={physics={}}}
        function R.time.now() return f.now end
        function R.input.focus()
            if f.on_focus then f.on_focus() end
            return {focused=f.focused,gameplay=f.gameplay,interface_open=f.overlay}
        end
        function R.input.gamepad()
            local pad={left_x=0,left_y=0,right_x=0,right_y=0,left_trigger=0,right_trigger=0,buttons={}}
            for _,name in {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"} do
                pad.buttons[name]=false
            end
            if f.on_pad then return f.on_pad(pad) end
            return pad
        end
        function R.menu.game() if f.on_menu then f.on_menu() end;return {open=f.game_menu} end
        function R.skater.get()
            if f.on_actor then f.on_actor() end
            return {position=f.position,heading=f.heading,airborne=f.airborne}
        end
        function R.skater.telemetry()
            if f.on_telemetry then f.on_telemetry() end
            return {skater=true,airborne=f.airborne,teleport_pending=false,watch={valid=true,state=f.stock,ragdoll_known=true,ragdoll=f.ragdoll==true}}
        end
        function R.storage.keys() if f.keys_raise then error("keys unavailable") end;return f.keys end
        function R.world.physics.prepare()
            f.prepares+=1;f.events[#f.events+1]="prepare"
            if f.on_prepare then return f.on_prepare(f.prepares) end
            return true
        end
        function R.world.probe(from,to)
            f.probes+=1;f.probe_tick+=1;f.probe_peak=math.max(f.probe_peak,f.probe_tick)
            if f.on_probe then f.on_probe(from,to) end
            -- A constructed world for the Return's stand (the kerb of t87): its answer, when it gives one.
            if f.world then local answer=f.world(from,to);if answer~=nil then return answer end end
            if from.y-to.y>1 then
                local y=math.tan(math.rad(f.slope))*from.x
                if f.rough and from.x>f.position.x then y+=.02 end
                return {status="hit",position=vector.create(from.x,y,from.z)}
            end
            if f.obstacle then return {status=f.obstacle,position=vector.create(to.x,to.y,to.z)} end
            return {status="clear"}
        end
        local owner={}
        function owner:status() if f.on_status then f.on_status() end;return copy(f.latest) end
        function owner:step(dt)
            f.steps+=1;f.events[#f.events+1]="step"
            if f.step_raise then error("constructed step failure") end
            if f.on_step then f.on_step(dt) end
            return copy(f.latest)
        end
        function owner:request_mount(slot)
            f.mounts+=1;f.events[#f.events+1]="mount";check(slot==0,"selected slot is preserved")
            if f.on_mount then return f.on_mount() end
            f.latest={phase="following",bike_cleanup_complete=false,bike_authority=true,cleanup_pending=false,
                cleanup_unknown=false,stock_toggle_blocked=true,unloaded=false,stop_latched=false}
            return true
        end
        function owner:request_stop(why)
            f.stops+=1;f.events[#f.events+1]="stop";check(type(why)=="string","stop reason remains explicit")
            f.latest={phase="cleanup",bike_cleanup_complete=false,bike_authority=true,cleanup_pending=true,
                cleanup_unknown=false,stock_toggle_blocked=true,unloaded=false,stop_latched=true}
            if f.on_stop then f.on_stop() end
            return true
        end
        function owner:request_stock_toggle(slot)
            f.toggles+=1;f.events[#f.events+1]="stock";check(slot==0,"stock transaction uses selected slot")
            if f.on_stock then return f.on_stock() end
            f.latest=cleaned();f.latest.stock_toggle_blocked=true;f.latest.cleanup_pending=true
            return true
        end
        function owner:unload()
            f.unloads+=1;f.events[#f.events+1]="unload"
            if f.on_unload then f.on_unload() end
            f.latest=cleaned();f.latest.unloaded=true;return copy(f.latest)
        end
        local Runtime={}
        function Runtime.new(services,config)
            f.new_calls+=1;check(services==R and config.qualification_only==true,"existing private lifecycle contract is preserved")
            return owner
        end
        local old_new=Runtime.new
        Runtime.new_experimental_two_cycle=function(services,config)
            f.experimental_factory=true
            return old_new(services,config)
        end
        function owner:can_prepare_next_mount(expected)
            if f.on_can_prepare then return f.on_can_prepare(expected) end
            return not f.failed_cycle
        end
        function owner:prepare_next_mount(slot,admitted_at_ms)
            f.stepoffs=(f.stepoffs or 0)+1;f.events[#f.events+1]="prepare504"
            f.second_admitted_at=admitted_at_ms
            if f.on_prepare504 then return f.on_prepare504() end
            f.latest=cleaned();f.latest.phase="stock_switching";f.latest.cleanup_pending=true;f.latest.stock_toggle_blocked=true
            return true
        end
        function owner:next_mount_ready()
            if f.on_ready504 then return f.on_ready504() end
            return false,"pending"
        end
        function owner:playable_grade_policy()return options.playable and Survey.PLAYABLE_GRADE_POLICY or nil end
        function owner:observed_onfoot_policy()return options.onfoot and "observed_onfoot_v1" or nil end
        function owner:prepare_next_onfoot(slot,admitted_at_ms)
            check(options.onfoot and f.stock==504 and slot==0,"direct preparation reads the real current on-foot state")
            f.direct_preps=(f.direct_preps or 0)+1;f.second_admitted_at=admitted_at_ms
            return true
        end
        -- As the runtime does: a later press than the current one, no later than now, within its own 60 s.
        function owner:renew_second_admission(admitted_at_ms,renewed_at_ms)
            f.renewals=(f.renewals or 0)+1
            if f.on_renew then return f.on_renew(admitted_at_ms,renewed_at_ms) end
            if admitted_at_ms~=f.second_admitted_at or renewed_at_ms<admitted_at_ms or renewed_at_ms>f.now
                or f.now-renewed_at_ms>=60000 then return false,"No second preparation to renew" end
            f.second_admitted_at=renewed_at_ms
            return true
        end
        function owner:second_preflight_ready(admitted_at_ms)
            f.preflight_proofs=(f.preflight_proofs or 0)+1
            if f.on_preflight_proof then return f.on_preflight_proof(admitted_at_ms) end
            -- The runtime's own window: a proof read with a Mount time 60 s old is refused (reuse6 in game).
            if f.now<admitted_at_ms or f.now-admitted_at_ms>=60000 then return false,"Second Mount admission expired" end
            if (f.stepoffs~=1 and f.direct_preps~=1) or f.mounts~=1 or admitted_at_ms~=f.second_admitted_at or f.stock~=504 then
                return false,"No current unrequested second intent"
            end
            if f.direct_preps then return true,"observed_onfoot" end
            return self:next_mount_ready()
        end
        f.R=R;f.owner=owner
        f.entry=Entry.new(R,Runtime,Survey,{admitted=options.admitted~=false,slot=0,experimental_two_cycle=options.two==true,session_renewable=options.playable==true,auto_return=options.auto_return==true,auto_recover=options.auto_recover,parked_bike=options.parked_bike})
        function f.tick(count)
            for _=1,count or 1 do f.now+=16;f.probe_tick=0;f.entry:step(16) end
        end
        function f.await_stepoff()
            for _=1,80 do
                f.tick()
                local s=f.entry:status()
                if f.stepoffs or s.phase=="blocked" or s.cancelled or s.phase=="unloaded" then return end
            end
            error("bounded fixture did not reach step-off or refusal")
        end
        function f.await_mount()
            for _=1,200 do f.tick();if f.entry:status().mount_requested or f.entry:status().phase=="blocked" then return end end
            error("bounded fixture did not reach mount or refusal")
        end
        function f.riding()
            f.overlay=false;check(f.entry:mount(),"explicit mount intent accepted")
            f.await_mount();check(f.mounts==1,"exactly one lifecycle mount requested");f.tick()
            check(f.entry:status().phase=="riding","actual supplied following status drives visible riding phase")
        end
        return f
    end
    local function first_return(f)
        f.riding()
        check(f.entry:return_to_skateboard(),"explicit first Return accepted")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="skateboard","first actual supplied100 closes Return")
    end
    local function await_terrain(f)
        for _=1,220 do
            f.tick();local s=f.entry:status()
            if s.phase=="preflight_refused" or s.phase=="blocked" or s.mount_requested then return s end
        end
        error("bounded constructed survey did not finish")
    end
    local function second_terrain(f)
        first_return(f);f.rough=true
        check(f.entry:mount(),"one original second intent")
        f.await_stepoff();check(f.stepoffs==1,"one consumed old-owner step-off")
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        f.tick();check(f.entry:status().phase=="preparing","NEW504 ACK precedes survey")
        local s=await_terrain(f)
        check(s.phase=="preflight_refused" and s.attempts_used==2 and f.mounts==1,
            "terrain-only second refusal retains charged intent before new native request")
        check(s.terrain_refusal_count==1 and s.terrain_refusals[1].residual_mm>3,
            "actual full constructed footprint is over unchanged3mm")
        return s
    end
    case("two-cycle completes two explicit cycles and spends third",function()
        local f=fixture({two=true});first_return(f)
        check(f.experimental_factory and f.new_calls==1,"one private manager, never a replacement Runtime.new")
        local before=f.probes
        check(f.entry:mount(),"second intent is accepted once")
        check(f.entry:status().attempts_used==2 and f.stepoffs==nil,"intent2 burned before the deferred old-owner504 request")
        f.await_stepoff();check(f.stepoffs==1,"released settled closed-menu dwell sends one old-owner504 request")
        f.tick(10);check(f.probes==before,"pending504 must never take a new survey")
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        f.tick();check(f.entry:status().phase=="preparing","only acknowledged504 begins preparation")
        f.await_mount();check(f.mounts==2 and f.probes>=before+1260,"second NEW full survey precedes fresh owner mount")
        f.tick();check(f.entry:status().phase=="riding","second supplied following status is visible")
        check(f.entry:return_to_skateboard(),"second explicit Return accepted")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="skateboard" and f.entry:mount(),"third intent begins the next cycle")
        check(f.entry:status().attempts_used==3 and f.entry:status().attempt_limit==8,"a third mount; the cap stays until a create reports reuse")
        check(f.new_calls==1 and f.mounts==2,"fixed manager; the third mount follows its own step-off")
    end)
    case("second Mount chord cannot race the strict equipment baseline",function()
        local f=fixture({two=true});first_return(f)
        local held=true
        f.on_pad=function(pad)pad.buttons.lb=held;pad.buttons.a=held;return pad end
        local admitted=f.now
        check(f.entry:mount(),"second intent is spent while the actual Mount chord is held")
        f.tick(50)
        check(f.stepoffs==nil and f.entry:status().attempts_used==2,"held chord cannot arm an equipment baseline or refund intent")
        held=false;f.airborne=true;f.stock=200;f.tick(45)
        check(f.stepoffs==nil,"known transient airborne stock state cannot arm the baseline")
        f.airborne=false;f.stock=100;f.tick(15)
        check(f.stepoffs==nil,"fresh100 for less than300ms cannot arm")
        held=true;f.tick();held=false;f.tick(18)
        check(f.stepoffs==nil,"a renewed input edge resets the full dwell")
        f.await_stepoff();check(f.stepoffs==1 and f.second_admitted_at==admitted,"one admission preserves the original intent time after release and300ms")
        local probes=f.probes;f.stock=504;f.latest=cleaned();f.on_ready504=function()return false,"stale old ACK"end
        f.tick();check(f.entry:status().phase=="blocked" and f.stepoffs==1 and f.probes==probes,"actual504 cannot replace a newer qualified targetACK")
        check(not f.entry:mount(),"baseline failure cannot retry the spent intent")
        local expired=fixture({two=true});first_return(expired);expired.overlay=true
        check(expired.entry:mount(),"one second intent before bounded wait")
        expired.now+=60000;expired.tick()
        check(expired.stepoffs==nil and expired.entry:status().phase=="blocked","original60s expires even with menus open")
        local unknown=fixture({two=true});first_return(unknown)
        unknown.on_pad=function()return nil end
        check(unknown.entry:mount(),"one second intent before unreadable pad proof")
        unknown.tick();check(unknown.stepoffs==nil and unknown.entry:status().phase=="blocked","missing release evidence is never classified neutral")
    end)
    case("legacy Entry retains one-shot factory and behavior",function()
        local f=fixture();first_return(f)
        check(not f.experimental_factory and f.entry:status().attempt_limit==1,"default uses legacy Runtime.new")
        check(not f.entry:mount() and f.stepoffs==nil,"legacy Return cannot enable a second intent")
    end)
    case("archive/preparation refusal permanently burns attempt2",function()
        local f=fixture({two=true});first_return(f)
        f.on_prepare504=function()return false,"archive refused"end
        local before=f.probes
        check(f.entry:mount(),"intent is accepted before its deferred callback")
        f.await_stepoff()
        check(f.entry:status().attempts_used==1 and f.entry:status().phase=="blocked","deferred refusal stays visible and spends no mount")
        check(f.probes==before and f.mounts==1,"no hidden allocation or survey retry")
    end)
    case("old sampled504 cannot replace private newer equipment ACK",function()
        local f=fixture({two=true});first_return(f);check(f.entry:mount(),"intent2 accepted")
        f.await_stepoff();check(f.stepoffs==1,"old-owner504 request starts before readiness check")
        f.stock=504;f.latest=cleaned();f.on_ready504=function()return false,"stale old ACK"end
        local before=f.probes;f.tick()
        check(f.entry:status().phase=="blocked" and f.probes==before,"private proof refusal blocks survey despite504 sample")
    end)
    case("private ready504 but wrong sampled state is refused",function()
        local f=fixture({two=true});first_return(f);check(f.entry:mount(),"intent2 accepted")
        f.await_stepoff()
        f.latest=cleaned();f.stock=100;f.on_ready504=function()return true,2 end
        f.tick();check(f.entry:status().phase=="blocked" and f.mounts==1,"fresh state check prevents premature survey/mount")
    end)
    case("Cancel during second archive/preparation callback cannot restart",function()
        local f=fixture({two=true});first_return(f)
        f.on_prepare504=function()f.entry:cancel();return true end
        check(f.entry:mount(),"intent accepted before deferred callback")
        f.await_stepoff();check(f.stepoffs==1 and f.entry:status().cancelled,"reentrant Cancel invalidates deferred acceptance")
        f.tick(20);check(f.entry:status().cancelled and f.mounts==1,"no second body after cancellation")
    end)
    case("Cancel during acknowledged504 callback cannot start prepare",function()
        local f=fixture({two=true});first_return(f);check(f.entry:mount(),"intent2 accepted")
        f.await_stepoff()
        f.latest=cleaned();f.stock=504
        f.on_ready504=function()f.entry:cancel();return true,2 end
        local before=f.prepares;f.tick()
        check(f.entry:status().cancelled and f.prepares==before,"no prepare after readiness callback Cancel")
    end)
    case("unload during second preparation cannot start prepare",function()
        local f=fixture({two=true});first_return(f);check(f.entry:mount(),"intent2 accepted")
        f.await_stepoff()
        f.latest=cleaned();f.stock=504
        f.on_ready504=function()f.entry:unload();return true,2 end
        local before=f.prepares;f.tick();check(f.entry:status().phase=="unloaded" and f.prepares==before,"unload remains terminal")
    end)
    case("Return unavailable during step-off cannot send a second transaction",function()
        local f=fixture({two=true});first_return(f);check(f.entry:mount(),"intent2 accepted")
        local before=f.toggles;check(not f.entry:return_to_skateboard(),"old mount proof does not authorize Return during504 setup")
        check(f.toggles==before and f.stepoffs==nil,"no pulse from premature Return while deferred")
        f.await_stepoff();check(f.stepoffs==1,"only the released closed-menu dwell starts step-off")
    end)
    case("prior namespace blocks experimental factory acquisition",function()
        local f=fixture({two=true,keys={"old_marker"}})
        check(not f.entry:mount(),"reload cannot adopt old terminal namespace")
        f.tick(10);check(f.prepares==0 and f.mounts==0 and f.stepoffs==nil,"no native work on reload refusal")
    end)
    case("new survey expiry remains unchanged for second mount",function()
        local f=fixture({two=true});first_return(f);f.overlay=true
        check(f.entry:mount(),"intent2 accepted")
        f.overlay=false;f.await_stepoff();check(f.stepoffs==1,"released closed-menu dwell starts step-off");f.overlay=true
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        for _=1,200 do f.tick();if f.entry:status().phase=="awaiting_mount" then break end end
        check(f.entry:status().phase=="awaiting_mount","fresh second survey waits behind overlay")
        f.now+=45001;f.overlay=false;f.tick()
        check(f.entry:status().phase=="blocked" and f.mounts==1,"old45s TTL is never extended for remount")
    end)
    case("second survey movement failure remains terminal",function()
        local f=fixture({two=true});first_return(f);f.overlay=true
        check(f.entry:mount(),"intent2 accepted")
        f.overlay=false;f.await_stepoff();check(f.stepoffs==1,"released closed-menu dwell starts step-off");f.overlay=true
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        for _=1,200 do f.tick();if f.entry:status().phase=="awaiting_mount" then break end end
        f.position=vector.create(1,.5,0);f.overlay=false;f.tick()
        check(f.entry:status().phase=="blocked" and f.mounts==1,"fresh original movement guard is retained")
    end)
    case("failed first cycle cannot advertise or admit another attempt",function()
        local f=fixture({two=true});f.riding();f.failed_cycle=true
        check(f.entry:return_to_skateboard(),"explicit cleanup Return remains available")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="spent" and not f.entry:mount(),"a cycle Core will not qualify refuses Mount and says so")
        check(f.stepoffs==nil and f.mounts==1,"no step-off or allocation before that cycle's own checks")
    end)    case("Root-approved narrower second Mount refuses already-onfoot504",function()
        local f=fixture({two=true});first_return(f);f.stock=504
        check(not f.entry:mount(),"second intent is not an optional manual504 rearm")
        check(f.entry:status().attempts_used==1 and f.entry:status().phase=="skateboard","the refused Mount spends nothing")
        check(f.stepoffs==nil and f.mounts==1 and not f.entry:mount(),"no archive/stock/body retry from already504")
    end)
    case("second Mount waits for both menus to close and sends once",function()
        local f=fixture({two=true});first_return(f);f.overlay=true
        local before=f.probes
        check(f.entry:mount(),"second intent armed in overlay")
        check(f.entry:status().attempts_used==2 and f.stepoffs==nil,"intent spent without menu callback pulse")
        check(not f.entry:mount(),"duplicate pending intent refused")
        f.tick(10);check(f.stepoffs==nil and f.probes==before,"overlay-open ticks send no step-off or survey")
        f.overlay=false;f.game_menu=true;f.tick(10)
        check(f.stepoffs==nil,"game menu also blocks step-off")
        f.game_menu=false;f.await_stepoff();check(f.stepoffs==1,"released closed-menu dwell sends exactly once")
        f.tick(10);check(f.stepoffs==1 and f.probes==before,"pending504 status cannot resend or survey")
        check(not f.entry:mount() and f.entry:status().attempts_used==2,"pending readiness never rearms intent")
    end)
    case("Cancel before closing menus suppresses deferred second request",function()
        local f=fixture({two=true});first_return(f);f.overlay=true
        check(f.entry:mount(),"second intent armed")
        f.entry:cancel();f.overlay=false;f.tick(10)
        check(f.entry:status().cancelled and f.stepoffs==nil and f.mounts==1,"cancel suppresses pending request permanently")
        check(not f.entry:mount() and f.entry:status().attempts_used==2,"cancel does not refund second intent")
    end)
    case("unload before closing menus suppresses deferred second request",function()
        local f=fixture({two=true});first_return(f);f.overlay=true
        check(f.entry:mount(),"second intent armed")
        f.entry:unload();f.overlay=false;f.tick(10)
        check(f.entry:status().phase=="unloaded" and f.stepoffs==nil and f.mounts==1,"unload suppresses pending request")
        check(not f.entry:mount() and f.entry:status().attempts_used==2,"unload leaves intent spent")
    end)
    case("lost old-owner cleanup proof while pending refuses without request",function()
        local f=fixture({two=true});first_return(f);f.overlay=true
        check(f.entry:mount(),"second intent armed")
        f.latest.cleanup_unknown=true;f.overlay=false;f.tick()
        check(f.entry:status().phase=="blocked" and f.stepoffs==nil,"fresh old-owner proof required on request tick")
        check(not f.entry:mount() and f.mounts==1,"proof failure is not a retry")
    end)
    case("changed stock100 while pending refuses without request",function()
        local f=fixture({two=true});first_return(f);f.overlay=true
        check(f.entry:mount(),"second intent armed")
        f.stock=504;f.overlay=false;f.tick()
        check(f.entry:status().phase=="blocked" and f.stepoffs==nil,"fresh100 still required after menus close")
        check(not f.entry:mount() and f.entry:status().attempts_used==1,"a step-off that never ran spends no mount")
    end)
    case("request callback reentry cannot resend deferred step-off",function()
        local f=fixture({two=true});first_return(f)
        f.on_prepare504=function()
            check(not f.entry:mount(),"reentrant Mount refused after intent burn")
            f.entry:step(16)
            return true
        end
        check(f.entry:mount(),"second intent armed")
        f.await_stepoff()
        check(f.stepoffs==1 and f.entry:status().cancelled and f.mounts==1,"reentrant tick cancels without duplicate request/body")
    end)
    case("Cancel during fresh menu proof suppresses deferred request",function()
        local f=fixture({two=true});first_return(f)
        check(f.entry:mount(),"second intent armed")
        f.on_focus=function()f.on_focus=nil;f.entry:cancel()end
        f.tick(10)
        check(f.entry:status().cancelled and f.stepoffs==nil,"cancel during environment read wins before owner callback")
    end)
    local function fall(f,issue)
        f.latest=cleaned();f.latest.phase="stopping";f.latest.bike_cleanup_complete=false
        f.latest.bike_authority=true;f.latest.cleanup_pending=true;f.latest.stock_toggle_blocked=true
        f.latest.stop_reason="subordinate requested stop"
        f.latest.ride={stop_requested=true,issue=issue}
        f.tick()
    end
    case("with auto_return a ride that stopped hands back without asking",function()
        local f=fixture({two=true,auto_return=true});f.riding()
        fall(f,"measured tilt 55.8 deg over the 55 deg Ride stop")
        check(f.entry:status().recovery_pending and f.stops==1,"a fall starts Recover on its own")
        local g=fixture({two=true,auto_return=true});g.riding()
        fall(g,"rider came off the bike")
        check(g.entry:status().recovery_pending and g.stops==1,"coming off the bike is a fall")
        local k=fixture({two=true,auto_return=true});k.riding()
        fall(k,"hit something at 7.5 m/s")
        check(k.entry:status().recovery_pending and k.stops==1,"a hit is a fall")
        local h=fixture({two=true,auto_return=true});h.riding()
        fall(h,"input source began cleanup")
        check(h.entry:status().return_requested and not h.entry:status().recovery_pending,"any other stop goes back to the board")
    end)
    case("explicit tilt recovery waits for clean Return and fresh504 survey",function()
        local f=fixture({two=true});f.riding()
        fall(f,"measured tilt 55.8 deg over the 55 deg Ride stop")
        check(f.entry:status().phase=="fallen" and f.entry:status().recovery_available,"known tilt is visible without restarting")
        check(f.toggles==0 and f.stops==0 and f.mounts==1,"fall observation alone sends no recovery command")
        check(f.entry:recover() and f.entry:status().recovery_pending,"one explicit Recover intent is accepted")
        check(not f.entry:recover() and f.stops==1,"repeated Recover never resends Return")
        f.tick(5);check(f.toggles==0 and f.mounts==1,"incomplete cleanup blocks stock input and a new mount")
        f.latest=cleaned();f.overlay=true;f.tick()
        check(f.toggles==0,"menu-open cleanup proof never sends stock input")
        f.overlay=false;f.tick();check(f.toggles==1 and f.mounts==1,"one existing stock transaction after clean proof")
        local probes=f.probes
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="stepping_off" and f.entry:status().attempts_used==2
            and not f.entry:status().recovery_pending and f.stepoffs==nil,"actual100 consumes the single fresh Mount intent before callbacks")
        f.await_stepoff();check(f.stepoffs==1 and f.probes==probes,"existing deferred504 request precedes all new survey work")
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        f.tick();f.await_mount();f.tick()
        check(f.mounts==2 and f.probes>=probes+1260 and f.entry:status().phase=="riding","fresh504 ACK and complete fresh survey precede mount two")
        check(f.new_calls==1 and f.entry:status().fall_reason==nil,"same bounded manager; the old fall is not shown once mount two rides")
        fall(f,"measured tilt 56.0 deg over the 55 deg Ride stop")
        check(f.entry:status().recovery_available and f.entry:recover() and f.mounts==2,"a second fall recovers like the first, spending another mount")
    end)
    case("explicit recovery can wait for known300 within its original stop window",function()
        local function pending_fall()
            local f=fixture({two=true});f.riding()
            fall(f,"measured tilt 55.8 deg over the 55 deg Ride stop")
            local stop=f.now
            check(f.entry:recover(),"one explicit Recover starts existing stop/Return")
            f.latest=cleaned();f.latest.stop_ms=stop;f.latest.stock_requested=false
            f.latest.initial_readiness={level="constructed",wipeouts=0}
            f.stock=300;f.level="constructed";f.ragdoll_known=true
            f.R.level={current=function()return{name=f.level}end}
            function f.R.skater.telemetry()
                return{skater=true,airborne=false,teleport_pending=false,
                    watch={valid=true,state=f.stock,ragdoll_known=f.ragdoll_known,ragdoll=f.stock==300,wipeouts=0}}
            end
            return f
        end
        local f=pending_fall();f.tick(5)
        check(f.entry:status().phase=="returning" and f.entry:status().recovery_pending
            and f.toggles==0 and f.mounts==1,"known300 waits after full cleanup without stock input or allocation")
        f.stock=504;f.tick()
        check(f.toggles==1 and f.mounts==1,"actual grounded504 permits exactly the existing stock transaction")
        f.latest=cleaned();f.stock=100
        f.latest.equipment={phase="done",outcome="target_observed",initial_state=504,expected_state=100,
            retained=false,acknowledged=true,qualified_transition=true,current_transition=true,unloaded=false,storage_fault=false,
            terminal_receipt={terminal=true,claim_released=true,report_debt=false,quarantined=false}}
        f.tick();f.await_stepoff()
        check(f.stepoffs==1 and f.entry:status().attempts_used==2,"supplied clean stock100ACK precedes one remaining explicit recovery handoff")
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        f.tick();f.await_mount();f.tick()
        check(f.mounts==2 and f.entry:status().phase=="riding","fresh504ACK and full survey still precede the new mounted session")
        -- A rider still down past stop+20 s used to end the recovery for good here. The ordinary Return now waits
        -- for them, still with no stock input, and switches once they stand.
        local expired=pending_fall();expired.tick();expired.now+=20000;expired.tick(5)
        check(expired.entry:status().phase=="returning" and expired.entry:status().recovery_pending
            and expired.toggles==0 and expired.mounts==1,"known300 past stop+20s waits on, with no stock input")
        expired.stock=504;expired.tick()
        check(expired.toggles==1 and expired.mounts==1,"standing up after it permits exactly the existing stock transaction")
        local unknown=pending_fall();unknown.ragdoll_known=false;unknown.tick()
        check(unknown.entry:status().phase=="blocked" and unknown.toggles==0,"unknown ragdoll context is never treated as a recoverable wait")
        local missing=pending_fall();missing.latest.stop_ms=nil;missing.tick()
        check(missing.entry:status().phase=="blocked" and missing.toggles==0,"missing original stop time cannot create a new recovery deadline")
        local changed=pending_fall();changed.tick();changed.level="other";changed.tick()
        check(changed.entry:status().phase=="blocked" and changed.toggles==0,"fresh level mismatch ends waiting before any stock request")
        -- A knock-down reaches this wait with the rider in any state. One it cannot read, or a rider ragdolled on foot
        -- after a known300, is left to the ordinary Return to wait for; both used to end the recovery for good.
        local odd=pending_fall();odd.stock=0;odd.tick(5)
        check(odd.entry:status().phase=="returning" and odd.entry:status().recovery_pending and odd.toggles==0,
            "a state the wait cannot read waits on, with no stock input")
        local rag=pending_fall();rag.tick();rag.stock=504
        function rag.R.skater.telemetry()
            return {skater=true,airborne=false,teleport_pending=false,
                watch={valid=true,state=504,ragdoll_known=true,ragdoll=true,wipeouts=0}}
        end
        rag.on_stock=function() return false,"Stock request refused by fresh readiness or cancelled intent." end
        rag.tick(5)
        check(rag.entry:status().phase=="returning" and rag.entry:status().recovery_pending and rag.toggles==1,
            "ragdolled on foot after a known300, Core is asked and refuses, and the Return waits")
    end)
    case("roll fall can recover after a separately completed Return",function()
        local f=fixture({two=true});f.riding()
        fall(f,"measured roll rate 8.25 rad/s over the 8 rad/s Ride stop")
        check(f.entry:status().phase=="fallen" and f.entry:return_to_skateboard(),"existing measured roll diagnostic enables the same guarded flow")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="skateboard" and f.mounts==1,"Return alone never requests a fresh Mount")
        check(f.entry:recover() and f.stops==1,"Recover after Return does not repeat the stock transaction or Stop")
        f.tick();check(f.entry:status().attempts_used==2 and f.stepoffs==nil,"next tick consumes one ordinary second Mount intent")
    end)
    case("closed nonfall and unknown cleanup cannot recover",function()
        local closed=fixture({two=true,admitted=false})
        check(not closed.entry:recover(),"closed admission never gains a recovery intent")
        for _,issue in {"selected riding pad unavailable or malformed","native command outcome unknown","measured tilt unavailable"} do
            local f=fixture({two=true});f.riding();fall(f,issue)
            check(f.entry:status().phase=="stopped" and not f.entry:recover(),"arbitrary Source/native/measurement faults are not fall recovery")
            f.tick(5);check(f.toggles==0 and f.mounts==1,"fault classification never sends stock or remount commands")
        end
        local f=fixture({two=true});f.riding();fall(f,"measured tilt 55.8 deg over the 55 deg Ride stop")
        check(f.entry:recover(),"known first fall intent starts once")
        f.latest.cleanup_unknown=true;f.tick(5)
        check(f.entry:status().recovery_pending and f.toggles==0 and f.mounts==1,
            "unknown cleanup holds the queued intent without any stock or Mount")
    end)
    case("recovery Cancel unload and successor failure never replay",function()
        for _,operation in {"cancel","unload"} do
            local f=fixture({two=true});f.riding();fall(f,"measured tilt 55.8 deg over the 55 deg Ride stop")
            check(f.entry:recover(),"one recover intent before explicit cancellation")
            f.entry[operation](f.entry);f.latest=cleaned();f.stock=100;f.tick(5)
            check(not f.entry:status().recovery_pending and f.mounts==1 and f.stepoffs==nil,"cancel/unload clears pending recovery before later clean status")
        end
        local f=fixture({two=true});f.riding();fall(f,"measured tilt 55.8 deg over the 55 deg Ride stop")
        check(f.entry:recover(),"one recover before successor proof")
        f.latest=cleaned();f.stock=100;f.failed_cycle=true;f.tick(5)
        check(f.entry:status().phase=="spent" and not f.entry:status().recovery_pending and f.mounts==1,"failed successor proof clears intent and never mounts")
        local g=fixture({two=true});g.riding();fall(g,"measured tilt 55.8 deg over the 55 deg Ride stop")
        check(g.entry:recover(),"one recover before equipment refusal")
        g.latest=cleaned();g.on_stock=function()return false,"constructed stock refusal" end;g.tick(5)
        check(g.entry:status().phase=="returning" and g.entry:status().recovery_pending
            and g.toggles==1 and g.mounts==1,"stock refusal waits to ask again and is not converted into a Mount")
    end)
    -- The later ride's first try and its terrain retry both wait in second_quiet (bmx_playable_entry.lua).
    local RETRY_QUIET_HELP="Getting the bike ready here: stand still and let go of the controls."
    case("second terrain retry keeps intent and step-off then repeats full survey",function()
        local f=fixture({two=true,playable=true});second_terrain(f)
        local probes,prepares=f.probes,f.prepares
        local held=true;f.on_pad=function(p) p.buttons.lb=held;p.buttons.a=held;return p end
        f.rough=false;f.position=vector.create(4,.5,0)
        local admitted=f.now
        check(f.entry:mount(),"explicit terrain retry accepted on existing second intent")
        check(f.renewals==1 and f.second_admitted_at==admitted,"the retry press is the intent's new Mount time")
        f.tick(45)
        check(f.probes==probes and f.prepares==prepares and f.mounts==1 and f.stepoffs==1,
            "held retry chord delays all preparation and never repeats Y")
        -- The retry waits in second_quiet with every control at rest, so its line says to let go, as the first try's.
        check(f.entry:help_line()==RETRY_QUIET_HELP,"the held retry's HUD says to let go: "..tostring(f.entry:help_line()))
        held=false;f.tick(38)
        check(f.probes==probes and f.mounts==1,"less than600ms neutral cannot start a new survey")
        check(f.entry:help_line()==RETRY_QUIET_HELP,"under 600 ms at rest the line stays: "..tostring(f.entry:help_line()))
        f.tick(3)
        check(f.probes>probes,"600 ms neutral lets the terrain retry start its survey: "..f.entry:status().phase)
        check(f.entry:help_line()~=RETRY_QUIET_HELP,"the survey started, the wait's line is gone: "..tostring(f.entry:help_line()))
        f.await_mount()
        check(f.mounts==2 and f.stepoffs==1 and f.new_calls==1 and f.second_admitted_at==admitted,
            "one fresh owner request after the retry press, no replacement manager or step-off")
        local counts=Survey.survey_counts()
        check(counts.floor==180 and counts.obstacle==1080 and counts.obstacle_ticks==35
            and counts.probes==1295 and Survey.SURVEY_RAYS_PER_TICK==32,
            "unchanged180floor+1080obstacle+35check rays and32ray per-tick policy")
        check(f.probes-probes==counts.probes,
            string.format("fresh complete survey probe count: got%d expected%d",f.probes-probes,counts.probes))
        check(f.probe_peak<=Survey.SURVEY_RAYS_PER_TICK,
            string.format("original per-tick probe budget: got%d limit%d",f.probe_peak,Survey.SURVEY_RAYS_PER_TICK))
        check(f.entry:status().attempts_used==2 and f.entry:status().terrain_refusal_count==1,
            "attempt and retained numeric history never refunded")
        check(not f.entry:mount(),"a native request permanently closes this retry seam")
    end)
    case("second terrain retry's wait says to let go in bike mode's words too",function()
        local f=fixture({two=true,playable=true});second_terrain(f)
        check(f.entry:set_controls("y"),"bike mode's words")
        local probes=f.probes
        local held=true;f.on_pad=function(p) p.buttons.y=held;return p end
        f.rough=false;f.position=vector.create(4,.5,0)
        check(f.entry:mount(),"explicit terrain retry accepted")
        f.tick(45)
        check(f.probes==probes and f.entry:help_line()==RETRY_QUIET_HELP,
            "the held retry's HUD says to let go: "..tostring(f.entry:help_line()))
        held=false;f.tick(41)
        check(f.probes>probes and f.entry:help_line()~=RETRY_QUIET_HELP,
            "at rest the survey starts and the line goes: "..tostring(f.entry:help_line()))
    end)
    case("second terrain proof loss is sticky and never repeats native work",function()
        for _,kind in {"cleanup","ack","missingproof","state","pad"} do
            local f=fixture({two=true,playable=true});second_terrain(f)
            local probes,prepares=f.probes,f.prepares;f.rough=false
            if kind=="cleanup" then f.latest.cleanup_unknown=true
            elseif kind=="ack" then f.on_preflight_proof=function()return false,"newACK lost" end
            elseif kind=="missingproof" then f.owner.second_preflight_ready=nil
            elseif kind=="state" then f.stock=100
            else f.on_pad=function()return nil end end
            local accepted=f.entry:mount()
            if kind=="state" then check(accepted and f.entry:status().phase=="stepping_off","back on the board, this Mount starts a new cycle")
            elseif kind=="pad" then check(accepted,"pending retry before malformed new pad read");f.tick()
            else check(not accepted,"exact prior proof required before retry") end
            -- Back on the board with a clean ride, Mount starts a whole new cycle rather than a terrain retry.
            if kind~="state" then
            check(f.entry:status().phase=="blocked" and not f.entry:mount(),"proof loss cannot become another terrain retry")
            check(f.mounts==1 and f.stepoffs==1 and f.probes==probes and f.prepares==prepares,
                "no body request, Y or survey after unknown proof")
            end
        end
    end)
    case("each terrain retry press arms its own 60 seconds, and nothing else does",function()
        -- reuse6 in game: the third press came 74 s after the step-off and blocked the rest of the launch.
        local f=fixture({two=true,playable=true});second_terrain(f);f.rough=false
        local original=f.second_admitted_at
        f.now=original+74000
        check(f.entry:mount(),"a retry long after the step-off's press is still a retry")
        check(f.second_admitted_at==original+74000 and f.entry:status().phase=="preparing","the press renews the Mount time")
        f.await_mount()
        check(f.mounts==2 and f.stepoffs==1 and f.new_calls==1,"the retry mounts with no second step-off or manager")
        local g=fixture({two=true,playable=true});second_terrain(g);g.rough=false
        g.now=g.second_admitted_at+30000
        local pressed=g.now;check(g.entry:mount(),"one pending terrain retry")
        g.on_pad=function(p)p.buttons.a=true;return p end;g.tick(4)
        check(g.entry:status().phase=="preparing","held controls keep the retry preparing")
        g.now=pressed+50000
        check(not g.entry:mount() and g.renewals==1 and g.second_admitted_at==pressed,
            "a Mount press while the retry prepares renews nothing")
        g.now=pressed+60000;g.tick()
        check(g.entry:status().phase=="blocked" and g.second_admitted_at==pressed and g.mounts==1 and g.stepoffs==1,
            "held controls cannot turn retry time into a fresh arm window")
        local h=fixture({two=true,playable=true});second_terrain(h)
        local probes,prepares=h.probes,h.prepares
        h.on_renew=function()return false,"constructed renewal refusal" end
        check(not h.entry:mount() and h.entry:status().phase=="blocked","a refused renewal is no retry")
        check(h.mounts==1 and h.stepoffs==1 and h.probes==probes and h.prepares==prepares,"refusal admits no native or survey work")
        -- Two slow retries in a row: the second renews from its own press, not the first retry's.
        local i=fixture({two=true,playable=true});second_terrain(i)
        local first=i.second_admitted_at
        i.now=first+50000
        check(i.entry:mount() and i.renewals==1 and i.second_admitted_at==first+50000,"a first slow retry renews")
        local s=await_terrain(i)
        check(s.phase=="preflight_refused" and s.terrain_refusal_count==2,"its survey refuses the ground again")
        i.rough=false;i.now=first+115000
        check(i.entry:mount(),"a second retry 65 s after the first is still a retry: "..tostring(i.entry:status().detail))
        check(i.renewals==2 and i.second_admitted_at==first+115000 and i.entry:status().phase=="preparing",
            "the second retry renews from its own press")
        i.await_mount()
        check(i.mounts==2 and i.stepoffs==1 and i.new_calls==1,"the second retry mounts with no new step-off")
    end)
    case("eight terrain refusals of one Mount intent never allocate or evict",function()
        local f=fixture({two=true,playable=true});second_terrain(f)
        for count=2,8 do
            check(f.entry:mount(),"explicit bounded terrain retry")
            local s=await_terrain(f)
            check(s.terrain_refusal_count==count,"same existing refusal history appends")
            check(f.mounts==1 and f.stepoffs==1 and f.new_calls==1,"terrain refusals cannot create new owners or repeat stock")
        end
        local s=f.entry:status()
        check(s.phase=="blocked" and #s.terrain_refusals==8 and s.terrain_refusals[1].index==1,
            "eighth refusal of one intent is final without dropping the first")
        check(not f.entry:mount(),"no ninth terrain attempt in that intent")
    end)
    case("terrain refusals of separate Mount intents do not add up",function()
        local f=fixture({two=true,playable=true});first_return(f)
        f.on_preflight_proof=function(at) return at==f.second_admitted_at and f.stock==504,2 end
        -- Each later intent steps off, then refuses `refusals` times before clear ground mounts: nine in the launch.
        for intent,refusals in ipairs({5,4}) do
            f.rough=true;check(f.entry:mount(),"intent "..(intent+1).." accepted")
            local stepoffs=f.stepoffs or 0
            for _=1,80 do f.tick();if f.stepoffs and f.stepoffs>stepoffs then break end end
            check(f.stepoffs==stepoffs+1,"intent "..(intent+1).." steps off once")
            f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end;f.tick()
            for count=1,refusals do
                local s=await_terrain(f)
                check(s.phase=="preflight_refused" and s.terrain_refusal_count==count,
                    "refusal "..count.." of intent "..(intent+1).." is a retry: "..tostring(s.detail))
                if count<refusals then check(f.entry:mount(),"terrain retry") end
            end
            f.rough=false;check(f.entry:mount(),"retry on clear ground")
            f.await_mount();f.tick()
            check(f.mounts==intent+1 and f.entry:status().phase=="riding","intent "..(intent+1).." mounts")
            check(f.entry:return_to_skateboard(),"Return");f.latest=cleaned();f.stock=100;f.tick()
            check(f.entry:status().phase=="skateboard","back on the board")
        end
    end)
    case("second obstacle or native refusal never gains terrain retry",function()
        local f=fixture({two=true,playable=true});first_return(f)
        check(f.entry:mount(),"second intent before unknown obstacle result");f.await_stepoff()
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end;f.obstacle="unavailable"
        local s=await_terrain(f)
        check(s.phase=="preflight_refused" and s.terrain_refusal_count==1,"an obstacle is somewhere to move away from")
        check(f.mounts==1 and f.stepoffs==1,"unknown query never sends new allocation or Y")
        local g=fixture({two=true,playable=true});second_terrain(g);g.rough=false
        g.on_mount=function()return false,"constructed native refusal" end
        check(g.entry:mount(),"one resurvey intent before native refusal")
        g.await_mount();g.tick()
        check(g.entry:status().phase=="blocked" and g.mounts==2 and g.stepoffs==1 and not g.entry:mount(),
            "native-request refusal stays spent even after successful terrain retry")
    end)
    case("terrain proof callback cancellation keeps its terminal phase",function()
        for _,operation in {"cancel","unload"} do
            local f=fixture({two=true,playable=true});second_terrain(f);f.rough=false
            check(f.entry:mount(),"one terrain retry before later proof callback cancellation")
            local stopped=f.stops
            f.on_preflight_proof=function()
                f.entry[operation](f.entry)
                return false,"cancelled during private proof"
            end
            for _=1,80 do
                f.tick();local phase=f.entry:status().phase
                if phase=="cancelled" or phase=="unloaded" or phase=="blocked" then break end
            end
            check(f.entry:status().phase==(operation=="cancel" and "cancelled" or "unloaded"),
                "reentrant cancellation is checked before a false proof can replace its phase")
            check(f.stops==stopped+(operation=="cancel" and 1 or 0),"no extra stop callback after cancelled/unloaded proof")
            check(f.mounts==1 and f.stepoffs==1 and not f.entry:mount(),"no allocation/Y or retry after cancellation")
        end
    end)
    -- An explicit Return measures where to put the rider once the switch is done. In the user's log of 2026-11-02
    -- the SDK revoked (19:31:56) or expired (19:33:11) that switch's Y in warmup while the controller was held, so
    -- no Y reached the game, and the Return stopped at once where one without a placement would press again.
    local function measured_return(f)
        f.placements=0
        function f.R.input.allowed() return true end
        f.R.level={current=function() return {name="constructed"} end}
        function f.R.skater.telemetry()
            return {skater=true,airborne=false,teleport_pending=false,
                watch={valid=true,state=f.stock,ragdoll_known=true,ragdoll=false,wipeouts=0}}
        end
        function f.R.skater.teleport() f.placements+=1;return true end
        function f.owner:request_return()
            self:request_stop("explicit return to skateboard")
            return true,table.freeze({schema="measured_return_position_v1",ground=table.freeze({0,0,0}),
                actor_floor_clearance_m=.5,heading=0,level="constructed",wipeouts=0,stop_ms=f.now,expires_ms=f.now+20000})
        end
        check(f.entry:return_to_skateboard() and f.entry:status().return_position~=nil,"an explicit Return carries its placement")
        f.latest=cleaned();f.tick()
        check(f.toggles==1 and f.entry:status().stock_attempted,"finished cleanup arms one stock switch")
    end
    -- The switch's transaction as the lifecycle reports it once it is over; by default one whose Y never published.
    local function switch_ended(f,change)
        f.latest=cleaned()
        f.latest.equipment={phase="done",outcome="failed",reason="no_confirmed_report_pair",attempt=f.toggles,
            initial_state=504,expected_state=100,retained=false,acknowledged=true,qualified_transition=false,
            current_transition=false,unloaded=false,storage_fault=false,
            terminal_receipt={terminal=true,claim_released=true,report_debt=false,quarantined=false}}
        if change then change(f.latest.equipment) end
        f.tick()
    end
    case("an explicit Return whose stock press sends no Y presses again and reaches the skateboard",function()
        local f=fixture({two=true});f.riding();measured_return(f)
        local held=true
        f.on_pad=function(pad) pad.buttons.rb=held;return pad end
        switch_ended(f)
        local s=f.entry:status()
        check(s.phase=="returning" and s.return_requested and not s.stock_attempted and s.return_position==nil,
            "the Return goes on without its placement instead of stopping")
        f.tick(20);check(f.toggles==1 and f.entry:status().phase=="returning","the next press waits for the controls to be let go")
        held=false;f.tick();check(f.toggles==2,"let go, the switch is armed once more")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="skateboard" and f.placements==0 and f.toggles==2,
            "the second press reaches the skateboard where the rider stands, with nothing placed")
        -- Pressing again keeps the bound every Return has: four more goes, then it stops.
        local g=fixture({two=true});g.riding();measured_return(g)
        for _=1,5 do switch_ended(g);g.tick() end
        check(g.toggles==5 and g.entry:status().phase=="blocked"
            and g.entry:status().detail:find("without an observed skateboard",1,true),"five presses that all fail end the Return")
        -- A switch that still holds its claim, is unresolved, faulted storage, or matched its target without the
        -- ACK keeps the existing refusal, and so does one after the rider has been placed.
        for _,change in {function(e) e.retained=true end,function(e) e.outcome="unresolved" end,
            function(e) e.storage_fault=true end,function(e) e.outcome="target_observed";e.acknowledged=false end} do
            local h=fixture({two=true});h.riding();measured_return(h);switch_ended(h,change)
            check(h.entry:status().phase=="blocked" and h.toggles==1 and h.placements==0,"the placement guard still refuses")
        end
        local p=fixture({two=true});p.riding();measured_return(p);p.stock=100
        switch_ended(p,function(e)
            e.outcome="target_observed";e.qualified_transition=true;e.current_transition=true
        end)
        check(p.placements==1 and p.entry:status().return_position.attempted,"a matched switch places the rider once")
        switch_ended(p);check(p.entry:status().phase=="blocked" and p.placements==1 and p.toggles==1,
            "once placed, a later failed report never drops the placement or presses again")
    end)
    case("a switch that matches its target too late to place the rider still reaches the skateboard",function()
        -- One queued placement needs 5.1 s of the 20 s after the stop. A Y that waited for a held controller, or for
        -- the game to be in front, can match its target with less left. Nothing has been placed then, and the rider
        -- is on the board, so the Return finishes there instead of stopping.
        local function matched(e) e.outcome="target_observed";e.qualified_transition=true;e.current_transition=true end
        for _,left in {5100,2000,0,-3000} do
            local f=fixture({two=true});f.riding();local stop=f.now;measured_return(f);f.stock=100
            f.now=stop+20000-left-16;switch_ended(f,matched)
            local s=f.entry:status()
            check(s.phase=="skateboard" and f.placements==0 and f.toggles==1 and s.return_position==nil,
                left.." ms of the window left ends on the board with nothing placed: "..tostring(s.detail))
        end
        -- 16 ms more than one placement needs still places the rider, as before.
        local g=fixture({two=true});g.riding();local stop=g.now;measured_return(g);g.stock=100
        g.now=stop+20000-5116-16;switch_ended(g,matched)
        check(g.placements==1 and g.entry:status().return_position.attempted,"a placement that fits is still made")
        g.tick(30);check(g.entry:status().phase=="skateboard" and g.entry:status().return_position.observed,"and seen there")
        -- The window can also close during the reads before the placement, after its first clock read passed.
        local r=fixture({two=true});r.riding();stop=r.now;measured_return(r);r.stock=100
        local read,lag=r.R.skater.telemetry,nil
        function r.R.skater.telemetry() if lag then r.now+=lag;lag=nil end;return read() end
        r.now=stop+20000-5300-16;lag=300;switch_ended(r,matched)
        check(r.entry:status().phase=="skateboard" and r.placements==0 and r.now==stop+20000-5000,
            "a window that closes during the reads places nothing and ends on the board")
        -- Once the rider has been placed the window still holds while the game may still carry the placement out: one
        -- still pending when the window runs out stops the Return.
        local h=fixture({two=true});h.riding();stop=h.now;measured_return(h);h.stock=100
        local read_h=h.R.skater.telemetry
        function h.R.skater.telemetry() local t=read_h();t.teleport_pending=h.pending==true;return t end
        h.position=vector.create(3,.5,0)
        h.now=stop+20000-6000-16;switch_ended(h,matched);h.pending=true
        check(h.placements==1 and h.entry:status().phase=="returning","placed with time to spare, not yet seen there")
        h.now=stop+20000-16;h.tick()
        check(h.entry:status().phase=="blocked" and h.placements==1 and h.toggles==1,
            "a placement still pending when the window runs out stops the Return")
        -- One the game has finished with that never held still at the target cannot land later. loop5 (2026-11-04): on a
        -- grade the board turned and rolled 5.7 m away. That Return finishes on the board where the rider is.
        local u=fixture({two=true});u.riding();stop=u.now;measured_return(u);u.stock=100
        u.position=vector.create(3,.5,0)
        u.now=stop+20000-6000-16;switch_ended(u,matched)
        check(u.placements==1 and u.entry:status().phase=="returning","placed, then away from the target")
        u.now=stop+20000-16;u.tick()
        local s=u.entry:status()
        check(s.phase=="skateboard" and u.placements==1 and u.toggles==1 and s.return_position==nil,
            "a finished placement the window ran out on ends on the board: "..tostring(s.phase).." "..tostring(s.detail))
        -- The same rider read on the board, with time to spare, ends the Return a second after the game is done with
        -- the placement, not at the deadline: loop7 (2026-11-04) stood a rider still in a traffic lane for the rest of
        -- the 20 s. This pending flag is never read true, so the game counts as done 600 ms after the send.
        local v=fixture({two=true});v.R.log=function(line) v.lines=v.lines or {};v.lines[#v.lines+1]=line end
        v.riding();stop=v.now;measured_return(v);v.stock=100
        v.position=vector.create(3,.5,0)
        v.now=stop+20000-9000-16;switch_ended(v,matched)
        local sent=v.now
        check(v.placements==1 and v.entry:status().phase=="returning","placed 9 s before the deadline, away from the target")
        for _=1,600 do v.tick();if v.entry:status().phase~="returning" then break end end
        s=v.entry:status()
        local said=false
        for _,line in v.lines or {} do if line:find("The game is done with the Return placement, off its target",1,true) then said=true end end
        check(s.phase=="skateboard" and v.placements==1 and v.toggles==1 and s.return_position==nil and said
            and v.now-sent>=1600 and v.now-sent<1800 and v.now<stop+20000,
            "on the board a second after the placement is done ends the Return there: "..tostring(s.phase).." "
                ..(v.now-sent).." ms after the send")
        check(v.entry:mount(),"and the second Mount is offered")
    end)
    case("time out of the game does not run out a Return waiting to press the switch",function()
        -- The user's log of 2026-11-02: a ride ended by focus loss at 19:33:32 went back on its own, and that Return
        -- gave up at 19:34:17, its 45 s spent in another window, a second before the game was in front again.
        local f=fixture({two=true,auto_return=true});f.riding()
        f.focused=false;fall(f,"fresh sampled upright/focus/context/fall readiness lost")
        check(f.entry:status().return_requested and f.stops==1,"the stopped ride goes back to the board on its own")
        f.latest=cleaned()
        for _=1,60 do f.now+=984;f.tick() end
        check(f.entry:status().phase=="returning" and f.toggles==0,"a minute in another window sends nothing and does not give up")
        f.focused=true;f.game_menu=true
        for _=1,60 do f.now+=984;f.tick() end
        check(f.entry:status().phase=="returning" and f.toggles==0,"nor does a minute in the pause menu")
        -- The Insert overlay, focused and with the pause menu closed, at a pace the 250 ms gap cap leaves whole:
        -- 48 s that would all count if the overlay were not a time out of the game.
        f.game_menu=false;f.overlay=true
        for _=1,240 do f.now+=184;f.tick() end
        check(f.entry:status().phase=="returning" and f.toggles==0,"nor do 48 s with the Insert overlay open")
        f.overlay=false;f.tick()
        check(f.toggles==1,"back in the game the switch is armed")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="skateboard","and the Return reaches the skateboard")
        -- Nor does a stretch with no ticks at all, as when the game stops ticking out of focus.
        local h=fixture({two=true});h.riding();h.on_stock=function() return false,"constructed refusal" end
        check(h.entry:return_to_skateboard(),"Return accepted")
        h.latest=cleaned();h.tick();h.now+=60000;h.tick()
        check(h.entry:status().phase=="returning","a minute between two ticks counts as one short tick")
        -- Time in the game still counts: a switch refused every time stops after the same 45 s.
        local g=fixture({two=true});g.riding();g.on_stock=function() return false,"constructed refusal" end
        check(g.entry:return_to_skateboard(),"Return accepted")
        g.latest=cleaned();g.tick()
        for _=1,224 do g.now+=184;g.tick() end
        check(g.entry:status().phase=="returning" and g.toggles>=40,"44.8 s in the game, asking all along, is inside the limit")
        g.now+=184;g.tick()
        check(g.entry:status().phase=="blocked" and g.entry:status().detail:find("Return did not finish",1,true),
            "45 s in the game ends it")
    end)
    case("a Return only asks a positively observed fallen rider to get up",function()
        local f=fixture({two=true});f.riding()
        f.on_stock=function() return false,"constructed fresh readiness refusal" end
        check(f.entry:return_to_skateboard(),"Return accepted")
        f.latest=cleaned();f.ragdoll=true;f.tick()
        check(f.entry:help_line()=="Press A to get up.","confirmed ragdoll asks to get up")
        local asked=f.toggles
        for _,sample in {403,701,200} do
            f.stock=sample;f.ragdoll=false;f.tick()
            check(f.entry:status().phase=="returning" and f.toggles==asked
                and f.entry:help_line()=="Waiting for the rider to settle.",
                "grind and air states wait without a false get-up instruction or stock request: "..sample)
        end
        f.stock=300;f.tick()
        check(f.entry:help_line()=="Press A to get up." and f.toggles==asked,"known wipeout state asks to get up")
        local read=f.R.skater.telemetry
        function f.R.skater.telemetry() error("constructed unreadable telemetry") end
        f.tick()
        check(f.entry:help_line()=="Waiting for the rider to settle." and f.toggles==asked,
            "an unreadable sample clears the prior fallen instruction")
        f.R.skater.telemetry=function() local w=read();w.watch.valid=false;return w end
        f.tick()
        check(f.entry:help_line()=="Waiting for the rider to settle.","invalid watch cannot prove a wipeout")
        f.stock=403;f.ragdoll=true
        f.R.skater.telemetry=function() local w=read();w.watch.ragdoll_known=false;return w end
        f.tick()
        check(f.entry:help_line()=="Waiting for the rider to settle.","unknown ragdoll cannot prove the rider is down")
        f.R.skater.telemetry=read;f.ragdoll=false
        for _=1,400 do f.now+=184;f.tick() end
        check(f.entry:status().phase=="returning" and f.toggles==asked,
            "unsupported states still pause the ordinary45-second limit and admit no stock input")
        for _=1,510 do f.now+=184;f.tick();if f.entry:status().phase=="blocked" then break end end
        check(f.entry:status().phase=="blocked" and f.entry:status().detail:find("Return did not finish",1,true)
            and f.toggles==asked,"the existing hard timeout still ends the unsupported-state wait")
    end)
    -- Core's answer to a stock request while the rider is down (bike_runtime_core.lua request_stock_toggle).
    local DOWN="Stock request refused by fresh readiness or cancelled intent."
    local function refused_while_down(f)
        f.on_stock=function()
            if f.ragdoll then return false,DOWN end
            f.latest=cleaned();f.latest.stock_toggle_blocked=true;f.latest.cleanup_pending=true
            return true
        end
    end
    case("a knock-down mid-ride is a fall; the readiness text is still a plain Return",function()
        local f=fixture({two=true,auto_return=true});f.riding()
        fall(f,"rider was knocked down")
        local s=f.entry:status()
        check(s.fall_reason=="rider was knocked down" and s.recovery_pending and s.return_requested and f.stops==1,
            "a knock-down starts Recover on its own")
        local g=fixture({two=true,auto_return=true});g.riding()
        g.focused=false;fall(g,"fresh sampled upright/focus/context/fall readiness lost")
        s=g.entry:status()
        check(s.return_requested and not s.recovery_pending and s.fall_reason==nil,
            "the readiness text, as losing focus gives, goes back to the board")
    end)
    case("a rider kept down after a crash is returned once they stand, not stopped at 45 s",function()
        -- loop3 (2026-11-04): the rider lay beside an SUV, Core refused every switch, and after 45 s the Return gave up for good.
        local f=fixture({two=true,auto_return=true});f.riding()
        fall(f,"hit something at 4.5 m/s")
        f.latest=cleaned();f.ragdoll=true;refused_while_down(f)
        for _=1,400 do f.now+=184;f.tick() end
        local s=f.entry:status()
        check(s.phase=="returning" and s.recovery_pending and f.toggles>=100,
            "80 s down, asked every 500 ms or so all along, is still a Return: "..tostring(s.phase).." "..tostring(f.toggles))
        check(f.entry:help_line()=="Press A to get up.","while down the HUD says so")
        local asked=f.toggles
        f.ragdoll=false;f.now+=500;f.tick()
        check(f.toggles==asked+1 and f.entry:status().stock_attempted,"once they stand the next ask arms the switch")
        check(f.entry:help_line()=="Going back to the skateboard: let go of the controls.","and the HUD goes back to its usual line")
        f.latest=cleaned();f.stock=100;f.tick()
        s=f.entry:status()
        check(s.phase=="stepping_off" and s.attempts_used==2,"the switch reaches the board and the remount starts")
        -- A refusal for anything else is not a rider who is down: its line stays, and the 45 s still run (case above).
        local g=fixture({two=true,auto_return=true});g.riding();fall(g,"hit something at 4.5 m/s")
        g.latest=cleaned();g.on_stock=function() return false,"constructed refusal" end
        g.now+=5000;g.tick(3)
        check(g.entry:help_line()=="Going back to the skateboard: let go of the controls.","another refusal keeps the usual line")
        -- The hard cap still ends a Return that never finishes.
        local h=fixture({two=true,auto_return=true});h.riding();fall(h,"hit something at 4.5 m/s")
        h.latest=cleaned();h.ragdoll=true;refused_while_down(h)
        local from=h.now
        for _=1,1000 do h.now+=184;h.tick();if h.entry:status().phase=="blocked" then break end end
        s=h.entry:status()
        check(s.phase=="blocked" and s.detail:find("Return did not finish",1,true) and h.now-from>=179000 and h.now-from<=181000,
            "three minutes down ends it: "..tostring(h.now-from).." ms")
        -- loop5 (2026-11-04): a rider still lying there once the mod stops waiting is told to get up, not to find a board.
        h.tick(16)
        check(h.entry:help_line()=="Press A to get up.","a blocked rider still down is told to get up: "..tostring(h.entry:help_line()))
        h.ragdoll=false;h.tick(16)
        check(h.entry:help_line()~="Press A to get up." and h.entry:status().phase=="blocked","standing, the blocked line comes back")
        -- Only a ragdoll is a rider who is down. In the air, or back on the board and skating, nothing is said.
        h.airborne=true;h.tick(16)
        check(h.entry:help_line()~="Press A to get up.","a rider in the air is not told to get up")
        local k=fixture({two=true});first_return(k);k.ragdoll=true;k.tick(32)
        check(k.entry:status().phase=="skateboard" and k.entry:help_line()~="Press A to get up.","a bail on the skateboard is the game's: "..tostring(k.entry:help_line()))
    end)
    case("a rider who stands up holding a control is asked to let go, and the 45 s run",function()
        -- No switch is asked for while a control is held, so Core's last answer, given while the rider was down, said
        -- nothing about a rider who had stood since. Until 2026-11-04 that answer kept the HUD on 'Waiting for the rider
        -- to get up.' over a standing rider, and stopped the 45 s, so only the 3-minute cap ended the Return.
        local f=fixture({two=true,auto_return=true});f.riding()
        fall(f,"hit something at 4.5 m/s")
        f.latest=cleaned();f.ragdoll=true;refused_while_down(f)
        for _=1,30 do f.now+=184;f.tick() end
        check(f.entry:help_line()=="Press A to get up." and f.toggles>0,"down, and the switch refused")
        local asked,stood=f.toggles,f.now
        f.ragdoll=false;f.on_pad=function(pad) pad.left_x=1;return pad end
        for _=1,55 do f.now+=184;f.tick() end
        local s=f.entry:status()
        check(s.phase=="returning" and f.toggles==asked and s.detail=="Let go of the controls to go back to the skateboard.",
            "standing with the stick held, nothing is asked: "..tostring(s.detail))
        check(f.entry:help_line()=="Going back to the skateboard: let go of the controls.",
            "and the HUD asks to let go: "..tostring(f.entry:help_line()))
        for _=1,300 do f.now+=184;f.tick();if f.entry:status().phase=="blocked" then break end end
        s=f.entry:status()
        check(s.phase=="blocked" and s.detail:find("Return did not finish",1,true) and f.now-stood>=44000 and f.now-stood<=46000,
            "held while standing, the 45 s limit ends it: "..tostring(f.now-stood).." ms "..s.phase)
        -- Letting go asks at once.
        local g=fixture({two=true,auto_return=true});g.riding()
        fall(g,"hit something at 4.5 m/s")
        g.latest=cleaned();g.ragdoll=true;refused_while_down(g)
        for _=1,30 do g.now+=184;g.tick() end
        g.ragdoll=false;g.on_pad=function(pad) pad.left_x=1;return pad end
        for _=1,55 do g.now+=184;g.tick() end
        asked=g.toggles;g.on_pad=nil;g.now+=500;g.tick()
        check(g.toggles==asked+1 and g.entry:status().stock_attempted,"letting go arms the switch")
        g.latest=cleaned();g.stock=100;g.tick()
        check(g.entry:status().phase=="stepping_off" and g.entry:status().attempts_used==2,"and the remount starts on the board")
    end)
    case("a rider kept down with a control held is still down, and stands into the switch",function()
        -- A stick held from the crash on: nothing is asked of Core, so only the rider's own read says they are down.
        -- Until 2026-11-04 that Return gave up at 45 s, as loop3's did beside the SUV.
        local f=fixture({two=true,auto_return=true});f.riding()
        fall(f,"hit something at 4.5 m/s")
        f.latest=cleaned();f.ragdoll=true;refused_while_down(f)
        f.on_pad=function(pad) pad.left_x=1;return pad end
        for _=1,330 do f.now+=184;f.tick();if f.entry:status().phase=="blocked" then break end end
        local s=f.entry:status()
        check(s.phase=="returning" and f.toggles==0 and f.entry:help_line()=="Press A to get up.",
            "60 s ragdolled with the stick held: "..s.phase.." "..tostring(f.entry:help_line()))
        -- Let go while still down: the switch is asked for and refused, and the HUD still says why it waits.
        f.on_pad=nil;f.now+=500;f.tick()
        check(f.toggles==1 and not f.entry:status().stock_attempted and f.entry:help_line()=="Press A to get up.",
            "let go while down, refused, and still waiting")
        f.ragdoll=false;f.now+=500;f.tick()
        check(f.toggles==2 and f.entry:status().stock_attempted,"up and let go, the switch is armed")
    end)
    case("each Return after a crash gets its own three minutes",function()
        local f=fixture({two=true,auto_return=true});f.riding()
        fall(f,"hit something at 4.5 m/s")
        f.latest=cleaned();f.ragdoll=true;refused_while_down(f)
        for _=1,650 do f.now+=184;f.tick() end
        check(f.entry:status().phase=="returning","first crash, 120 s down, still a Return")
        f.ragdoll=false;f.now+=500;f.tick()
        f.latest=cleaned();f.stock=100;f.tick()
        f.await_stepoff()
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        f.tick();f.await_mount();f.tick()
        check(f.entry:status().phase=="riding","rides again")
        fall(f,"hit something at 4.5 m/s")
        f.latest=cleaned();f.ragdoll=true
        for _=1,650 do f.now+=184;f.tick() end
        check(f.entry:status().phase=="returning","a second 120 s crash is not cut short by the first one's time: "
            ..f.entry:status().phase.." "..tostring(f.entry:status().detail))
    end)
    case("the remount after a crash waits out a rider off the board as it steps off",function()
        -- The user's crash of 2026-11-02 19:35: the board read once, the step-off read the rider off it 1.1 s later,
        -- and the remount stopped for good with 'Attempt two lost its stock100 baseline before admission.'
        local f=fixture({two=true,auto_return=true});f.riding()
        fall(f,"rider was knocked down")
        f.latest=cleaned();f.tick();check(f.toggles==1,"the Return's one switch")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="stepping_off" and f.entry:status().attempts_used==2,"on the board, Recover's Mount steps off")
        f.ragdoll=true;f.tick(3)
        check(f.entry:status().phase=="stepping_off" and f.stepoffs==nil,"a ragdoll sample waits rather than stopping")
        f.ragdoll=false;f.stock=504;f.tick(3);f.stock=100
        check(f.entry:status().phase=="stepping_off" and f.stepoffs==nil,"and so does one on foot")
        local quiet=f.now
        f.await_stepoff()
        check(f.stepoffs==1 and f.now-quiet>=300 and f.now-quiet<=350,
            "back on the board, 300 ms and ten samples of quiet precede the step-off")
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        f.tick();f.await_mount();f.tick()
        check(f.mounts==2 and f.entry:status().phase=="riding","and the ride goes on")
        -- A Mount the rider chose keeps its rule: off the board before the step-off spends it.
        local g=fixture({two=true});first_return(g)
        check(g.entry:mount(),"a deliberate second Mount")
        g.ragdoll=true;g.tick()
        check(g.entry:status().phase=="blocked" and g.entry:status().detail:find("stock100 baseline",1,true),
            "its step-off still stops on the same sample")
        -- Still off the board when the step-off's 60 s run out: the rider is told plainly what to press.
        local h=fixture({two=true,auto_return=true});h.riding();fall(h,"rider was knocked down")
        h.latest=cleaned();h.tick();h.latest=cleaned();h.stock=100;h.tick()
        check(h.entry:status().phase=="stepping_off","Recover's step-off")
        h.stock=504
        for _=1,400 do h.now+=184;h.tick();if h.entry:status().phase=="blocked" then break end end
        check(h.entry:status().phase=="blocked" and h.stepoffs==nil,"60 s off the board ends the step-off")
        check(h.entry:help_line()=="Press Y for your skateboard, then hold LB and press A.","the notice says what to press")
        h.now+=4000;h.tick()
        check(h.entry:help_line()=="Press Y for your skateboard, then hold LB and press A.","and so does the line after it")
    end)
    case("while the remount after a crash waits for the board, the HUD says what helps",function()
        -- Until 2026-11-04 the HUD said 'Stepping off the board: stand still and let go of the controls.' all the
        -- while, for up to 60 s. A rider standing on foot is not put back on the board by the game: Y does that.
        local Y_LINE="Press Y for your skateboard, then let go of the controls."
        local function recover_stepping_off(f)
            f.riding();fall(f,"rider was knocked down")
            f.latest=cleaned();f.tick();f.latest=cleaned();f.stock=100;f.tick()
            check(f.entry:status().phase=="stepping_off" and f.entry:status().attempts_used==2,"Recover's step-off")
        end
        local f=fixture({two=true,auto_return=true});recover_stepping_off(f)
        f.ragdoll=true
        for _=1,25 do f.now+=184;f.tick() end
        check(f.entry:status().phase=="stepping_off" and f.entry:help_line()=="Press A to get up.",
            "a rider the game has down is waited for, and the HUD says so: "..tostring(f.entry:help_line()))
        f.ragdoll=false;f.stock=504;f.now+=184;f.tick()
        check(f.entry:help_line()~=Y_LINE,"a first standing read does not yet ask for Y")
        for _=1,6 do f.now+=184;f.tick() end
        check(f.entry:help_line()==Y_LINE,"standing on foot for a second, the HUD asks for Y: "..tostring(f.entry:help_line()))
        for _=1,16 do f.now+=184;f.tick() end
        check(f.entry:status().phase=="stepping_off" and f.stepoffs==nil and f.entry:help_line()==Y_LINE,"and keeps asking")
        f.stock=100;f.tick()
        check(f.entry:help_line()=="Stepping off the board: stand still and let go of the controls.","Y pressed, the usual line")
        f.await_stepoff()
        check(f.stepoffs==1,"the step-off goes on")
        f.latest=cleaned();f.stock=504;f.on_ready504=function()return true,2 end
        f.tick();f.await_mount();f.tick()
        check(f.mounts==2 and f.entry:status().phase=="riding" and f.entry:status().attempts_used==2,"and the ride goes on")
        -- One odd read of the rider on foot never asks a rider on the board for Y.
        local g=fixture({two=true,auto_return=true});recover_stepping_off(g)
        g.on_pad=function(pad) pad.buttons.x=true;return pad end
        for _=1,25 do g.now+=184;g.tick() end
        g.on_pad=nil
        local shown=false
        g.stock=504
        for _=1,12 do g.tick();shown=shown or g.entry:help_line()==Y_LINE end
        g.stock=100
        for _=1,80 do g.tick();shown=shown or g.entry:help_line()==Y_LINE;if g.stepoffs then break end end
        check(not shown and g.stepoffs==1,"a 200 ms read on foot, then the board: no Y line, and the step-off goes on")
    end)
    case("a Recover step-off that runs out with the rider back on the board is not told to press Y",function()
        local h=fixture({two=true,auto_return=true});h.riding();fall(h,"rider was knocked down")
        h.latest=cleaned();h.tick();h.latest=cleaned();h.stock=100;h.tick()
        check(h.entry:status().phase=="stepping_off","Recover's step-off")
        h.ragdoll=true;h.tick(2);h.ragdoll=false
        h.on_pad=function(pad) pad.buttons.x=true;return pad end
        for _=1,400 do h.now+=184;h.tick();if h.entry:status().phase=="blocked" then break end end
        check(h.entry:status().phase=="blocked" and h.stepoffs==nil,"the step-off ran out")
        check(h.entry:help_line()=="That didn't finish. Get on your skateboard, then hold LB and press A.",
            "on the board the HUD gives the general line: "..tostring(h.entry:help_line()))
    end)
    case("a Mount from a blocked ride that cannot start yet keeps the blocked help line up",function()
        local f=fixture({two=true});f.riding();f.on_stock=function() return false,"constructed refusal" end
        check(f.entry:return_to_skateboard(),"Return accepted")
        f.latest=cleaned()
        for _=1,300 do f.now+=184;f.tick();if f.entry:status().phase=="blocked" then break end end
        check(f.entry:status().phase=="blocked","the Return gave up on foot")
        local mounted,why=f.entry:mount()
        check(not mounted and why=="Get on your skateboard, then hold LB and press A.","on foot, Mount says why")
        check(f.entry:status().phase=="blocked","and the ride stays blocked rather than 'skateboard'")
        f.now+=4000;f.tick()
        check(f.entry:help_line()=="That didn't finish. Get on your skateboard, then hold LB and press A.",
            "so the HUD keeps a line after the notice")
        f.stock=100
        check(f.entry:mount() and f.entry:status().phase=="stepping_off","on the board the same Mount goes")
    end)
    case("the log says which readiness failed and why a switch's settle gave up",function()
        local lines={}
        local f=fixture({two=true});f.R.log=function(line) lines[#lines+1]=line end
        f.riding()
        fall(f,"rider was knocked down")
        f.latest.readiness={state=504,ragdoll=true,wipeouts=1};f.latest.initial_readiness={wipeouts=0}
        f.latest.equipment={phase="done",outcome="failed",reason="settle_deadline",baseline_wait="long",baseline_why="speed:0.070",
            suffix={last_failure="ragdoll_true"}}
        f.tick()
        local found=false
        for _,line in lines do
            if line:find("ready_state=504 ready_ragdoll=true ready_wipeouts=1/0 baseline_wait=long baseline_why=speed:0.070 settle_failure=ragdoll_true",1,true) then found=true end
        end
        check(found,"one lifecycle line carries the frozen facts, why the baseline was long and the settle suffix's last failure")
    end)
    case("a short baseline adds nothing to the lifecycle line",function()
        local lines={}
        local f=fixture({two=true});f.R.log=function(line) lines[#lines+1]=line end
        f.riding()
        fall(f,"rider was knocked down")
        f.latest.equipment={phase="done",outcome="failed",reason="settle_deadline",baseline_wait="short",suffix={last_failure="ragdoll_true"}}
        f.tick()
        local found,named=false,false
        for _,line in lines do
            if line:find("baseline_wait=short settle_failure=ragdoll_true",1,true) then found=true end
            if line:find("baseline_why",1,true) then named=true end
        end
        check(found and not named,"baseline_wait=short is followed by the settle failure, with no baseline_why")
    end)
    case("a step-off still run is logged at completion, not on every settle tick",function()
        local function settle_lines(ticks)
            local lines={}
            local f=fixture({two=true});f.R.log=function(line) lines[#lines+1]=line end
            f.overlay=false;check(f.entry:mount(),"constructed Mount intent starts")
            f.overlay=true -- Keep Entry in a logging phase while the supplied Core switch settles.
            f.latest.equipment={phase="settling",expected_state=504,suffix={still_ms=0}}
            for i=1,ticks do
                f.latest.equipment.suffix.still_ms=i*16
                f.tick()
            end
            local during=0
            for _,line in lines do if line:match("still_ms=%d+") then during+=1 end end
            f.latest.equipment.phase="done"
            f.tick()
            local total,finished=0,false
            for _,line in lines do
                if line:match("still_ms=%d+") then
                    total+=1
                    if line:find("still_ms="..ticks*16,1,true) then finished=true end
                end
            end
            return during,total,finished
        end
        local short_during,short_total,short_finished=settle_lines(10)
        local long_during,long_total,long_finished=settle_lines(40)
        check(short_during==0 and long_during==0,"growing still run prints no numeric value during settle")
        check(short_total==1 and long_total==1 and short_finished and long_finished,
            "one completion line carries the final still run regardless of settle length")
    end)
    case("an F8 whose position Core could not measure goes on as a plain Return",function()
        local f=fixture({two=true});f.riding()
        function f.owner:request_return()
            -- Core's request_return: stop the bike always, then say the capture failed (bike_runtime_core.lua).
            self:request_stop("explicit return to skateboard")
            f.latest.return_capture_issue="Return measured support unavailable"
            return false,"Return measured support unavailable"
        end
        check(f.entry:return_to_skateboard(),"the Return is accepted")
        local s=f.entry:status()
        check(s.phase=="returning" and s.return_position==nil and f.stops==1,"with no placement, and the one stop Core made")
        f.tick(3);check(f.toggles==0,"no switch before cleanup finishes")
        f.latest=cleaned();f.tick();check(f.toggles==1,"one switch once it has")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="skateboard" and f.stops==1,"and the Return ends on the board")
        -- A refusal from before Core, or one without Core's stop and capture issue, still ends the Return and asks
        -- for the ordinary stop.
        for _,stopped in {false,true} do
            local g=fixture({two=true});g.riding()
            function g.owner:request_return()
                if stopped then self:request_stop("explicit return to skateboard") end
                return false,"Live Return owner unavailable"
            end
            check(not g.entry:return_to_skateboard() and g.entry:status().phase=="blocked",
                "a refusal Core did not explain stays a failure")
            check(g.stops==(stopped and 2 or 1) and g.toggles==0,"with the ordinary stop asked for, as before")
        end
    end)
    case("a ride's end is told in plain words, and the log and status keep Core's reason",function()
        -- The beta told riders 'Ride ended: fresh sampled upright/focus/context/fall readiness lost' and the like.
        -- A ride's end line is Core's reason and then the frame clock's part (bmx_playable_entry.lua frame.line), whose
        -- numbers depend on this fixture's clock: the reason is matched whole, up to that part.
        local function logged(lines,line)
            for _,l in lines do if l==line or string.sub(l,1,#line+13)==line.." | frame gap=" then return true end end
            return false
        end
        local lines={}
        local f=fixture({two=true,auto_return=true});f.R.log=function(line) lines[#lines+1]=line end
        f.riding();fall(f,"hit something at 4.5 m/s")
        check(f.entry:help_line()=="The rider came off. Getting back on the bike.","a crash says the rider came off and what comes next")
        check(logged(lines,"[BMX] Ride ended: hit something at 4.5 m/s")
            and logged(lines,"[BMX] told: The rider came off. Getting back on the bike."),"the log keeps Core's reason and what was told")
        check(f.entry:status().last_stop=="hit something at 4.5 m/s","and the status, for the menu page, keeps the reason")
        local k=fixture({two=true,auto_return=true});k.riding();fall(k,"rider was knocked down")
        check(k.entry:help_line()=="The rider came off. Getting back on the bike.","a knock-down is told the same way")
        lines={}
        local g=fixture({two=true,auto_return=true});g.R.log=function(line) lines[#lines+1]=line end
        -- Core's own stop: its reason is the stop's, as when focus is lost (bike_runtime_core.lua stop_all).
        g.riding();g.focused=false
        g.latest=cleaned();g.latest.phase="stopping";g.latest.bike_cleanup_complete=false
        g.latest.bike_authority=true;g.latest.cleanup_pending=true;g.latest.stock_toggle_blocked=true
        g.latest.stop_reason="fresh sampled upright/focus/context/fall readiness lost"
        g.latest.ride={stop_requested=true,issue=g.latest.stop_reason}
        g.tick()
        -- The Return starts on the same tick, and LB + A is refused until it reaches the board, so the notice says where
        -- the rider is going. Until 2026-11-04 it said 'Hold LB and press A to ride again.' over the Return.
        check(g.entry:help_line()=="The ride stopped. Going back to the skateboard." and g.entry:status().phase=="returning",
            "any other end says the ride stopped and where the rider is going: "..tostring(g.entry:help_line()))
        check(logged(lines,"[BMX] Ride ended: fresh sampled upright/focus/context/fall readiness lost")
            and g.entry:status().last_stop=="fresh sampled upright/focus/context/fall readiness lost","with the reason kept in the log and status")
        -- With no mount left (an SDK that cannot reuse the bike), a fall goes back to the skateboard instead.
        local h=fixture({auto_return=true});h.riding();fall(h,"hit something at 4.5 m/s")
        check(h.entry:help_line()=="The rider came off. Going back to the skateboard." and h.entry:status().return_requested,
            "a fall with no mount left says where the rider is going")
        local m=fixture({two=true});m.riding();fall(m,"hit something at 4.5 m/s")
        check(m.entry:help_line()=="The rider came off. Hold LB and press A to ride again.","without the automatic Return the rider is told what to press")
    end)
    case("only a long frame that ended the lease, or Core's stalled tick, with menus closed, is told as the game's hitch",function()
        local SOURCE="input source began cleanup"
        -- A ride whose end Core reports as given, seen on a tick gap ms after the one before.
        local function ended(o)
            local lines={}
            local f=fixture({two=true,auto_return=o.auto_return~=false});f.R.log=function(line) lines[#lines+1]=line end
            if o.controls then check(f.entry:set_controls(o.controls),"controls") end
            f.riding();f.tick(70)
            f.latest=cleaned();f.latest.phase="stopping";f.latest.bike_cleanup_complete=false
            f.latest.bike_authority=true;f.latest.cleanup_pending=true;f.latest.stock_toggle_blocked=true
            f.latest.stop_reason=o.stop or SOURCE.." (lease "..o.status.."/"..o.reason.."): fresh input unavailable: "..o.reason
            f.latest.source={phase="stopping",reason="fresh input unavailable: "..tostring(o.reason),
                lease_state={status=o.status or "active",reason=o.reason or "none"}}
            f.latest.readiness={focused=o.focused~=false,gameplay=o.gameplay~=false,interface_closed=o.interface_closed~=false,
                game_menu_closed=o.game_menu_closed~=false}
            f.latest.ride={stop_requested=true,issue=o.issue or f.latest.stop_reason}
            f.now+=o.gap-16;f.tick()
            return f,lines
        end
        local HITCHED="The game hitched and the ride stopped. Going back to the skateboard."
        local STOPPED="The ride stopped. Going back to the skateboard."
        local function said(lines,line) for _,l in lines do if l=="[BMX] told: "..line then return true end end;return false end
        local rows={
            {name="menu_open at 120 ms",status="revoked",reason="menu_open",gap=120,hitch=true},
            {name="client_not_ready",status="revoked",reason="client_not_ready",gap=120,hitch=true},
            {name="deadline",status="expired",reason="deadline",gap=120,hitch=true},
            {name="source_stale",status="expired",reason="source_stale",gap=120,hitch=true},
            {name="menu_open at 90 ms, the bound",status="revoked",reason="menu_open",gap=90,hitch=true},
            {name="menu_open at 89 ms",status="revoked",reason="menu_open",gap=89,hitch=false},
            {name="a lost pad",status="revoked",reason="source_unavailable",gap=120,hitch=false},
            {name="lost focus",status="revoked",reason="focus_lost",gap=120,hitch=false},
            {name="interference",status="revoked",reason="interference",gap=120,hitch=false},
            {name="a lease still live",status="active",reason="menu_open",gap=120,hitch=false},
            {name="a released lease",status="released",reason="menu_open",gap=120,hitch=false},
            {name="the game menu open",status="revoked",reason="menu_open",gap=120,game_menu_closed=false,hitch=false},
            {name="ReSkate's interface open",status="revoked",reason="menu_open",gap=120,interface_closed=false,hitch=false},
            {name="the game in the background",status="revoked",reason="menu_open",gap=120,focused=false,hitch=false},
            {name="not in play",status="revoked",reason="menu_open",gap=120,gameplay=false,hitch=false},
            {name="Core's own menu stop",status="revoked",reason="menu_open",gap=120,stop="ride menu/input gate lost",hitch=false},
            {name="Core's stalled tick",gap=300,stop="invalid, stalled or reversed wall tick",hitch=true},
            {name="Core's stalled tick on a short frame",gap=16,stop="invalid, stalled or reversed wall tick",hitch=false},
        }
        for _,o in rows do
            local f,lines=ended(o)
            local help=f.entry:help_line()
            check(help==(o.hitch and HITCHED or STOPPED),o.name..": "..tostring(help))
            check(said(lines,o.hitch and HITCHED or STOPPED),o.name..": the log says what was told")
        end
        -- A fall on a long frame is still a fall.
        local f=ended({status="revoked",reason="menu_open",gap=120,issue="hit something at 4.5 m/s"})
        check(f.entry:help_line()=="The rider came off. Getting back on the bike.","a fall is told as a fall: "..tostring(f.entry:help_line()))
        -- Without the automatic Return, the words name the controls.
        f=ended({status="revoked",reason="menu_open",gap=120,auto_return=false})
        check(f.entry:help_line()=="The game hitched and the ride stopped. Hold LB and press A to ride again.","LB + A: "..tostring(f.entry:help_line()))
        f=ended({status="revoked",reason="menu_open",gap=120,auto_return=false,controls="y"})
        check(f.entry:help_line()=="The game hitched and the ride stopped. Press Y to ride again.","Y: "..tostring(f.entry:help_line()))
        for _,line in {HITCHED,"The game hitched and the ride stopped. Hold LB and press A to ride again.",
            "The game hitched and the ride stopped. Press Y to ride again."} do
            check(#line<=96 and not string.find(line,"[^ -~]"),"fits the HUD's 96 printable characters: "..#line)
        end
    end)
    case("a ride's end line says this tick's frame gap and, over the second up to it, the longest gap and mod tick",function()
        local lines={}
        local f=fixture({two=true,auto_return=true});f.R.log=function(line) lines[#lines+1]=line end
        f.riding()
        -- One tick as main.lua runs it: the Entry's step at `at`, and tick_done `spent` ms later.
        local at=f.now
        local function tick(gap,spent)
            at+=gap;f.now=at;f.entry:step(16)
            if spent then f.now=at+spent;f.entry:tick_done();f.now=at end
        end
        for _=1,10 do tick(16,2) end
        tick(80,50) -- over a second before the end: in neither longest
        for _=1,70 do tick(16,2) end
        tick(60,9) -- half a second before the end
        tick(16,30)
        for _=1,30 do tick(16,2) end
        tick(16) -- a tick main.lua's tick_done did not follow: its time is not known
        f.latest=cleaned();f.latest.phase="stopping";f.latest.bike_cleanup_complete=false
        f.latest.bike_authority=true;f.latest.cleanup_pending=true;f.latest.stock_toggle_blocked=true
        f.latest.stop_reason="fresh sampled upright/focus/context/fall readiness lost"
        f.latest.ride={stop_requested=true,issue=f.latest.stop_reason}
        tick(16)
        -- The window: the end's tick at E and every tick from E-1000 on: the 32 16 ms apart from E-512 to E-16, the
        -- 60 ms one at E-528, and 26 of the 70 before it (E-588 to E-988). The 80 ms one is at E-1708.
        local want="[BMX] Ride ended: fresh sampled upright/focus/context/fall readiness lost | frame gap=16.0 ms; "
            .."last 1 s: longest gap 60.0 ms, longest mod tick 30.0 ms, 60 ticks"
        local found=false
        for _,l in lines do if l==want then found=true end end
        check(found,"the end line: "..tostring(lines[#lines-1]))
        -- Before any tick there is no frame to say.
        local g=fixture({two=true});g.R.time=nil
        local ok=pcall(function() g.entry:step(16) end)
        check(ok,"a missing clock leaves the step alone")
    end)
    case("grind help names only current accepted double-peg support",function()
        local f=fixture({two=true});f.riding()
        local function supported(phase)
            return {phase="observing",stop_requested=false,unknown=false,last_serial="901",
                model_history={kind="predictive_accepted",serial="901",sequence="902"},
                grind={active=true,phase=phase or "double_peg",side="left",support_steps=3,
                    serial="901",accepted_sequence="902",native_grind=false,wheel_grounded=false,
                    prediction_only=true,scope="measured_peg_support"}}
        end
        local function show(ride) f.latest.ride=ride;f.tick();return f.entry:help_line() end
        local line="Double-peg grind: B to slow, R3 to hop off."
        check(show(supported())==line,"accepted current support names the grind and its controls")
        check(f.entry:set_controls("y") and f.entry:help_line()==line,"bike mode keeps the same riding controls")
        check(show(supported("peg_stall"))=="Double-peg stall: R3 to hop off.","a supported stall asks for the hop out")
        for _,phase in {"none","peg_approach","peg_contact","hop_out"} do
            check(show(supported(phase))==nil,"unqualified or departed peg support has no named grind: "..phase)
        end
        for _,change in {
            function(r)r.last_serial="903"end,
            function(r)r.grind.accepted_sequence="903"end,
            function(r)r.model_history.serial="900"end,
            function(r)r.model_history.kind="refused"end,
            function(r)r.model_history=nil end,
            function(r)r.grind.active=false end,
            function(r)r.grind.support_steps=2 end,
            function(r)r.grind.support_steps=3.5 end,
            function(r)r.grind.side="none"end,
            function(r)r.grind.native_grind=true end,
            function(r)r.grind.wheel_grounded=true end,
            function(r)r.grind.prediction_only=false end,
            function(r)r.grind.scope="native_trick"end,
            function(r)r.grind.serial="0";r.last_serial="0";r.model_history.serial="0"end,
            function(r)r.grind.accepted_sequence="0";r.model_history.sequence="0"end,
            function(r)r.grind.accepted_sequence="18446744073709551616";r.model_history.sequence=r.grind.accepted_sequence end,
            function(r)r.unknown=true end,
            function(r)r.stop_requested=true end,
            function(r)r.phase="stopped"end,
        } do
            local ride=supported();change(ride)
            check(show(ride)==nil,"stale, rejected, malformed or native facts cannot name a bike grind")
        end
        check(show(supported())==line,"fresh qualified support can show the help again")
        local mount_count,toggle_count=f.mounts,f.toggles
        for _=1,5 do check(f.entry:help_line()==line,"HUD reads keep the last current accepted serial") end
        check(f.mounts==mount_count and f.toggles==toggle_count,"grind help sends no mount or equipment request")
        check(f.entry:return_to_skateboard(),"Return remains available during a grind")
        check(f.entry:help_line()~="Double-peg grind: B to slow, R3 to hop off.","Return help takes priority over the old grind")
        local g=fixture({two=true});g.riding();g.latest.ride=supported();g.tick()
        fall(g,"hit something at 4.5 m/s")
        check(g.entry:help_line()=="The rider came off. Hold LB and press A to ride again.","a fall notice takes priority over grind help")
        local h=fixture({two=true});h.riding();h.latest.ride=supported();h.tick();h.step_raise=true;h.tick()
        check(h.entry:status().phase=="blocked" and h.entry:help_line()~=line,"unreadable current lifecycle status cannot retain grind help")
    end)
    case("a failure shows the blocked help line, and the log keeps why",function()
        local lines={}
        local f=fixture({two=true,auto_return=true});f.R.log=function(line) lines[#lines+1]=line end
        f.riding();fall(f,"hit something at 4.5 m/s")
        check(f.entry:help_line()=="The rider came off. Getting back on the bike.","the ride's end is up")
        f.step_raise=true;f.tick()
        check(f.entry:status().phase=="blocked","the lifecycle step failing ends it")
        check(f.entry:help_line()=="That didn't finish. Get on your skateboard, then hold LB and press A.",
            "at once the HUD shows what to do, not the internal reason or the earlier notice")
        local found=false
        for _,line in lines do if line=="[BMX] Stopped: Lifecycle step unavailable; cleanup remains required." then found=true end end
        check(found,"the log keeps why it stopped")
    end)
    -- Every line of Entry's that names the controls (set_controls), each reached the way a rider reaches it, read with
    -- the controls picked in order from kinds before the Mount. lines[name] is what the HUD showed there; up[name] is a
    -- fixture left with that line on screen and no notice over it, so a case can change the controls under it.
    local function idle_facade()
        -- What the facade reports before any ride: a first ride's retry proof (preflight_clear) asks for it.
        return require("./bike_runtime").new({},{qualification_only=true}):status()
    end
    local function controls_lines(kinds)
        local lines,up={},{}
        local function pick(f)
            for _,kind in kinds do check(f.entry:set_controls(kind),"controls: "..kind) end
            return f
        end
        local function after_notice(f) f.now+=4001;f.tick() end
        local function awaiting(f)
            check(f.entry:mount(),"first intent")
            for _=1,200 do f.tick();if f.entry:status().phase=="awaiting_mount" then return end end
            error("bounded survey did not pass")
        end
        -- The first ride's Mount on the board.
        local a=pick(fixture({two=true}));a.overlay=false;a.stock=100
        local mounted,why=a.entry:mount()
        check(not mounted and why==a.entry:help_line(),"a first Mount on the board says why")
        lines.step_off=why
        -- Its survey passed, and the rider got on the board, or moved, before the bike was asked for.
        for name,move in pairs({refused_step_off=function(f) f.stock=100 end,
            moved=function(f) f.position=vector.create(.3,.5,0) end}) do
            local f=pick(fixture({two=true}));f.latest=idle_facade();f.overlay=true
            awaiting(f);move(f);f.overlay=false;f.tick()
            check(f.entry:status().phase=="preflight_refused" and f.mounts==0,"the retry stays open: "..name)
            lines[name.."_notice"]=f.entry:help_line()
            after_notice(f);lines[name]=f.entry:help_line();up[name]=f
        end
        -- A first ride's ground refused.
        local t=pick(fixture({two=true}));t.latest=idle_facade();t.rough=true;t.overlay=false
        check(t.entry:mount(),"first intent")
        check(await_terrain(t).phase=="preflight_refused","the ground is refused")
        after_notice(t);lines.preflight_refused=t.entry:help_line();up.preflight_refused=t
        -- A later ride's Mount on foot; on the board it steps off.
        local b=pick(fixture({two=true}));first_return(b);b.stock=504
        mounted,why=b.entry:mount()
        check(not mounted and why==b.entry:help_line() and b.entry:status().phase=="skateboard","on foot a later Mount says why")
        lines.board=why
        local s=pick(fixture({two=true}));first_return(s)
        check(s.entry:mount() and s.entry:status().phase=="stepping_off","on the board it steps off")
        lines.stepping_off=s.entry:help_line()
        local m=pick(fixture({two=true}));m.overlay=false
        check(m.entry:mount(),"first intent");m.await_mount()
        check(m.entry:status().phase=="mounting","the bike asked for")
        lines.mounting=m.entry:help_line()
        -- A fall with no automatic Return, then a Mount while the bike is still being put away.
        local fl=pick(fixture({two=true}));fl.riding();fall(fl,"hit something at 4.5 m/s")
        check(fl.entry:status().phase=="fallen","fallen")
        lines.came_off=fl.entry:help_line()
        after_notice(fl);lines.fallen=fl.entry:help_line()
        fl.latest.equipment={retained=true,phase="settling"};fl.tick()
        mounted,why=fl.entry:mount()
        check(not mounted and why==fl.entry:help_line(),"equipment still held: Mount says why")
        lines.let_go=why
        fl.latest.equipment=nil;fl.latest.source={phase="releasing"};fl.tick()
        mounted,why=fl.entry:mount()
        check(not mounted and why==fl.entry:help_line(),"the input source still releasing: Mount says why")
        lines.close_menus=why
        -- The SDK ended that lease because the controller's reports stopped or its stream changed: no menu is in
        -- the way, and the release waits for the controller. Any other reason keeps the menu line.
        for _,reason in {"source_unavailable","source_stale","source_changed"} do
            fl.latest.source={phase="cleanup_unknown",lease_state={status="revoked",reason=reason}};fl.tick()
            mounted,why=fl.entry:mount()
            check(not mounted and why==fl.entry:help_line() and why~=lines.close_menus,
                "the controller gone while its release waits: Mount says so: "..reason)
            check(lines.controller==nil or lines.controller==why,"the same line for each such reason: "..reason)
            lines.controller=why
        end
        for _,reason in {"menu_open","focus_lost","cancelled","interference","deadline"} do
            fl.latest.source={phase="cleanup_unknown",lease_state={status="revoked",reason=reason}};fl.tick()
            mounted,why=fl.entry:mount()
            check(not mounted and why==lines.close_menus,"a lease ended for another reason keeps the menu line: "..reason)
        end
        after_notice(fl);up.fallen=fl
        -- A ride that ended by itself, with no automatic Return.
        local st=pick(fixture({two=true}));st.riding();fall(st,"input source began cleanup")
        check(st.entry:status().phase=="stopped","stopped, not fallen")
        lines.ride_stopped=st.entry:help_line()
        -- Blocked, and spent.
        local bl=pick(fixture({two=true}));bl.riding();bl.step_raise=true;bl.tick()
        check(bl.entry:status().phase=="blocked","blocked")
        lines.blocked=bl.entry:help_line();up.blocked=bl
        local sp=pick(fixture({two=true}));sp.riding();sp.failed_cycle=true
        check(sp.entry:return_to_skateboard(),"Return")
        sp.latest=cleaned();sp.stock=100;sp.tick()
        check(sp.entry:status().phase=="spent","spent")
        after_notice(sp);lines.spent=sp.entry:help_line();up.spent=sp
        -- A ride that ended whose next Mount Core refuses only for how the rider is now (t12, 2026-11-14): down, then
        -- up but not standing ready.
        local nr=pick(fixture({two=true}));nr.riding();nr.failed_cycle=true
        check(nr.entry:return_to_skateboard(),"Return")
        nr.latest=cleaned();nr.stock=100;nr.tick()
        check(nr.entry:status().phase=="spent","spent")
        nr.on_can_prepare=function() return false,"Rider is not standing ready" end
        nr.ragdoll=true
        mounted,why=nr.entry:mount()
        check(not mounted and why==nr.entry:help_line() and nr.entry:status().phase=="spent","down, Mount says why")
        lines.get_up=why
        nr.ragdoll=false
        mounted,why=nr.entry:mount()
        check(not mounted and why==nr.entry:help_line() and nr.entry:status().phase=="spent","not standing ready, Mount says why")
        lines.not_standing=why
        -- A fall's own remount whose step-off finds the rider down on foot, then standing, and still there at 60 s.
        local h=pick(fixture({two=true,auto_return=true}));h.riding();fall(h,"rider was knocked down")
        h.latest=cleaned();h.tick();h.latest=cleaned();h.stock=100;h.tick()
        check(h.entry:status().phase=="stepping_off","Recover's step-off")
        h.stock=504;h.ragdoll=true
        for _=1,25 do h.now+=184;h.tick() end
        lines.remount_down=h.entry:help_line()
        h.ragdoll=false;h.now+=184;h.tick()
        lines.remount_on_foot=h.entry:help_line()
        for _=1,6 do h.now+=184;h.tick() end
        lines.remount_y=h.entry:help_line()
        for _=1,400 do h.now+=184;h.tick();if h.entry:status().phase=="blocked" then break end end
        check(h.entry:status().phase=="blocked" and h.stepoffs==nil,"60 s off the board ends the step-off")
        lines.off_board_notice=h.entry:help_line()
        after_notice(h);lines.off_board=h.entry:help_line();up.off_board=h
        return lines,up
    end
    -- What every one of those paths says with LB + A, as before bike mode, and in bike mode.
    local LB_A_LINES={step_off="Step off your skateboard with Y, then hold LB and press A.",
        refused_step_off_notice="Step off your skateboard with Y, then hold LB and press A.",
        refused_step_off="Step off your skateboard with Y, then hold LB and press A.",
        moved_notice="Stand still while the bike gets ready. Hold LB and press A again.",
        moved="Stand still while the bike gets ready. Hold LB and press A again.",
        preflight_refused="No room here or too steep: move, then hold LB and press A.",
        board="Get on your skateboard, then hold LB and press A.",
        stepping_off="Stepping off the board: stand still and let go of the controls.",
        mounting="Getting on the bike: let go of the controls.",
        came_off="The rider came off. Hold LB and press A to ride again.",
        fallen="The ride ended. Hold LB and press A to ride again.",
        let_go="Let go of every control for a moment, then hold LB and press A.",
        close_menus="Close menus and let go of the controls, then hold LB and press A.",
        controller="Check the controller is connected and let go of the controls, then hold LB and press A.",
        ride_stopped="The ride stopped. Hold LB and press A to ride again.",
        blocked="That didn't finish. Get on your skateboard, then hold LB and press A.",
        spent="That didn't finish. Get on your skateboard, then hold LB and press A.",
        remount_down="Press A to get up.",
        remount_on_foot="Stepping off the board: stand still and let go of the controls.",
        remount_y="Press Y for your skateboard, then let go of the controls.",
        off_board_notice="Press Y for your skateboard, then hold LB and press A.",
        off_board="Press Y for your skateboard, then hold LB and press A.",
        get_up="Press A to get up, then hold LB and press A.",
        not_standing="Stand still on the ground with menus closed, then hold LB and press A."}
    local Y_LINES={step_off="Press Y to get on the bike.",
        refused_step_off_notice="Press Y to get on the bike.",
        refused_step_off="Press Y to get on the bike.",
        moved_notice="Stand still while the bike gets ready. Press Y again.",
        moved="Stand still while the bike gets ready. Press Y again.",
        preflight_refused="No room here or too steep: move, then press Y.",
        board="Press Y to ride again.",
        stepping_off="Stepping off the board for the bike: stand still and don't press Y.",
        mounting="Getting on the bike: let go of the controls and don't press Y.",
        came_off="The rider came off. Press Y to ride again.",
        fallen="The ride ended. Press Y to ride again.",
        let_go="Let go of every control for a moment, then press Y.",
        close_menus="Close menus and let go of the controls, then press Y.",
        controller="Check the controller is connected and let go of the controls, then press Y.",
        ride_stopped="The ride stopped. Press Y to ride again.",
        blocked="That didn't finish. Press Y to ride again.",
        spent="That didn't finish. Press Y to ride again.",
        remount_down="Press A to get up.",
        -- Not the step-off's line, which says not to press Y: a moment later this rider is asked for it.
        remount_on_foot="Getting back on the bike.",
        remount_y="Press Y for your skateboard, then let go of the controls.",
        off_board_notice="Press Y to ride again.",
        off_board="Press Y to ride again.",
        get_up="Press A to get up, then press Y.",
        not_standing="Stand still on the ground with menus closed, then press Y."}
    local function same_lines(lines,want,label)
        for name,line in pairs(want) do
            check(lines[name]==line,label..": "..name.." said '"..tostring(lines[name]).."'")
        end
        for name in pairs(lines) do check(want[name]~=nil,label..": no line expected for "..name) end
    end
    case("in bike mode every line that names the controls names Y, and a line on screen follows a change of them",function()
        local lines,up=controls_lines({"y"})
        same_lines(lines,Y_LINES,"bike mode")
        -- The lines kept as keys of words (refused_help, blocked_help) and the phase lines are read as they are shown.
        for name,f in pairs(up) do
            check(f.entry:help_line()==Y_LINES[name],"still up: "..name)
            check(f.entry:set_controls("lb_a") and f.entry:help_line()==LB_A_LINES[name],
                "LB + A picked under it: "..name.." said '"..tostring(f.entry:help_line()).."'")
            check(f.entry:set_controls("y") and f.entry:help_line()==Y_LINES[name],"and Y again: "..name)
        end
        check(up.moved and up.refused_step_off and up.off_board and up.preflight_refused and up.fallen and up.blocked and up.spent,
            "each of them was on screen")
    end)
    case("switched back to LB + A every line is the one from before bike mode, byte for byte",function()
        same_lines(controls_lines({"y","lb_a"}),LB_A_LINES,"switched back")
        same_lines(controls_lines({}),LB_A_LINES,"never switched")
    end)
    case("a persistent bike waits for the player to choose the next mount after a fall",function()
        local f=fixture({two=true,auto_return=true,auto_recover=false,parked_bike={}});f.riding()
        fall(f,"rider was knocked down")
        local s=f.entry:status()
        check(s.return_requested and not s.recovery_pending and f.mounts==1,"fall returns controls without automatic remount intent")
        check(f.entry:help_line()=="The rider came off. Going back to the skateboard.",
            "a fall does not promise a parked visual before its publication is known")
        f.latest=cleaned();f.stock=100;f.tick()
        check(f.entry:status().phase=="skateboard","ordinary cleanup and board return still finish")
        f.tick(120)
        check(f.mounts==1 and not f.entry:status().recovery_pending,"waiting near the bike does not mount or consume an attempt")
        check(f.entry:mount(),"the player can explicitly mount again")
    end)
    case("a later on-foot mount keeps the current spot without boarding",function()
        local f=fixture({two=true,playable=true,onfoot=true});first_return(f)
        check(f.entry:next_start_state()==100,"a board start keeps its existing guarded path")
        f.stock=504;f.on_ready504=function()return true,"observed_onfoot" end
        check(f.entry:next_start_state()==504,"standing on foot can start the next ride directly")
        local toggles=f.toggles
        check(f.entry:mount(),"on-foot LB+A asks for the bike rather than the skateboard")
        f.await_mount();f.tick()
        check(f.mounts==2 and f.direct_preps==1 and not f.stepoffs and f.toggles==toggles,
            "one new mount uses observed504 with no100 roundtrip or equipment pulse")
        check(f.entry:status().phase=="riding","direct on-foot mount reaches the supplied following state")
    end)
    case("a direct on-foot mount refuses drift from the request point",function()
        local f=fixture({two=true,playable=true,onfoot=true});first_return(f)
        f.stock=504;check(f.entry:mount(),"on-foot intent starts")
        f.position=vector.create(11,.5,0);f.tick()
        check(f.entry:status().phase=="blocked" and f.mounts==1 and not f.direct_preps and not f.stepoffs,
            "eleven metres of slope drift cannot silently move the mount to flat ground")
        check(f.entry:help_line()=="Stand still while the bike gets ready. Hold LB and press A again.",
            "drift asks for a fresh mount instead of claiming success at another point")
    end)
    case("a Mount refused only for how the rider is now says what to do, and any other refusal says stuck",function()
        -- t12 (2026-11-14): a rider run over after a stopped mount pressed Mount lying on the road and was told the
        -- bike was stuck and to restart the game. The lifecycle's answer here is constructed: Core's one reason for a
        -- rider who is only not standing ready, then others.
        local STUCK="The bike is stuck: restart the game to ride again."
        local GET_UP="Press A to get up, then hold LB and press A."
        local STAND="Stand still on the ground with menus closed, then hold LB and press A."
        local MOVED="Stand still while the bike gets ready. Hold LB and press A again."
        local f=fixture({two=true,playable=true,onfoot=true})
        local lines={}
        f.R.log=function(line) lines[#lines+1]=line end
        local function count(line)
            local found=0
            for _,l in lines do if l=="[BMX] "..line then found+=1 end end
            return found
        end
        first_return(f)
        f.stock=504;check(f.entry:mount(),"on-foot intent starts")
        f.position=vector.create(.6,.5,0);f.tick()
        check(f.entry:status().phase=="blocked" and f.entry:help_line()==MOVED,"shoved, the mount stops")
        f.latest=cleaned();f.tick() -- the stop asked of the constructed lifecycle finishes clean
        local asked={}
        f.on_can_prepare=function(expected) asked[#asked+1]=expected;return false,"Rider is not standing ready" end
        f.ragdoll=true;f.tick(20)
        check(f.entry:help_line()==MOVED,"the stop's own notice has its 4 s")
        f.now+=4001;f.tick()
        check(f.entry:help_line()=="Press A to get up.","then, down, the HUD says to get up")
        local logged,told_before=#lines,f.entry:help_line()
        for _=1,50 do check(f.entry:next_start_state()==nil,"down, no Mount can start") end
        check(#lines==logged and f.entry:help_line()==told_before and f.entry:status().phase=="blocked",
            "asking where the next ride starts logs and tells nothing")
        local mounted,why=f.entry:mount()
        check(not mounted and why==GET_UP and f.entry:help_line()==GET_UP,"down, Mount says to get up first: "..tostring(why))
        check(asked[#asked]==504,"the lifecycle was asked about a mount on foot")
        check(count("Mount cannot start: Rider is not standing ready")==1 and count("told: "..GET_UP)==1 and count("told: "..STUCK)==0,
            "the log keeps the lifecycle's reason and what the rider was told, once")
        local s=f.entry:status()
        check(s.phase=="blocked" and s.attempts_used==1 and f.mounts==1 and not f.direct_preps,"and the stopped mount is as it was")
        f.tick(20)
        check(count("Mount cannot start: Rider is not standing ready")==1 and f.entry:help_line()==GET_UP,"ticks add nothing while the notice is up")
        -- The rider gets up inside the notice's 4 s: the line that says to get up goes with the reason for it.
        f.ragdoll=false;f.tick(20)
        check(f.entry:help_line()==MOVED,"up again, the HUD says what the stopped mount needs: "..tostring(f.entry:help_line()))
        -- Up but not standing ready (in the air, a menu, out of focus: the lifecycle does not say which).
        mounted,why=f.entry:mount()
        check(not mounted and why==STAND and f.entry:help_line()==STAND,"not down, Mount says where to be: "..tostring(why))
        check(count("Mount cannot start: Rider is not standing ready")==2 and count("told: "..STAND)==1,"logged once for that press too")
        f.tick(20)
        check(f.entry:help_line()==STAND,"a rider who is up keeps that line for its 4 s")
        -- Any other refusal is the old ride's, down or not: stuck, with the reason in the log.
        for _,row in {{function() return false,"Prior lifecycle is not fully clean" end,"Prior lifecycle is not fully clean"},
            {function() return false end,"no reason given"},
            {function() return nil,"Rider is not standing ready" end,"Rider is not standing ready"},
            {function() return "Rider is not standing ready" end,"no reason given"},
            {function() error("constructed gate fault",0) end,"readiness check raised: constructed gate fault"}} do
            for _,down in {false,true} do
                f.on_can_prepare=row[1];f.ragdoll=down
                local before=count("Mount cannot start: "..row[2])
                check(f.entry:next_start_state()==nil,"no Mount can start: "..row[2])
                mounted,why=f.entry:mount()
                check(not mounted and why==STUCK,"anything but a plain refusal with that reason is stuck: "..row[2].." said "..tostring(why))
                check(count("Mount cannot start: "..row[2])==before+1,"and the log says why: "..row[2])
                check(f.entry:status().phase=="blocked" and f.entry:status().attempts_used==1,"nothing else changes: "..row[2])
            end
        end
        check(count("told: "..GET_UP)==1 and count("told: "..STAND)==1,"none of those was told as the rider's to fix")
        -- The lifecycle's yes, and the same Mount goes.
        f.ragdoll=false;f.on_can_prepare=function() return true end;f.on_ready504=function() return true,"observed_onfoot" end
        check(f.entry:next_start_state()==504 and f.entry:mount(),"standing ready over a clean old ride, Mount is accepted")
        f.await_mount();f.tick()
        check(f.mounts==2 and f.direct_preps==1 and f.entry:status().phase=="riding","and rides")
    end)
    -- The Return's look (STAND in bmx_playable_entry.lua), on t87's kerb as constructed here: the road at y 0, a kerb
    -- KERB m high whose face is `face` m along z from a rider at the origin facing +z (heading 0), and any boxes given as
    -- {x1,x2,y1,y2,z1,z2}. A ray that starts inside a box does not see it. The game is t88's and t92's as far as they
    -- were seen: Y on foot gives the board on the road 0.70 m or more from the face, and anywhere nearer glides the rider
    -- onto the kerb's top, 0.10 m past its face, with no board; a teleport with on_board=true is pending `queue` ticks and
    -- then the rider is on the board where it was sent (or on foot there, with f.place_foot).
    -- The rider's reported height is not the ground they stand on: as game trial t101 measured it (TRIAL_RAYS lines of
    -- its ReSkate.log), skater.get().position.y reads ON_FOOT over the ground under the rider on foot (state 504) and
    -- ON_BOARD on the board (state 100). Round 2's tests stood the rider's reported height on the ground itself, the
    -- belief its Entry shared, and so passed while the game said "the rays cannot say ... 12 lower" (t99, t100).
    local KERB=.196
    local ON_FOOT,ON_BOARD=.950,1.029
    local function kerb(f,face,boxes,height)
        f.position=vector.create(0,ON_FOOT,0);f.heading=0;f.face=face;f.casts=0;f.cast_ticks={};f.rays={}
        local solids={{-50,50,-1,height or KERB,-50,face}}
        for _,b in boxes or {} do solids[#solids+1]=b end
        local hit
        -- Where the game puts a rider it places: on the ground under the target, as t101's arrival read.
        f.ground_at=function(x,z) local a=hit(vector.create(x,20,z),vector.create(x,-1,z));return a.position and a.position.y or 0 end
        f.world=function(from,to)
            f.casts+=1;f.cast_ticks[f.steps]=(f.cast_ticks[f.steps] or 0)+1;f.rays[#f.rays+1]={from=from,to=to,step=f.steps}
            if f.rays_unavailable then return {status="unavailable"} end
            if f.world_answer then local a=f.world_answer(from,to);if a~=nil then return a end end
            return hit(from,to)
        end
        hit=function(from,to)
            local o,d={from.x,from.y,from.z},{to.x-from.x,to.y-from.y,to.z-from.z}
            local best
            if from.y>=0 and to.y<0 then best=from.y/(from.y-to.y) end
            for _,b in solids do
                local inside=from.x>b[1] and from.x<b[2] and from.y>b[3] and from.y<b[4] and from.z>b[5] and from.z<b[6]
                local lo,hi,miss=0,1,inside
                for axis=1,3 do
                    local a,bb=b[axis*2-1],b[axis*2]
                    if math.abs(d[axis])<1e-9 then
                        if o[axis]<a or o[axis]>bb then miss=true end
                    else
                        local t1,t2=(a-o[axis])/d[axis],(bb-o[axis])/d[axis]
                        lo,hi=math.max(lo,math.min(t1,t2)),math.min(hi,math.max(t1,t2))
                    end
                end
                if not miss and lo<=hi and (not best or lo<best) then best=lo end
            end
            if not best then return {status="clear"} end
            return {status="hit",position=vector.create(o[1]+d[1]*best,o[2]+d[2]*best,o[3]+d[3]*best),fraction=best}
        end
    end
    local function equipment(f,outcome,reason)
        local e={phase="done",outcome=outcome,reason=reason,attempt=f.toggles,initial_state=504,expected_state=100,
            retained=false,acknowledged=true,qualified_transition=outcome=="target_observed",current_transition=outcome=="target_observed",
            unloaded=false,storage_fault=false,receipt={status="released",press_publications="51",neutral_publications="1"},
            terminal_receipt={terminal=true,claim_released=true,report_debt=false,quarantined=false}}
        f.latest=cleaned();f.latest.equipment=e
    end
    -- The constructed game round a Return: its rider reads, its teleport queue, and its answer to each stock request.
    -- A request's switch settles for settle_ticks (equipment phase "settling", after its Y), then ends: "give" (the
    -- board), "keep" (settle_deadline, the rider left standing where they were) or "glide" (t87's: onto the kerb's top
    -- on the first tick, then settle_deadline). f.answers gives them in order; otherwise t88's rule above decides.
    local function game(f)
        f.sent={};f.queue=3;f.placements=0;f.settle_ticks=1
        function f.R.input.allowed() return true end
        f.R.level={current=function() return {name="constructed"} end}
        function f.R.skater.telemetry()
            if f.on_telemetry then f.on_telemetry() end
            return {skater=true,airborne=f.airborne==true,teleport_pending=f.pending==true,
                watch={valid=true,state=f.stock,ragdoll_known=true,ragdoll=f.ragdoll==true,wipeouts=0}}
        end
        function f.R.skater.teleport(at,heading,options)
            f.sent[#f.sent+1]={at=at,heading=heading,on_board=options and options.on_board,step=f.steps,stock=f.stock}
            f.events[#f.events+1]="teleport:"..tostring(options and options.on_board)
            check(type(options)=="table" and options.on_board==true,"every teleport the mod sends says on_board=true")
            if f.teleport_answer then return f.teleport_answer() end
            -- On the board already: the Return's measured placement, carried out at once as before.
            if f.stock==100 then f.placements+=1;f.position=at;return true end
            f.pending=true;f.pending_ticks=f.queue;f.target,f.target_heading=at,heading
            return true
        end
        f.on_stock=function()
            f.latest=cleaned();f.latest.stock_toggle_blocked=true;f.latest.cleanup_pending=true
            f.latest.equipment={phase="settling",reason="none"}
            local p=f.position
            f.answer=f.answers and (f.answers[f.toggles] or "keep")
                or (f.gives or not f.refuses and p.y<ON_FOOT+.05 and p.z-f.face>=.70) and "give" or "glide"
            f.resolve=0
            return true
        end
        f.on_step=function()
            if f.pending_ticks then
                f.pending_ticks-=1
                if f.pending_ticks<=0 and f.pending_ticks>-1000 then
                    f.pending_ticks=nil;f.pending=false;f.heading=f.target_heading
                    if not f.place_foot then f.stock=100 end
                    local t=f.target
                    f.position=vector.create(t.x,f.ground_at(t.x,t.z)+(f.place_foot and ON_FOOT or ON_BOARD),t.z)
                    f.arrived=(f.arrived or 0)+1
                end
            end
            if f.resolve then
                f.resolve+=1
                if f.resolve==1 and f.answer=="glide" then local p=f.position;f.position=vector.create(p.x+.05,KERB+ON_FOOT,f.face-.10) end
                -- t126's two answers (BmxBeta_20261116_t126, the fourth Return): "fall", the gear's failed/fall_observed
                -- at once with the rider down (state 300, fall_state=300 in its log); "down", the rider neither on the
                -- board nor on foot (state 403 here) to the settle's deadline. Either way they stand on foot again
                -- down_ticks later, at f.stand_at when given. "slump": the deadline with the rider on foot but read
                -- ragdolled from the answer for down_ticks.
                if f.resolve==1 and f.answer=="fall" then
                    f.resolve=nil;f.stock=300;f.down=f.down_ticks or 60;equipment(f,"failed","fall_observed")
                elseif f.resolve==1 and f.answer=="down" then f.stock=403 end
                if f.resolve and f.resolve>=f.settle_ticks then
                    f.resolve=nil
                    if f.answer=="give" then
                        local p=f.position;f.position=vector.create(p.x,p.y+ON_BOARD-ON_FOOT,p.z)
                        f.stock=100;equipment(f,"target_observed","none")
                    else
                        -- f.fail_reasons[n]: the reason the nth request ends with, as request_refused:source_unavailable.
                        equipment(f,"failed",f.answer=="down" and "settle_deadline" or f.fail_reasons and f.fail_reasons[f.toggles] or f.fail_reason or "settle_deadline")
                        if f.answer=="down" then f.down=f.down_ticks or 60 end
                        if f.answer=="slump" then f.ragdoll=true;f.down=f.down_ticks or 60 end
                    end
                end
            elseif f.down then
                f.down-=1
                if f.down<=0 then f.down=nil;f.stock=504;f.ragdoll=false;if f.stand_at then f.position=f.stand_at end end
            end
        end
    end
    -- A ride, then the Return, its position measured where the bike stopped (the origin), beside the kerb.
    local function stand_return(f,face,boxes,window_ms,height,no_plan)
        f.riding();kerb(f,face,boxes,height);game(f)
        local stop=f.now
        function f.owner:request_return()
            self:request_stop("explicit return to skateboard")
            if no_plan then return true end
            return true,table.freeze({schema="measured_return_position_v1",ground=table.freeze({0,0,0}),
                actor_floor_clearance_m=.08,heading=0,level="constructed",wipeouts=0,stop_ms=stop,expires_ms=stop+20000})
        end
        check(f.entry:return_to_skateboard() and (no_plan or f.entry:status().return_position~=nil),"the Return carries its placement")
        if window_ms then f.now=stop+20000-window_ms end
        f.latest=cleaned()
    end
    local function settle(f,limit)
        for _=1,limit or 900 do f.tick();if f.entry:status().phase~="returning" then break end end
        return f.entry:status()
    end
    local function stand_lines(f)
        f.lines={}
        f.R.log=function(line) f.lines[#f.lines+1]=line end
    end
    local function said(f,text)
        local n=0
        for _,line in f.lines or {} do if line:find(text,1,true) then n+=1 end end
        return n
    end
    -- What the look logged, for an assertion's message.
    local function stand_log(f)
        local out={}
        for _,line in f.lines or {} do if line:find("Return look",1,true) or line:find("Return placement",1,true)
            or line:find("on foot after",1,true) or line:find("Return's Y",1,true) or line:find("Stopped:",1,true) then out[#out+1]=line end end
        return table.concat(out," | ")
    end
    local function near(a,b) return math.abs(a-b)<1e-6 end
    local function until_sent(f,limit)
        for _=1,limit or 40 do f.tick();if #f.sent>0 or f.toggles>0 or f.entry:status().phase~="returning" then break end end
    end
    local NO_BOARD_LB="The game wouldn't give the board here. Walk to open ground, then press Y for your board."
    local NO_BOARD_Y="The game wouldn't give the board here. Walk to open ground, then press Y to ride."
    -- Level ground, call by call against ca345253. Each row is a Return's owner calls and teleports in order, a 'step'
    -- for each tick, then how it ended (phase, detail, HUD line and the lifecycle stops asked for). The expected strings
    -- are what Entry at ca345253 made on this same fixture: they were recorded by running this suite with that
    -- commit's plugin/bmx_playable_entry.lua in place of this one (git show ca345253:<that path>), on the night of
    -- this change. Each "teleport:true" in them is the measured placement sent once the board was read, as before.
    local function calls(answers,rays,settle_ticks,face)
        local f=fixture({two=true});stand_lines(f);stand_return(f,face or -50)
        f.answers=answers;f.rays_unavailable=not rays;f.settle_ticks=settle_ticks
        local from=#f.events
        local s=settle(f,1500)
        local out={}
        -- A run of the same call is written once with its count, "step*60".
        for i=from+1,#f.events do
            local e=f.events[i]
            local last=out[#out]
            if last and (last==e or last:sub(1,#e+1)==e.."*") then out[#out]=e.."*"..((tonumber(last:sub(#e+2)) or 1)+1)
            else out[#out+1]=e end
        end
        local seq=table.concat(out,",").."|"..tostring(s.phase).."|"..tostring(s.detail).."|"..tostring(f.entry:help_line()).."|stops="..f.stops
        return seq,f
    end
    local CA345253={
        ["one request, the board, rays"]="step,stock,step,teleport:true,step*12|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["one request, the board, no rays"]="step,stock,step,teleport:true,step*12|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot once, then the board, rays"]="step,stock,step*2,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot once, then the board, no rays"]="step,stock,step*2,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot four times, then the board, rays"]="step,stock,step*2,stock,step*2,stock,step*2,stock,step*2,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot four times, then the board, no rays"]="step,stock,step*2,stock,step*2,stock,step*2,stock,step*2,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot five times: the old stop, rays"]="step,stock,step*2,stock,step*2,stock,step*2,stock,step*2,stock,step,stop|blocked|Stock transition ended without an observed skateboard.|That didn't finish. Get on your skateboard, then hold LB and press A.|stops=2",
        ["kept on foot five times: the old stop, no rays"]="step,stock,step*2,stock,step*2,stock,step*2,stock,step*2,stock,step,stop|blocked|Stock transition ended without an observed skateboard.|That didn't finish. Get on your skateboard, then hold LB and press A.|stops=2",
        ["one request, the board, a 1 s settle, rays"]="step,stock,step*60,teleport:true,step*12|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["one request, the board, a 1 s settle, no rays"]="step,stock,step*60,teleport:true,step*12|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot twice in 1 s settles, then the board, rays"]="step,stock,step*61,stock,step*61,stock,step*60|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot twice in 1 s settles, then the board, no rays"]="step,stock,step*61,stock,step*61,stock,step*60|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot five times in 1 s settles: the old stop, rays"]="step,stock,step*61,stock,step*61,stock,step*61,stock,step*61,stock,step*60,stop|blocked|Stock transition ended without an observed skateboard.|That didn't finish. Get on your skateboard, then hold LB and press A.|stops=2",
        ["kept on foot five times in 1 s settles: the old stop, no rays"]="step,stock,step*61,stock,step*61,stock,step*61,stock,step*61,stock,step*60,stop|blocked|Stock transition ended without an observed skateboard.|That didn't finish. Get on your skateboard, then hold LB and press A.|stops=2",
        ["t87's kerb, no rays"]="step,stock,step*2,stock,step*2,stock,step*2,stock,step*2,stock,step,stop|blocked|Stock transition ended without an observed skateboard.|That didn't finish. Get on your skateboard, then hold LB and press A.|stops=2",
    }
    case("level ground: a Return makes ca345253's calls, tick by tick, on success and on failure, rays or none",function()
        local rows={
            {"one request, the board",{"give"},1},
            {"kept on foot once, then the board",{"keep","give"},1},
            {"kept on foot four times, then the board",{"keep","keep","keep","keep","give"},1},
            {"kept on foot five times: the old stop",{"keep","keep","keep","keep","keep"},1},
            {"one request, the board, a 1 s settle",{"give"},60},
            {"kept on foot twice in 1 s settles, then the board",{"keep","keep","give"},60},
            {"kept on foot five times in 1 s settles: the old stop",{"keep","keep","keep","keep","keep"},60},
        }
        for _,row in rows do for _,rays in {true,false} do
            local name=row[1]..(rays and ", rays" or ", no rays")
            local seq,f=calls(row[2],rays,row[3])
            check(seq==CA345253[name],"level ground, "..name..": the same calls as ca345253:\n  "..seq.."\n  "..tostring(CA345253[name]))
            check(#f.sent==0 or #f.sent==1 and f.sent[1].stock==100,"level ground, "..name..": no teleport but the measured placement")
            if rays then
                check(said(f,"Return look: level ground within 0.60 m of 0.000,0.950,0.000 heading 0.000, ground 0.000, 0.950 m under the rider; asking")==1,"level ground, "..name..": the first look said level")
                check(said(f,"refused")==0 and said(f,"placing")==0 and said(f,"goes on as before")==0,"level ground, "..name..": and nothing else")
                check(said(f,"Return look, after")==0,"level ground, "..name..": no look again from where the last one said level")
            -- A look that could not say is made again after a failed Y (round 4), on the request's own tick, or at the
            -- fifth's answer on that tick: more lines, the same calls. With 1 s settles each request's own look, made
            -- while it settled, is from where its Y left the rider, so none is made after it.
            else
                local failed=f.toggles-(seq:find("|skateboard|",1,true) and 1 or 0)
                local again=said(f,"Return look, after a Y that ended settle_deadline: the rays cannot say")
                check(said(f,"Return look: the rays cannot say")==1 and again==(row[3]>1 and 0 or math.min(failed,7)),
                    "no rays, "..name..": the look said so, and again after each failed Y: "..again.." "..stand_log(f))
            end
            if row[3]>1 and rays and row[2][1]=="keep" then
                check(said(f,"Return look, a request under way: level ground")>=1,"level ground, "..name..": the look while a request settled said level")
            end
        end end
        -- t87's kerb with no answer from the rays at all: also ca345253's calls, five requests and the old stop.
        local seq=calls(nil,false,1,-.35)
        local name="t87's kerb, no rays"
        check(seq==CA345253[name],name..": the same calls as ca345253:\n  "..seq.."\n  "..tostring(CA345253[name]))
    end)
    case("t87: a Return beside a kerb gives the board by one placement 1.05 m ahead, with no stock request",function()
        -- t87's Return as the game played it: the rider set down on foot 0.35 m in front of the kerb's face, facing away,
        -- and every Y answered with a glide onto the kerb's top. At ca345253 that was five requests and a stop.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35)
        local stops=f.stops
        local s=settle(f)
        check(s.phase=="skateboard","the Return ends on the board: "..tostring(s.phase).." "..tostring(s.detail))
        check(#f.sent==1 and f.sent[1].on_board==true and f.sent[1].stock==504 and f.toggles==0,
            "one teleport with on_board=true from on foot, and no stock request: "..#f.sent.." teleports, "..f.toggles.." requests")
        local q=f.sent[1].at
        check(near(q.x,0) and near(q.y,ON_FOOT) and near(q.z,1.05) and f.sent[1].heading==0,
            "the place is 1.05 m straight ahead, the rider's own height over the road, facing the bike's way: "..q.x..","..q.y..","..q.z)
        check(f.placements==0 and s.return_position==nil and said(f,"Return placement not sent")==1,
            "the measured placement, back against the kerb, is not sent")
        check(said(f,"Return look: the ground within 0.60 m of 0.000,0.950,0.000 heading 0.000, ground 0.000, 0.950 m under the rider is not level (9 level, 3 raised, 0 lower, 0 not ground, 0 unanswered); looking 1.05 m away.")==1
            and said(f,"Return look: a level, clear place at 0.000,0.950,1.050 (1.05 m at +0 deg), its ground 0.000.")==1
            and said(f,"Return look: placing the rider on the board at 0.000,0.950,1.050 (1.05 m at +0 deg) heading 0.000; queued.")==1
            and said(f,"Return look: the game is done with the placement; the rider is on the board at 0.000,1.029,1.050, 0.000 m from it.")==1,
            "the log says what the rays saw, where the rider was placed and that the game was done with it: "..stand_log(f))
        check(f.stops==stops and s.detail=="Skateboard observed. Mount first obtains on-foot504 again.","no stop: the Return ended as an ordinary one does")
        check(f.entry:next_start_state()==100 and f.entry:mount() and f.entry:status().phase=="stepping_off",
            "and the next Mount goes from the board as after an ordinary Return")
    end)
    -- Game trial t101's own numbers (2026-11-16, an idle mod, rays and one teleport sent by hand: TRIAL_RAYS and
    -- TRIAL_STATE lines of BmxBeta_20261116_t101\collect-141517\ReSkate.log). The world here knows only the points t101
    -- cast its rays down at, and the ground each one found: under the rider, their ring at 0.60 m, the eight places
    -- 1.05 m away and the rings of the three it cast (0 and +-45 deg). A ray down anywhere else gets no answer, so a look
    -- that asks something t101 did not measure cannot say. A level line, or the ray up from a place, is clear: t101 cast
    -- none of those, and its screenshots were not read for this, so that much is assumed.
    local T101={heading=-.378,
        refused={x=621.088,y=199.694,z=1067.955,ground=198.744},
        plaza={x=621.630,y=199.894,z=1066.590,ground=198.944},
        road=198.744,top=198.944,
        -- The places as t101 logged them (x, z), and the ground at their centre.
        places={{0,620.700,1068.931,"road"},{45,621.504,1068.919,"road"},{-45,620.124,1068.371,"road"},{90,622.064,1068.342,"road"},
            {-90,620.112,1067.567,"road"},{135,622.052,1067.539,"top"},{-135,620.672,1066.991,"top"},{180,621.476,1066.979,"top"}}}
    local function t101_dir(deg)
        local a,h=math.rad(deg),T101.heading
        return math.cos(a)*math.sin(h)+math.sin(a)*math.cos(h),math.cos(a)*math.cos(h)-math.sin(a)*math.sin(h)
    end
    local function t101_world(f,spot)
        local o=T101[spot]
        local points={{o.x,o.z,o.ground}}
        local function ring(cx,cz,height_of)
            for i=0,11 do local ux,uz=t101_dir(i*30);points[#points+1]={cx+.6*ux,cz+.6*uz,height_of(i*30)} end
        end
        if spot=="refused" then
            -- The ring read the road at 0 to 90 and 270 to 330 deg from the heading, the kerb's top at 120 to 240.
            ring(o.x,o.z,function(deg) return (deg>=120 and deg<=240) and T101.top or T101.road end)
            for _,p in T101.places do
                points[#points+1]={p[2],p[3],T101[p[4]]}
                if p[1]==0 or p[1]==45 or p[1]==-45 then ring(p[2],p[3],function() return T101.road end) end
            end
        else ring(o.x,o.z,function() return T101.plaza.ground end) end
        f.position=vector.create(o.x,o.y,o.z);f.heading=T101.heading;f.casts=0;f.cast_ticks={};f.rays={}
        local function measured(x,z) for _,p in points do if math.abs(p[1]-x)<.01 and math.abs(p[2]-z)<.01 then return p[3] end end end
        -- Round 5's way to a place samples the ground between the rider and it, where t101 cast nothing. A point on the
        -- straight line from the rider to one of the eight places answers the one height that the rider's ground, that
        -- place's centre and the rider's ring points within 30 deg of its direction all read, where they agree; anywhere
        -- else no answer. That much is this world's interpolation, not t101's.
        local function between(x,z)
            if spot~="refused" then return nil end
            for _,p in T101.places do
                local ux,uz=t101_dir(p[1])
                local t=(x-o.x)*ux+(z-o.z)*uz
                local side=math.abs((x-o.x)*uz-(z-o.z)*ux)
                if side<.01 and t>0 and t<1.05 then
                    local y=T101[p[4]]
                    local agree=y==o.ground
                    for i=0,11 do
                        local d=math.abs((i*30-p[1]+540)%360-180)
                        if d<30 then
                            local rx,rz=t101_dir(i*30)
                            if measured(o.x+.6*rx,o.z+.6*rz)~=y then agree=false end
                        end
                    end
                    if agree then return y end
                end
            end
            return nil
        end
        -- Round 6 casts the ground under the board, within 0.50 m of a place's centre. Under the three places t101 read
        -- all of the ring of (0 and +-45 deg), a point within their ring answers the road, as the centre and all twelve
        -- ring points did; that too is this world's interpolation.
        local function under_board(x,z)
            if spot~="refused" then return nil end
            for _,p in T101.places do
                if (p[1]==0 or p[1]==45 or p[1]==-45) and (x-p[2])^2+(z-p[3])^2<.6^2 then return T101.road end
            end
            return nil
        end
        local function find(x,z) return measured(x,z) or between(x,z) or under_board(x,z) end
        f.ground_at=function(x,z) return find(x,z) or o.ground end
        f.world=function(from,to)
            f.casts+=1;f.cast_ticks[f.steps]=(f.cast_ticks[f.steps] or 0)+1;f.rays[#f.rays+1]={from=from,to=to,step=f.steps}
            if math.abs(from.x-to.x)>1e-4 or math.abs(from.z-to.z)>1e-4 then return {status="clear"} end
            local y=find(from.x,from.z)
            if not y then return {status="unavailable"} end
            if y>math.max(from.y,to.y) or y<math.min(from.y,to.y) then return {status="clear"} end
            return {status="hit",position=vector.create(from.x,y,from.z),fraction=(from.y-y)/(from.y-to.y)}
        end
    end
    local function t101_return(spot)
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);t101_world(f,spot);f.probe_peak=0
        -- Beside the kerb every Y is kept on foot, as at t99 and t100; on the plaza the first Y gives the board (t100).
        if spot=="refused" then f.answers={"keep","keep","keep","keep","keep"} else f.gives=true end
        return f
    end
    local function events_since(f,from)
        local out={}
        for i=from+1,#f.events do
            local e=f.events[i]
            local last=out[#out]
            if last and (last==e or last:sub(1,#e+1)==e.."*") then out[#out]=e.."*"..((tonumber(last:sub(#e+2)) or 1)+1)
            else out[#out+1]=e end
        end
        return table.concat(out,",")
    end
    local function close(a,b) return math.abs(a-b)<1e-3 end
    case("t101's places are where this world puts them: the eight places 1.05 m from the refused spot, as t101 logged them",function()
        local o=T101.refused
        for _,p in T101.places do
            local ux,uz=t101_dir(p[1])
            check(close(o.x+1.05*ux,p[2]) and close(o.z+1.05*uz,p[3]),p[1].." deg: "..(o.x+1.05*ux)..","..(o.z+1.05*uz))
        end
    end)
    case("t101 at the refused spot: the rider 0.950 m over the road is placed once on the board at the place ahead, no Y",function()
        local f=t101_return("refused")
        local from=#f.events
        local s=settle(f,1500)
        check(s.phase=="skateboard" and f.toggles==0 and #f.sent==1 and f.sent[1].on_board==true and f.sent[1].stock==504,
            "the Return ends on the board by one placement and no stock request: "..tostring(s.phase).." "..f.toggles.." requests, "
            ..#f.sent.." teleports: "..stand_log(f))
        local q=f.sent[1] and f.sent[1].at
        check(q and close(q.x,620.700) and close(q.y,199.694) and close(q.z,1068.931) and near(f.sent[1].heading,T101.heading),
            "sent where t101 sent its teleport by hand, at the rider's own reported y: "..(q and (q.x..","..q.y..","..q.z) or "nothing"))
        check(said(f,"Return look: the ground within 0.60 m of 621.088,199.694,1067.955 heading -0.378, ground 198.744, 0.950 m under the rider is not level (7 level, 5 raised, 0 lower, 0 not ground, 0 unanswered); looking 1.05 m away.")==1
            and said(f,"Return look: a level, clear place at 620.700,199.694,1068.931 (1.05 m at +0 deg), its ground 198.744.")==1
            and said(f,"Return look: placing the rider on the board at 620.700,199.694,1068.931 (1.05 m at +0 deg) heading -0.378; queued.")==1
            -- The arrival is read back as a float32 vector: the target's x, 620.70047, reads 620.70050.
            and said(f,"Return look: the game is done with the placement; the rider is on the board at 620.701,199.773,1068.931, 0.000 m from it.")==1
            and said(f,"12 lower")==0 and said(f,"refused")==3
            and said(f,"Return look: the place 1.05 m away at +135 deg is refused: its ground 198.944 is +0.200 m from the ground under the rider.")==1
            and said(f,"Return look: the place 1.05 m away at -135 deg is refused: its ground 198.944 is +0.200 m from the ground under the rider.")==1
            and said(f,"Return look: the place 1.05 m away at +180 deg is refused: its ground 198.944 is +0.200 m from the ground under the rider.")==1,
            "the log gives the ground under the rider, the ring t101 saw, the three places on the kerb's top and the place ahead: "..stand_log(f))
        -- Round 5: the first tick casts 21 (the ray under the rider, the ring, the eight places' centres), the way 41 and
        -- the place 37; round 6 the ground under the board 35, and the place goes on the fourth tick.
        check(f.probe_peak==41 and events_since(f,from):find("stock",1,true)==nil,"at most 41 rays a tick, and no Y: "..f.probe_peak)
        check(f.sent[1].step==f.rays[1].step+3,"sent on the fourth tick of the look: "..(f.sent[1].step-f.rays[1].step))
    end)
    case("t101 on the plaza: level to the millimetre, so the Return makes ca345253's calls, one Y and the board",function()
        local f=t101_return("plaza")
        local from=#f.events
        local s=settle(f,1500)
        local seq=events_since(f,from).."|"..tostring(s.phase)
        -- ca345253's row is "step,stock,step,teleport:true,step*12": after the measured placement its own checks cast
        -- at the constructed plan's ground, which this world, knowing only t101's points, does not answer, so only the
        -- calls up to that teleport are compared.
        check(seq:sub(1,#"step,stock,step,teleport:true,")=="step,stock,step,teleport:true," and s.phase=="skateboard",
            "ca345253's one request, the board: "..seq)
        check(said(f,"Return look: level ground within 0.60 m of 621.630,199.894,1066.590 heading -0.378, ground 198.944, 0.950 m under the rider; asking for the board with Y.")==1
            and said(f,"cannot say")==0,"the log says level, with the ground under the rider: "..stand_log(f))
        check(#f.sent==1 and f.sent[1].stock==100,"the one teleport is the measured placement once on the board, as before")
    end)
    -- How high over the ground under them the rider reads. t101 read 0.950 m on foot at three places and 1.029 m on the
    -- board; the look takes 0.90 to 1.00 m (STAND.over_min_m, over_max_m), and anything else cannot say.
    -- Since round 4 a rider over the band (the ground under their root lower than their feet) is not on level ground:
    -- no Y on the request's tick, and a search, placed at a place's ground and 0.950 m. Round 5: the places' centres
    -- are cast on that first tick (16), and at 1.45 m over the road the rider stands 0.50 m over it, so the way to every
    -- place on the road steps more than 0.25 m at its first sample and none is taken. Under the band the look cannot
    -- say and the request goes on its own tick, as at 4b3d061d.
    case("the rider's height over the ground under them: 0.905 and 0.995 m are looked round; 1.005 and 1.029 m are searched by each place's own ground; 0.895 m cannot say",function()
        for _,row in {{.905,"ring"},{.995,"ring"},{.895,"under"},{.5,"under"},{1.005,"own"},{ON_BOARD,"own"},{1.45,"none"}} do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35)
            f.position=vector.create(0,row[1],0)
            local what=string.format("%.3f m over the ground",row[1])
            if row[2]=="ring" then
                until_sent(f)
                check(#f.sent==1 and f.toggles==0 and near(f.sent[1].at.y,row[1]),what..": looked round and placed, at that height: "..stand_log(f))
            elseif row[2]=="under" then
                f.tick()
                check(#f.sent==0 and f.toggles==1 and f.casts==1
                    and said(f,string.format("Return look: the rays cannot say round 0.000,%.3f,0.000 heading 0.000, ground 0.000, %.3f m under the rider: a rider standing on foot reads 0.90 to 1.00 m over it; asking for the board with Y.",row[1],row[1]))==1,
                    what..": under the band the look cannot say, and the request goes on its own tick: "..stand_log(f))
            else
                f.tick()
                check(#f.sent==0 and f.toggles==0 and f.casts==17
                    and said(f,string.format("Return look: round 0.000,%.3f,0.000 heading 0.000, ground 0.000, %.3f m under the rider: a rider standing on level ground reads 0.90 to 1.00 m over it, so they stand at about %.3f",row[1],row[1],row[1]-.950))==1,
                    what..": not on level ground, after its ray and the sixteen places' centres: no Y on the request's tick: "..f.casts.." "..stand_log(f))
                until_sent(f)
                if row[2]=="own" then
                    check(#f.sent==1 and f.toggles==0 and math.abs(f.sent[1].at.y-.950)<1e-6 and near(f.sent[1].at.z,1.05),
                        what..": placed 1.05 m ahead at its ground and 0.950 m: "..stand_log(f))
                else
                    check(#f.sent==0 and f.toggles==1 and said(f,"Return look: no place level with where they stand or with the ground under them")==1
                        and said(f,"Return look: the place 1.05 m away at +0 deg is refused: the ground on the way steps -0.500 m 0.15 m out, more than 0.25 m.")==1,
                        what..": the way to every place steps down 0.50 m, and the Return asks with Y: "..stand_log(f))
                end
            end
        end
    end)
    case("no ground under the rider, or no plain answer for it: the look cannot say, and the request goes on its own tick",function()
        local G=vector.create
        for _,row in {
            {"a hole under the rider",function() return {status="clear"} end,"no ground within 1.50 m under the rider"},
            {"no answer",function() return {status="unavailable"} end,"no answer for the ground under the rider"},
            {"a hit 3 cm off the ray",function(from) return {status="hit",position=G(from.x+.03,0,from.z),fraction=.5} end,"no answer for the ground under the rider"},
            {"a hit under the ray's end",function(from,to) return {status="hit",position=G(from.x,to.y-.01,from.z),fraction=1} end,"no answer for the ground under the rider"},
        } do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35)
            f.world_answer=function(from,to) if f.casts==1 then return row[2](from,to) end end
            f.tick()
            check(f.toggles==1 and #f.sent==0 and f.casts==1
                and said(f,"Return look: the rays cannot say round 0.000,0.950,0.000 heading 0.000: "..row[3].."; asking for the board with Y.")==1,
                row[1]..": "..stand_log(f))
        end
        -- The ray under the rider ends 1.50 m under their reported height: ground 1.45 m down is found (and is not in the
        -- band), ground 1.55 m down is not.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.position=vector.create(0,1.55,0);f.tick()
        check(said(f,"no ground within 1.50 m under the rider")==1,"1.55 m over the ground: none found: "..stand_log(f))
    end)
    case("every height of a place is over the ground under the rider: a rider on a kerb's top 0.196 m up, with a step behind",function()
        -- The rider stands on the kerb's top, 2.65 m back from its face, facing the road; a slab 0.196 m high on the top
        -- behind them is under their ring's back ray only. The place ahead is on the kerb's top too.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35,{{-.2,.2,-1,2*KERB,-3.65,-3.5}})
        f.position=vector.create(0,KERB+ON_FOOT,-3)
        until_sent(f)
        check(#f.sent==1 and f.toggles==0,"placed: "..stand_log(f))
        local q=f.sent[1].at
        check(near(q.x,0) and near(q.z,-1.95) and near(q.y,KERB+ON_FOOT),"at the rider's own height over the kerb's top: "..q.y)
        local under=f.rays[1]
        check(near(under.from.y,KERB+ON_FOOT+.30) and near(under.to.y,KERB+ON_FOOT-1.50),"the ray under the rider spans their reported height")
        for i=2,13 do
            check(near(f.rays[i].from.y,KERB+2) and near(f.rays[i].to.y,KERB-.5),"ring ray "..(i-1).." from 2 m over the kerb's top to 0.5 m under it")
        end
        -- Round 5: the eight places' centres on the first tick, then the way (6 samples and 35 lines), then the place (37);
        -- round 6, then the ground under the board (35).
        check(#f.rays==13+8+41+37+35,"21 rays on the look's first tick, 41 for the way, 37 for the place and 35 under the board: "..#f.rays)
        for i=14,21 do check(near(f.rays[i].from.y,KERB+2) and near(f.rays[i].to.y,KERB-.5),"centre ray "..(i-13).." from 2 m over the kerb's top") end
        local way,place={},{}
        for i=22,62 do way[#way+1]=f.rays[i] end
        for i=63,99 do place[#place+1]=f.rays[i] end
        for i=100,134 do check(near(f.rays[i].from.y,KERB+2) and near(f.rays[i].to.y,KERB-.5),"board ray "..(i-99).." from 2 m over the kerb's top to 0.5 m under it") end
        for i=1,6 do check(near(way[i].from.y,KERB+2) and near(way[i].to.y,KERB-.5),"way sample "..i.." from 2 m over the kerb's top") end
        for i,h in {.30,.55,.80,1.05,1.30,1.55,1.80} do
            for k=1,5 do
                local r=way[6+(i-1)*5+k]
                check(near(r.from.y,KERB+h) and near(r.to.y,KERB+h),"line "..i.."."..k.." at "..h.." m over the kerb's top: "..r.from.y)
            end
        end
        check(near(place[1].from.y,KERB+.3) and near(place[1].to.y,KERB+2),"the line up from 0.30 m to 2 m over the kerb's top")
        for i=2,13 do check(near(place[i].from.y,KERB+2) and near(place[i].to.y,KERB-.5),"ring ray "..i.." from 2 m over the kerb's top") end
        for i=14,37 do
            local h=i<=25 and 1.0 or .55
            check(near(place[i].from.y,KERB+h) and near(place[i].to.y,KERB+h),"spoke "..i.." at "..h.." m over the kerb's top")
        end
    end)
    case("the target keeps the rider's height over the ground: a place 5 cm higher than the rider's ground is sent 5 cm higher",function()
        -- A slab 0.05 m high under the whole place ahead and the rider's ring in front of them; level within 0.08 m.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35,{{-.7,.7,-1,.05,.3,1.8}})
        until_sent(f)
        local q=f.sent[1] and f.sent[1].at
        check(q and near(q.z,1.05) and math.abs(q.y-(ON_FOOT+.05))<1e-6,
            "sent at the rider's reported y and the 0.05 m the place's ground is higher: "..(q and q.y or "nothing")..": "..stand_log(f))
        check(said(f,"Return look: a level, clear place at 0.000,1.000,1.050 (1.05 m at +0 deg), its ground 0.050.")==1,"and the log says both: "..stand_log(f))
    end)
    case("a Recover's Return makes no look and no placement, beside a kerb or not: it asks with Y as before the look",function()
        local f=fixture({two=true});stand_lines(f);f.riding()
        fall(f,"measured tilt 55.8 deg over the 55 deg Ride stop")
        local stop=f.now
        check(f.entry:recover() and f.entry:status().recovery_pending,"one Recover")
        -- Each request settles for 1 s, long enough for a look while it settles (stand_watch), as there is none here.
        kerb(f,-.35);game(f);f.settle_ticks=60
        -- The fallen rider read down first (300), as recovery_stock_wait waits for, then standing on foot beside the kerb.
        local function context()
            f.latest.stop_ms=stop;f.latest.stock_requested=false;f.latest.initial_readiness={level="constructed",wipeouts=0}
        end
        f.latest=cleaned();context()
        local step=f.on_step
        f.on_step=function() step();context() end
        f.stock=300;f.tick(3);f.stock=504
        for _=1,40 do f.tick();if f.toggles>0 or #f.sent>0 or f.entry:status().phase=="blocked" then break end end
        check(f.casts==0 and #f.sent==0 and f.toggles==1,"no ray, no teleport, one Y: "..f.casts.." rays, "..#f.sent.." teleports, "
            ..f.toggles.." Y, "..tostring(f.entry:status().detail))
        local s=settle(f,4000)
        check(f.casts==0 and #f.sent==0 and s.detail~="Fall recovery needs known same-owner stock context and original stop time.",
            "and none after, nor the block the review found: "..tostring(s.phase).." "..tostring(s.detail))
    end)
    case("a placement the game answers with the rider on foot: the Return asks with Y from there, once, as before",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.place_foot=true
        local s=settle(f)
        check(s.phase=="skateboard" and #f.sent==1 and f.toggles==1 and f.placements==0,
            "one placement, then one stock request on the level road 1.40 m from the face, and the board: "..#f.sent.." "..f.toggles)
        check(said(f,"the rider is on foot at 0.000,0.950,1.050, 0.000 m from it; asking for the board with Y.")==1,"the log says so: "..stand_log(f))
    end)
    case("a request the game keeps on foot beside a kerb is followed by the placement in place of the next Y, once",function()
        -- No rays for the first look, so the first request goes; the game glides the rider onto the kerb's top. While the
        -- switch settles the look is made again from there, and finds the plaza behind them.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true
        f.tick();check(f.toggles==1 and #f.sent==0,"no rays: the first request goes on its own tick")
        f.rays_unavailable=false;f.settle_ticks=60
        local step=f.on_step
        f.on_step=function() local r=f.resolve;step();if r and not f.resolve then f.answered=f.steps end end
        local s=settle(f)
        check(s.phase=="skateboard" and f.toggles==1 and #f.sent==1,"one request, then one placement, and the board: "..f.toggles.." "..#f.sent)
        local a=math.rad(135)
        local q=f.sent[1].at
        check(near(q.x,.05+1.05*math.sin(a)) and near(q.y,KERB+ON_FOOT) and near(q.z,-.45+1.05*math.cos(a)),
            "placed on the kerb's top 1.05 m at +135 deg from where the game left the rider, at their height over it: "..q.x..","..q.y..","..q.z)
        check(said(f,"The game kept the rider on foot after the Return's Y, now at 0.050,1.146,-0.450; giving the board by placement instead of asking again.")==1
            and said(f,"Return look, a request under way: a level, clear place at")==1
            and said(f,"Return look: the place 1.05 m away at +0 deg is refused: its ground 0.000 is -0.196 m from the ground under the rider.")==1
            and said(f,"Return look: the place 1.05 m away at +90 deg is refused: the ground within 0.60 m of it is not level.")==1,
            "the log says where the game left the rider and what the look found there: "..stand_log(f))
        -- Placed on the tick after the request's answer, the tick its retry goes on at ca345253 (the level-ground rows'
        -- "step,stock,step,step,stock").
        check(f.answered and f.sent[1].step==f.answered+1,"sent on the tick the next request would have gone: "
            ..tostring(f.answered).." "..f.sent[1].step)
    end)
    case("the fifth request kept on foot: a placement found then still goes, and ends on the board or in the old stop",function()
        for _,foot in {false,true} do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true
            f.settle_ticks=60
            -- The rays answer only while the fifth request settles; every request is kept on foot where it stands.
            f.answers={"keep","keep","keep","keep","keep"}
            local stock=f.on_stock
            f.on_stock=function() local ok=stock();f.rays_unavailable=f.toggles<5;return ok end
            f.place_foot=foot
            local stops=f.stops
            local s=settle(f,4000)
            check(f.toggles==5 and #f.sent==1,"five requests, then one placement: "..f.toggles.." "..#f.sent)
            if foot then
                check(s.phase=="blocked" and s.detail=="Stock transition ended without an observed skateboard." and f.stops==stops+1,
                    "on foot after it: the old stop, its words and its one stop call: "..tostring(s.detail))
                check(f.entry:help_line()=="That didn't finish. Get on your skateboard, then hold LB and press A.",
                    "and the old HUD line, as the last look found a place: "..tostring(f.entry:help_line()))
            else
                check(s.phase=="skateboard" and f.stops==stops,"on the board after it: the Return ends on the skateboard")
            end
        end
    end)
    case("beside a step with nowhere to place the rider: five requests as before, the old stop, and the HUD says what helps",function()
        -- A wall across the road ahead and one across the plaza behind the kerb's top.
        local f=fixture({two=true});stand_lines(f)
        stand_return(f,-.35,{{-5,5,-1,3,.8,1.0},{-5,5,-1,3,-1.0,-.9}})
        f.settle_ticks=60
        local stops=f.stops
        local s=settle(f,4000)
        check(f.stops==stops+1 and s.phase=="blocked" and f.toggles==5 and #f.sent==0,
            "five requests, no teleport, then the old stop: "..tostring(s.phase).." "..f.toggles.." "..#f.sent)
        check(s.detail=="Stock transition ended without an observed skateboard." and said(f,"Stopped: Stock transition ended without an observed skateboard.")==1,
            "with the old words: "..tostring(s.detail))
        check(said(f,"Return look: no level, clear place 1.05 m away; asking for the board with Y.")==1
            and said(f,"Return look, a request under way: no level, clear place 1.05 m away.")>=1
            and said(f,"goes on as before")==0,"the log says each look found nowhere, and never that the Return goes on and then it stops: "..stand_log(f))
        local plain=0
        for _,line in f.lines do if line=="[BMX] "..NO_BOARD_LB then plain+=1 end end
        check(f.entry:help_line()==NO_BOARD_LB and plain==1 and said(f,"help: "..NO_BOARD_LB)==1,
            "the HUD says what to do, and both log lines appear once: "..tostring(f.entry:help_line()))
        f.tick();check(said(f,"help: "..NO_BOARD_LB)==1,"blocked help is not repeated while its words stay the same")
        f.now+=4001;f.tick()
        check(f.entry:help_line()==NO_BOARD_LB,"and keeps saying it once the notice has gone")
        f.latest=cleaned();f.tick()
        local mounted,why=f.entry:mount()
        check(not mounted and why=="Get on your skateboard, then hold LB and press A.","on foot, Mount says to get on the board, as after the old stop")
        f.stock=100
        check(f.entry:mount() and f.entry:status().phase=="stepping_off","on the board the next Mount goes")
    end)
    case("the words for that stop fit the HUD's 96 characters with either controls: 88 and 81",function()
        local f=fixture({two=true});stand_return(f,-.35,{{-5,5,-1,3,.8,1.0},{-5,5,-1,3,-1.0,-.9}})
        settle(f,4000);f.now+=4001;f.tick()
        local lb=f.entry:help_line()
        check(f.entry:set_controls("y"),"bike mode's controls")
        local y=f.entry:help_line()
        check(lb==NO_BOARD_LB and #lb==88 and #lb<=96,"LB + A: "..#lb)
        check(y==NO_BOARD_Y and #y==81 and #y<=96,"Y: "..#y)
    end)
    -- Round 13. A Return whose Ys the SDK refused for want of the controller (t662, t781, t848 and t885 stopped so, the
    -- harness's pad unplugged) says to check it; one asking again after the game kept a still rider on foot (t830, t885)
    -- says so while that request is under way. A refusal is built here as a request that settles and then ends failed
    -- with its reason (f.fail_reasons): the Return reads only the answer's reason.
    local RETURN_PAD_LB="Check the controller is connected, then press Y for your board."
    local RETURN_PAD_Y="Check the controller is connected, then press Y to ride."
    local RETURN_KEPT="The game kept you on foot. Trying again: stand still and let go of the controls."
    local RETURNING="Going back to the skateboard: let go of the controls."
    local GENERAL_LB="That didn't finish. Get on your skateboard, then hold LB and press A."
    local GENERAL_Y="That didn't finish. Press Y to ride again."
    local PAD_GONE="request_refused:source_unavailable"
    local KEEP5={"keep","keep","keep","keep","keep"}
    local function refused(answers,reasons,controls,face,boxes)
        local f=fixture({two=true});stand_lines(f)
        if controls then check(f.entry:set_controls(controls),"controls: "..controls) end
        stand_return(f,face or -50,boxes);f.answers=answers;f.fail_reasons=reasons
        return f
    end
    -- Ticks until the nth request has gone (answered=false) or has been answered and the next not yet sent.
    local function to_request(f,n,answered)
        for _=1,400 do
            local s=f.entry:status()
            if f.toggles>=n and (not answered or not s.stock_attempted) or s.phase~="returning" then return s end
            f.tick()
        end
        error("bounded fixture did not reach request "..n)
    end
    -- The stop after five requests, its HUD line on the tick and once the 4 s notice has gone, and the words in the log.
    local function pad_stop(f,line,name)
        local stops=f.stops
        local s=settle(f,4000)
        check(f.toggles==5 and s.phase=="blocked" and f.stops==stops+1 and s.detail=="Stock transition ended without an observed skateboard."
            and said(f,"Stopped: Stock transition ended without an observed skateboard.")==1,
            name..": five requests and the old stop: "..f.toggles.." "..tostring(s.phase).." "..tostring(s.detail).." "..stand_log(f))
        check(f.entry:help_line()==line,name..": the HUD line on the stop: "..tostring(f.entry:help_line()))
        f.tick();f.now+=4001;f.tick()
        check(f.entry:help_line()==line,name..": and once the notice has gone: "..tostring(f.entry:help_line()))
        local plain=0
        for _,l in f.lines do if l=="[BMX] "..line then plain+=1 end end
        check(plain==1 and said(f,"help: "..line)==1,name..": the log has the words, once each: "..plain.." "..said(f,"help: "..line))
    end
    -- The Return after a second Mount, on level ground, with f.answers (indexed by the launch's request count).
    local function second_return(f)
        f.world=nil;f.on_step=nil;f.on_stock=nil
        check(f.entry:mount(),"a second Mount");f.await_stepoff()
        f.latest=cleaned();f.stock=504;f.on_ready504=function() return true,2 end
        f.tick();f.await_mount();f.tick()
        check(f.entry:status().phase=="riding" and f.mounts==2,"rides again")
        local toggles=f.toggles
        kerb(f,-50);game(f);f.answers={};f.fail_reasons=nil
        function f.owner:request_return() self:request_stop("explicit return to skateboard");return true end
        check(f.entry:return_to_skateboard(),"the second Return");f.latest=cleaned()
        return toggles
    end
    case("Ys the SDK refused for want of the controller five times: the old stop, and the HUD says to check the controller",function()
        -- source_stale and source_changed only as a precaution: no Return request is refused with them today (they
        -- revoke a pulse already under way), but the gate takes them as it takes source_unavailable.
        for _,reason in {"source_unavailable","source_stale","source_changed"} do for _,controls in {"lb_a","y"} do
            local name=reason..", "..controls
            local r="request_refused:"..reason
            local f=refused(KEEP5,{r,r,r,r,r},controls)
            pad_stop(f,controls=="y" and RETURN_PAD_Y or RETURN_PAD_LB,name)
            check(said(f,"The Return's Y ended without the board ("..r..")")==5 and said(f,"kept the rider on foot")==0,name..": each refusal told: "..stand_log(f))
        end end
    end)
    case("t848: four refusals for want of the controller, then readiness_lost: still the controller line",function()
        for _,controls in {"lb_a","y"} do
            local f=refused(KEEP5,{PAD_GONE,PAD_GONE,PAD_GONE,PAD_GONE,"readiness_lost"},controls)
            pad_stop(f,controls=="y" and RETURN_PAD_Y or RETURN_PAD_LB,"t848, "..controls)
        end
    end)
    case("t885: three Ys kept on foot, then two refusals for want of the controller: the controller line",function()
        for _,controls in {"lb_a","y"} do
            local f=refused(KEEP5,{"settle_deadline","settle_deadline","settle_deadline",PAD_GONE,PAD_GONE},controls)
            pad_stop(f,controls=="y" and RETURN_PAD_Y or RETURN_PAD_LB,"t885, "..controls)
            check(said(f,"The game kept the rider on foot after the Return's Y")==3,"t885, "..controls..": three kept on foot: "..stand_log(f))
        end
    end)
    case("one refusal for want of the controller, then four Ys kept on foot beside a step with nowhere to place them: the no_board line",function()
        local f=refused(nil,{PAD_GONE},nil,-.35,{{-5,5,-1,3,.8,1.0},{-5,5,-1,3,-1.0,-.9}});f.settle_ticks=60
        pad_stop(f,NO_BOARD_LB,"a refusal, then four kept")
        check(said(f,"The Return's Y ended without the board ("..PAD_GONE..")")==1 and said(f,"The game kept the rider on foot after the Return's Y")==4,
            "one refusal, then four kept on foot: "..stand_log(f))
    end)
    case("a Return after a new Mount starts with the controller flag clear: five readiness_lost, the general line",function()
        local f=refused({"keep","give"},{PAD_GONE})
        local s=settle(f,4000)
        check(s.phase=="skateboard" and f.toggles==2,"the first Return: a refusal, then the board: "..tostring(s.phase).." "..f.toggles)
        local toggles=second_return(f)
        -- readiness_lost leaves the flag as it is, so only a Return that starts clear reaches the general line here;
        -- kept-on-foot answers would clear a carried flag and prove nothing.
        f.fail_reasons={};for i=toggles+1,toggles+5 do f.fail_reasons[i]="readiness_lost" end
        s=settle(f,4000)
        check(s.phase=="blocked" and f.toggles==toggles+5 and s.detail=="Stock transition ended without an observed skateboard.",
            "the second Return: five readiness_lost and the old stop: "..tostring(s.phase).." "..(f.toggles-toggles))
        check(f.entry:help_line()==GENERAL_LB,"the general blocked line on the stop: "..tostring(f.entry:help_line()))
        f.tick();f.now+=4001;f.tick()
        check(f.entry:help_line()==GENERAL_LB,"and after the notice: "..tostring(f.entry:help_line()))
    end)
    case("while the Return asks again after a Y the game kept on foot, the HUD says so; waiting for released controls it says to let go",function()
        for _,controls in {"lb_a","y"} do
            local f=refused({"keep","give"},nil,controls)
            local s=to_request(f,1)
            check(s.stock_attempted and f.entry:help_line()==RETURNING,controls..": the first request: the ordinary line: "..tostring(f.entry:help_line()))
            s=to_request(f,1,true)
            check(f.toggles==1 and not s.stock_attempted and s.phase=="returning" and f.entry:help_line()==RETURNING,
                controls..": kept on foot, the next not yet sent: the ordinary line: "..tostring(f.entry:help_line()))
            -- A control held: the second request waits for it, and the HUD says to let go.
            f.on_pad=function(pad) pad.buttons.x=true;return pad end
            f.tick(10)
            check(f.toggles==1 and f.entry:help_line()==RETURNING,controls..": held: no request, the let-go line: "..f.toggles.." "..tostring(f.entry:help_line()))
            f.on_pad=nil
            s=to_request(f,2)
            check(f.toggles==2 and s.stock_attempted and s.phase=="returning" and f.entry:help_line()==RETURN_KEPT,
                controls..": the second request under way: "..tostring(f.entry:help_line()))
            s=settle(f,400)
            check(s.phase=="skateboard" and f.toggles==2 and f.entry:help_line()~=RETURN_KEPT,controls..": the second Y gets the board: "..tostring(s.phase).." "..tostring(f.entry:help_line()))
        end
    end)
    case("kept on foot five times: five requests, the old stop and the general line, the kept line only while tries 2 to 5 are under way",function()
        for _,controls in {"lb_a","y"} do
            local f=refused(KEEP5,nil,controls)
            local stops=f.stops
            local under,between,wrong={},0,{}
            for _=1,4000 do
                f.tick()
                local s=f.entry:status()
                if s.phase~="returning" then break end
                local help=f.entry:help_line()
                if s.stock_attempted then
                    local want=f.toggles==1 and RETURNING or RETURN_KEPT
                    under[f.toggles]=(under[f.toggles] or 0)+1
                    if help~=want then wrong[#wrong+1]=f.toggles..": "..tostring(help) end
                else between+=1;if help~=RETURNING then wrong[#wrong+1]="between: "..tostring(help) end end
            end
            local s=f.entry:status()
            check(f.toggles==5 and s.phase=="blocked" and f.stops==stops+1 and s.detail=="Stock transition ended without an observed skateboard.",
                controls..": five requests and the old stop: "..f.toggles.." "..tostring(s.phase))
            check(#wrong==0 and under[2] and under[3] and under[4] and under[5] and between>0,
                controls..": the kept line while tries 2 to 5 are under way, the ordinary line otherwise: "..table.concat(wrong," | "))
            local general=controls=="y" and GENERAL_Y or GENERAL_LB
            check(f.entry:help_line()==general,controls..": the general line on the stop: "..tostring(f.entry:help_line()))
            f.tick();f.now+=4001;f.tick()
            check(f.entry:help_line()==general,controls..": and after the notice: "..tostring(f.entry:help_line()))
        end
    end)
    case("a rider down while the request after a kept one is under way is told to get up; a fall is never told as kept",function()
        local f=refused({"keep","give"});f.settle_ticks=60
        local s=to_request(f,2)
        check(s.stock_attempted and f.entry:help_line()==RETURN_KEPT,"the second request under way: "..tostring(f.entry:help_line()))
        f.ragdoll=true;f.tick()
        check(f.entry:help_line()=="Press A to get up.","down during it: "..tostring(f.entry:help_line()))
        -- Falls: every answer clears the flag, so the kept line never shows.
        local g=refused({"fall","fall","give"})
        local seen=0
        for _=1,4000 do g.tick();if g.entry:status().phase~="returning" then break end;if g.entry:help_line()==RETURN_KEPT then seen+=1 end end
        check(g.entry:status().phase=="skateboard" and g.toggles==3 and seen==0 and said(g,"ended in a fall")==2,
            "two falls, then the board, never the kept line: "..tostring(g.entry:status().phase).." "..g.toggles.." "..seen)
        -- A kept answer, then one that is not (a fall, a refusal for want of the controller, readiness_lost): that answer
        -- clears the flag, so the third request under way has the ordinary line, not the kept one.
        for _,row in {{"a fall",{"keep","fall","give"},nil},{"a refusal",{"keep","keep","give"},{"settle_deadline",PAD_GONE}},
            {"readiness_lost",{"keep","keep","give"},{"settle_deadline","readiness_lost"}}} do
            local h=refused(row[2],row[3])
            local kept3,under3=0,0
            for _=1,4000 do
                h.tick();local s=h.entry:status();if s.phase~="returning" then break end
                if s.stock_attempted and h.toggles==3 then under3+=1;if h.entry:help_line()==RETURN_KEPT then kept3+=1 end end
            end
            check(h.entry:status().phase=="skateboard" and h.toggles==3 and under3>0 and kept3==0,
                "kept, then "..row[1]..": the third request under way is not told as kept: "..tostring(h.entry:status().phase).." "..h.toggles.." "..under3.." "..kept3)
        end
    end)
    -- t895: the request after a kept one put the rider on the board, and they read state 100 for about half a second
    -- before the switch reported it. From that read to the skateboard the HUD has the ordinary line, not the kept one.
    -- The switch is held settling for 60 ticks here, so the rider reads on the board well before the answer.
    local function on_board_line(f,name)
        local ticks,wrong=0,{}
        for _=1,400 do
            f.tick();local s=f.entry:status();if s.phase~="returning" then break end
            ticks+=1;local help=f.entry:help_line();if help~=RETURNING then wrong[#wrong+1]=tostring(help) end
        end
        local s=f.entry:status()
        check(s.phase=="skateboard" and f.toggles==2 and ticks>0 and #wrong==0,
            name..": on the board before the answer, the ordinary line to the skateboard: "..tostring(s.phase).." "..f.toggles.." "..ticks.." "..table.concat(wrong," | "))
    end
    case("t895: the request after a kept one puts the rider on the board: the ordinary line from that read until the skateboard",function()
        for _,controls in {"lb_a","y"} do
            local f=refused({"keep","give"},nil,controls);f.settle_ticks=60
            to_request(f,2)
            -- Every tick of a long request with the rider on foot keeps the kept line: only a read on the board clears it.
            for i=1,30 do
                f.tick();local s=f.entry:status();local help=f.entry:help_line()
                check(s.stock_attempted and s.phase=="returning" and help==RETURN_KEPT,controls..": on foot, tick "..i.." of the second request: "..tostring(help))
            end
            f.stock=100
            on_board_line(f,controls)
        end
    end)
    case("t895, with the switch's passing state between: the settle line on that tick, then the ordinary line on the board",function()
        for _,controls in {"lb_a","y"} do
            local f=refused({"keep","give"},nil,controls);f.settle_ticks=60
            local s=to_request(f,2);f.tick(5);s=f.entry:status()
            check(s.stock_attempted and f.entry:help_line()==RETURN_KEPT,controls..": the second request under way on foot: "..tostring(f.entry:help_line()))
            f.stock=403;f.tick();s=f.entry:status()
            check(s.stock_attempted and s.phase=="returning" and f.entry:help_line()=="Waiting for the rider to settle.",
                controls..": neither on the board nor on foot: "..tostring(f.entry:help_line()))
            f.stock=100
            on_board_line(f,controls)
        end
    end)
    -- Round fourteen, t915 and its replay t930: a Return's Y left the rider on the board at a kerb's lip, reading 403
    -- for 25 to 40 s, about 10 s sliding 40 m down the kerb at up to 7 m/s, then held (0.01 to 0.035 m/s, the position
    -- and watch.changes constant). The HUD said the settle line throughout. In t918 and t920 the game's Y stepped such
    -- a rider off at once, and in t930 the Return then went on by itself. Only the words change: most of these cases
    -- hold the Return's switch settling (f.settle_ticks) while the rider reads a kerb state, and count no further
    -- request; one lets the switch end first, as in t915 and t930 (their slide and hold outlasted its 6 s settle).
    do
        local K={SLIDING="Your board is sliding along a kerb or ledge. Going back waits for it to stop.",
            HELD="Your board is held on a kerb or ledge. Press Y to step off it.",SETTLE="Waiting for the rider to settle.",
            AT="Return: the rider is on the board in state ",STILL=", held still for 1 s ("}
        -- Opt-in: the telemetry also gives speed (f.speed), position (f.tpos, a vector apart from f.position so the
        -- Return's looks and placement read the rider as before) and watch.changes (f.changes). Each nil leaves it out.
        function K.reads(f)
            local read=f.R.skater.telemetry
            f.R.skater.telemetry=function()
                local t=read()
                if type(t)=="table" then
                    if f.speed~=nil then t.speed=f.speed end
                    if f.tpos~=nil then t.position=f.tpos end
                    if f.changes~=nil and type(t.watch)=="table" then t.watch.changes=f.changes end
                end
                return t
            end
            f.speed,f.tpos,f.changes=0,vector.create(0,.5,0),7
        end
        -- A Return whose first Y has gone, its switch held settling until f.settle_ticks is lowered.
        function K.kerb(controls,plain)
            local f=refused({"keep","give"},nil,controls)
            if not plain then K.reads(f) end
            f.settle_ticks=1e9
            local s=to_request(f,1)
            check(s.stock_attempted and s.phase=="returning" and f.toggles==1,"the Return's Y has gone: "..tostring(s.phase).." "..f.toggles)
            return f
        end
        -- n ticks of the rider in state st at speed v, the position moving dx along x a tick; the HUD lines seen, and
        -- the time of each tick, in order.
        function K.ride(f,n,st,v,dx,lines)
            lines=lines or {}
            for _=1,n do
                f.stock=st;f.speed=v
                if f.tpos then local p=f.tpos;f.tpos=vector.create(p.x+(dx or 0),p.y,p.z) end
                f.tick();lines[#lines+1]={at=f.now,help=f.entry:help_line()}
            end
            return lines
        end
        function K.count(lines,help) local n=0;for _,l in lines do if l.help==help then n+=1 end end;return n end
        function K.list(lines) local out={};for _,l in lines do out[#out+1]=tostring(l.help) end;return table.concat(out," | ") end
        -- The slide, then the hold, of one kerb state: the old line under 1 s, the sliding line from 1 s, the held line
        -- once the still reads have lasted 1 s over 10 reads; each trace once; the Return still waiting on its one Y.
        function K.slide_then_hold(f,st,name)
            local slide=K.ride(f,90,st,6,.1)
            local first=slide[1].at
            for i,l in slide do
                local want=l.at-first<1000 and K.SETTLE or K.SLIDING
                check(l.help==want,name..": slide tick "..i.." ("..(l.at-first).." ms): "..tostring(l.help))
            end
            local hold=K.ride(f,90,st,.02,0)
            local still=hold[1].at
            for i,l in hold do
                local want=l.at-still<1000 and K.SLIDING or K.HELD
                check(l.help==want,name..": hold tick "..i.." ("..(l.at-still).." ms): "..tostring(l.help))
            end
            local s=f.entry:status()
            check(said(f,string.format("%s%d at 6.00 m/s for 1 s (not ragdolled, not in the air); the Return waits for them.",K.AT,st))==1
                and said(f,string.format("%s%d, held still for 1 s (0.02 m/s, moved 0.000 m); the game's Y steps them off, and the Return waits for that.",K.AT,st))==1,
                name..": each trace once: "..said(f,K.AT))
            check(s.phase=="returning" and s.return_requested==true and s.stock_attempted and f.toggles==1,
                name..": the Return waits on its one Y: "..tostring(s.phase).." "..f.toggles)
        end
        case("t930: a Return's Y leaves the rider sliding along a kerb, then held there: the sliding line, then press Y",function()
            local f=K.kerb()
            local early=K.ride(f,5,103,0,0)
            check(K.count(early,K.SETTLE)==5,"103 for 80 ms: the old line: "..K.list(early))
            K.slide_then_hold(f,403,"403")
            -- Still held for 10 s more: the same line, no further trace, no Y from the mod.
            local more=K.ride(f,625,403,.03,0)
            check(K.count(more,K.HELD)==625 and said(f,K.AT)==2 and f.toggles==1 and f.entry:status().return_requested==true,
                "held for 10 s more: the held line, nothing else: "..said(f,K.AT).." "..f.toggles)
        end)
        case("the sliding and held lines for kerb states 401, 404 and 701, with either set of controls",function()
            for _,controls in {"lb_a","y"} do
                for _,st in {401,404,701} do K.slide_then_hold(K.kerb(controls),st,controls.." "..st) end
            end
        end)
        -- 402 is the one kerb state the Return ends on by itself once the switch has settled, so it slides but is never
        -- told to press Y (round fourteen's review: a held line there could only show inside the settle, and was false).
        case("402 inside the Return's switch settle: the sliding line, never the held one, then the stall rule ends the Return on the board",function()
            for _,controls in {"lb_a","y"} do
                local f=K.kerb(controls)
                local name=controls.." 402"
                local slide=K.ride(f,90,402,6,.1)
                local first=slide[1].at
                for i,l in slide do
                    local want=l.at-first<1000 and K.SETTLE or K.SLIDING
                    check(l.help==want,name..": slide tick "..i.." ("..(l.at-first).." ms): "..tostring(l.help))
                end
                local hold=K.ride(f,90,402,.02,0)
                check(K.count(hold,K.SLIDING)==90 and K.count(hold,K.HELD)==0 and said(f,K.STILL)==0
                    and said(f,string.format("%s402 at 6.00 m/s for 1 s (not ragdolled, not in the air); the Return waits for them.",K.AT))==1,
                    name..": held still, the sliding line and no held one: "..K.list(hold).." "..said(f,K.AT))
                local s=f.entry:status()
                check(s.phase=="returning" and s.stock_attempted and f.toggles==1,name..": the Return waits on its one Y: "..tostring(s.phase).." "..f.toggles)
                -- The switch ends with the rider still held in the stall: the existing 402 rule, as before.
                f.settle_ticks=0
                local s=settle(f,400)
                check(s.phase=="skateboard" and f.toggles==1
                    and said(f,"Return: the rider is on the board, held in a stall (state 402, not ragdolled, not in the air) for ")==1,
                    controls..": the 402 rule ends the Return on the board: "..tostring(s.phase).." "..f.toggles.." "..stand_log(f))
            end
        end)
        case("t930: the game's Y steps the held rider off: the held line goes on that tick and the Return goes on as before",function()
            for _,controls in {"lb_a","y"} do
                -- The same Return twice: one whose telemetry gives speed, position and changes, one as before.
                local f,g=K.kerb(controls),K.kerb(controls,true)
                local seen=0
                for _,x in {f,g} do
                    K.ride(x,5,103,0,0);K.ride(x,90,403,6,.1)
                    for _,l in K.ride(x,90,403,.02,0) do if l.help==K.HELD then seen+=1 end end
                end
                check(seen>0,controls..": the held line was shown before the step-off: "..seen)
                local fl,gl=K.ride(f,1,504,0,0),K.ride(g,1,504,0,0)
                check(fl[1].help~=K.HELD and fl[1].help==gl[1].help,controls..": stepped off: the held line is gone on that tick: "..tostring(fl[1].help).." / "..tostring(gl[1].help))
                -- The switch ends; from here every line, request and trace is the one the Return has without the new reads.
                f.settle_ticks,g.settle_ticks=0,0
                local fh,gh={},{}
                for _=1,900 do
                    for _,x in {f,g} do
                        if x.entry:status().phase=="returning" then
                            x.tick();local into=x==f and fh or gh;into[#into+1]=tostring(x.entry:help_line()).." "..x.toggles
                        end
                    end
                    if f.entry:status().phase~="returning" and g.entry:status().phase~="returning" then break end
                end
                local function trimmed(x) local out={};for _,l in x.lines do if not l:find(K.AT,1,true) then out[#out+1]=l end end;return table.concat(out,"\n") end
                local fs,gs=f.entry:status(),g.entry:status()
                check(fs.phase=="skateboard" and gs.phase=="skateboard" and f.toggles==g.toggles and f.placements==g.placements
                    and #f.sent==#g.sent and table.concat(fh,"|")==table.concat(gh,"|") and trimmed(f)==trimmed(g),
                    controls..": the rest of the Return is today's: "..tostring(fs.phase).." "..tostring(gs.phase).." "..f.toggles.." "..g.toggles
                        .." "..f.placements.." "..g.placements.." "..stand_log(f))
                check(said(f,K.AT)==2 and said(g,K.AT)==0,controls..": the two traces, only with the new reads")
            end
        end)
        case("kerb guards: a slow slide, interrupted holds, a counter step, a drift, a read gap: never the held line too soon",function()
            -- 403 at 0.4 to 0.8 m/s for 20 s: sliding, never held.
            local f=K.kerb()
            local lines={}
            for i=1,1250 do K.ride(f,1,403,.4+.1*(i%5),.01,lines) end
            check(K.count(lines,K.HELD)==0 and said(f,K.STILL)==0,"a slow slide is never held: "..K.count(lines,K.HELD))
            -- Still 0.9 s, a moving read, still 0.9 s: never held.
            f=K.kerb()
            lines=K.ride(f,57,403,.02,0);K.ride(f,1,403,6,.1,lines);K.ride(f,57,403,.02,0,lines)
            check(K.count(lines,K.HELD)==0 and said(f,K.STILL)==0,"two short holds are not one: "..K.list(lines))
            -- watch.changes steps 0.64 s in: 1 s from the first still read, but not from the step, is not held.
            f=K.kerb()
            lines=K.ride(f,41,403,.02,0);f.changes+=1;K.ride(f,61,403,.02,0,lines)
            check(K.count(lines,K.HELD)==0,"a counter step restarts the hold: "..K.list(lines))
            -- A 6 cm drift at 0.04 m/s, 0.48 s in: 1 s from the first still read, but not from the drift, is not held.
            f=K.kerb()
            lines=K.ride(f,30,403,.04,0);K.ride(f,1,403,.04,.06,lines);K.ride(f,61,403,.04,0,lines)
            check(K.count(lines,K.HELD)==0,"a 6 cm drift restarts the hold: "..K.list(lines))
            -- A read gap over 250 ms restarts both spans.
            f=K.kerb()
            lines=K.ride(f,50,403,6,.1);f.now+=300;K.ride(f,40,403,6,.1,lines)
            check(K.count(lines,K.SLIDING)==0,"a read gap restarts the slide's second: "..K.list(lines))
            f=K.kerb()
            lines=K.ride(f,50,403,.02,0);f.now+=300;K.ride(f,40,403,.02,0,lines)
            check(K.count(lines,K.HELD)==0 and K.count(lines,K.SLIDING)==0,"a read gap restarts the hold: "..K.list(lines))
        end)
        case("kerb guards: a reading that is not a rider on the board at a kerb keeps the old lines",function()
            local rows={{"ragdolled",function(f) f.ragdoll=true end,"Press A to get up."},
                {"ragdoll unknown",function(f) local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.watch.ragdoll_known=false;return t end end},
                {"airborne",function(f) f.airborne=true end},{"teleport pending",function(f) f.pending=true end},
                {"no speed",function(f) local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.speed=nil;return t end end},
                {"no position",function(f) f.tpos=nil end},{"no changes",function(f) f.changes=nil end},
                {"position not a vector",function(f) local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.position={x=0,y=0,z=0};return t end end},
                {"speed not finite",function(f) local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.speed=0/0;return t end end}}
            for _,row in rows do
                local f=K.kerb();row[2](f)
                local lines=K.ride(f,90,403,6,.1);K.ride(f,90,403,.02,0,lines)
                local want=row[3] or K.SETTLE
                check(K.count(lines,want)==180 and said(f,K.AT)==0 and f.toggles==1,row[1]..": "..K.list(lines))
            end
            for _,st in {200,201,602,700,0,300,103,100} do
                if st~=100 then
                    local f=K.kerb()
                    local lines=K.ride(f,90,st,.02,0)
                    local want=st==300 and "Press A to get up." or K.SETTLE
                    check(K.count(lines,want)==90 and said(f,K.AT)==0,"state "..st..": "..K.list(lines))
                end
            end
            -- After the held line, a fall (300) or a ragdoll: the get-up line wins.
            for _,fall in {function(f) f.stock=300 end,function(f) f.ragdoll=true end} do
                local f=K.kerb()
                local lines=K.ride(f,70,403,.02,0)
                fall(f);f.speed=.02;f.tick()
                check(f.entry:help_line()=="Press A to get up.","the get-up line wins after the held line: "..tostring(f.entry:help_line()))
            end
            -- Before the Return's Y, a 403 read is the rider on foot, not on a kerb: the old line.
            local f=refused({"keep","give"});K.reads(f);f.settle_ticks=1e9
            local lines=K.ride(f,90,403,.02,0)
            check(not f.entry:status().stock_attempted and f.toggles==0 and K.count(lines,K.SETTLE)==90 and said(f,K.AT)==0,
                "before the Y: the old line: "..K.list(lines))
        end)
        case("t930's timing: the switch has ended its settle while the rider reads 403: the sliding and held lines, then the Y steps them off",function()
            for _,controls in {"lb_a","y"} do
                local f=refused({"down"},nil,controls);K.reads(f);f.down_ticks=1e9;f.settle_ticks=5
                to_request(f,1)
                K.ride(f,20,403,6,.1)
                local st=f.entry:status()
                local e=f.latest and f.latest.equipment
                check(st.stock_attempted and st.phase=="returning" and e and e.phase=="done",
                    controls..": the switch is done, the Return waits: "..tostring(st.phase).." "..tostring(st.stock_attempted).." "..tostring(e and e.phase))
                local lines=K.ride(f,90,403,6,.1)
                local hold=K.ride(f,90,403,.02,0)
                check(K.count(lines,K.SLIDING)>0 and K.count(hold,K.HELD)>0 and f.toggles==1,
                    controls..": after the settle, the lines: "..K.count(lines,K.SLIDING).." "..K.count(hold,K.HELD).." "..f.toggles)
                -- The game's Y steps them off: the Return goes on and asks again with its own Y.
                local after=K.ride(f,1,504,0,0)
                check(after[1].help~=K.HELD,controls..": the held line is gone on 504: "..tostring(after[1].help))
                for _=1,600 do if f.toggles>=2 or f.entry:status().phase~="returning" then break end;f.stock=504;f.tick() end
                check(f.toggles==2 or f.entry:status().phase~="returning",controls..": the Return went on: "..f.toggles.." "..tostring(f.entry:status().phase))
                -- On the next request, the old spans do not show.
                check(f.entry:help_line()~=K.HELD and f.entry:help_line()~=K.SLIDING,controls..": no stale line: "..tostring(f.entry:help_line()))
            end
        end)
        case("kerb guards: nine reads over 1 s are not held (still_samples)",function()
            local f=K.kerb("lb_a")
            local lines={}
            for _=1,9 do f.now+=109;K.ride(f,1,403,.02,0,lines) end
            check(K.count(lines,K.HELD)==0,"nine sparse reads: "..K.list(lines))
        end)
        case("kerb guards: a fast read with the position unchanged restarts the hold (still_mps on a continuing window)",function()
            local f=K.kerb("lb_a")
            local lines=K.ride(f,30,403,.02,0);K.ride(f,1,403,.5,0,lines);K.ride(f,40,403,.02,0,lines)
            check(K.count(lines,K.HELD)==0,"a fast read: "..K.list(lines))
        end)
        case("after the held line, a non-kerb state the rider is down in shows the old line, not a stale one",function()
            local f=K.kerb("lb_a")
            K.ride(f,90,403,.02,0)
            check(f.entry:help_line()==K.HELD,"held first: "..tostring(f.entry:help_line()))
            local l=K.ride(f,1,200,.02,0)
            check(l[1].help==K.SETTLE,"200 after the held line: "..tostring(l[1].help))
        end)
        case("the sliding and held lines fit the HUD's 93 characters",function()
            check(#K.SLIDING==77 and #K.HELD==62 and #K.SLIDING<=93 and #K.HELD<=93,"lengths: "..#K.SLIDING.." "..#K.HELD)
        end)
    end
    case("a rider on the board, then on foot again, and kept once more: the request after it has the kept line again",function()
        local f=refused({"keep","keep","give"});f.settle_ticks=60
        local s=to_request(f,2);f.tick(5)
        check(f.entry:help_line()==RETURN_KEPT,"the second request under way on foot: "..tostring(f.entry:help_line()))
        f.stock=100;f.tick(3)
        check(f.entry:status().stock_attempted and f.entry:help_line()==RETURNING,"on the board during it: "..tostring(f.entry:help_line()))
        f.stock=504
        s=to_request(f,2,true)
        check(f.toggles==2 and not s.stock_attempted and s.phase=="returning" and said(f,"The game kept the rider on foot after the Return's Y")==2,
            "on foot again, the second request ends kept on foot: "..f.toggles.." "..tostring(s.phase).." "..stand_log(f))
        local under,wrong=0,{}
        for _=1,400 do
            f.tick();s=f.entry:status();if s.phase~="returning" then break end
            if s.stock_attempted and f.toggles==3 then under+=1;if f.entry:help_line()~=RETURN_KEPT then wrong[#wrong+1]=tostring(f.entry:help_line()) end end
        end
        check(s.phase=="skateboard" and f.toggles==3 and under>0 and #wrong==0,
            "the third request under way on foot has the kept line: "..tostring(s.phase).." "..f.toggles.." "..under.." "..table.concat(wrong," | "))
    end)
    case("a Return after a new Mount says the ordinary line on its first try, though the last Return ended kept on foot",function()
        local f=refused({"keep","give"})
        local s=settle(f,4000)
        check(s.phase=="skateboard" and f.toggles==2,"the first Return: kept on foot, then the board")
        local toggles=second_return(f)
        s=to_request(f,toggles+1)
        check(s.stock_attempted and s.phase=="returning" and f.entry:help_line()==RETURNING,"the second Return's first try: "..tostring(f.entry:help_line()))
    end)
    case("round 13's words fit the HUD: 63, 56 and 80 characters, each 93 or fewer",function()
        for _,w in {{RETURN_PAD_LB,63},{RETURN_PAD_Y,56},{RETURN_KEPT,80}} do
            check(#w[1]==w[2] and #w[1]<=93,w[1]..": "..#w[1])
        end
    end)
    case("the look's rays are where it says: one under the rider, twelve round them at 0.60 m, then 45 for a place 1.05 m off",function()
        local f=fixture({two=true});stand_return(f,-.35)
        f.tick()
        check(#f.rays==21 and f.sent[1]==nil and f.toggles==0,"the request's tick casts the ray under the rider, their ring and the eight places' centres, and asks for nothing: "..#f.rays)
        local centres={}
        for i=14,21 do centres[#centres+1]=f.rays[i] end
        for i=21,14,-1 do table.remove(f.rays,i) end
        for i,deg in {0,45,-45,90,-90,135,-135,180} do
            local r,a=centres[i],math.rad(deg)
            check(near(r.from.x,1.05*math.sin(a)) and near(r.from.z,1.05*math.cos(a)) and near(r.to.x,r.from.x) and near(r.to.z,r.from.z)
                and near(r.from.y,2) and near(r.to.y,-.5),"centre ray "..i.." straight down at the place 1.05 m away at "..deg.." deg, from 2 m over to 0.5 m under")
        end
        local under=table.remove(f.rays,1)
        check(near(under.from.x,0) and near(under.from.z,0) and near(under.to.x,0) and near(under.to.z,0)
            and near(under.from.y,ON_FOOT+.30) and near(under.to.y,ON_FOOT-1.50),
            "the first ray is straight down through the rider, from 0.30 m over their reported height to 1.50 m under it: "
            ..under.from.y.." to "..under.to.y)
        -- The ground here is at 0, so every ray below is at its height over the ground found under the rider.
        for i,ray in f.rays do
            local a=math.rad((i-1)*30)
            check(near(ray.from.x,.6*math.sin(a)) and near(ray.from.z,.6*math.cos(a)) and near(ray.to.x,ray.from.x)
                and near(ray.to.z,ray.from.z) and near(ray.from.y,2) and near(ray.to.y,-.5),
                "ring ray "..i.." is straight down at 0.60 m and "..((i-1)*30).." deg, from 2 m over to 0.5 m under")
        end
        -- The way to the place ahead on the next tick: the ground every 0.15 m from the rider out, then level lines from
        -- the rider's own centre, on the line and 0.125 and 0.25 m either side of it, at each height.
        f.tick()
        local way={}
        for i=13,#f.rays do way[#way+1]=f.rays[i] end
        check(#way==41 and #f.sent==0 and f.probe_peak<=64,"the way to the place ahead takes 41 rays on the next tick, under the SDK's 64: "..#way)
        for k=1,6 do
            local r=way[k]
            check(near(r.from.x,0) and near(r.from.z,.15*k) and near(r.to.x,0) and near(r.to.z,.15*k) and near(r.from.y,2) and near(r.to.y,-.5),
                "way sample "..k.." straight down "..(.15*k).." m out, from 2 m over to 0.5 m under")
        end
        for i,h in {.30,.55,.80,1.05,1.30,1.55,1.80} do
            for k,off in {0,.125,-.125,.25,-.25} do
                local r=way[6+(i-1)*5+k]
                check(near(r.from.x,off) and near(r.from.z,0) and near(r.to.x,off) and near(r.to.z,1.05) and near(r.from.y,h) and near(r.to.y,h),
                    "line "..i.."."..k.." runs level at "..h.." m from the rider's centre, "..off.." m across, to the place's")
            end
        end
        f.tick()
        local place={}
        for i=13+41,#f.rays do place[#place+1]=f.rays[i] end
        check(#place==37 and f.probe_peak<=64,"the place ahead takes 37 rays on the tick after: "..#place)
        check(near(place[1].from.z,1.05) and near(place[1].from.y,.3) and near(place[1].to.y,2) and near(place[1].to.z,1.05),
            "a line goes up from the place, from 0.30 m to 2 m")
        for i=0,11 do
            local down=place[2+i]
            local a=math.rad(i*30)
            check(near(down.from.x,.6*math.sin(a)) and near(down.from.z,1.05+.6*math.cos(a)) and near(down.from.y,2) and near(down.to.y,-.5),
                "a ray down at the place's ring, "..(i*30).." deg round it")
        end
        for k,spoke in {{1.0,0},{.55,15}} do
            for i=0,11 do
                local r=place[14+(k-1)*12+i]
                local a=math.rad(i*30+spoke[2])
                check(near(r.from.x,0) and near(r.from.z,1.05) and near(r.from.y,spoke[1]) and near(r.to.y,spoke[1])
                    and near(r.to.x,.6*math.sin(a)) and near(r.to.z,1.05+.6*math.cos(a)),
                    "spoke "..i.." at "..spoke[1].." m runs out to the ring at "..(i*30+spoke[2]).." deg")
            end
        end
        check(#f.sent==0,"the place is not taken on that tick")
        -- Round 6: the ground under the board on the tick after, 7 along it by 5 across it 0.14 m apart, each straight
        -- down from 2 m over the place's ground to 0.5 m under it; the rider faces +z, so along is z and across (+90) x.
        f.tick()
        local board={}
        for i=13+41+37,#f.rays do board[#board+1]=f.rays[i] end
        check(#board==35 and f.probe_peak<=64,"the ground under the board takes 35 rays on the tick after: "..#board)
        local k=0
        for _,a in {-.42,-.28,-.14,0,.14,.28,.42} do for _,c in {-.28,-.14,0,.14,.28} do
            k+=1
            local r=board[k]
            check(r and near(r.from.x,c) and near(r.from.z,1.05+a) and near(r.to.x,c) and near(r.to.z,1.05+a) and near(r.from.y,2) and near(r.to.y,-.5),
                string.format("board ray %d straight down %+.2f m along and %+.2f m across",k,a,c))
        end end
        check(#f.sent==1,"the place is taken on that tick")
    end)
    case("the review's thin things are now refused: a rail beside the place, a rail across the path, a post between spokes",function()
        -- The reviewers' constructions against 0bf95978, which placed the rider at the place ahead in all three: a rail
        -- 0.45 to 0.70 m high and 4 cm thick 0.20 m beyond the place, the same rail across the path 0.80 m out, and a
        -- post 4 cm thick standing 0.15 m from the place's centre at 15 deg, between round 1's spokes.
        local c=math.rad(15);local px,pz=.15*math.sin(c),1.05+.15*math.cos(c)
        for _,row in {
            {"the rail beside",{{-5,5,.45,.70,1.23,1.27}},"Return look: the place 1.05 m away at +0 deg is refused: something stands beside it, 0.55 m over its ground."},
            {"the rail across",{{-5,5,.45,.70,.78,.82}},"Return look: the place 1.05 m away at +0 deg is refused: something in the way, 0.55 m up on the line."},
            {"the post",{{px-.02,px+.02,-1,3,pz-.02,pz+.02}},"Return look: the place 1.05 m away at +0 deg is refused: something stands beside it, 0.55 m over its ground."},
        } do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35,row[2])
            for _=1,12 do f.tick();if #f.sent>0 or f.toggles>0 then break end end
            check(said(f,row[3])==1,row[1]..": the place ahead is refused: "..stand_log(f))
            check(not (f.sent[1] and near(f.sent[1].at.x,0) and near(f.sent[1].at.z,1.05)),row[1]..": nobody is placed there")
        end
        -- With the post the place at 45 deg is clear of it, and the rider is placed there.
        local f=fixture({two=true});stand_return(f,-.35,{{px-.02,px+.02,-1,3,pz-.02,pz+.02}})
        for _=1,12 do f.tick();if #f.sent>0 or f.toggles>0 then break end end
        local a=math.rad(45)
        check(#f.sent==1 and near(f.sent[1].at.x,1.05*math.sin(a)) and near(f.sent[1].at.z,1.05*math.cos(a)) and f.sent[1].heading==0,
            "the post: placed at 45 deg, facing the rider's own way")
    end)
    case("the ring's 0.60 m: a kerb face 0.57 m behind is seen, one 0.63 m behind is not",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.57);until_sent(f)
        check(#f.sent==1 and f.toggles==0,"0.57 m behind, the rider is placed")
        local g=fixture({two=true});stand_lines(g);stand_return(g,-.63);g.tick()
        check(#g.sent==0 and g.toggles==1 and said(g,"Return look: level ground")==1,"0.63 m behind is level ground: asked at once")
    end)
    -- Half a centimetre either side of level_m and step_m: the box world's hits are not exact at the boundary itself.
    case("how high a step is: 7.5 cm is level, 8.5 cm a step, 44.5 cm a step, and 45.5 cm not ground",function()
        for _,row in {{.075,"level"},{.085,"step"},{.445,"step"},{.455,"high"}} do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35,nil,nil,row[1]);until_sent(f)
            if row[2]=="step" then
                check(#f.sent==1 and f.toggles==0,row[1].." m behind the rider is a step to place them clear of")
            elseif row[2]=="level" then
                check(#f.sent==0 and f.toggles==1 and said(f,"Return look: level ground")==1,row[1].." m is level ground")
            else
                check(#f.sent==0 and f.toggles==1 and said(f,"Return look: the rays cannot say")==1
                    and said(f,"0 raised, 0 lower, 3 not ground")==1,row[1].." m is not ground, so the look cannot say")
            end
        end
    end)
    case("the places are looked at ahead first, then 45 deg right and left, 90, 135 and straight back",function()
        -- No kerb: a slab 0.196 m high just behind the rider, under the ring's back ray only, and a pillar on each place
        -- already looked at. Round 6: the slab ends 0.43 m from the place straight back, clear of its board (0.42 m).
        local DIRS={0,45,-45,90,-90,135,-135,180}
        for k,want in DIRS do
            local boxes={{-.2,.2,-1,KERB,-.62,-.5}}
            for j=1,k-1 do
                local a=math.rad(DIRS[j])
                local x,z=1.05*math.sin(a),1.05*math.cos(a)
                boxes[#boxes+1]={x-.1,x+.1,-1,3,z-.1,z+.1}
            end
            local f=fixture({two=true});stand_return(f,-50,boxes)
            for _=1,12 do f.tick();if #f.sent>0 or f.toggles>0 then break end end
            local a=math.rad(want)
            check(#f.sent==1 and near(f.sent[1].at.x,1.05*math.sin(a)) and near(f.sent[1].at.z,1.05*math.cos(a)),
                "with the first "..(k-1).." places blocked the rider is placed at "..want.." deg")
        end
    end)
    case("at t87's spot only ahead and 45 deg either side can pass at all: the rest are on or over the kerb",function()
        -- Ahead and both 45s blocked by pillars: the other five are refused by the kerb itself.
        local boxes={}
        for _,deg in {0,45,-45} do
            local a=math.rad(deg);local x,z=1.05*math.sin(a),1.05*math.cos(a)
            boxes[#boxes+1]={x-.1,x+.1,-1,3,z-.1,z+.1}
        end
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35,boxes)
        for _=1,12 do f.tick();if #f.sent>0 or f.toggles>0 then break end end
        check(#f.sent==0 and f.toggles==1,"no place: asked with Y")
        for _,row in {{"+90","the ground within 0.60 m of it is not level"},{"-90","the ground within 0.60 m of it is not level"},
            {"+135","its ground 0.196 is +0.196 m from the ground under the rider"},{"-135","its ground 0.196 is +0.196 m from the ground under the rider"},
            {"+180","its ground 0.196 is +0.196 m from the ground under the rider"}} do
            check(said(f,"Return look: the place 1.05 m away at "..row[1].." deg is refused: "..row[2]..".")==1,row[1].." deg: "..row[2]..": "..stand_log(f))
        end
    end)
    case("no answer from the rays, or something that is not ground: the Return asks on the request's own tick, as before",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true
        f.tick()
        check(f.toggles==1 and #f.sent==0 and said(f,"Return look: the rays cannot say round 0.000,0.950,0.000 heading 0.000: no answer for the ground under the rider; asking for the board with Y.")==1
            and f.casts==1,
            "asked on the request's own tick, as before")
        -- A missing world.probe is the same as one that gives no answer.
        local g=fixture({two=true});stand_return(g,-.35);g.R.world.probe=nil;g.tick()
        check(g.toggles==1 and #g.sent==0,"no world.probe: asked at once")
        -- One ray down that answers off its own line is no answer.
        local h=fixture({two=true});stand_return(h,-.35)
        h.world_answer=function(from,to) if from.y-to.y>2 then return {status="hit",position=vector.create(from.x+.03,0,from.z),fraction=.8} end end
        h.tick()
        check(h.toggles==1 and #h.sent==0,"a hit 3 cm off the ray is no answer")
        -- A car beside the rider: 1.4 m high, from 0.4 m to the right.
        local k=fixture({two=true});stand_lines(k);stand_return(k,-.35,{{.4,2.4,-1,1.4,-.5,.5}})
        k.tick()
        check(k.toggles==1 and #k.sent==0 and said(k,"Return look: the rays cannot say")==1,"a car: asked at once, nothing moved")
    end)
    case("a refused placement is not sent again: the request goes on that tick and keeps the measured placement",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35)
        f.teleport_answer=function() return false,"asked more than twice in a second" end
        until_sent(f)
        check(#f.sent==1 and f.toggles==1 and f.entry:status().return_position~=nil and f.sent[1].step==f.steps
            and said(f,"was refused: asked more than twice in a second; it is not sent again.")==1,
            "refused, the request goes at once, placement kept: "..stand_log(f))
        f.teleport_answer=nil
        local s=settle(f)
        check(s.phase=="blocked" and #f.sent==1 and f.toggles==5,"the game's glide then gets the old five requests: the one placement was spent")
        -- A refused placement is not waited for, also when the lifecycle refuses the request that follows it.
        local k=fixture({two=true});stand_lines(k);stand_return(k,-.35)
        k.teleport_answer=function() return false,"asked more than twice in a second" end
        local stock,refuse=k.on_stock,true
        k.on_stock=function() if refuse then refuse=false;return false,"constructed refusal" end;return stock() end
        settle(k)
        check(#k.sent==1 and said(k,"the game is done with the placement")==0 and said(k,"not read settled")==0,
            "nothing waits for a refused placement: "..stand_log(k))
    end)
    case("a placement with no plain answer is not sent again: the request goes at once without the measured placement",function()
        for _,answer in {function() error("constructed teleport fault") end,function() return nil end,function() return true,"extra" end,
            function() return false,"refused","extra" end} do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.teleport_answer=answer
            until_sent(f)
            check(#f.sent==1 and f.toggles==1 and f.entry:status().return_position==nil and said(f,"gave no plain answer")==1,
                "no plain answer: asked at once, the placement dropped")
            local s=settle(f)
            check(s.phase=="blocked" and #f.sent==1 and f.toggles==5,"and never sent again")
        end
    end)
    case("a rider not standing on foot when the Return asks is not looked round, and is when a later request finds them standing",function()
        for name,set in {ragdolled=function(f) f.ragdoll=true end,in_the_air=function(f) f.airborne=true end,
            pending=function(f) f.pending=true end,not_the_skater=function(f)
                local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.skater=false;return t end end,
            unknown_ragdoll=function(f)
                local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.watch.ragdoll_known=false;return t end end,
            invalid=function(f)
                local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.watch.valid=false;return t end end,
            no_position=function(f) f.R.skater.get=function() error("constructed read fault") end end,
            actor_in_the_air=function(f) f.R.skater.get=function() return {position=f.position,heading=0,airborne=true} end end,
            telemetry_in_the_air=function(f)
                local read=f.R.skater.telemetry;f.R.skater.telemetry=function() local t=read();t.airborne=true;return t end end,
            no_heading=function(f) f.R.skater.get=function() return {position=f.position,heading=0/0,airborne=false} end end,
            -- Off foot at the look's own read, the first after the controls were read let go, though not at the
            -- Return's read before it.
            not_on_foot_at_the_look=function(f)
                local after_pad=false
                f.on_pad=function(pad) after_pad=true;return pad end
                local read=f.R.skater.telemetry
                f.R.skater.telemetry=function() local t=read();if after_pad then after_pad=false;t.watch.state=300 end;return t end
            end} do
            -- No placement: this is about the look, and a placement needs a rider standing on the board.
            local f=fixture({two=true});stand_return(f,-.35,nil,nil,nil,true);set(f);f.gives=true
            f.tick()
            check(f.toggles==1 and f.casts==0 and #f.sent==0,name..": asked at once, no ray cast")
            local s=settle(f)
            check(s.phase=="skateboard" and #f.sent==0,name..": and the Return goes on as before")
        end
        -- Down at first, and the lifecycle refuses the request; standing at the retry, the look runs then.
        local f=fixture({two=true});stand_return(f,-.35);f.ragdoll=true
        local refuse=true
        local stock=f.on_stock
        f.on_stock=function() if refuse then return false,"constructed rider down" end;return stock() end
        f.tick();check(f.casts==0 and #f.sent==0,"down: no ray")
        refuse=false;f.ragdoll=false
        local s=settle(f)
        check(s.phase=="skateboard" and #f.sent==1 and f.toggles==1,"standing at the retry, the rider is placed once, and is on the board")
    end)
    case("a held controller: nothing is looked at or sent until it is let go, and the placement's wait does not need it let go",function()
        local f=fixture({two=true});stand_return(f,-.35)
        local held=true
        f.on_pad=function(pad) pad.buttons.rb=held;return pad end
        f.tick(20)
        check(f.casts==0 and #f.sent==0 and f.toggles==0,"held: no ray, no teleport, no request")
        held=false;until_sent(f)
        check(#f.sent==1 and f.toggles==0,"let go: placed")
        held=true
        local s=settle(f)
        check(s.phase=="skateboard" and f.toggles==0,"held again after the teleport: the board is the game's answer, and the Return ends")
    end)
    case("a 20 s window nearly spent: level ground drops the measured placement as before; beside the kerb one placement and no other",function()
        local f=fixture({two=true});stand_return(f,-50,nil,5000)
        local s=settle(f)
        check(s.phase=="skateboard" and f.placements==0 and #f.sent==0 and f.toggles==1,"level: no placement, as before")
        local g=fixture({two=true});stand_return(g,-.35,nil,7000)
        local began=g.now
        s=settle(g)
        check(s.phase=="skateboard" and g.placements==0 and #g.sent==1 and g.toggles==0,"beside the kerb: placed once, nothing else")
        check(g.now-began<=6000+16*9,"the look and its wait took no more than 6 s and the search's ticks: "..(g.now-began))
    end)
    case("a second Return in the same launch gets a look and a placement of its own",function()
        local f=fixture({two=true});stand_return(f,-.35)
        local s=settle(f)
        check(s.phase=="skateboard" and #f.sent==1,"the first Return is placed once")
        f.world=nil;f.on_step=nil;f.on_stock=nil
        check(f.entry:mount(),"a second Mount");f.await_stepoff()
        f.latest=cleaned();f.stock=504;f.on_ready504=function() return true,2 end
        f.tick();f.await_mount();f.tick()
        check(f.entry:status().phase=="riding" and f.mounts==2,"rides again")
        kerb(f,-.35);local sent=f.sent;game(f);f.sent=sent
        function f.owner:request_return() self:request_stop("explicit return to skateboard");return true end
        check(f.entry:return_to_skateboard(),"the second Return");f.latest=cleaned()
        s=settle(f)
        check(s.phase=="skateboard" and #f.sent==2 and f.sent[2].on_board==true and f.toggles==0,
            "is placed again, its own once: "..#f.sent.." teleports")
    end)
    case("the placement is waited for: the game done with it and the rider read the same way for 250 ms in three reads, or 6 s at most",function()
        local function ended(f) for _=1,900 do f.tick();if f.entry:status().phase~="returning" then return f.now end end end
        local function done_at(f) local step=f.on_step;f.on_step=function() local was=f.pending;step();if was and not f.pending then f.done=f.now end end end
        -- Its pending flag read true, then false: the Return ends 256 ms (16 ticks) after the queue was done.
        local f=fixture({two=true});stand_return(f,-.35);done_at(f)
        local t=ended(f)
        check(f.done and t-f.done==256,"ended 256 ms after the queue was done: "..tostring(f.done and t-f.done))
        -- Never read pending: the game counts as done at 600 ms, then requires 250 ms of settled reads.
        local g=fixture({two=true});stand_return(g,-.35)
        g.teleport_answer=function() g.sent_at=g.now;g.stock=100;return true end
        until_sent(g)
        while g.now-g.sent_at<592 do g.tick() end
        check(g.entry:status().phase=="returning","a false flag before 600 ms does not settle the look")
        t=ended(g)
        check(t-g.sent_at==608+256,"never pending, ended 864 ms after the send: "..(t-g.sent_at))
        -- Never done: the wait ends 6 s after the send, and the Return goes on from where the rider is.
        local h=fixture({two=true});stand_lines(h);stand_return(h,-.35);h.queue=100000
        until_sent(h);local sent=h.now
        while h.now-sent<608 do h.tick() end
        check(h.entry:status().phase=="returning" and h.pending==true and said(h,"the game is done with the placement")==0,
            "pending at 600 ms cannot settle the look")
        while h.now-sent<3200 do h.tick() end
        check(h.entry:status().phase=="returning" and h.pending==true and said(h,"the game is done with the placement")==0,
            "pending at 600 ms and for seconds after cannot settle the look")
        local asked
        local stock=h.on_stock;h.on_stock=function() asked=h.now;return stock() end
        for _=1,600 do h.tick();if said(h,"not read settled")>0 then break end end
        check(h.now-sent==6000 and said(h,"Return look: the rider was not read settled 6000 ms after the placement; the Return goes on from where they are.")==1,
            "never done, the wait ends 6 s after the send: "..(h.now-sent))
        -- A gap over 250 ms between reads starts the 250 ms again.
        local k=fixture({two=true});stand_return(k,-.35);done_at(k)
        for _=1,40 do k.tick();if k.done then break end end
        k.tick(6);k.now+=300;k.tick()
        local back=k.now
        t=ended(k)
        check(t-back==256,"the reads start again after the gap: "..(t-back))
        -- Three reads: at 250 ms a tick, the third read is 500 ms in.
        local m=fixture({two=true});stand_return(m,-.35);done_at(m)
        for _=1,40 do m.tick();if m.done then break end end
        for _=1,6 do m.now+=234;m.tick();if m.entry:status().phase~="returning" then break end end
        check(m.now-m.done==500,"three reads 250 ms apart: "..(m.now-m.done))
        -- A read that is not done (the game has a teleport pending again) starts the 250 ms again.
        local n=fixture({two=true});stand_return(n,-.35);done_at(n)
        for _=1,40 do n.tick();if n.done then break end end
        n.tick(10);n.pending=true;n.tick();n.pending=false
        back=n.now
        t=ended(n)
        check(t-back==16+256,"the reads start again after one not done: "..(t-back))
        -- A rider read on the board, then on foot: the 250 ms start again for the reads on foot, then Y.
        local p=fixture({two=true});stand_return(p,-.35);done_at(p)
        for _=1,40 do p.tick();if p.done then break end end
        p.tick(10);p.stock=504
        local off=p.now
        local asked_p
        local stock_p=p.on_stock;p.on_stock=function() asked_p=p.now;return stock_p() end
        for _=1,40 do p.tick();if asked_p then break end end
        check(asked_p and asked_p-off==16+256,"on the board, then on foot: asked 272 ms later: "..tostring(asked_p and asked_p-off))
        -- Something else than on the board or on foot (a hop, state 200) is not settled.
        local q=fixture({two=true});stand_return(q,-.35);done_at(q)
        for _=1,40 do q.tick();if q.done then break end end
        q.tick(5);q.stock=200;q.tick(30);q.stock=100
        back=q.now
        t=ended(q)
        check(t-back==16+256,"a hop reads as not settled: ended 272 ms after it: "..(t-back))
        -- A rider read down is not settled either.
        local u=fixture({two=true});stand_return(u,-.35);done_at(u)
        for _=1,40 do u.tick();if u.done then break end end
        u.tick(5);u.ragdoll=true;u.tick(30);u.ragdoll=false
        back=u.now
        t=ended(u)
        check(t-back==16+256,"a rider down reads as not settled: ended 272 ms after: "..(t-back))
    end)
    case("cancel or unload while the placement is queued: it cannot be withdrawn, and nothing acts on its arrival",function()
        for _,how in {"cancel","unload"} do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.queue=40
            until_sent(f)
            check(#f.sent==1 and f.pending==true,how..": the placement is queued")
            if how=="cancel" then check(f.entry:cancel(),"cancelled") else f.entry:unload() end
            check(said(f,"Return look: "..(how=="cancel" and "cancelled" or "unloaded")
                .." with the placement still queued; the SDK cannot withdraw it, and nothing here acts on its arrival.")==1,
                how..": the log says so: "..stand_log(f))
            local events=#f.events
            -- The game's queue runs on whether or not the lifecycle is still stepped.
            for _=1,80 do local steps=f.steps;f.tick();if f.steps==steps then f.on_step() end end
            local later={}
            for i=events+1,#f.events do if f.events[i]~="step" then later[#later+1]=f.events[i] end end
            check(f.arrived==1 and f.stock==100 and f.toggles==0 and #f.sent==1 and #later==0,
                how..": the game carries it out, and the mod sends nothing after: "..table.concat(later,","))
            check(f.entry:status().phase==(how=="cancel" and "cancelled" or "unloaded"),how..": and the phase stays "..f.entry:status().phase)
        end
    end)
    case("a request the game answers with the rider down is not taken for one kept on foot: the Return presses again as before",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true
        local step=f.on_step
        f.on_step=function() local r=f.resolve;step();if r and not f.resolve then f.ragdoll=true end end
        for _=1,40 do f.tick();if f.toggles>=2 then break end end
        check(f.toggles==2 and f.entry:status().phase=="returning" and said(f,"kept the rider on foot")==0,
            "down after the switch, the Return asks again, and is not told the game kept them on foot")
    end)
    case("a rider who moves or turns during the search is not placed; one within the limits is placed from where the look began",function()
        -- Half a step either side of move_m and turn_rad, as the reads are float32 vectors.
        for _,row in {{.055,0,0,false},{.045,0,0,true},{0,.055,0,false},{0,.045,0,true},{0,0,5.5,false},{0,0,4.5,true}} do
            local f=fixture({two=true});stand_return(f,-.35)
            f.tick()
            f.position=vector.create(row[1],ON_FOOT+row[2],0);f.heading=math.rad(row[3])
            -- The place's way, the place, then the ground under the board (round 6): three ticks, each reading the rider
            -- first.
            f.tick(3)
            local what=row[1].." m across, "..row[2].." m up, "..row[3].." deg"
            if row[4] then
                check(#f.sent==1 and near(f.sent[1].at.x,0) and near(f.sent[1].at.y,ON_FOOT) and near(f.sent[1].at.z,1.05) and f.sent[1].heading==0,
                    what..": placed where the look began, at 0,0.95,1.05 facing +z")
            else check(#f.sent==0 and f.toggles==1,what..": not placed, asked at once") end
        end
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35)
        f.tick();f.ragdoll=true;f.tick()
        check(#f.sent==0 and f.toggles==1 and said(f,"the rider moved or stopped standing during the search")==1,"ragdolled during the search: not placed, asked at once")
    end)
    -- One ring ray's answer replaced, on open ground. The rays' own limits, level_m and step_m, cannot be hit exactly: the
    -- answers are float32 vectors and those numbers are not float32 (nor a difference of two), so '<' for '<=' there
    -- changes nothing.
    case("what one ray's answer counts as: lower, raised, not ground, or no answer",function()
        local G=vector.create
        for _,row in {
            {"a hit with a metatable",function(from) return setmetatable({status="hit",position=G(from.x,0,from.z),fraction=.8},{}) end,"11 level, 0 raised, 0 lower, 0 not ground, 1 unanswered","the rays cannot say"},
            {"clear all the way down",function() return {status="clear"} end,"11 level, 0 raised, 1 lower, 0 not ground, 0 unanswered","is not level"},
            {"a hit 3 cm off in x",function(from) return {status="hit",position=G(from.x+.03,0,from.z),fraction=.8} end,"11 level, 0 raised, 0 lower, 0 not ground, 1 unanswered","the rays cannot say"},
            {"a hit 3 cm off in z",function(from) return {status="hit",position=G(from.x,0,from.z+.03),fraction=.8} end,"11 level, 0 raised, 0 lower, 0 not ground, 1 unanswered","the rays cannot say"},
            {"a hit above the ray's start",function(from) return {status="hit",position=G(from.x,from.y+.01,from.z),fraction=0} end,"11 level, 0 raised, 0 lower, 0 not ground, 1 unanswered","the rays cannot say"},
            {"a hit below the ray's end",function(from,to) return {status="hit",position=G(from.x,to.y-.01,from.z),fraction=1} end,"11 level, 0 raised, 0 lower, 0 not ground, 1 unanswered","the rays cannot say"},
            {"a status that is not hit",function(from) return {status="maybe",position=G(from.x,0,from.z),fraction=.8} end,"11 level, 0 raised, 0 lower, 0 not ground, 1 unanswered","the rays cannot say"},
            {"ground 0.20 m lower",function(from) return {status="hit",position=G(from.x,-.2,from.z),fraction=.88} end,"11 level, 0 raised, 1 lower, 0 not ground, 0 unanswered","is not level"},
            {"ground 0.20 m higher",function(from) return {status="hit",position=G(from.x,.2,from.z),fraction=.72} end,"11 level, 1 raised, 0 lower, 0 not ground, 0 unanswered","is not level"},
        } do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-50)
            local first=true
            f.world_answer=function(from,to) if first and from.y-to.y>2 then first=false;return row[2](from,to) end end
            f.tick()
            check(said(f,row[3])==1 and said(f,row[4])==1,row[1].." counts as "..row[3]..", so "..row[4]..": "..stand_log(f))
        end
    end)
    case("a place's own rays: one with no answer ends the search, and a roof, raised ground or something beside it refuses that place",function()
        -- The place ahead of t87's rider, centre 0,1.05: one of its rays answered as given; a refused place moves the
        -- look on to 45 deg.
        local G=vector.create
        -- The ground under the rider is at 0, so each height here is over that ground (the rider reads ON_FOOT).
        -- Round 5: the way's lines start at the rider's centre (0,0), the one on the line first, then 0.125 and 0.25 m
        -- either side of it; the way's samples are rays down every 0.15 m out.
        local function path(h) return function(from,to) return near(from.x,0) and near(from.z,0) and near(to.z,1.05) and near(from.y,h) and near(to.y,h) end end
        local function side(h,off) return function(from,to) return near(from.x,off) and near(from.z,0) and near(to.x,off) and near(to.z,1.05) and near(from.y,h) and near(to.y,h) end end
        local function sample(z) return function(from,to) return near(from.x,0) and near(from.z,z) and near(to.z,z) and near(from.y,2) and near(to.y,-.5) end end
        local function up(from,to) return near(from.x,0) and near(from.z,1.05) and near(from.y,.3) and near(to.y,2) end
        local function centre(from,to) return near(from.x,0) and near(from.z,1.05) and near(from.y,2) and near(to.y,-.5) end
        local function spoke(h,z) return function(from,to) return near(from.x,0) and near(from.z,1.05) and near(from.y,h) and near(to.y,h) and near(to.z,z) end end
        local function ring(from,to) return near(from.x,0) and near(from.z,1.65) and near(from.y,2) and near(to.y,-.5) end
        local NONE={status="unavailable"}
        local HIT={status="hit",position=G(0,1,1.3),fraction=.4}
        local rows={}
        for _,h in {.30,.55,.80,1.05,1.30,1.55,1.80} do rows[#rows+1]={"the line at "..h.." m",path(h),NONE,"unknown"} end
        for _,row in {
            {"the line up",up,NONE,"unknown"},{"the centre's ray",centre,NONE,"unknown"},{"a spoke at 1.0 m",spoke(1,1.65),NONE,"unknown"},
            {"a spoke at 0.55 m",spoke(.55,1.05+.6*math.cos(math.rad(15))),NONE,"unknown"},{"a ring ray",ring,NONE,"unknown"},
            {"the line up hitting a roof at 1.5 m",up,{status="hit",position=G(0,1.5,1.05),fraction=.7},"refused"},
            {"the centre on ground 0.20 m higher",centre,{status="hit",position=G(0,.2,1.05),fraction=.72},"refused"},
            {"a ring point on ground 0.20 m higher",ring,{status="hit",position=G(0,.2,1.65),fraction=.72},"refused"},
            {"the line at 0.80 m hitting",path(.8),HIT,"refused"},
            {"a spoke at 1.0 m hitting",spoke(1,1.65),HIT,"refused"},
            {"a spoke at 0.55 m hitting",spoke(.55,1.05+.6*math.cos(math.rad(15))),HIT,"refused"},
            {"a way sample 0.30 m out",sample(.3),NONE,"unknown"},
            {"a way sample 0.30 m out on ground 0.30 m higher",sample(.3),{status="hit",position=G(0,.3,.3),fraction=.68},"refused"},
            {"a way sample 0.30 m out on ground 0.20 m higher, a kerb",sample(.3),{status="hit",position=G(0,.2,.3),fraction=.72},"taken"},
            {"a way sample 0.30 m out with no ground",sample(.3),{status="clear"},"refused"},
            {"the line at 0.30 m, 0.25 m across",side(.3,.25),NONE,"unknown"},
            {"the line at 0.30 m, 0.25 m across, hitting",side(.3,.25),HIT,"refused"},
            {"the line at 1.80 m, 0.25 m the other way, hitting",side(1.8,-.25),HIT,"refused"},
            {"the line at 1.05 m, 0.125 m across, hitting",side(1.05,.125),HIT,"refused"},
            {"the line at 0.55 m, 0.125 m the other way, hitting",side(.55,-.125),HIT,"refused"},
        } do rows[#rows+1]=row end
        for _,row in rows do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35)
            f.world_answer=function(from,to) if row[2](from,to) then return row[3] end end
            until_sent(f)
            if row[4]=="taken" then
                check(#f.sent==1 and near(f.sent[1].at.x,0) and near(f.sent[1].at.z,1.05),row[1]..": the place ahead is taken: "..stand_log(f))
            elseif row[4]=="unknown" then
                check(#f.sent==0 and f.toggles==1 and said(f,"Return look: the rays cannot say at 1.05 m, +0 deg; asking for the board with Y.")==1,
                    row[1].." with no answer: the search ends and the request goes: "..stand_log(f))
            else
                check(#f.sent==1 and near(f.sent[1].at.x,1.05*math.sin(math.rad(45))) and near(f.sent[1].at.z,1.05*math.cos(math.rad(45))),
                    row[1]..": the place ahead is refused and the rider is placed at 45 deg: "..stand_log(f))
            end
        end
    end)
    case("the rays and the place turn with the rider: facing +x, a step behind them places them 1.05 m along +x, facing the same way",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50,{{-.65,-.5,-1,KERB,-.2,.2}});f.heading=math.pi/2
        until_sent(f)
        check(said(f,"(11 level, 1 raised, 0 lower, 0 not ground, 0 unanswered)")==1,"the ring sees the step behind: "..stand_log(f))
        check(#f.sent==1 and near(f.sent[1].at.x,1.05) and near(f.sent[1].at.z,0) and near(f.sent[1].heading,math.pi/2),
            "placed at 1.05,0 facing +x: "..(f.sent[1] and (f.sent[1].at.x..","..f.sent[1].at.z.." "..f.sent[1].heading) or "nothing sent"))
    end)
    case("the looks a Return makes are bounded: one before the first request, then at most seven while requests settle",function()
        -- A rider the game shuffles 6 cm every 40 ticks while each request settles, on level ground, five times.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);f.answers={"keep","keep","keep","keep","keep"};f.settle_ticks=90
        local step=f.on_step
        local n=0
        f.on_step=function() step();n+=1;if f.resolve and n%40==0 then local p=f.position;f.position=vector.create(p.x+.06,p.y,p.z) end end
        settle(f,4000)
        local looks=said(f,"Return look: level ground")+said(f,"Return look, a request under way: level ground")+said(f,"Return look, after a Y that ended settle_deadline: level ground")
        check(looks==8,"eight looks in all: "..looks)
    end)
    case("the rider's heading wraps: a look made at +179.4 deg still holds for a rider read at -179.4 deg",function()
        local f=fixture({two=true});stand_return(f,-.35);f.heading=3.13
        f.tick();f.heading=-3.13
        for _=1,12 do f.tick();if #f.sent>0 or f.toggles>0 then break end end
        check(#f.sent==1 and f.toggles==0 and near(f.sent[1].heading,3.13),"1.3 deg apart across the wrap is not a turn: placed, facing the look's heading")
    end)
    case("the place's ring and spokes turn with the rider, at a heading that is not a multiple of their 30 deg",function()
        -- A slab behind a rider facing 10 deg, under their ring's back ray only.
        local h=math.rad(10)
        local bx,bz=-.575*math.sin(h),-.575*math.cos(h)
        local f=fixture({two=true});stand_return(f,-50,{{bx-.07,bx+.07,-1,KERB,bz-.07,bz+.07}});f.heading=h
        until_sent(f)
        check(#f.sent==1,"placed ahead")
        -- The look's first tick (21 rays), the way (41), the place (37), then the ground under the board (35).
        local place={}
        for i=13+8+41+1,13+8+41+37 do place[#place+1]=f.rays[i] end
        check(#f.rays==13+8+41+37+35,"37 rays for the place, then 35 under the board: "..#f.rays)
        local cx,cz=1.05*math.sin(h),1.05*math.cos(h)
        -- The board's rays are in the rider's heading's frame: its first 0.42 m back along it and 0.28 m to the -90 side.
        local b=f.rays[13+8+41+37+1]
        check(near(b.from.x,cx-.42*math.sin(h)-.28*math.cos(h)) and near(b.from.z,cz-.42*math.cos(h)+.28*math.sin(h)),
            "the board's first ray, 0.42 m back and 0.28 m to the -90 deg side, turned with the rider")
        for i=0,11 do
            local a=h+math.rad(i*30)
            local r=place[2+i]
            check(near(r.from.x,cx+.6*math.sin(a)) and near(r.from.z,cz+.6*math.cos(a)),"ring ray "..i.." at "..(i*30).." deg from the rider's heading")
        end
        -- The way's side lines are across the rider's heading: 0.25 m to the +90 deg side.
        local s=f.rays[22+6+3]
        check(near(s.from.x,.25*math.cos(h)) and near(s.from.z,-.25*math.sin(h)) and near(s.to.x,cx+.25*math.cos(h)) and near(s.to.z,cz-.25*math.sin(h)),
            "the way's line 0.25 m across runs beside the line to the place, turned with the rider")
        for k,off in {0,15} do
            for i=0,11 do
                local a=h+math.rad(i*30+off)
                local r=place[14+(k-1)*12+i]
                check(near(r.to.x,cx+.6*math.sin(a)) and near(r.to.z,cz+.6*math.cos(a)),"spoke "..i.." of ring "..k.." at "..(i*30+off).." deg from it")
            end
        end
    end)
    -- t87's spot with no answer from the rays for the first look, so the first request goes; then the rays answer, and
    -- the game glides the rider onto the kerb's top on the first tick of a long switch. step is the request's tick.
    local function watched(settle_ticks)
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true;f.settle_ticks=settle_ticks or 200
        f.tick();check(f.toggles==1,"the first request goes")
        f.rays_unavailable=false
        return f,f.steps,#f.rays
    end
    local function rays_since(f,n) return #f.rays-n end
    case("while a request settles the look waits for the rider read still 250 ms over three reads with no gap over 250 ms",function()
        local f,step,n=watched()
        for _=1,40 do f.tick();if rays_since(f,n)>0 then break end end
        check(f.rays[n+1].step==step+17,"the look's first ray is 256 ms after the first still read, the tick after the glide: "..(f.rays[n+1].step-step))
        -- Two reads 250 ms apart are not three.
        local g,_,m=watched()
        g.tick();g.now+=234;g.tick()
        check(rays_since(g,m)==0,"two reads 250 ms apart: no look yet")
        g.tick()
        check(rays_since(g,m)==21,"the third read: the look's ray under the rider, its ring and the eight places' centres")
        -- A gap over 250 ms starts the stillness again.
        local k,_,j=watched()
        k.tick();k.now+=300;k.tick();k.tick(2)
        check(rays_since(k,j)==0,"after a 316 ms gap the reads start again")
        k.tick(14)
        check(rays_since(k,j)==21,"and the look comes 256 ms after the read that restarted them")
    end)
    case("no look is made before the request's switch settles: only while the equipment reads settling",function()
        local f,step,n=watched()
        local base=f.on_step
        f.on_step=function()
            base()
            if f.resolve then f.latest.equipment.phase=f.resolve<=30 and "pressing" or "settling" end
        end
        for _=1,29 do f.tick() end
        check(rays_since(f,n)==0,"no ray while the Y is pressed")
        for _=1,40 do f.tick();if rays_since(f,n)>0 then break end end
        check(f.rays[n+1].step>=step+31+16,"the look comes once the switch has settled 256 ms: "..(f.rays[n+1].step-step))
    end)
    case("a look the rider leaves during its search while a request settles is dropped, not kept as its answer",function()
        local f,_,n=watched()
        for _=1,40 do f.tick();if rays_since(f,n)>0 then break end end
        -- The tick after the look's ring: the rider reads down at the look's own read, after the watch's.
        local gets=0
        local get=f.R.skater.get
        f.R.skater.get=function(...) gets+=1;local a=get(...);if gets==1 then f.ragdoll=true end;return a end
        f.tick()
        f.R.skater.get=get;f.ragdoll=false
        check(said(f,"the rider moved or stopped standing during the search")==0 and said(f,"a request under way: the rider moved")==0,
            "the dropped look says nothing as an answer: "..stand_log(f))
        local s=settle(f)
        check(s.phase=="skateboard" and #f.sent==1,"a later look from there places the rider")
    end)
    -- Until round 4 only a request that ran to the settle's deadline was followed by the placement; any failed Y is now.
    case("a request that ends for another reason than the settle's deadline is followed by the placement too, in place of the next Y",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true;f.settle_ticks=60
        f.fail_reason="press_interrupted"
        f.tick();f.rays_unavailable=false
        for _=1,80 do f.tick();if f.toggles>=2 or #f.sent>0 then break end end
        check(f.toggles==1 and #f.sent==1,"not asked again, placed once: "..f.toggles.." "..#f.sent)
        check(said(f,"The Return's Y ended without the board (press_interrupted); the rider is on foot, now at 0.050,1.146,-0.450; giving the board by placement instead of asking again.")==1,
            "the log says what ended the Y: "..stand_log(f))
    end)
    -- Round 4: a rider who moved at the answer is looked at again from where they now stand (a look after a failed Y), and
    -- that look's place is the one sent; the look made before they moved is never used.
    case("a rider who moves at the request's answer is looked at again where they stand; one who moves before the placement goes is asked again with Y",function()
        for _,when in {"answer","send"} do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true
            f.tick();f.rays_unavailable=false;f.settle_ticks=60
            local step=f.on_step
            f.on_step=function()
                local r=f.resolve;step()
                if r and not f.resolve then f.answered=f.steps end
                local shift=when=="answer" and f.answered==f.steps or when=="send" and f.answered and f.steps==f.answered+1
                if shift then local p=f.position;f.position=vector.create(p.x+.10,p.y,p.z) end
            end
            for _=1,120 do f.tick();if f.toggles>=2 or #f.sent>0 then break end end
            if when=="answer" then
                check(f.toggles==1 and #f.sent==1,"answer: one placement from a look made where they now stand: "..f.toggles.." "..#f.sent)
                local q=f.sent[1] and f.sent[1].at
                check(q and said(f,"looking again from where they stand before the next Y")==1
                    and said(f,"Return look, after a Y that ended settle_deadline: a level, clear place at")==1
                    and said(f,"since the look; no placement")==0,"answer: the log says so: "..stand_log(f))
                local p=f.position
                check(q~=nil and math.abs(math.sqrt((q.x-p.x)^2+(q.z-p.z)^2)-1.05)<1e-6,"answer: the place is 1.05 m from where they moved to")
            else
                check(f.toggles==2 and #f.sent==0,when..": asked again on the next tick, nothing placed: "..f.toggles.." "..#f.sent)
                check(said(f,"giving the board by placement")==1 and said(f,"since the look; no placement")==1,when..": the log says so: "..stand_log(f))
            end
        end
    end)
    case("after a placement that leaves the rider on foot, no other look or placement, and every Y counts as before",function()
        -- The first request's answer is a glide onto the kerb's top, and the placement from there leaves the rider on foot
        -- on the plaza; every later Y glides them back to the kerb's top beside its face.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.rays_unavailable=true
        f.tick();f.rays_unavailable=false;f.settle_ticks=60;f.place_foot=true
        f.answers={"glide","glide","glide","glide","glide","glide"}
        local stops=f.stops
        local s=settle(f,4000)
        check(#f.sent==1 and said(f,"Return look, a request under way")==1,"one placement and no look after it: "..#f.sent.." "..stand_log(f))
        check(s.phase=="blocked" and f.toggles==5 and f.stops==stops+1 and s.detail=="Stock transition ended without an observed skateboard.",
            "five requests in all, the placement costing none, then the old stop: "..f.toggles)
    end)
    -- Round 4: a rider whose height over the ground under them is outside the band is not on level ground. Game trial
    -- t126 (BmxBeta_20261116_t126, the fourth Return, on 4b3d061d) logged the ground 1.014 m under the rider, asked with
    -- Y, the Y ended in a fall (gear=done/failed/fall_observed, fall_state=300), a second Y went with no look before it
    -- and ran to its deadline with the rider down, and the rider was left on foot 66 s later. t119 (a kerb's very edge,
    -- 1.150 m) had a refused Y first. t126's place is constructed here: nobody has measured it with rays, and 1.014 m is
    -- all its log says of it. A pavement at 0 beside a row of concrete road barriers 0.80 m high with a gap between two
    -- of them, and a truck's side 1.0 m away.
    local T126={{.75,1.35,-1,.80,-3.3,-.30},{.75,1.35,-1,.80,.30,3.3},{-3.5,-1.0,-1,3.0,-4,4}}
    local function t126(answers,boxes,y)
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50,boxes or T126)
        f.position=vector.create(0,y or 1.014,0);f.answers=answers;f.probe_peak=0
        return f
    end
    -- The rays answer nothing until the first Y goes: the first look cannot say, and the Return asks with Y.
    local function first_unanswered(f)
        f.rays_unavailable=true
        local stock=f.on_stock
        f.on_stock=function() f.rays_unavailable=false;return stock() end
    end
    local FIRST_1014="Return look: round 0.000,1.014,0.000 heading 0.000, ground 0.000, 1.014 m under the rider: a rider standing on level ground reads 0.90 to 1.00 m over it, so they stand at about 0.064 (their height less 0.950 m) and not on level ground; no Y here: looking for a place level with where they stand, then one level with the ground under them, 1.05 m then 1.65 m away."
    local function on_board_once(f,s,what)
        check(s.phase=="skateboard" and #f.sent==1 and f.sent[1].on_board==true and f.sent[1].stock==504 and f.stock==100,
            what..": the Return ends with the rider on the board by one placement: "..tostring(s.phase).." "..tostring(s.detail)..", "
            ..f.toggles.." Y, "..#f.sent.." teleports, stock "..tostring(f.stock)..": "..stand_log(f))
    end
    case("t126: the ground 1.014 m under the rider and every Y a fall: no Y, one placement judged by its own ground, and the board",function()
        local f=t126({"fall","fall","fall","fall","fall"})
        local s=settle(f,4000)
        on_board_once(f,s,"t126, every Y a fall")
        check(f.toggles==0,"t126, every Y a fall: no Y at all, as the look says the rider is not on level ground: "..f.toggles.." Y")
        local q=f.sent[1].at
        check(near(q.x,0) and near(q.z,1.05) and math.abs(q.y-.950)<1e-6 and f.sent[1].heading==0,
            "t126: placed 1.05 m ahead, at its ground and 0.950 m, facing the rider's way: "..q.x..","..q.y..","..q.z)
        check(said(f,FIRST_1014)==1
            and said(f,"Return look: a place level with the ground under them at 0.000,0.950,1.050 (1.05 m at +0 deg), its ground 0.000: -0.064 m from where they stand and +0.000 m from the ground under them; sent at its ground and 0.950 m.")==1
            and said(f,"Return look: placing the rider on the board at 0.000,0.950,1.050 (1.05 m at +0 deg) heading 0.000; queued.")==1
            and said(f,"Return look: the game is done with the placement; the rider is on the board at 0.000,1.029,1.050, 0.000 m from it.")==1
            and said(f,"asking for the board with Y")==0,"t126: the log says why there is no Y, and where the rider was placed: "..stand_log(f))
        check(f.probe_peak<=45,"t126: at most 45 rays a tick: "..f.probe_peak)
    end)
    case("t126's second Y: the rider down to the settle's deadline, every Y: no Y, one placement, and the board",function()
        local f=t126({"down","down","down","down","down"});f.settle_ticks=60
        local s=settle(f,6000)
        on_board_once(f,s,"t126, every Y down to its deadline")
        check(f.toggles==0 and said(f,FIRST_1014)==1,"t126, down to the deadline: no Y: "..f.toggles.." Y: "..stand_log(f))
    end)
    case("a fall after a Y the first look could not say for: a look from where the rider stands again places them, in place of the next Y",function()
        local f=t126({"fall"});first_unanswered(f);f.stand_at=vector.create(0,1.014,.3)
        local s=settle(f,4000)
        on_board_once(f,s,"after a fall")
        check(f.toggles==1,"after a fall: the one Y the first look asked for, and no other: "..f.toggles.." Y")
        local q=f.sent[1].at
        check(near(q.x,0) and near(q.z,1.35) and math.abs(q.y-.950)<1e-6,"after a fall: placed 1.05 m ahead of where they stood up: "..q.x..","..q.y..","..q.z)
        check(said(f,"Return look: the rays cannot say round 0.000,1.014,0.000 heading 0.000: no answer for the ground under the rider; asking for the board with Y.")==1
            and said(f,"Return waits for the rider: neither on the board nor on foot.")==1
            and said(f,"The Return's Y ended in a fall (fall_observed); the rider is on foot again, now at 0.000,1.014,0.300; looking again from where they stand before the next Y.")==1
            and said(f,"Return look, after a Y that ended fall_observed: round 0.000,1.014,0.300 heading 0.000, ground 0.000, 1.014 m under the rider: a rider standing on level ground reads")==1
            and said(f,"Return look, after a Y that ended fall_observed: a place level with the ground under them at 0.000,0.950,1.350 (1.05 m at +0 deg)")==1,
            "after a fall: the log says what failed, which look this is, and what it found: "..stand_log(f))
    end)
    case("a Y the game kept on foot to its deadline where the first look could not say: a look from the same spot places them",function()
        local f=t126({"keep"});first_unanswered(f)
        local s=settle(f,4000)
        on_board_once(f,s,"kept on foot")
        check(f.toggles==1 and near(f.sent[1].at.z,1.05),"kept on foot: one Y, then placed 1.05 m ahead: "..f.toggles.." Y")
        check(said(f,"The game kept the rider on foot after the Return's Y, now at 0.000,1.014,0.000; looking again from where they stand before the next Y.")==1
            and said(f,"Return look, after a Y that ended settle_deadline: a place level with the ground under them at 0.000,0.950,1.050")==1,
            "kept on foot: the log: "..stand_log(f))
    end)
    case("a Y that ran to its deadline with the rider down: once they stand, a look from there places them",function()
        local f=t126({"down"});first_unanswered(f);f.settle_ticks=60
        local s=settle(f,4000)
        on_board_once(f,s,"down to the deadline")
        check(f.toggles==1,"down to the deadline: one Y: "..f.toggles)
        check(said(f,"The Return's Y ran to the settle's deadline (settle_deadline) with the rider down; they are on foot again, now at 0.000,1.014,0.000; looking again from where they stand before the next Y.")==1
            and said(f,"kept the rider on foot")==0,"down to the deadline: told as a deadline with the rider down, not as kept on foot: "..stand_log(f))
    end)
    case("t119: a rider on a kerb's very edge reads 1.146 m over the road under them: no refused Y first, placed on the pavement they stand on when it is free, facing either way",function()
        -- t119's rider stood on the kerb's very edge with the ray under them on the road (t101's kerb: 0.196 to 0.200 m);
        -- the game kept them on foot after the Y, and the look from where it left them placed them 7.9 s after the
        -- get-off. Here the kerb's top (the pavement, z under -0.35) is behind a rider facing the road, and ahead of one
        -- facing it. Round 5: the pavement is their own level and comes first, at either heading; at 804b3609 the
        -- rider facing the road was placed on the road 1.05 m ahead.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35);f.position=vector.create(0,KERB+ON_FOOT,-.34)
        f.answers={"glide","keep","keep","keep","keep"};f.settle_ticks=60;f.probe_peak=0
        local s=settle(f,4000)
        on_board_once(f,s,"t119")
        check(f.toggles==0,"t119: no Y before the placement: "..f.toggles.." Y")
        local q=f.sent[1].at
        local a=math.rad(135)
        check(near(q.x,1.05*math.sin(a)) and near(q.z,-.34+1.05*math.cos(a)) and math.abs(q.y-(KERB+.950))<1e-6,
            "t119, facing the road: on the pavement 1.05 m at +135 deg, at its ground and 0.950 m: "..q.x..","..q.y..","..q.z)
        check(said(f,"Return look: round 0.000,1.146,-0.340 heading 0.000, ground 0.000, 1.146 m under the rider: a rider standing on level ground reads 0.90 to 1.00 m over it, so they stand at about 0.196")==1
            and said(f,"Return look: 6 places level with where they stand, 10 with the ground under them; looking at them in that order.")==1
            and said(f,"Return look: a place level with where they stand at 0.742,1.146,-1.082 (1.05 m at +135 deg), its ground 0.196: ")==1
            and said(f,"m from where they stand and +0.196 m from the ground under them; sent at its ground and 0.950 m.")==1
            and said(f,"is refused")==0,"t119: the log gives both heights, the order and the place: "..stand_log(f))
        check(f.probe_peak<=45,"t119: at most 45 rays a tick: "..f.probe_peak)
        -- Facing the pavement: the place ahead is on it.
        local h=fixture({two=true});stand_lines(h);stand_return(h,-.35);h.position=vector.create(0,KERB+ON_FOOT,-.34);h.heading=math.pi
        h.answers={"keep","keep","keep","keep","keep"}
        s=settle(h,4000)
        on_board_once(h,s,"t119 facing the pavement")
        check(near(h.sent[1].at.x,0) and near(h.sent[1].at.z,-1.39) and math.abs(h.sent[1].at.y-(KERB+.950))<1e-6,
            "t119, facing the pavement: on it 1.05 m ahead: "..h.sent[1].at.x..","..h.sent[1].at.z)
        -- The pavement not free (a wall 0.30 m behind the kerb's face along it): the road, the ground under the root,
        -- 0.196 m down, a step the way may take; placed 1.05 m ahead on it.
        local g=fixture({two=true});stand_lines(g);stand_return(g,-.35,{{-50,50,-1,2,-.75,-.65}});g.position=vector.create(0,KERB+ON_FOOT,-.34)
        g.answers={"keep","keep","keep","keep","keep"}
        s=settle(g,4000)
        on_board_once(g,s,"t119, the pavement walled")
        check(near(g.sent[1].at.x,0) and near(g.sent[1].at.z,.71) and math.abs(g.sent[1].at.y-.950)<1e-6
            and said(g,"is refused")==6
            and said(g,"Return look: a place level with the ground under them at 0.000,0.950,0.710 (1.05 m at +0 deg), its ground 0.000: ")==1,
            "t119, the pavement walled: each place on it refused first, then the road ahead: "..stand_log(g))
    end)
    -- Bollards 1.2 m high and 0.2 m across, 1.05 m from the rider half way between the eight directions: each stands
    -- within 0.6 m of a place 1.05 m away, off the lines to it, and further than 0.6 m from the places 1.65 m away.
    local BOLLARDS={}
    for k=0,7 do
        local a=math.rad(22.5+45*k);local x,z=1.05*math.sin(a),1.05*math.cos(a)
        BOLLARDS[#BOLLARDS+1]={x-.1,x+.1,-1,1.2,z-.1,z+.1}
    end
    case("the second ring: where every place 1.05 m away is refused, the place 1.65 m ahead is taken; 45 rays a tick at most, twenty ticks",function()
        local f=t126({"keep"},BOLLARDS)
        until_sent(f,40)
        check(#f.sent==1 and f.toggles==0,"placed, no Y: "..#f.sent.." "..f.toggles..": "..stand_log(f))
        local q=f.sent[1].at
        check(near(q.x,0) and near(q.z,1.65) and math.abs(q.y-.950)<1e-6,"placed 1.65 m ahead: "..q.x..","..q.y..","..q.z)
        local refused=0
        for _,deg in {"+0","+45","-45","+90","-90","+135","-135","+180"} do
            if said(f,"Return look: the place 1.05 m away at "..deg.." deg is refused: something stands beside it")==1 then refused+=1 end
        end
        check(refused==8,"each place 1.05 m away is refused for the bollard beside it: "..refused..": "..stand_log(f))
        local first=f.rays[1].step
        -- Round 6: a place refused at its own rays took two ticks, the one taken three (the ground under the board).
        check(f.sent[1].step==first+19,"the ray under the rider and the centres on the first tick, then two ticks a refused place and three for the one taken: sent on the twentieth: "..(f.sent[1].step-first))
        for step,n in f.cast_ticks do check(n<=45,"tick "..step.." cast "..n.." rays") end
        check(f.probe_peak<=45,"at most 45 rays a tick: "..f.probe_peak)
    end)
    case("nowhere on level ground of its own: sixteen places refused in sixteen ticks, then the old calls, and the HUD says what helps",function()
        -- Walls 1.5 m high 0.8 m round the rider: every line out to a place crosses one.
        local f=t126({"keep","keep","keep","keep","keep"},{{-5,5,-1,1.5,.8,.9},{-5,5,-1,1.5,-.9,-.8},{.8,.9,-1,1.5,-5,5},{-.9,-.8,-1,1.5,-5,5}})
        local stops=f.stops
        local s=settle(f,4000)
        check(s.phase=="blocked" and #f.sent==0 and f.toggles==5 and f.stops==stops+1 and s.detail=="Stock transition ended without an observed skateboard.",
            "no place: five Ys and the old stop: "..tostring(s.phase).." "..f.toggles.." "..#f.sent..": "..stand_log(f))
        check(said(f,"is refused")==16
            and said(f,"Return look: no place level with where they stand or with the ground under them, 1.05 or 1.65 m away; asking for the board with Y.")==1
            and said(f,"Return look, after")==0,"sixteen refused, one look, and no look again from the same spot: "..stand_log(f))
        local first,last=f.rays[1].step,0
        for _,r in f.rays do last=math.max(last,r.step) end
        check(f.cast_ticks[first+16]~=nil and last==first+16,"the search's last place on the seventeenth tick, and no ray after it: "..(last-first))
        check(f.entry:help_line()==NO_BOARD_LB,"the HUD: "..tostring(f.entry:help_line()))
    end)
    case("a place is taken at the level its ground is nearer, where the rider stands or the ground under them, within 0.08 m: a barrier's top, a car's roof and drops are refused",function()
        for _,row in {
            {"a barrier's top 0.80 m up under the place ahead",{{-.8,.8,-1,.80,.4,1.8}},1.014,
                "Return look: the place 1.05 m away at +0 deg is refused: its ground 0.800 is +0.736 m from where they stand and +0.800 m from the ground under them, neither within 0.08 m."},
            {"a car's roof 1.50 m up",{{-.8,.8,-1,1.5,.4,1.8}},1.014,
                "Return look: the place 1.05 m away at +0 deg is refused: its ground 1.500 is +1.436 m from where they stand and +1.500 m from the ground under them, neither within 0.08 m."},
            {"a drop of 0.40 m off a platform",{{-50,50,-1,.4,-50,.5}},.4+1.014,
                "Return look: the place 1.05 m away at +0 deg is refused: its ground 0.000 is -0.464 m from where they stand and -0.400 m from the ground under them, neither within 0.08 m."},
            {"a slab 0.20 m up, a kerb's height, under the place ahead",{{-.7,.7,-1,.2,.4,1.7}},1.014,
                "Return look: the place 1.05 m away at +0 deg is refused: its ground 0.200 is +0.136 m from where they stand and +0.200 m from the ground under them, neither within 0.08 m."},
            {"a drop of 1.00 m off a platform, past the ray's end",{{-50,50,-1,1.0,-50,.5}},1.0+1.014,
                "Return look: the place 1.05 m away at +0 deg is refused: no ground under it."},
        } do
            local f=t126({"keep"},row[2],row[3])
            until_sent(f,40)
            check(said(f,row[4])==1,row[1]..": refused: "..stand_log(f))
            check(not (f.sent[1] and near(f.sent[1].at.x,0) and near(f.sent[1].at.z,1.05)),row[1]..": nobody is placed there")
        end
        -- A platform 0.50 m high over ground 0.10 m high ahead, the rider standing on it over a gap whose floor is 0.30 m:
        -- 1.150 m over it. The ground ahead is neither level, and the platform is where they stand.
        local PLATFORM={{-50,50,-1,.1,-50,50},{-50,50,-1,.5,-50,-.1},{-50,50,-1,.5,.1,.5},{-50,-.1,-1,.5,-.1,.1},{.1,50,-1,.5,-.1,.1},{-.1,.1,-1,.3,-.1,.1}}
        local f=t126({"keep"},PLATFORM,.5+.950)
        until_sent(f,40)
        check(said(f,"Return look: the place 1.05 m away at +0 deg is refused: its ground 0.100 is -0.400 m from where they stand and -0.200 m from the ground under them, neither within 0.08 m.")==1,
            "a drop of 0.40 m from where they stand, though 0.20 m from the gap's floor: refused: "..stand_log(f))
        local a=math.rad(135)
        check(#f.sent==1 and near(f.sent[1].at.x,1.05*math.sin(a)) and near(f.sent[1].at.z,1.05*math.cos(a)) and math.abs(f.sent[1].at.y-1.45)<1e-6,
            "placed on the platform at +135 deg, at its ground and 0.950 m: "..stand_log(f))
        -- The rider on ground 0.60 m high over a drain 0.2 m across whose floor is 0.10 m: 1.450 m over the drain's floor.
        -- Round 4 refused every place, each 0.50 m from that floor; round 5 takes the ground they stand on, level with
        -- them and reached without a step, 1.05 m ahead.
        local DRAIN={{-50,50,-1,.6,-50,-.1},{-50,50,-1,.6,.1,50},{-50,-.1,-1,.6,-.1,.1},{.1,50,-1,.6,-.1,.1},{-.1,.1,-1,.1,-.1,.1}}
        local g=t126({"keep"},DRAIN,.6+.950)
        until_sent(g,40)
        check(#g.sent==1 and g.toggles==0 and near(g.sent[1].at.z,1.05) and math.abs(g.sent[1].at.y-1.55)<1e-6
            and said(g,"Return look: a place level with where they stand at 0.000,1.550,1.050 (1.05 m at +0 deg), its ground 0.600: ")==1,
            "over a drain: placed on the ground they stand on: "..stand_log(g))
    end)
    case("the own place's rays are where it says: its centre's first, then everything over the place's own ground",function()
        -- A slab 0.10 m high under the place ahead and its ring; the rider 1.014 m over the ground 0 under them, so they
        -- stand at 0.064 and the slab is their own level (0.036 m from it, 0.100 m from the ground under them).
        local f=t126({"keep"},{{-.7,.7,-1,.1,.4,1.7}})
        f.tick()
        check(#f.rays==17 and f.toggles==0,"the first tick casts the ray under the rider and the sixteen places' centres, and asks for nothing: "..#f.rays)
        check(near(f.rays[1].from.y,1.014+.30) and near(f.rays[1].to.y,1.014-1.50),"the ray under the rider, as before")
        for i,reach in {1.05,1.65} do
            for k,deg in {0,45,-45,90,-90,135,-135,180} do
                local c,a=f.rays[1+(i-1)*8+k],math.rad(deg)
                check(near(c.from.x,reach*math.sin(a)) and near(c.from.z,reach*math.cos(a)) and near(c.to.x,c.from.x) and near(c.to.z,c.from.z)
                    and near(c.from.y,1.014-.950+2) and near(c.to.y,-.5),
                    "centre "..reach.." m at "..deg.." deg, from 2 m over the higher of where the rider stands and the ground under them, to 0.5 m under the lower: "..c.from.y.." to "..c.to.y)
            end
        end
        f.tick()
        local w={}
        for i=18,#f.rays do w[#w+1]=f.rays[i] end
        check(#w==41 and #f.sent==0,"the way to the place ahead takes 41 rays on the second tick: "..#w)
        for k=1,6 do
            check(near(w[k].from.z,.15*k) and near(w[k].from.y,.1+2) and near(w[k].to.y,1.014-.950-.5),
                "way sample "..k.." from 2 m over the higher of where the rider stands and the place's ground, to 0.5 m under the lower")
        end
        for i,h in {.30,.55,.80,1.05,1.30,1.55,1.80} do
            for k=1,5 do
                local r=w[6+(i-1)*5+k]
                check(near(r.from.z,0) and near(r.to.z,1.05) and near(r.from.y,1.014-.950+h) and near(r.to.y,1.014-.950+h),
                    "line "..i.."."..k.." at "..h.." m over the lower of where the rider stands and the place's ground")
            end
        end
        f.tick()
        local p={}
        for i=18+41,#f.rays do p[#p+1]=f.rays[i] end
        check(#p==37 and #f.sent==0,"the place ahead takes 37 rays on the third tick: "..#p)
        -- Round 6: the ground under the board on the fourth, from 2 m over the place's own ground to 0.5 m under it.
        f.tick()
        check(#f.rays==17+41+37+35 and #f.sent==1,"35 rays under the board on the fourth tick, and the place is taken: "..#f.rays)
        for i=18+41+37,#f.rays do
            local r=f.rays[i]
            check(near(r.from.y,.1+2) and near(r.to.y,.1-.5),"board ray "..(i-17-41-37).." from 2 m over the place's ground to 0.5 m under it")
        end
        check(near(p[1].from.z,1.05) and near(p[1].from.y,.4) and near(p[1].to.y,2.1),"the line up from 0.30 m to 2 m over the place's ground")
        for i=0,11 do
            local r=p[2+i];local a=math.rad(i*30)
            check(near(r.from.x,.6*math.sin(a)) and near(r.from.z,1.05+.6*math.cos(a)) and near(r.from.y,1.014-.950+2) and near(r.to.y,1.014-.950-.5),
                "ring ray "..i.." from 2 m over where the rider stands, the level the place is taken at, to 0.5 m under it")
        end
        for k,spoke in {{1.0,0},{.55,15}} do
            for i=0,11 do
                local r=p[14+(k-1)*12+i];local a=math.rad(i*30+spoke[2])
                check(near(r.from.y,.1+spoke[1]) and near(r.to.y,.1+spoke[1]) and near(r.to.x,.6*math.sin(a)) and near(r.to.z,1.05+.6*math.cos(a)),
                    "spoke "..i.." at "..spoke[1].." m over the place's ground")
            end
        end
        check(math.abs(f.sent[1].at.y-(.1+.950))<1e-6 and said(f,"Return look: a place level with where they stand at 0.000,1.050,1.050 (1.05 m at +0 deg), its ground 0.100: +0.036 m from where they stand and +0.100 m from the ground under them; sent at its ground and 0.950 m.")==1,
            "sent at the place's ground and 0.950 m: "..f.sent[1].at.y..": "..stand_log(f))
    end)
    -- Level ground with t126's answers to a Y: the calls 4b3d061d made, recorded by running this case with that
    -- commit's plugin/bmx_playable_entry.lua (git show 4b3d061d:<that path>) in place of this one on the night of this
    -- change, on this same fixture. "fall": down at once, standing again 60 ticks later; "down": down to the deadline.
    local B4B3D061D={
        ["a fall, then the board, rays"]="step,stock,step*62,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["a fall, then the board, no rays"]="step,stock,step*62,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["five falls: the old stop, rays"]="step,stock,step*62,stock,step*62,stock,step*62,stock,step*62,stock,step*61,stop|blocked|Stock transition ended without an observed skateboard.|That didn't finish. Get on your skateboard, then hold LB and press A.|stops=2",
        ["five falls: the old stop, no rays"]="step,stock,step*62,stock,step*62,stock,step*62,stock,step*62,stock,step*61,stop|blocked|Stock transition ended without an observed skateboard.|That didn't finish. Get on your skateboard, then hold LB and press A.|stops=2",
        ["down to the deadline, then the board, rays"]="step,stock,step*121,stock,step*60|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["down to the deadline, then the board, no rays"]="step,stock,step*121,stock,step*60|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot, a fall, down, then the board, rays"]="step,stock,step*2,stock,step*62,stock,step*62,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot, a fall, down, then the board, no rays"]="step,stock,step*2,stock,step*62,stock,step*62,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["a fall that moves the rider 0.30 m, then the board, rays"]="step,stock,step*62,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["a fall that moves the rider 0.30 m, then the board, no rays"]="step,stock,step*62,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["read down at the answer, then the board, rays"]="step,stock,step*2,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["read down at the answer, then the board, no rays"]="step,stock,step*2,stock,step|skateboard|Skateboard observed. Mount first obtains on-foot504 again.|nil|stops=1",
        ["kept on foot four times, then read down at the fifth's answer: the old stop, rays"]="step,stock,step*2,stock,step*2,stock,step*2,stock,step*2,stock,step,stop|blocked|Stock transition ended without an observed skateboard.|Press A to get up.|stops=2",
        ["kept on foot four times, then read down at the fifth's answer: the old stop, no rays"]="step,stock,step*2,stock,step*2,stock,step*2,stock,step*2,stock,step,stop|blocked|Stock transition ended without an observed skateboard.|Press A to get up.|stops=2",
    }
    case("level ground with a fall or a rider down: the Return makes 4b3d061d's calls, tick by tick, rays or none",function()
        local rows={
            {"a fall, then the board",{"fall","give"},1},
            {"five falls: the old stop",{"fall","fall","fall","fall","fall"},1},
            {"down to the deadline, then the board",{"down","give"},60},
            {"kept on foot, a fall, down, then the board",{"keep","fall","down","give"},1},
            {"a fall that moves the rider 0.30 m, then the board",{"fall","give"},1,vector.create(.3,ON_FOOT,0)},
            {"read down at the answer, then the board",{"slump","give"},1},
            {"kept on foot four times, then read down at the fifth's answer: the old stop",{"keep","keep","keep","keep","slump"},1},
        }
        for _,row in rows do for _,rays in {true,false} do
            local name=row[1]..(rays and ", rays" or ", no rays")
            local f=fixture({two=true});stand_lines(f);stand_return(f,-50)
            f.answers=row[2];f.rays_unavailable=not rays;f.settle_ticks=row[3];f.stand_at=row[4]
            local from=#f.events
            local s=settle(f,4000)
            local seq=events_since(f,from).."|"..tostring(s.phase).."|"..tostring(s.detail).."|"..tostring(f.entry:help_line()).."|stops="..f.stops
            if seq~=B4B3D061D[name] then print("ROW "..name.." = "..seq) end
            check(seq==B4B3D061D[name],"level ground, "..name..": the same calls as 4b3d061d:\n  "..seq.."\n  "..tostring(B4B3D061D[name]))
            check(#f.sent==0 or #f.sent==1 and f.sent[1].stock==100,"level ground, "..name..": no teleport but the measured placement")
            check(said(f,"is not level")==0 and said(f,"not on level ground")==0 and said(f,"placing")==0,"level ground, "..name..": no search")
            if rays and not row[4] then check(said(f,"Return look, after")==0,"level ground, "..name..": no look again from where the last one said level") end
        end end
    end)
    case("one placement a Return: an own placement that leaves the rider on foot is followed by the Ys, and no other look or placement",function()
        local f=t126({"keep","keep","keep","keep","keep"});f.place_foot=true
        local stops=f.stops
        local s=settle(f,4000)
        check(#f.sent==1 and f.toggles==5 and s.phase=="blocked" and f.stops==stops+1 and said(f,"Return look, after")==0,
            "one placement, five Ys after it, no look again, then the old stop: "..#f.sent.." "..f.toggles.." "..tostring(s.phase)..": "..stand_log(f))
        check(f.entry:help_line()=="That didn't finish. Get on your skateboard, then hold LB and press A.","the old HUD line, as the look found a place")
    end)
    case("a Cancel or an unload during the own search sends nothing after it",function()
        for _,how in {"cancel","unload"} do
            local f=t126({"keep"},BOLLARDS)
            f.tick(4)
            check(#f.sent==0 and f.toggles==0 and f.casts>1,how..": the search is under way")
            if how=="cancel" then check(f.entry:cancel(),"cancelled") else f.entry:unload() end
            local casts=f.casts
            f.tick(40)
            check(#f.sent==0 and f.toggles==0 and f.casts==casts,how..": no ray, teleport or Y after it: "..#f.sent.." "..f.toggles.." "..(f.casts-casts))
        end
    end)
    case("the fifth Y's failure: a look from where the rider stands still places them, and a placement leaving them on foot ends in the old stop",function()
        for _,foot in {false,true} do
            local f=t126({"keep","keep","keep","keep","keep"});f.rays_unavailable=true;f.place_foot=foot
            -- The rays answer once the fifth Y has gone.
            local stock=f.on_stock
            f.on_stock=function() local ok=stock();f.rays_unavailable=f.toggles<5;return ok end
            local step=f.on_step
            f.on_step=function() local r=f.resolve;step();if r and not f.resolve then f.answered=f.steps end end
            local stops=f.stops
            local s=settle(f,4000)
            check(f.toggles==5 and #f.sent==1,"five Ys, then one placement: "..f.toggles.." "..#f.sent..": "..stand_log(f))
            -- The look is made on the fifth's answer tick, the way to its place on the next, once the controls are let go,
            -- the place itself on the tick after, and the ground under the board (round 6) on the third, when it goes.
            check(f.sent[1].step==f.answered+3,"the place is sent on the third tick after the fifth's answer: "..tostring(f.answered).." "..f.sent[1].step)
            check(said(f,"The game kept the rider on foot after the Return's Y, now at 0.000,1.014,0.000; looking again from where they stand before the Return stops.")==1,
                "the fifth's answer: "..stand_log(f))
            if foot then
                check(s.phase=="blocked" and f.stops==stops+1 and s.detail=="Stock transition ended without an observed skateboard.","on foot after it: the old stop")
            else check(s.phase=="skateboard" and f.stops==stops,"on the board after it: the Return ends on the skateboard") end
        end
        -- Nothing found after the fifth: the old stop, told so.
        local g=t126({"keep","keep","keep","keep","keep"},{{-5,5,-1,1.5,.8,.9},{-5,5,-1,1.5,-.9,-.8},{.8,.9,-1,1.5,-5,5},{-.9,-.8,-1,1.5,-5,5}})
        g.rays_unavailable=true
        local stock=g.on_stock
        g.on_stock=function() local ok=stock();g.rays_unavailable=g.toggles<5;return ok end
        local s=settle(g,4000)
        check(s.phase=="blocked" and g.toggles==5 and #g.sent==0
            and said(g,"no place level with where they stand or with the ground under them, 1.05 or 1.65 m away; no request is left.")==1
            and g.entry:help_line()==NO_BOARD_LB,"nothing found after the fifth: the old stop, and the HUD says what helps: "..stand_log(g))
    end)
    case("looks after a failed Y: where the rider moved, while they are down at the fifth, a place the rays cannot say for, and what each Y's answer is told as",function()
        local WALLS={{-5,5,-1,1.5,.8,.9},{-5,5,-1,1.5,-.9,-.8},{.8,.9,-1,1.5,-5,5},{-.9,-.8,-1,1.5,-5,5}}
        -- Moved 0.30 m at the first Y's answer: the look that found nowhere was made elsewhere, so one is made again.
        local f=t126({"keep","keep","keep","keep","keep"},WALLS)
        local step=f.on_step
        f.on_step=function()
            local r=f.resolve;step()
            if r and not f.resolve and f.toggles==1 then local p=f.position;f.position=vector.create(p.x+.30,p.y,p.z) end
        end
        local s=settle(f,4000)
        check(s.phase=="blocked" and f.toggles==5 and #f.sent==0
            and said(f,"The game kept the rider on foot after the Return's Y, now at 0.300,1.014,0.000; looking again from where they stand before the next Y.")==1
            and said(f,"Return look, after a Y that ended settle_deadline: no place level with where they stand or with the ground under them")==1 and said(f,"is refused")==32,
            "moved at the answer: one look from where they now stand, and none again from there: "..f.toggles.." "..stand_log(f))
        -- Down at the fifth's answer, after looks that found nowhere: the old stop on that tick, as at 4b3d061d, with no
        -- sixth Y and no look (at 804b3609 the look waited for them to stand).
        local g=t126({"keep","keep","keep","keep","slump"},WALLS);g.down_ticks=30
        local gstep=g.on_step
        g.on_step=function() local r=g.resolve;gstep();if r and not g.resolve and g.toggles==5 then g.answered=g.steps end end
        local stopped
        for _=1,4000 do g.tick();if g.entry:status().phase~="returning" then stopped=g.steps;break end end
        s=g.entry:status()
        check(s.phase=="blocked" and g.toggles==5 and #g.sent==0 and stopped==g.answered and said(g,"no request is left")==0
            and g.entry:help_line()==NO_BOARD_LB,
            "down at the fifth's answer: the old stop on that tick, no sixth Y, no look, and the HUD says what helps: "..g.toggles.." "
            ..tostring(stopped).." "..tostring(g.answered).." "..stand_log(g))
        -- A place whose centre ray gets no answer: the look cannot say there, and the Return asks with Y on that tick.
        local h=t126({"keep","keep","keep","keep","keep"})
        h.world_answer=function() if h.casts==2 then return {status="unavailable"} end end
        h.tick();h.tick()
        check(h.toggles==1 and said(h,"Return look: the rays cannot say at 1.05 m, +0 deg; asking for the board with Y.")==1,
            "a place the rays cannot say for: Y on that tick: "..h.toggles.." "..stand_log(h))
        -- Each Y's answer is told by its own: a Y with the rider down to the deadline, then four kept on foot.
        local k=t126({"down","keep","keep","keep","keep"},WALLS)
        s=settle(k,4000)
        check(said(k,"The Return's Y ran to the settle's deadline (settle_deadline) with the rider down")==1
            and said(k,"The game kept the rider on foot after the Return's Y")==4,"one deadline with the rider down, then four kept on foot: "..stand_log(k))
        -- Read standing but with a teleport pending at the fifth's answer: no look then, and the old stop on that tick.
        local m=t126({"keep","keep","keep","keep","keep"});m.rays_unavailable=true
        local stock=m.on_stock
        m.on_stock=function() local ok=stock();m.rays_unavailable=m.toggles<5;return ok end
        local mstep=m.on_step
        m.on_step=function() local r=m.resolve;mstep();m.pending=r~=nil and not m.resolve and m.toggles==5 end
        local stopped
        for _=1,4000 do
            local r=m.resolve;m.tick()
            if r and not m.resolve and m.toggles==5 then stopped=m.entry:status().phase;break end
        end
        check(stopped=="blocked" and #m.sent==0 and said(m,"The game kept the rider on foot after the Return's Y.")==1
            and said(m,"before the Return stops")==0,
            "not read standing at the fifth's answer: the old stop on that tick: "..tostring(stopped).." "..stand_log(m))
    end)
    case("a rider read down at a Y's answer and standing on the next tick is looked at from there, not asked again",function()
        local f=t126({"slump"});first_unanswered(f);f.down_ticks=1
        local s=settle(f,4000)
        on_board_once(f,s,"read down at the answer")
        check(f.toggles==1 and said(f,"Return look, after a Y that ended settle_deadline: a place level with the ground under them")==1,
            "one Y, then the look from where they stood up: "..f.toggles..": "..stand_log(f))
        -- Down at the fifth's answer with every look before it one the rays could not say for: the old stop at once, as
        -- at 4b3d061d (the level rows with no rays make the same calls), though the rays would answer now.
        local g=t126({"keep","keep","keep","keep","slump"});g.rays_unavailable=true;g.down_ticks=30
        local stock=g.on_stock
        g.on_stock=function() local ok=stock();g.rays_unavailable=g.toggles<5;return ok end
        local stops=g.stops
        s=settle(g,4000)
        check(s.phase=="blocked" and g.toggles==5 and #g.sent==0 and g.stops==stops+1 and said(g,"Return look, after a Y that ended settle_deadline: a place")==0,
            "read down at the fifth's answer after looks that could not say: the old stop, no sixth Y and no placement: "
            ..tostring(s.phase).." "..g.toggles.." "..#g.sent..": "..stand_log(g))
    end)
    case("a rider not read standing when the look after a failed Y would go: that Y goes as before, and the look is made while it settles",function()
        -- Nowhere to place them (the walls 0.8 m round the rider), so each look says so; the first could not say.
        local f=t126({"keep","keep","keep","keep","keep"},{{-5,5,-1,1.5,.8,.9},{-5,5,-1,1.5,-.9,-.8},{.8,.9,-1,1.5,-5,5},{-.9,-.8,-1,1.5,-5,5}})
        first_unanswered(f)
        -- The first Y's answer comes on the next tick; on the tick after it the rider reads a teleport pending.
        local answered
        local step=f.on_step
        f.on_step=function()
            local r=f.resolve;step()
            if r and not f.resolve and f.toggles==1 then answered=f.steps;f.settle_ticks=60 end
            f.pending=answered~=nil and f.steps==answered+1
        end
        local s=settle(f,6000)
        check(s.phase=="blocked" and f.toggles==5 and #f.sent==0,"five Ys and the old stop: "..tostring(s.phase).." "..f.toggles)
        check(said(f,"Return look, a request under way: no place level with where they stand or with the ground under them")>=1 and said(f,"Return look, after")==0,
            "the look was made while the second Y settled, and none again from that spot: "..stand_log(f))
        -- The same with a second Y that settles at once, so no look is made while it settles: once its answer finds the
        -- rider standing, the look still owed is made, and none again from that spot.
        local g=t126({"keep","keep","keep","keep","keep"},{{-5,5,-1,1.5,.8,.9},{-5,5,-1,1.5,-.9,-.8},{.8,.9,-1,1.5,-5,5},{-.9,-.8,-1,1.5,-5,5}})
        first_unanswered(g)
        local at
        local gstep=g.on_step
        g.on_step=function()
            local r=g.resolve;gstep()
            if r and not g.resolve and g.toggles==1 then at=g.steps end
            g.pending=at~=nil and g.steps==at+1
        end
        local gstock,owed=g.on_stock,nil
        g.on_stock=function()
            if g.toggles==3 then owed=said(g,"Return look, after a Y that ended settle_deadline: no place level with where they stand or with the ground under them") end
            return gstock()
        end
        s=settle(g,6000)
        check(s.phase=="blocked" and g.toggles==5 and #g.sent==0 and owed==1
            and said(g,"Return look, after a Y that ended settle_deadline: no place level with where they stand or with the ground under them")==1
            and said(g,"Return look, a request under way")==0,
            "the look owed is made at the second Y's answer, before the third, and none again from there: "..tostring(owed).." "..stand_log(g))
    end)
    -- The review of round 4 (804b3609), its own worlds as it built them: ground(x,z) gives the ground's height (nil for
    -- none) and boxes {x1,x2,y1,y2,z1,z2} stand on it; a ray down finds the higher of the two under its start, any other
    -- ray is marched in 600 steps and hits the first point under the ground or inside a box. A ray down that starts
    -- inside a box hits at its own start, as the reviewer had it. Each W case below was red on 804b3609 for the reason
    -- its name gives (run with that commit's Entry in place of this one), as was the 180 s wait.
    local function review_world(f,ground,boxes)
        boxes=boxes or {}
        local function inside(b,x,y,z) return x>b[1] and x<b[2] and y>b[3] and y<b[4] and z>b[5] and z<b[6] end
        local function top(x,z,from_y,to_y)
            local best=nil
            local h=ground(x,z)
            if h and h<=from_y and h>=to_y then best=h end
            for _,b in boxes do
                if x>b[1] and x<b[2] and z>b[5] and z<b[6] then
                    if from_y>b[3] and from_y<b[4] then return from_y end
                    if b[4]<=from_y and b[4]>=to_y and (not best or b[4]>best) then best=b[4] end
                end
            end
            return best
        end
        f.surface=function(x,z) return top(x,z,50,-50) end
        f.ground_at=function(x,z) return top(x,z,50,-50) or -99 end
        f.world_answer=function(from,to)
            local dx,dy,dz=to.x-from.x,to.y-from.y,to.z-from.z
            if math.abs(dx)<1e-7 and math.abs(dz)<1e-7 and dy<0 then
                local y=top(from.x,from.z,from.y,to.y)
                if not y then return {status="clear"} end
                return {status="hit",position=vector.create(from.x,y,from.z),fraction=(from.y-y)/(from.y-to.y)}
            end
            for i=0,600 do
                local t=i/600
                local x,y,z=from.x+dx*t,from.y+dy*t,from.z+dz*t
                local h=ground(x,z)
                local hit=h~=nil and y<h
                if not hit then for _,b in boxes do if inside(b,x,y,z) then hit=true;break end end end
                if hit then return {status="hit",position=vector.create(x,y,z),fraction=t} end
            end
            return {status="clear"}
        end
    end
    local function review_return(spec)
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50)
        review_world(f,spec.ground,spec.boxes)
        f.position=vector.create(spec.x or 0,spec.y,spec.z or 0);f.heading=spec.heading or 0
        f.answers=spec.answers or {"keep","keep","keep","keep","keep"};f.settle_ticks=1
        f.probe_peak=0
        return f,settle(f,6000)
    end
    -- t119's kerb: the pavement 0.196 m up for x < -0.02, the road at 0 beyond; the rider's root over the road's edge.
    local function review_kerb(h) return function(x,z) if x< -.02 then return h end return 0 end end
    case("review W1: at a kerb's very edge the Return places the rider on the pavement they stand on, facing along it either way or facing the road",function()
        for _,row in {{0,"along the kerb"},{math.pi,"along the kerb, the other way"},{math.pi/2,"facing the road (W1b)"}} do
            for _,ans in {"keep","give"} do
                local f,s=review_return({ground=review_kerb(KERB),y=KERB+ON_FOOT,heading=row[1],answers={ans,ans,ans,ans,ans}})
                local q=#f.sent==1 and f.sent[1].at
                check(s.phase=="skateboard" and q and q.x< -.02 and near(f.surface(q.x,q.z),KERB) and math.abs(q.y-(KERB+ON_FOOT))<1e-6 and f.toggles==0,
                    "W1 "..row[2]..", Y "..ans..": placed once on the pavement at its ground and 0.950 m, no Y: "..tostring(s.phase).." "..
                    (q and string.format("%.3f,%.3f,%.3f",q.x,q.y,q.z) or "no placement").." "..stand_log(f))
                check(said(f,"6 places level with where they stand, 10 with the ground under them; looking at them in that order.")==1
                    and said(f,"Return look: a place level with where they stand at")==1,"W1 "..row[2]..": the pavement's places came first: "..stand_log(f))
                check(f.probe_peak<=45,"W1 "..row[2]..": 45 rays a tick at most: "..f.probe_peak)
            end
        end
    end)
    -- t126 as t133's screenshot shows it: a kerb 0.064 m up, the road beyond it at +x, a truck ahead and barriers on the
    -- pavement's side with a gap between them; the rider reads 1.014 m.
    local REVIEW_T126={{-0.9,1.8,-1,3.0,1.0,6},{-1.6,-1.0,-1,.864,-4,-.5},{-1.6,-1.0,-1,.864,.5,4}}
    case("review W2: in t126's screenshot world the pavement's places are looked at before the road's, and taken when clear",function()
        -- Turned as t126's rider was (heading 1.881), the place on the pavement that round 5 took (+90 deg) has the kerb's
        -- face under the board's nose (round 6): it is refused for that, and the road ahead, flat under the whole board, is
        -- taken.
        local f,s=review_return({ground=review_kerb(.064),y=1.014,boxes=REVIEW_T126,heading=1.881})
        local q=#f.sent==1 and f.sent[1].at
        check(said(f,"Return look: the place 1.05 m away at +90 deg is refused: the ground under the board is not flat: -0.064 m off its slope between +0.14 and +0.28 m along it, -0.28 m across it, more than 0.03 m.")==1,
            "W2b turned to 1.881: the pavement's place over the kerb's face is refused for it: "..stand_log(f))
        check(s.phase=="skateboard" and q and q.x-.42-.28> -.02 and near(f.surface(q.x,q.z),0) and math.abs(q.y-.950)<1e-6,
            "W2b turned to 1.881: placed on the road at its ground and 0.950 m, the board clear of the kerb: "..tostring(s.phase).." "..
            (q and string.format("%.3f,%.3f,%.3f",q.x,q.y,q.z) or "no placement").." "..stand_log(f))
        -- Facing the truck (heading 0) every place on the pavement is behind a barrier or the truck: each is refused,
        -- then the road 0.064 m down, the ground under the root, is taken.
        f,s=review_return({ground=review_kerb(.064),y=1.014,boxes=REVIEW_T126})
        q=#f.sent==1 and f.sent[1].at
        check(s.phase=="skateboard" and q and near(q.x,1.05) and near(q.y,ON_FOOT) and near(q.z,0),
            "W2 facing the truck: placed on the road 1.05 m away at +90 deg: "..tostring(s.phase).." "..stand_log(f))
        check(said(f,"4 places level with where they stand, 7 with the ground under them; looking at them in that order.")==1 and said(f,"a place level with the ground under them at 1.050,0.950,0.000")==1,
            "W2 facing the truck: the place on the road was taken as level with the ground under the rider, after their own: "..stand_log(f))
        local own=0
        for _,line in f.lines do if line:find("refused: something in the way",1,true) or line:find("refused: something stands beside it",1,true)
            or line:find("refused: the ground",1,true) then own+=1 end end
        check(own>=1,"W2 facing the truck: the pavement's places were refused, each said: "..stand_log(f))
    end)
    case("review W3: a gap in a barrier row between the pavement and a road 0.12 m lower does not take the rider into the road",function()
        local s8=math.tan(math.rad(8))
        for _,gap in {.6,.8,1.0,1.2,1.6} do for _,y in {1.014,ON_FOOT} do
            local g2=gap/2
            local f,s=review_return({ground=function(x,z) if x<.6 then return s8*z end return -.12 end,
                boxes={{.6,1.2,-1,.68,g2,6},{.6,1.2,-1,.68,-6,-g2}},y=y})
            local into=0
            for _,t in f.sent do if t.at.x>=.6 then into+=1 end end
            check(into==0,string.format("W3 gap %.1f m, rider reading %.3f: no placement past the barriers: %d %s",gap,y,into,stand_log(f)))
            check(f.probe_peak<=45,"W3: 45 rays a tick at most: "..f.probe_peak)
        end end
        -- W3c: the pavement flat, bollards on the pavement side at the places, the gap 1.2 m.
        local boxes={{.6,1.2,-1,.68,.6,6},{.6,1.2,-1,.68,-6,-.6}}
        for k=0,15 do
            local a=math.rad(22.5*k);local r=k%2==0 and 1.05 or 1.65
            local bx,bz=r*math.sin(a),r*math.cos(a)
            if bx<.3 then boxes[#boxes+1]={bx-.1,bx+.1,-1,1.2,bz-.1,bz+.1} end
        end
        local f,s=review_return({ground=function(x,z) if x<.6 then return 0 end return -.12 end,boxes=boxes,y=1.014})
        local into=0
        for _,t in f.sent do if t.at.x>=.6 then into+=1 end end
        check(into==0 and s.phase=="blocked" and f.toggles==5,"W3c: no placement into the road; Y was asked as before: "..into.." "..tostring(s.phase).." "..stand_log(f))
        check(said(f,"is refused: its ground -0.120 is -0.184 m from where they stand and -0.120 m from the ground under them, neither within 0.08 m.")>=1,
            "W3c: the road's places are neither level, and said so: "..stand_log(f))
    end)
    case("review W4: a thin fence 0.36 to 0.40 m beside the rider refuses every place behind it, in the band and over it",function()
        local s8=math.tan(math.rad(8))
        for _,row in {{ON_FOOT,0,"in the band"},{1.03,0,"over the band"},{1.03,-.2,"over the band, beyond it 0.2 m lower"}} do
            local f,s=review_return({ground=function(x,z) if x<.38 then return s8*z end return row[2] end,boxes={{.36,.40,-1,1.2,-6,6}},y=row[1]})
            local behind=0
            for _,t in f.sent do if t.at.x>=.36 then behind+=1 end end
            check(behind==0,"W4 "..row[3]..": no placement behind the fence: "..behind.." "..stand_log(f))
            check(f.probe_peak<=45,"W4: 45 rays a tick at most: "..f.probe_peak)
        end
    end)
    case("review: the way's lines are a body's width, so an opening 0.40 m wide is refused and one 0.60 m wide passes",function()
        -- Level ground, the rider over the band facing +x, a thin wall 0.30 to 0.40 m ahead across the way with an
        -- opening of `gap` m centred on the line to the place ahead; the place's own ring and spokes (0.60 m) are clear of it.
        for _,row in {{.40,false},{.60,true},{.80,true}} do
            local g2=row[1]/2
            local f=fixture({two=true});stand_lines(f);stand_return(f,-50,{{.3,.4,-1,1.6,g2,6},{.3,.4,-1,1.6,-6,-g2}})
            f.position=vector.create(0,1.014,0);f.heading=math.pi/2;f.answers={"keep","keep","keep","keep","keep"}
            local s=settle(f,6000)
            local ahead=#f.sent==1 and near(f.sent[1].at.x,1.05) and near(f.sent[1].at.z,0)
            if row[2] then
                check(s.phase=="skateboard" and ahead and said(f,"1.05 m away at +0 deg is refused")==0,
                    string.format("an opening %.2f m wide: the place ahead, through it, is taken: %s",row[1],stand_log(f)))
            else
                check(not ahead and said(f,"Return look: the place 1.05 m away at +0 deg is refused: something in the way, 0.30 m up, +0.250 m beside the line.")==1,
                    string.format("an opening %.2f m wide: the place ahead is refused by the line 0.25 m beside its own: %s",row[1],stand_log(f)))
            end
        end
    end)
    case("review: a rider read down (ragdolled) for ever after the fifth Y gets the old stop at its answer, not 180 s later",function()
        local f=fixture({two=true});stand_lines(f);stand_return(f,-.35,{{-5,5,-1,3,.8,1.0},{-5,5,-1,3,-1.0,-.9}})
        f.answers={"keep","keep","keep","keep","slump"};f.down_ticks=100000
        local start=f.now
        for _=1,15000 do f.tick();if f.entry:status().phase~="returning" then break end end
        local s=f.entry:status()
        check(s.phase=="blocked" and s.detail=="Stock transition ended without an observed skateboard." and f.toggles==5 and f.now-start<1000,
            string.format("the old stop within 1 s: %s %s after %.1f s",tostring(s.phase),tostring(s.detail),(f.now-start)/1000))
        check(f.entry:help_line()==NO_BOARD_LB,"and the HUD says to walk to open ground: "..tostring(f.entry:help_line()))
    end)
    case("the look owed after the fifth Y, with the rider read down between its two reads, stops at once with no sixth Y",function()
        -- Level ground with no answer from the rays, so a look is owed after every failed Y. At the fifth's answer the
        -- Return reads the rider standing and the look's own read, on the same tick, finds them ragdolled for good.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);f.rays_unavailable=true
        f.answers={"keep","keep","keep","keep","keep"}
        local get,armed,fired=f.R.skater.get,false,nil
        f.R.skater.get=function(...)
            local out=table.pack(get(...))
            if armed and not fired then fired=f.steps;f.ragdoll=true end
            return table.unpack(out,1,out.n)
        end
        local stock=f.on_stock
        f.on_stock=function() if f.toggles==5 then armed=true end;return stock() end
        local s=settle(f,15000)
        check(fired~=nil and s.phase=="blocked" and s.detail=="Stock transition ended without an observed skateboard." and f.toggles==5 and f.steps==fired,
            "the old stop on that tick, five Ys: "..tostring(s.phase).." "..f.toggles.." Y, stopped "..(f.steps-(fired or 0)).." ticks after")
        check(said(f,"looking again from where they stand before the Return stops.")==1,"the look owed was begun: "..stand_log(f))
    end)
    case("the way's last step, to the place's own ground, is judged as the others are",function()
        -- A ramp 0.60 m wide up the line ahead, 0.045 m a sample to 0.270 m at 0.90 m, then the place's ground level with
        -- the rider's: every step on the way is 0.045 m but the last, 0.270 m down.
        local f,s=review_return({ground=function(x,z) if math.abs(x)<.3 and z>0 and z<1.0 then return .045*math.floor(z/.15+.5) end return 0 end,y=ON_FOOT})
        check(said(f,"Return look: the place 1.05 m away at +0 deg is refused: the ground on the way steps -0.270 m 1.05 m out, more than 0.25 m.")==1,
            "the place ahead is refused by its last step: "..stand_log(f))
    end)
    -- Game trial t139 (BmxBeta_20261116_t139\collect-225148\ReSkate.log, its TRIAL_PLACE SCAN lines): a rider on foot
    -- teleported to t126's place and rays cast round them from an idle mod. The heights are against the ground under the
    -- rider (199.324), at the angles from the heading the scan gives (its dir is stand_dir's); "deg" for the rings 1.05 m
    -- and out is k*22.5, as the scan's 22, 67, 112 ... are.
    local T139={x=549.461,y=200.338,z=1042.317,heading=1.881,ground=199.324,
        rings={{.60,30,{.059,.869,.873,.759,.069,.005,.004,.002,-.000,-.003,-.004,-.005}},
            {1.05,22.5,{.058,.063,.067,.071,.073,.884,.074,.008,.007,.005,.002,-.002,-.005,-.007,-.008,.054}},
            {1.65,22.5,{.056,.063,.069,2.043,2.094,.080,.079,.013,.011,.007,.002,-.003,-.008,-.011,-.013,.049}},
            {2.20,22.5,{.054,.062,.071,2.077,2.240,1.527,.194,.018,.015,.010,.003,-.004,-.010,-.015,-.018,.873}}},
        -- Metres to the hit of a level line from the rider's centre at 0.30, 0.90 and 1.50 m over the ground under them,
        -- at k*22.5 deg (false: clear).
        lines={{.30,{.76,.52,.45,.45,.54,.83,false,false,false,false,false,false,false,false,false,1.80}},
            {.90,{false,false,false,1.31,1.28,1.96,false,false,false,false,false,false,false,false,false,false}},
            {1.50,{false,false,false,1.39,1.29,1.98,false,false,false,false,false,false,false,false,false,false}}}}
    -- The world between the scan's rays is this test's construction, not t139's: in each 22.5 deg sector round the rider
    -- what stood up (the barriers, the truck) is a run of radii at one height, from where the level lines hit it to past
    -- the ring points that read its top and short of those that read ground; everywhere else the ground is the nearest
    -- point the scan read ground at (the ring points under 0.3 m, and the ground under the rider at its centre).
    local T139_STANDING={[0]={{.76,1.0,.87}},[1]={{.52,1.0,.869}},[2]={{.45,1.0,.873}},
        [3]={{.45,1.0,.873},{1.35,1.9,2.043},{1.9,3,2.077}},[4]={{.54,1.0,.759},{1.28,1.9,2.094},{1.9,3,2.240}},
        [5]={{.83,1.3,.884},{1.96,3,1.527}},[15]={{1.80,3,.873}}}
    local function t139_dir(deg) local a=T139.heading+math.rad(deg);return math.sin(a),math.cos(a) end
    local function t139_at(r,deg)
        local x,z=t139_dir(deg)
        return T139.x+r*x,T139.z+r*z
    end
    local function t139_world(f)
        local samples={{T139.x,T139.z,0}}
        for _,ring in T139.rings do for i,v in ring[3] do
            if v<.3 then local x,z=t139_at(ring[1],(i-1)*ring[2]);samples[#samples+1]={x,z,v} end
        end end
        local function height(x,z)
            local dx,dz=x-T139.x,z-T139.z
            local r=math.sqrt(dx*dx+dz*dz)
            local deg=(math.deg(math.atan2(dx,dz)-T139.heading))%360
            local k=math.floor(deg/22.5+.5)%16
            for _,run in T139_STANDING[k] or {} do if r>=run[1] and r<run[2] then return T139.ground+run[3] end end
            local best,bd=0,math.huge
            for _,s in samples do local d=(s[1]-x)^2+(s[2]-z)^2;if d<bd then best,bd=s[3],d end end
            return T139.ground+best
        end
        f.t139_height=height
        f.position=vector.create(T139.x,T139.y,T139.z);f.heading=T139.heading;f.casts=0;f.cast_ticks={};f.rays={}
        f.ground_at=height
        f.world=function(from,to)
            f.casts+=1;f.cast_ticks[f.steps]=(f.cast_ticks[f.steps] or 0)+1;f.rays[#f.rays+1]={from=from,to=to,step=f.steps}
            local dx,dy,dz=to.x-from.x,to.y-from.y,to.z-from.z
            if math.abs(dx)<1e-4 and math.abs(dz)<1e-4 then
                local h=height(from.x,from.z)
                if from.y<h then return {status="hit",position=from,fraction=0} end
                if h<to.y then return {status="clear"} end
                return {status="hit",position=vector.create(from.x,h,from.z),fraction=(from.y-h)/(from.y-to.y)}
            end
            local n=math.ceil(math.sqrt(dx*dx+dy*dy+dz*dz)/.005)
            for i=0,n do
                local t=i/n
                local x,y,z=from.x+dx*t,from.y+dy*t,from.z+dz*t
                if y<height(x,z) then return {status="hit",position=vector.create(x,y,z),fraction=t} end
            end
            return {status="clear"}
        end
    end
    case("t139: at t126's place, measured, the pavement's places behind the barriers are refused and the rider is placed on the open ground behind, level with the ground under them",function()
        -- The world gives back the scan's own numbers: every ring point's ground, and every level line's hit to 0.05 m.
        local w=fixture({two=true});stand_return(w,-50);t139_world(w)
        local g=T139.ground
        for _,ring in T139.rings do for i,v in ring[3] do
            local x,z=t139_at(ring[1],(i-1)*ring[2])
            local a=w.world(vector.create(x,g+3,z),vector.create(x,g-1,z))
            check(a.status=="hit" and math.abs(a.position.y-(g+v))<1e-4,string.format("t139's ring %.2f m at %.1f deg reads %+.3f",ring[1],(i-1)*ring[2],v))
        end end
        for _,row in T139.lines do for i,d in row[2] do
            local x,z=t139_at(2.4,(i-1)*22.5)
            local a=w.world(vector.create(T139.x,g+row[1],T139.z),vector.create(x,g+row[1],z))
            local got=a.status=="hit" and a.fraction*2.4 or false
            check(d==false and got==false or d~=false and got~=false and math.abs(got-d)<=.05,
                string.format("t139's level line %.2f m up at %.1f deg: %s, scan %s",row[1],(i-1)*22.5,tostring(got),tostring(d)))
        end end
        -- The rider as t139 read them, 1.014 m over the ground under them: their own level is 199.388.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);t139_world(f)
        f.answers={"give"};f.probe_peak=0
        local s=settle(f,6000)
        local q=#f.sent==1 and f.sent[1].at
        check(s.phase=="skateboard" and f.toggles==0 and q and math.abs(q.x-549.782)<1e-3 and math.abs(q.y-200.269)<1e-3 and math.abs(q.z-1043.317)<1e-3,
            "placed once, with no Y, 1.05 m away at -90 deg, at that place's ground and 0.950 m: "..tostring(s.phase).." "..stand_log(f))
        check(said(f,"Return look: round 549.461,200.338,1042.317 heading 1.881, ground 199.324, 1.014 m under the rider: a rider standing on level ground reads 0.90 to 1.00 m over it, so they stand at about 199.388 (their height less 0.950 m) and not on level ground; no Y here")==1
            and said(f,"Return look: 7 places level with where they stand, 8 with the ground under them; looking at them in that order.")==1
            and said(f,"Return look: the place 1.65 m away at +90 deg is refused: its ground 201.388 is +2.000 m from where they stand and +2.064 m from the ground under them, neither within 0.08 m.")==1
            and said(f,"Return look: the place 1.05 m away at +0 deg is refused: the ground on the way steps +0.811 m 0.90 m out, more than 0.25 m.")==1
            and said(f,"Return look: the place 1.05 m away at +45 deg is refused: the ground on the way steps +0.814 m 0.60 m out, more than 0.25 m.")==1
            and said(f,"Return look: the place 1.05 m away at +90 deg is refused: the ground on the way steps +0.690 m 0.60 m out, more than 0.25 m.")==1
            and said(f,"Return look: the place 1.05 m away at +135 deg is refused: something in the way, 0.30 m up, -0.250 m beside the line.")==1
            and said(f,"Return look: the place 1.65 m away at +135 deg is refused: something in the way, 0.30 m up, -0.250 m beside the line.")==1
            and said(f,"Return look: the place 1.05 m away at -45 deg is refused: something stands beside it, 0.55 m over its ground.")==1
            and said(f,"Return look: a place level with the ground under them at 549.782,200.269,1043.317 (1.05 m at -90 deg), its ground 199.319: -0.069 m from where they stand and -0.005 m from the ground under them; sent at its ground and 0.950 m.")==1
            and said(f,"refused")==9,
            "every place on the pavement was refused, each with its reason, before the open ground behind: "..stand_log(f))
        check(f.probe_peak<=45,"45 rays a tick at most: "..f.probe_peak)
        -- The trial's ride in: from on foot at 548.03,200.28,1042.78 (1.50 m behind the place) a tap rolls about 1.4 m.
        -- Where it starts the ground is level all round, and the look asks with Y as on any level ground; at rest 0.05 and
        -- 0.10 m behind t126's place the root is over the road at 0.950 m and the ring meets the barriers' tops, so the
        -- look cannot say and asks with Y as 4b3d061d did; 0.20 m back the ring is level.
        for _,row in {{548.03,200.28,1042.78,"level ground within 0.60 m of 548.030,200.280,1042.780 heading 1.881, ground 199.335, 0.945 m under the rider; asking for the board with Y."},
            {-.05,nil,nil,"the rays cannot say round 549.413,200.274,1042.332 heading 1.881, ground 199.324, 0.950 m under the rider (9 level, 0 raised, 0 lower, 3 not ground, 0 unanswered); asking for the board with Y."},
            {-.10,nil,nil,"the rays cannot say round 549.366,200.274,1042.348 heading 1.881, ground 199.324, 0.950 m under the rider (9 level, 0 raised, 0 lower, 3 not ground, 0 unanswered); asking for the board with Y."},
            {-.20,nil,nil,"level ground within 0.60 m of 549.271,200.274,1042.378 heading 1.881, ground 199.324, 0.950 m under the rider; asking for the board with Y."}} do
            local h=fixture({two=true});stand_lines(h);stand_return(h,-50);t139_world(h)
            if row[2] then h.position=vector.create(row[1],row[2],row[3])
            else local x,z=t139_at(-row[1],180);h.position=vector.create(x,h.t139_height(x,z)+ON_FOOT,z) end
            h.answers={"give"}
            local hs=settle(h,6000)
            check(hs.phase=="skateboard" and h.toggles==1 and said(h,"Return look: "..row[4])==1,"the look on the way in: "..row[4].." | "..stand_log(h))
        end
    end)
    -- t101's kerb as a plane, for riders t101 did not stand where: the road 198.744 and the kerb's top 198.944, its face
    -- square to t101's heading and FACE m behind the refused spot. t101's ring there puts the face between 0 (the road
    -- at 90 and 270 deg) and 0.30 m behind (the top at 120 and 240 deg); FACE is half way, this test's choice. A ray down
    -- finds the ground; any other ray is marched in 5 mm steps and hits under it.
    local FACE=.15
    local function t101_plane(f,x,y,z)
        local o,h=T101.refused,T101.heading
        local function height(px,pz)
            local along=(px-o.x)*math.sin(h)+(pz-o.z)*math.cos(h)
            return along< -FACE and T101.top or T101.road
        end
        f.position=vector.create(x,y,z);f.heading=h;f.casts=0;f.cast_ticks={};f.rays={}
        f.ground_at=height
        f.world=function(from,to)
            f.casts+=1;f.cast_ticks[f.steps]=(f.cast_ticks[f.steps] or 0)+1;f.rays[#f.rays+1]={from=from,to=to,step=f.steps}
            local dx,dy,dz=to.x-from.x,to.y-from.y,to.z-from.z
            if math.abs(dx)<1e-4 and math.abs(dz)<1e-4 then
                local g=height(from.x,from.z)
                if g>from.y or g<to.y then return {status="clear"} end
                return {status="hit",position=vector.create(from.x,g,from.z),fraction=(from.y-g)/(from.y-to.y)}
            end
            local n=math.ceil(math.sqrt(dx*dx+dy*dy+dz*dz)/.005)
            for i=0,n do
                local t=i/n
                local px,py,pz=from.x+dx*t,from.y+dy*t,from.z+dz*t
                if py<height(px,pz) then return {status="hit",position=vector.create(px,py,pz),fraction=t} end
            end
            return {status="clear"}
        end
    end
    case("t118 and t119 on t101's kerb: beside it the rider is placed on the road ahead; on its very edge, on the kerb's top they stand on",function()
        -- t118 (round 3, 516c6a58) was placed beside the kerb 0.68 s after the get-off, 0.08 m from the target: the
        -- rider where t101's refused spot is, 0.950 m over the road.
        local o=T101.refused
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);t101_plane(f,o.x,o.y,o.z)
        f.answers={"keep","keep","keep","keep","keep"};f.probe_peak=0
        local s=settle(f,1500)
        local q=#f.sent==1 and f.sent[1].at
        check(s.phase=="skateboard" and f.toggles==0 and q and close(q.x,620.700) and close(q.y,199.694) and close(q.z,1068.931),
            "t118: placed once, no Y, at t101's place ahead: "..tostring(s.phase).." "..stand_log(f))
        check(said(f,"Return look: the ground within 0.60 m of 621.088,199.694,1067.955 heading -0.378, ground 198.744, 0.950 m under the rider is not level (7 level, 5 raised, 0 lower, 0 not ground, 0 unanswered); looking 1.05 m away.")==1
            and said(f,"refused")==3 and f.probe_peak<=45,"t118: the ring t101 read, the three places on the top refused: "..f.probe_peak.." "..stand_log(f))
        -- t119: on the kerb's very edge, the root 0.01 m on the road's side of the face, reading 1.150 m over the road
        -- as t119 did: they stand on the top, 0.200 m up; facing the road and facing the kerb.
        for _,row in {{0,"facing the road",135},{math.pi,"facing the kerb",0}} do
            local ux,uz=t101_dir(180)
            local x,z=o.x+(FACE-.01)*ux,o.z+(FACE-.01)*uz
            local g=fixture({two=true});stand_lines(g);stand_return(g,-50);t101_plane(g,x,T101.road+1.150,z)
            g.heading=T101.heading+row[1];g.answers={"keep","keep","keep","keep","keep"};g.probe_peak=0
            local gs=settle(g,1500)
            local p=#g.sent==1 and g.sent[1].at
            check(gs.phase=="skateboard" and g.toggles==0 and p and close(p.y,T101.top+.950) and math.abs(g.ground_at(p.x,p.z)-T101.top)<1e-6,
                "t119 "..row[2]..": placed once, no Y, on the kerb's top at its ground and 0.950 m: "..tostring(gs.phase).." "..stand_log(g))
            check(said(g,"so they stand at about 198.944 (their height less 0.950 m) and not on level ground")==1
                and said(g,"Return look: a place level with where they stand at")==1 and said(g,string.format("(1.05 m at %+d deg)",row[3]))>=1 and g.probe_peak<=45,
                "t119 "..row[2]..": the place is on their own level at "..row[3].." deg: "..g.probe_peak.." "..stand_log(g))
        end
    end)
    -- Round 6. Game trial t142 (BmxBeta_20261116_t142, on 91581423): a ride brought to rest at t126's spot, the rider
    -- read on foot at 549.493,200.338,1042.332 heading 1.881, 1.014 m over the ground under them (199.324). The seven
    -- places on the pavement were refused and the road 1.05 m away at -45 deg taken; 0.57 s later the rider read on the
    -- board there (state 100) and 0.07 s after that state 402, the board across a kerb's lip in a stall (the t142
    -- screenshot chop-kerb-10-029s.png). Trial t146 (BmxBeta_20261116_t146, its TRIAL_PLACE GRID lines) then teleported a
    -- rider on foot to that place (550.427,200.266,1042.812 heading 1.881, 0.950 m over 199.316) and cast rays down on two
    -- grids in the heading's frame: along it (sin h, cos h in x, z) and to its +90 deg side (cos h, -sin h), the heights
    -- against 199.316; and level lines 0.30, 0.90 and 1.50 m up (TRIAL_PLACE SCAN).
    local T146={x=550.427,z=1042.812,ground=199.316,
        fine_f={-.60,-.45,-.30,-.15,0,.15,.30,.45,.60},
        fine={{-.30,{.003,.002,.001,-.000,-.001,-.002,-.003,-.004,-.005}},{-.15,{.003,.002,.001,.000,-.001,-.002,-.003,-.004,-.005}},
            {0,{.004,.003,.002,.001,.000,-.001,-.002,.059,.058}},{.15,{.005,.004,.003,.002,.001,-.000,.061,.060,.059}},
            {.30,{.005,.004,.003,.002,.001,.063,.062,.061,.060}}},
        coarse_f={-1.5,-1.25,-1,-.75,-.5,-.25,0,.25,.5,.75,1,1.25,1.5},
        coarse={{-.90,{.006,.004,.003,.001,-.001,-.002,-.004,-.006,-.007,-.009,-.011,-.012,-.014}},
            {-.60,{.007,.006,.004,.002,.001,-.001,-.003,-.004,-.006,-.008,-.009,-.011,.048}},
            {.60,{.013,.011,.009,.008,.006,.068,.066,.064,.064,.064,.063,.062,.061}},
            {.90,{.014,.013,.011,.073,.071,.218,.873,.068,.068,.067,.066,.064,.063}}},
        -- Metres to the hit of a level line from the place's centre at k*22.5 deg from the heading (false: clear).
        lines={{.30,{1.01,1.03,false,false,.76,1.17,false,false,false,false,false,false,false,false,false,false}},
            {.90,{false,false,false,false,2.03,2.30,false,false,false,false,false,false,false,false,false,false}},
            {1.50,{false,false,false,false,2.04,2.32,false,false,false,false,false,false,false,false,false,false}}}}
    local T142={x=549.493,y=200.338,z=1042.332,heading=1.881}
    -- The world at t142's spot is this test's construction from three trials. The ground is the nearest point either
    -- t146's grids or t139's rings and the ground under its rider read ground at (under 0.3 m), so every one of those is
    -- given back exactly and the lip falls half way between a sample on it and one off it. What stands up is fitted, in
    -- t142's frame (a along the heading from the rest spot, b to its +90 side), to where the level lines of t139 (from
    -- the rider's centre) and t146 (from the place) hit: a row of barriers whose face is the line b = 0.546 - 0.7116 a
    -- (those hits lie on it to 0.005 m), 0.40 m deep, a foot 0.210 m high in the 0.04 m before it (t146: +0.218 over 199.316), 0.76 m up in its
    -- first 0.08 m and 0.87 m behind that, ending at 0.68 m along the row (the way's samples ahead of the rider found
    -- no step 0.90 m out in t142, and t146's line at 67.5 deg is clear); a second barrier from 1.58 m along it whose face
    -- is 0.04 m nearer the road, as t139's line at 337.5 deg and t146's at 0 and 22.5 deg hit it; and a truck whose side
    -- is b = 1.29 m from a = -0.026 to 1.2 m, its rear slanting back to b = 1.84 m at a = -0.78 m, 2.064 m high (t142's
    -- place 1.65 m away at +90 deg: 201.388) and 1.527 m at its rear, with a step 1.2 m high 0.056 m out from its side
    -- between a = 0.2 and 0.7 m (t139's line 0.90 m up at 67.5 deg). Rays down meet that height; other rays are marched
    -- in 5 mm steps and hit under it.
    local function t142_world(f)
        local h=T142.heading
        local fx,fz,lx,lz=math.sin(h),math.cos(h),math.cos(h),-math.sin(h)
        local ground={{T139.x,T139.z,T139.ground}}
        for _,grid in {{T146.fine_f,T146.fine},{T146.coarse_f,T146.coarse}} do
            for _,row in grid[2] do for i,v in row[2] do
                if v<.3 then local a,c=grid[1][i],row[1];ground[#ground+1]={T146.x+a*fx+c*lx,T146.z+a*fz+c*lz,T146.ground+v} end
            end end
        end
        for _,ring in T139.rings do for i,v in ring[3] do
            if v<.3 then local x,z=t139_at(ring[1],(i-1)*ring[2]);ground[#ground+1]={x,z,T139.ground+v} end
        end end
        local function profile(d) if d< -.04 then return nil elseif d<0 then return .210 elseif d<.08 then return .76 end return .87 end
        local function standing(x,z)
            local dx,dz=x-T142.x,z-T142.z
            local a,b=dx*fx+dz*fz,dx*lx+dz*lz
            local n,u=.5798*a+.8148*b,.8148*a-.5798*b
            local best=nil
            local function top(v) if v and (not best or v>best) then best=v end end
            if u>=-1.5 and u<=.68 and n-.4449<=.40 then top(profile(n-.4449)) end
            if u>=1.58 and u<=4 and n-.4123<=.60 then top(profile(n-.4123)) end
            local side=a>=-.026 and 1.29 or 1.29+.727*(-.026-a)
            if b>=side and b<=4 and a>=-1.2 and a<=1.2 then top(a>=-.3 and 2.064 or 1.527) end
            if a>=.2 and a<=.7 and b>=1.234 and b<=4 then top(1.2) end
            return best and T139.ground+best
        end
        local function height(x,z)
            local s=standing(x,z);if s then return s end
            local best,bd=0,math.huge
            for _,p in ground do local d=(p[1]-x)^2+(p[2]-z)^2;if d<bd then best,bd=p[3],d end end
            return best
        end
        f.t142_height=height
        f.position=vector.create(T142.x,T142.y,T142.z);f.heading=h;f.casts=0;f.cast_ticks={};f.rays={}
        f.ground_at=height
        f.world=function(from,to)
            f.casts+=1;f.cast_ticks[f.steps]=(f.cast_ticks[f.steps] or 0)+1;f.rays[#f.rays+1]={from=from,to=to,step=f.steps}
            local dx,dy,dz=to.x-from.x,to.y-from.y,to.z-from.z
            if math.abs(dx)<1e-4 and math.abs(dz)<1e-4 then
                local y=height(from.x,from.z)
                if from.y<y then return {status="hit",position=from,fraction=0} end
                if y<to.y then return {status="clear"} end
                return {status="hit",position=vector.create(from.x,y,from.z),fraction=(from.y-y)/(from.y-to.y)}
            end
            local n=math.ceil(math.sqrt(dx*dx+dy*dy+dz*dz)/.005)
            for i=0,n do
                local t=i/n
                local x,y,z=from.x+dx*t,from.y+dy*t,from.z+dz*t
                if y<height(x,z) then return {status="hit",position=vector.create(x,y,z),fraction=t} end
            end
            return {status="clear"}
        end
    end
    case("t142 at t126's spot, on t146's grids: the road 1.05 m away at -45 deg, a kerb's lip under its board, is refused, and the rider is placed on the road at -90 deg",function()
        local w=fixture({two=true});stand_return(w,-50);t142_world(w)
        local h=T142.heading
        local fx,fz,lx,lz=math.sin(h),math.cos(h),math.cos(h),-math.sin(h)
        -- Every sample of t146's grids is given back: its ground exactly, the barrier's two (+0.218, +0.873) within 0.01 m.
        for _,grid in {{T146.fine_f,T146.fine},{T146.coarse_f,T146.coarse}} do
            for _,row in grid[2] do for i,v in row[2] do
                local a,c=grid[1][i],row[1]
                local x,z=T146.x+a*fx+c*lx,T146.z+a*fz+c*lz
                local r=w.world(vector.create(x,T146.ground+3,z),vector.create(x,T146.ground-1,z))
                check(r.status=="hit" and math.abs(r.position.y-(T146.ground+v))<=(v<.3 and 1e-4 or .01),
                    string.format("t146's grid %+.2f along, %+.2f across reads %+.3f: %s",a,c,v,r.position and string.format("%+.4f",r.position.y-T146.ground) or r.status))
            end end
        end
        -- And its level lines from the place, to 0.05 m.
        for _,row in T146.lines do for k,d in row[2] do
            local a=h+math.rad((k-1)*22.5)
            local r=w.world(vector.create(T146.x,T146.ground+row[1],T146.z),vector.create(T146.x+2.4*math.sin(a),T146.ground+row[1],T146.z+2.4*math.cos(a)))
            local got=r.status=="hit" and r.fraction*2.4 or false
            check(d==false and got==false or d~=false and got~=false and math.abs(got-d)<=.05,
                string.format("t146's level line %.2f m up at %.1f deg: %s, scan %s",row[1],(k-1)*22.5,tostring(got),tostring(d)))
        end end
        -- t139's ring points on the ground, exactly, and its level lines 0.30 m up from its rider, to 0.05 m.
        for _,ring in T139.rings do for i,v in ring[3] do if v<.3 then
            local x,z=t139_at(ring[1],(i-1)*ring[2])
            local r=w.world(vector.create(x,T139.ground+3,z),vector.create(x,T139.ground-1,z))
            check(r.status=="hit" and math.abs(r.position.y-(T139.ground+v))<1e-4,string.format("t139's ring %.2f m at %.1f deg reads %+.3f",ring[1],(i-1)*ring[2],v))
        end end end
        for i,d in T139.lines[1][2] do
            local x,z=t139_at(2.4,(i-1)*22.5)
            local r=w.world(vector.create(T139.x,T139.ground+.30,T139.z),vector.create(x,T139.ground+.30,z))
            local got=r.status=="hit" and r.fraction*2.4 or false
            check(d==false and got==false or d~=false and got~=false and math.abs(got-d)<=.05,
                string.format("t139's level line 0.30 m up at %.1f deg: %s, scan %s",(i-1)*22.5,tostring(got),tostring(d)))
        end
        -- The Return at t142's rest spot.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);t142_world(f)
        f.answers={"give"};f.probe_peak=0
        local s=settle(f,6000)
        local q=#f.sent==1 and f.sent[1].at
        check(s.phase=="skateboard" and f.toggles==0 and q and math.abs(q.x-549.8135)<1e-3 and math.abs(q.y-200.269)<1e-3 and math.abs(q.z-1043.332)<1e-3,
            "placed once, with no Y, 1.05 m away at -90 deg, at that place's ground and 0.950 m: "..tostring(s.phase).." "..stand_log(f))
        -- As t142 logged it: the rider, the truck 1.65 m away at +90 deg, seven places on the pavement and eight on the road.
        check(said(f,"Return look: round 549.493,200.338,1042.332 heading 1.881, ground 199.324, 1.014 m under the rider: a rider standing on level ground reads 0.90 to 1.00 m over it, so they stand at about 199.388 (their height less 0.950 m) and not on level ground; no Y here")==1
            and said(f,"Return look: the place 1.65 m away at +90 deg is refused: its ground 201.388 is +2.000 m from where they stand and +2.064 m from the ground under them, neither within 0.08 m.")==1
            and said(f,"Return look: 7 places level with where they stand, 8 with the ground under them; looking at them in that order.")==1,
            "the rider, the truck and the count of places, as t142 logged them: "..stand_log(f))
        check(said(f,"Return look: the place 1.05 m away at +0 deg is refused: something in the way, 0.30 m up on the line.")==1
            and said(f,"Return look: the place 1.65 m away at +0 deg is refused: something in the way, 0.30 m up on the line.")==1,
            "the place ahead, at 1.05 and 1.65 m, is refused by the barrier on the line, as in t142: "..stand_log(f))
        -- The place t142 took: everything 91581423 judged passes (its line, as t142 logged it, is not said), and the
        -- ground under its board steps up the lip.
        check(said(f,"Return look: the place 1.05 m away at -45 deg is refused: the ground under the board is not flat: +0.063 m off its slope between +0.00 and +0.14 m along it, +0.28 m across it, more than 0.03 m.")==1
            and said(f,"a place level with the ground under them at 550.427,200.266,1042.812")==0,
            "the road at -45 deg is refused for the ground under its board: "..stand_log(f))
        check(said(f,"Return look: a place level with the ground under them at 549.813,200.269,1043.332 (1.05 m at -90 deg), its ground 199.319: -0.069 m from where they stand and -0.005 m from the ground under them; sent at its ground and 0.950 m.")==1
            and said(f,"refused")==9,
            "then the road at -90 deg, 1.05 m away: "..stand_log(f))
        check(f.probe_peak<=45,"45 rays a tick at most: "..f.probe_peak)
    end)
    case("t140 and t141 as the game played them on t101's kerb: the place beside it, the pavement at its very edge and the plaza are unchanged",function()
        -- t140 (as t118, t143 and t144): the rider at t101's refused spot, 0.950 m over the road.
        local o=T101.refused
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);t101_plane(f,o.x,o.y,o.z)
        f.answers={"keep","keep","keep","keep","keep"};f.probe_peak=0
        local s=settle(f,1500)
        check(s.phase=="skateboard" and f.toggles==0 and #f.sent==1
            and said(f,"Return look: a level, clear place at 620.700,199.694,1068.931 (1.05 m at +0 deg), its ground 198.744.")==1
            and said(f,"Return look: placing the rider on the board at 620.700,199.694,1068.931 (1.05 m at +0 deg) heading -0.378; queued.")==1,
            "t140: placed at t101's place ahead, as t140 logged it: "..stand_log(f))
        -- t141's kerb edge: 621.159,199.894,1067.903 heading -0.344, 1.150 m over the road (t141's own look).
        local g=fixture({two=true});stand_lines(g);stand_return(g,-50);t101_plane(g,621.159,199.894,1067.903);g.heading=-.344
        g.answers={"keep","keep","keep","keep","keep"};g.probe_peak=0
        local gs=settle(g,1500)
        check(gs.phase=="skateboard" and g.toggles==0 and #g.sent==1
            and said(g,"Return look: 6 places level with where they stand, 10 with the ground under them; looking at them in that order.")==1
            and said(g,"Return look: a place level with where they stand at 622.108,199.894,1067.454 (1.05 m at +135 deg), its ground 198.944: +0.000 m from where they stand and +0.200 m from the ground under them; sent at its ground and 0.950 m.")==1,
            "t141's kerb edge: placed on the pavement at +135 deg, as t141 logged it: "..stand_log(g))
        -- t141's plaza: level, so one Y, as before.
        local p=fixture({two=true});stand_lines(p);stand_return(p,-50);t101_plane(p,621.654,199.894,1066.529)
        p.answers={"give"}
        local ps=settle(p,1500)
        check(ps.phase=="skateboard" and p.toggles==1
            and said(p,"Return look: level ground within 0.60 m of 621.654,199.894,1066.529 heading -0.378, ground 198.944, 0.950 m under the rider; asking for the board with Y.")==1
            and said(p,"refused")==0,"t141's plaza: level ground, one Y: "..stand_log(p))
    end)
    -- The round 5 safety review's group H (its my_cases.lua): in the band beside a kerb, facing +x, the place ahead
    -- (1.35,0) taken, with a bollard 0.15 m square standing h tall r m ahead of the place's centre and 0.15 to 0.30 m to
    -- its -90 deg side, or on the board's own line 0.225 to 0.375 m ahead (H1). Round 5 placed the rider on the board over
    -- it in every row shorter than the spokes' 0.55 m.
    case("a low bollard under the board or the rider's feet refuses the place: the review's group H",function()
        local px=.3+1.05
        local rows={}
        for _,hh in {.30,.50,.54} do for _,r in {.20,.30,.40} do
            rows[#rows+1]={string.format("H bollard %.2f m tall %.2f m ahead",hh,r),{px+r-.075,px+r+.075,-1,hh,.15,.30},true}
        end end
        rows[#rows+1]={"H1 a 0.50 m bollard on the board's line",{px+.225,px+.375,-1,.5,-.075,.075},true}
        -- Past the board's nose, 0.425 m ahead of its centre and more, it is not under it: the place is taken.
        rows[#rows+1]={"H bollard 0.50 m tall 0.50 m ahead",{px+.425,px+.575,-1,.5,.15,.30},false}
        for _,row in rows do
            local f,s=review_return({ground=review_kerb(KERB),boxes={row[2]},x=.3,y=ON_FOOT,heading=math.pi/2})
            local ahead=false
            for _,t in f.sent do if near(t.at.x,px) and near(t.at.z,0) then ahead=true end end
            if row[3] then
                check(not ahead and said(f,"Return look: the place 1.05 m away at +0 deg is refused: the ground under the board is not flat:")==1,
                    row[1]..": the place over it is refused: "..stand_log(f))
            else
                check(ahead and s.phase=="skateboard" and said(f,"refused: the ground under the board")==0,row[1]..": the place ahead is taken: "..stand_log(f))
            end
            check(f.probe_peak<=45,row[1]..": 45 rays a tick at most: "..f.probe_peak)
        end
    end)
    case("the ground under the board: a plane the ring allows passes, a step 0.04 m off it does not, and a lip or a hole anywhere under it is found",function()
        -- The rider facing +z beside a kerb behind them (the ring sees it), the place ahead at 0,1.05. The ground ahead of
        -- the kerb is a plane rising s per metre along z from the rider, so the ring, the way and the centre all pass.
        for _,row in {
            {"a 4 % grade along",function(x,z) return z>-.35 and .04*z or KERB end,"taken"},
            {"a 10 % grade across",function(x,z) return z>-.35 and .10*x or KERB end,"taken"},
            {"a step 0.04 m up 0.20 m ahead of the place, across the board",function(x,z) return z>-.35 and (z>1.25 and .04 or 0) or KERB end,"+0.040 m off its slope between +0.14 and +0.28 m along it"},
            {"a step 0.04 m up along the board, 0.07 m beside its line",function(x,z) return z>-.35 and (x>.07 and .04 or 0) or KERB end,"+0.040 m off its slope between +0.00 and +0.14 m across it"},
            {"a step 0.025 m up 0.20 m ahead",function(x,z) return z>-.35 and (z>1.25 and .025 or 0) or KERB end,"taken"},
            {"a lip 0.06 m, slantwise, under the nose and one side",function(x,z) return z>-.35 and (z-1.05+(x-0)*.7>.30 and .06 or 0) or KERB end,"not flat"},
            {"a hole 0.15 m across and 0.10 m deep under the tail",function(x,z) if z>-.35 then if math.abs(x-.07)<.075 and math.abs(z-1.05+.35)<.075 then return -.10 end return 0 end return KERB end,"not flat"},
        } do
            local f,s=review_return({ground=row[2],y=ON_FOOT})
            local ahead=false
            for _,t in f.sent do if near(t.at.x,0) and near(t.at.z,1.05) then ahead=true end end
            if row[3]=="taken" then
                check(ahead and said(f,"refused: the ground under the board")==0,row[1]..": the place ahead is taken: "..stand_log(f))
            else
                check(not ahead and said(f,"Return look: the place 1.05 m away at +0 deg is refused: the ground under the board is not flat")==1
                    and said(f,row[3])>=1,row[1]..": refused, said so: "..stand_log(f))
            end
        end
        -- No ground under one of the board's points (the ray finds nothing within 0.5 m): refused, said so.
        local f=review_return({ground=function(x,z) if z>-.35 then if math.abs(x-.28)<.02 and math.abs(z-1.47)<.02 then return nil end return 0 end return KERB end,y=ON_FOOT})
        check(said(f,"Return look: the place 1.05 m away at +0 deg is refused: no ground under the board +0.42 m along it, +0.28 m across it.")==1,
            "no ground under the board's corner: "..stand_log(f))
    end)
    -- Round 6, the stall: t142's rider, placed on the board, read state 100 and 0.07 s later state 402 (the game's
    -- stall, the board across a kerb's lip), and in t145 held it 37 s while the Return waited. Here the rider's state
    -- after the look's placement or a Y is set tick by tick: stall_after(f,list) gives the state on each tick from the
    -- first 100, its last entry held, or with once, left to the game after it.
    local function stall_after(f,list,ragdoll,airborne,once)
        local base=f.on_step
        local seen=nil
        f.on_step=function()
            base()
            if f.stock==100 and not seen then seen=0 end
            if seen and not (once and seen>=#list) then
                seen+=1
                local i=math.min(seen,#list)
                if list[i] then f.stock=list[i] end
                if list[i]==402 then f.ragdoll=ragdoll==true;f.airborne=airborne==true else f.ragdoll=false;f.airborne=false end
            end
        end
    end
    local HELD="Return: the rider is on the board, held in a stall (state 402, not ragdolled, not in the air) for "
    case("stall: a rider read in state 402 after the look's placement is on the board, and the Return ends on the skateboard",function()
        local o=T101.refused
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);t101_plane(f,o.x,o.y,o.z)
        f.answers={"keep","keep","keep","keep","keep"};stall_after(f,{100,402})
        local s=settle(f,1500)
        check(s.phase=="skateboard" and f.toggles==0 and #f.sent==1 and said(f,HELD)==1
            and said(f,"Return look: the game is done with the placement; the rider is on the board, held in a stall (state 402), at")==1,
            "placed, then 402: on the board, said so, no Y: "..tostring(s.phase).." "..f.toggles.." "..stand_log(f))
        -- 402 from the arrival's very first read.
        local g=fixture({two=true});stand_lines(g);stand_return(g,-50);t101_plane(g,o.x,o.y,o.z)
        g.answers={"keep","keep","keep","keep","keep"};stall_after(g,{402})
        local gs=settle(g,1500)
        check(gs.phase=="skateboard" and g.toggles==0 and said(g,HELD)==1,"placed into 402: on the board: "..tostring(gs.phase).." "..stand_log(g))
    end)
    case("stall: a rider read in state 402 after a Y is on the board, whether the 402 comes at the Y's answer or after the placement behind it",function()
        -- Level ground, one Y, "give": the switch ends on the board (100) and the Return's measured placement follows.
        -- A stall of two ticks at the give, then 100: the placement waits for it and is sent.
        for _,row in {{"402 after the placement",{100,100,100,100,402},1,1},{"402 at the give",{402},0,1},{"402 for two ticks at the give, then 100",{402,402,100},1,0}} do
            local f=fixture({two=true});stand_lines(f);stand_return(f,-50);t101_plane(f,621.654,199.894,1066.529)
            f.answers={"give"};stall_after(f,row[2])
            local t0=f.now
            local s=settle(f,1500)
            check(s.phase=="skateboard" and f.toggles==1 and said(f,HELD)==row[4] and f.placements==row[3] and f.now-t0<8000,
                row[1]..": on the board after one Y within 8 s (the game done with the placement 600 ms after its send, and the held second), said so: "..tostring(s.phase).." Y "..f.toggles.." placed "..f.placements.." "..(f.now-t0).." ms "..stand_log(f))
            check(said(f,"Return placement skipped: the rider is held in a stall on the board (state 402).")==(row[3]==0 and 1 or 0)
                and (row[3]==0 or row[4]==0 or said(f,"The game is done with the Return placement, off its target")==1),
                row[1]..": the placement behind the Y skipped only when the stall came first: "..stand_log(f))
        end
    end)
    case("stall: 402 for a tick or two, then 100 or 504, goes on as either; 402 ragdolled or in the air is not on the board",function()
        local o=T101.refused
        -- Then 100: on the board, not told as a stall.
        local f=fixture({two=true});stand_lines(f);stand_return(f,-50);t101_plane(f,o.x,o.y,o.z)
        f.answers={"keep","keep","keep","keep","keep"};stall_after(f,{100,402,402,100})
        local s=settle(f,1500)
        check(s.phase=="skateboard" and f.toggles==0 and said(f,HELD)==0
            and said(f,"Return look: the game is done with the placement; the rider is on the board at")==1,
            "402 then 100: on the board as 100: "..tostring(s.phase).." "..stand_log(f))
        -- Then 504: on foot, so the Return asks for the board with Y, and the Y gives it.
        local g=fixture({two=true});stand_lines(g);stand_return(g,-50);t101_plane(g,o.x,o.y,o.z)
        g.answers={"give"};stall_after(g,{100,402,504},false,false,true)
        local gs=settle(g,1500)
        check(gs.phase=="skateboard" and g.toggles==1 and said(g,HELD)==0
            and said(g,"Return look: the game is done with the placement; the rider is on foot at")==1,
            "402 then 504: on foot, one Y, on the board: "..tostring(gs.phase).." Y "..g.toggles.." "..stand_log(g))
        -- 402 for 0.08 s (five ticks, past settle_samples but short of settle_ms), then 100: not told as a stall.
        local k=fixture({two=true});stand_lines(k);stand_return(k,-50);t101_plane(k,o.x,o.y,o.z)
        k.answers={"keep","keep","keep","keep","keep"};stall_after(k,{100,402,402,402,402,402,100})
        local ks=settle(k,1500)
        check(ks.phase=="skateboard" and k.toggles==0 and said(k,HELD)==0,"402 for 0.08 s then 100: on the board as 100: "..tostring(ks.phase).." "..stand_log(k))
        -- 402 with the rider ragdolled, or in the air: the Return waits, as for any rider neither on the board nor on
        -- foot, after the look's placement and after a Y and the placement behind it.
        for _,row in {{"ragdolled",true,false},{"in the air",false,true}} do
            local h=fixture({two=true});stand_lines(h);stand_return(h,-50);t101_plane(h,o.x,o.y,o.z)
            h.answers={"keep","keep","keep","keep","keep"};stall_after(h,{100,402},row[2],row[3])
            local hs=settle(h,120)
            check(hs.phase=="returning" and h.toggles==0 and said(h,HELD)==0 and said(h,"held in a stall")==0,
                "402 "..row[1]..": not on the board, the Return waits: "..tostring(hs.phase).." "..stand_log(h))
            local y=fixture({two=true});stand_lines(y);stand_return(y,-50);t101_plane(y,621.654,199.894,1066.529)
            y.answers={"give"};stall_after(y,{100,100,100,100,402},row[2],row[3])
            local ys=settle(y,180)
            check(ys.phase=="returning" and y.toggles==1 and said(y,HELD)==0,
                "402 "..row[1].." after a Y: not on the board, the Return waits: "..tostring(ys.phase).." "..stand_log(y))
            -- A Return with no measured placement: the stall is read as soon as the Y's switch has ended.
            local n=fixture({two=true});stand_lines(n);stand_return(n,-50,nil,nil,nil,true);t101_plane(n,621.654,199.894,1066.529)
            n.answers={"give"};stall_after(n,{402},row[2],row[3])
            local ns=settle(n,120)
            check(ns.phase=="returning" and n.toggles==1 and said(n,HELD)==0,
                "402 "..row[1].." after a Y with no placement behind it: the Return waits: "..tostring(ns.phase).." "..stand_log(n))
        end
        -- With no placement behind the Y: 402 for 0.08 s then 100 is not told as a stall, and 402 held is.
        for _,row in {{{402,402,402,402,402,100},0},{{402},1}} do
            local n=fixture({two=true});stand_lines(n);stand_return(n,-50,nil,nil,nil,true);t101_plane(n,621.654,199.894,1066.529)
            n.answers={"give"};stall_after(n,row[1])
            local ns=settle(n,600)
            check(ns.phase=="skateboard" and n.toggles==1 and said(n,HELD)==row[2],
                "no placement, "..#row[1].." states after the give: on the board, told as a stall "..row[2].." times: "..tostring(ns.phase).." "..stand_log(n))
        end
    end)
    case("the search's first tick can refuse every centre: no further ray, five Ys, the old stop, and the HUD says what helps",function()
        -- In the band, the ground 0.30 m up from 0.80 m round the rider and behind them: the ring is raised behind, and
        -- each of the eight centres 1.05 m away is 0.30 m from the ground under the rider.
        local f,s=review_return({ground=function(x,z) if x*x+z*z<.64 and z> -.35 then return 0 end return .30 end,y=ON_FOOT})
        check(s.phase=="blocked" and #f.sent==0 and f.toggles==5 and s.detail=="Stock transition ended without an observed skateboard.",
            "no place: five Ys and the old stop: "..tostring(s.phase).." "..f.toggles.." "..#f.sent..": "..stand_log(f))
        check(said(f,"is refused: its ground 0.300 is +0.300 m from the ground under the rider.")==8
            and said(f,"Return look: no level, clear place 1.05 m away; asking for the board with Y.")==1
            and said(f,"Return look, after")==0,"eight centres refused, then the Y: "..stand_log(f))
        local last=0
        for _,r in f.rays do last=math.max(last,r.step) end
        check(#f.rays==12+1+8 and f.cast_ticks[last]==12+1+8,"the ring, the ray under the rider and the eight centres on one tick, and no ray after it: "
            ..#f.rays.." "..tostring(f.cast_ticks[last]))
        check(f.entry:help_line()==NO_BOARD_LB,"the HUD: "..tostring(f.entry:help_line()))
    end)
    case("in the band a place's ground 0.08 m from the ground under the rider is level with it, and 0.085 m is not",function()
        -- A kerb behind the rider (so the ring is not level) and a slab ahead from 0.40 m, h high; the place ahead
        -- (0, 1.05) and its ring and board are on it.
        for _,row in {{.08,true},{.085,false}} do
            local h=row[1]
            local f,s=review_return({ground=function(x,z) if z< -.35 then return KERB end;if z>.40 then return h end;return 0 end,y=ON_FOOT})
            local ahead=false
            for _,t in f.sent do if near(t.at.x,0) and near(t.at.z,1.05) then ahead=true end end
            if row[2] then
                check(ahead and s.phase=="skateboard" and math.abs(f.sent[1].at.y-(h+ON_FOOT))<1e-6
                    and said(f,"Return look: a level, clear place at 0.000,1.030,1.050 (1.05 m at +0 deg), its ground 0.080.")==1,
                    "0.080 m: the place ahead is taken: "..stand_log(f))
            else
                check(not ahead and said(f,"Return look: the place 1.05 m away at +0 deg is refused: its ground 0.085 is +0.085 m from the ground under the rider.")==1,
                    "0.085 m: the place ahead is refused, said so: "..stand_log(f))
            end
        end
    end)
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false,gameplay=false}
end
return Tests
