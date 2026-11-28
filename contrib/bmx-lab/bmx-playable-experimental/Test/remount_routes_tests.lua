-- Every way a player found to lose the next ride after a fall: each ends riding again in the same launch.
-- Constructed services through the real Entry, facade, Core, Equipment and Source (remount_chain_fixture.lua).
local Chain=require("./remount_chain_fixture")
local T={}
local busy={stepping_off=true,preparing=true,surveying=true,awaiting_mount=true,mounting=true}
local function riding(w,from) local s=w.entry:status();return s.phase=="riding" and s.attempts_used>from end
-- What a player does: stands on the board, presses Mount, waits, and tries again a few times.
local function player_remounts(w,start)
    local from=start or w.entry:status().attempts_used
    for _=1,4 do
        if riding(w,from) then break end
        if not busy[w.entry:status().phase] then
            if w.stock~=100 then w.stock=100 end
            w.tick(70)
            w.entry:mount()
        end
        for _=1,1300 do w.tick();if riding(w,from) then break end end
    end
    return riding(w,from)
end
local function start(options)
    local w=Chain.new(options)
    w.mount_and_ride();w.ride_ms(500)
    return w
end
-- The SDK's create, with the real Spawn in the chain. One that can reuse is asked to every time, allocates the first
-- body and then re-activates the parked one, under a new handle each time.
local function reusing_sdk(w,...)
    local n,definition,options=select("#",...),...
    assert(n==2 and type(definition)=="table" and type(options)=="table" and options.reuse==true,
        "Spawn asks the SDK to reuse its parked bike")
    if w.body==nil then return newproxy(),nil,"allocated","none_parked" end
    return newproxy(),nil,"reused"
end
-- An older SDK ignores the option and returns the body alone.
local function older_sdk() return newproxy() end
local function refusing_sdk(why) return function() return nil,why end end
-- A reusing SDK that refuses the creates numbered `first` through `last`, with `why` (body_reuse_pending by default):
-- a parked bike still settling, or an SDK not ready yet.
local function refusing_from(first,last,why)
    return function(w,...)
        local at=#w.creates+1
        if at>=first and at<=last then return nil,why or "body_reuse_pending" end
        return reusing_sdk(w,...)
    end
end
local function refusing_once(at,why) return refusing_from(at,at,why) end
-- Ticks until the refused create has been cleaned up and the Entry has settled on or off the board.
local function until_refusal_settled(w)
    for _=1,4000 do
        w.tick()
        local p,core=w.entry:status().phase,w.manager:status()
        if core.spawn and core.spawn.creation_refusal and (p=="spent" or p=="skateboard" or p=="blocked") then break end
    end
end
-- What the Entry told the rider, from its log.
local function told(lines,message)
    for _,line in ipairs(lines) do if line=="[BMX] "..message then return true end end
    return false
end
-- Whether the Entry logged a ride's end with Core's reason why, whole, followed by the frame clock's part
-- (bmx_playable_entry.lua frame.line).
local function ride_ended(lines,why)
    local head="[BMX] Ride ended: "..why.." | frame gap="
    for _,line in ipairs(lines) do if string.sub(line,1,#head)==head then return true end end
    return false
end
-- How many times the Entry told the rider that.
local function times_told(lines,message)
    local n=0
    for _,line in ipairs(lines) do if line=="[BMX] "..message then n+=1 end end
    return n
end
-- Every create asked for reuse with the definition alone beside it.
local function asked_reuse(w)
    for _,c in ipairs(w.creates) do
        if c.args.n~=2 or type(c.args[2])~="table" or c.args[2].reuse~=true then return false end
    end
    return #w.creates>0
end
-- Falls with the automatic remount, from the mount after `from` through mount `to`.
local function falls(w,from,to,check)
    for used=from,to-1 do
        w.tilt_stop(59.7)
        for _=1,3000 do w.tick();if riding(w,used) then break end end
        check(riding(w,used),"the fall after mount "..used.." gets back on")
        w.ride_ms(500)
    end
end
local function obstacle(w)
    w.R.world.probe=function(from,to)
        if from.y-to.y>1 then return {status="hit",position=vector.create(from.x,0,from.z)} end
        return {status="hit",position=vector.create(from.x,from.y,from.z)}
    end
end
local function steep(w)
    w.R.world.probe=function(from,to)
        if from.y-to.y>1 then return {status="hit",position=vector.create(from.x,from.x*.5,from.z)} end
        return {status="clear"}
    end
end
local function until_refused(w)
    for _=1,1500 do w.tick();local p=w.entry:status().phase;if p=="blocked" or p=="preflight_refused" then break end end
end
-- Flat still ground under the bike for an explicit Return to measure, and a rider that goes where it is placed.
-- The ground is half a metre below the ray's start, or at floor_y when that is given.
local function measured(w,floor_y)
    local P=w.R.world.physics
    local base=P.probe_batch
    P.probe_batch=function(body,epoch,rays,settings)
        if #rays~=4 then return base(body,epoch,rays,settings) end
        local from=rays[1].from
        local y=floor_y or from.y-.5
        local batch={status="available",epoch=epoch,native_casts=4,budget_exhausted=false,local_actor_excluded=false,
            owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true,rays={}}
        batch.rays[1]={status="hit",fraction=(from.y-y)/(from.y-rays[1].to.y),position=vector.create(from.x,y,from.z),normal_available=true,
            normal=vector.create(0,1,0),motion="measured",surface_velocity_available=true,surface_velocity=vector.create(0,0,0)}
        for i=2,4 do batch.rays[i]={status="clear"} end
        return batch
    end
    local position,heading=vector.create(0,.5,0),0
    w.placed=0
    w.R.skater.teleport=function(p,h) position,heading=p,h;w.placed+=1;return true end
    w.R.skater.get=function() return {airborne=w.airborne,position=position,heading=heading} end
end
-- An explicit Return with a control held: from the Return until `before` ms later, and again from when its switch
-- arms until `after` ms later. As in the SDK, a press asked for while the controller is held is never published.
local function held_return(before,after)
    local w=start({real_ride=true});measured(w)
    local accepted=w.entry:return_to_skateboard()
    w.plan=accepted and w.entry:status().return_position~=nil
    local from=w.now
    w.pad.buttons.rb=before>0
    w.on_tick=function()
        local armed=w.T and w.T.gear_requested==true
        if armed and not w.armed_at then w.armed_at=w.now end
        if not w.armed_at and w.now-from>=before then w.pad.buttons.rb=false end
        if not w.held_at and armed and w.entry:status().phase=="returning" then w.held_at=w.now;w.pad.buttons.rb=after>0
        elseif w.held_at and not w.let_go_at and w.now-w.held_at>=after then w.let_go_at=w.now;w.pad.buttons.rb=false end
    end
    w.on_pulse=function(p) if w.pad.buttons.rb then p.mode="held" end end
    for _=1,4000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
    w.on_tick=nil;w.on_pulse=nil
    return w
end
function T.run()
    local n,cases=0,0
    local function check(v,why) n+=1;assert(v,why) end
    local function case(body) cases+=1;body() end
    local function switch_times(w,limit)
        local baseline,settling,done
        for _=1,limit or 1000 do
            w.tick()
            local e=w.manager:status().equipment
            if e then
                if e.phase=="baseline" and not baseline then baseline=w.now end
                if e.phase=="settling" and not settling then settling=w.now end
                if e.phase=="done" and baseline and not done then done=w.now;return baseline,settling,done,e end
            end
        end
        return baseline,settling,done,w.manager:status().equipment
    end
    case(function() -- A rolling board keeps the long baseline and the 2.5 s standing step-off.
        local w=start();check(w.entry:return_to_skateboard(),"setup Return accepted")
        for _=1,1000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
        check(w.entry:status().phase=="skateboard","setup reaches the board")
        w.speed=.5
        local before=w.pulse_n
        check(w.entry:mount(),"rolling-board Mount accepted")
        local baseline,settling,done,e=switch_times(w)
        check(baseline and w.pulses[before+1] and w.pulses[before+1].at>=baseline+600,
            "rolling-board step-off Y waits at least 600 ms after switch arm")
        check(settling and done and done-settling>=2500 and e.outcome=="target_observed" and e.baseline_wait=="long",
            "moving 504 rider holds the standing settle for 2.5 s")
    end)
    case(function() -- A later ride keeps its own waits: a rider read moving as it prepares starts no wait for rest.
        -- The first ride's wait (bmx_playable_entry.lua rest_step, after t742) returns at once on later cycles, whose
        -- step-off already waits for a still rider and whose refusals first_ride_retry does not take.
        local lines={}
        local w=start({log=function(line) lines[#lines+1]=line end})
        check(w.entry:return_to_skateboard(),"setup Return accepted")
        for _=1,1000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
        w.speed=.5
        check(w.entry:mount(),"later Mount accepted")
        local preparing=0
        for _=1,3000 do
            w.tick();local p=w.entry:status().phase
            if p=="preparing" then preparing+=1 end
            if p=="riding" or p=="blocked" or p=="preflight_refused" then break end
        end
        local waits=0
        for _,line in ipairs(lines) do if string.find(line,"Mount waits",1,true) then waits+=1 end end
        check(w.entry:status().phase=="riding" and w.entry:status().attempts_used==2,"the later ride rides: "..w.entry:status().phase)
        check(preparing<=2 and waits==0,"its preparation takes no wait for rest: "..preparing.." ticks, "..waits.." waits")
    end)
    case(function() -- Return can end its settle on a moving board without a speed rule.
        local w=start({real_ride=true});measured(w);w.speed=.5
        check(w.entry:return_to_skateboard(),"moving Return accepted")
        local let_go,before=w.now,w.pulse_n
        local baseline,settling,done,e=switch_times(w)
        check(baseline and w.pulses[before+1] and w.pulses[before+1].at>=let_go+600 and e.baseline_wait=="long",
            "moving Return's Y waits at least 600 ms after let-go")
        check(settling and done and done-settling>=500 and done-settling<600 and e.outcome=="target_observed",
            "moving Return settles at the 500 ms standing bound")
    end)
    case(function() -- Vertical motion alone keeps the Return baseline long.
        for _,v in {2,-2} do
            local w=start({real_ride=true});measured(w);w.speed=0;w.vertical=v
            check(w.entry:return_to_skateboard(),"vertical-motion Return accepted")
            local let_go,before=w.now,w.pulse_n
            local baseline,settling,done,e=switch_times(w)
            check(baseline and w.pulses[before+1] and w.pulses[before+1].at>=let_go+600 and e.baseline_wait=="long",
                "vertical motion keeps the 600 ms Return baseline")
            check(settling and done and e.outcome=="target_observed","vertical-motion Return reaches the board")
        end
    end)
    case(function() -- Beside a wall: the survey for the automatic remount finds something in the way.
        local w=start();local open=w.R.world.probe;obstacle(w);w.tilt_stop(59.7)
        until_refused(w)
        check(w.entry:status().phase=="preflight_refused","an obstacle is somewhere to move away from")
        w.R.world.probe=open;w.tick(100)
        check(player_remounts(w),"a Mount in the clear rides")
    end)
    case(function() -- On a hill, then rides the board somewhere flat.
        local w=start();local open=w.R.world.probe;steep(w);w.tilt_stop(59.7)
        until_refused(w)
        w.stock=100;w.tick(300);w.R.world.probe=open
        check(player_remounts(w),"a Mount from the board on flat ground rides")
    end)
    case(function() -- On a hill, then a long walk to flat ground.
        local w=start();local open=w.R.world.probe;steep(w);w.tilt_stop(59.7)
        until_refused(w)
        w.tick(math.ceil(70000/16));w.R.world.probe=open
        w.entry:mount();w.tick(100)
        check(player_remounts(w),"the step-off's time limit costs no ride")
    end)
    case(function() -- On a hill, then a long walk: the late Mount itself rides, with no new step-off (reuse6 in game).
        local w=start();local open=w.R.world.probe;steep(w);w.tilt_stop(59.7)
        until_refused(w)
        local s=w.entry:status()
        check(s.phase=="preflight_refused" and s.attempts_used>=2,"the later cycle's survey refuses the hill")
        local from=s.attempts_used
        w.tick(math.ceil(74000/16));w.R.world.probe=open
        check(w.stock==504,"still on foot after the walk")
        w.clock_offset=.25 -- the press reads a fractional game time, which the runtime only takes as whole ms
        check(w.entry:mount(),"a Mount 74 s after the step-off is a terrain retry: "..tostring(w.entry:status().detail))
        check(w.entry:status().phase=="preparing","the retry surveys again rather than block")
        for _=1,1500 do w.tick();local p=w.entry:status().phase;if p=="riding" or p=="blocked" then break end end
        s=w.entry:status()
        check(s.phase=="riding" and s.attempts_used==from,
            "the retry rides with its own 60 s, in the same cycle: "..tostring(s.phase).." "..tostring(s.detail))
    end)
    case(function() -- A native settings menu revokes capture but cannot certify old-stream cleanup.
        local w=start();local handle,sequence=w.handle,w.seq
        local pulse_count=w.pulse_n
        w.game_menu=true;w.pad.left_x=-1
        w.tick(math.ceil(30000/16))
        check(w.capture and w.capture.phase=="releasing" and w.capture.debt and
            w.capture.neutral_releases=="0","settings remain open with release debt beyond every time bound")
        check(w.passive.status=="revoked" and w.passive.reason=="menu_open" and
            not w.passive.source_released and w.passive.capture_reserved,"native menu loss keeps the original source reserved")
        check(w.handle==handle and w.seq==sequence and w.lease_n==1 and w.pulse_n==pulse_count,
            "opening settings starts neither a replacement lease nor a stock pulse")
        w.game_menu=false;w.tick(20)
        check(w.capture and w.capture.debt,"closing settings does not hand back a held control")
        w.pad.left_x=0;w.source_in_flight=true;w.tick(20)
        check(w.capture and w.capture.debt and w.capture.polls_in_flight==1,
            "physical rest alone does not prove the exact callbacks drained")
        w.source_in_flight=false;w.tick(100)
        check(w.capture==nil and w.handle==nil,"the same stream's neutral handback and actual ACKs retire the key")
        check(w.lease_n==1,"cleanup does not resume or reacquire a ride")
    end)
    case(function() -- Insert opened while riding and left open past the cleanup watchdog.
        local w=start();w.interface_open=true;w.capture_hold=true
        w.on_tick=function()
            if w.stop_seen_at and w.capture_hold and w.now-w.stop_seen_at>=25000 then
                w.capture_hold=false;w.interface_open=false
            end
        end
        w.tick(math.ceil(30000/16))
        check(player_remounts(w),"cleanup past its watchdog still finishes")
    end)
    case(function() -- The Return's press went out, then a control stayed held for 20 s.
        local w=start({pulse_mode="stuck_release"});w.tilt_stop(59.7)
        w.on_tick=function()
            if w.pulse and w.pulse.mode=="stuck_release" and w.pulse.pressed and w.now-w.pulse.at>=20000 then
                w.pulse.mode="neutral";w.pulse_mode="neutral"
            end
        end
        w.tick(math.ceil(60000/16))
        check(player_remounts(w),"a pulse's deadline ends the wait, not the watch")
    end)
    case(function() -- First ride, fell, and got on the board by hand before the mod's own switch.
        local w=start();w.tilt_stop(59.7)
        w.pad.left_x=-1
        w.on_tick=function()
            if w.stop_seen_at and not w.boarded and w.stock==504 and w.now-w.stop_seen_at>=1000 then
                w.boarded=true;w.stock=100;w.pad.left_x=0
            end
        end
        w.tick(math.ceil(10000/16));w.on_tick=nil
        check(player_remounts(w),"boarding first costs no ride")
    end)
    case(function() -- A fall during the Y pulse, the session that was reported.
        local w=Chain.new({pulse_mode="held"})
        w.mount_and_ride();w.ride_ms(10600);w.tilt_stop(59.7)
        local opened,undone
        w.on_tick=function()
            if not opened and w.T and w.T.gear_requested then opened=w.now end
            if opened and not undone and w.now-opened>=900 then w.ragdoll=true end
            if opened and not undone and w.now-opened>=2400 then undone=true;w.ragdoll=false end
        end
        w.tick(math.ceil(30000/16));w.on_tick=nil;w.ragdoll=false;w.pulse_mode="neutral"
        check(player_remounts(w),"a fall during the pulse ends that pulse, not the session")
    end)
    case(function() -- The controls let go for a moment as the Return arms its switch, then held again.
        -- The user's log of 2026-11-02: the Return saw the controller at rest once and armed the switch, the
        -- controller was held again before the Y went out, and the SDK let that press expire unpressed.
        local w=start();w.tilt_stop(59.7)
        local arms,was,held,released={},false
        w.on_tick=function()
            local armed=w.T and w.T.gear_requested==true
            if armed and not was then arms[#arms+1]=w.now end;was=armed
            if not held and armed and w.entry:status().phase=="returning" then held=w.now;w.pad.buttons.rb=true
            elseif held and not released and w.now-held>=2000 then released=w.now;w.pad.buttons.rb=false end
        end
        -- As in the SDK, a press asked for while the controller is held is never published.
        w.on_pulse=function(p) if w.pad.buttons.rb then p.mode="held" end end
        for _=1,3000 do w.tick();if riding(w,1) then break end end
        local first,second=w.pulses[1],w.pulses[2]
        check(held and released and first and first.at>=released+300 and first.mode=="neutral",
            "the switch asks for no Y while the control is held, and asks 300 ms after it is let go")
        check(w.pulse_n==2 and riding(w,1),"that one press reaches the board, and the ride goes on")
        check(second and #arms==2 and second.at-arms[2]<=350,"the step-off's switch, the pad at rest, goes 300 ms after it is armed")
    end)
    case(function() -- An explicit Return: let go as it arms its switch about 3 s after the stop, then held 13 s more.
        -- The Y waits for the controller at rest, so the switch matched its target with less of the measured placement's
        -- 20 s left than one queued placement needs, the rider already on the board.
        local w=held_return(3000,13000)
        local stop,s=w.stop_seen_at,w.entry:status()
        check(w.plan and math.abs(w.armed_at-stop-3000)<=250,"the Return measured a placement and armed about 3 s after the stop")
        check(w.pulse_n==1 and w.pulses[1].at>=w.let_go_at+300 and w.now-stop>=20000-5100,
            "one Y, once the control was let go, finishing with too little of the window left to place the rider")
        check(s.phase=="skateboard" and w.stock==100 and w.placed==0 and s.return_position==nil,
            "the Return ends on the board where the rider stands: "..tostring(s.detail))
        check(player_remounts(w),"and the next Mount rides")
    end)
    case(function() -- The same Return let go after 6 s: its placement still fits the window and still runs.
        local w=held_return(3000,6000)
        local s=w.entry:status()
        check(w.plan and w.pulse_n==1 and w.pulses[1].at>=w.let_go_at+300,"one Y, once the control was let go")
        check(s.phase=="skateboard" and w.placed==1 and s.return_position and s.return_position.observed==true,
            "the rider is placed once and seen there: "..tostring(s.detail))
        check(player_remounts(w),"and the next Mount rides")
    end)
    case(function() -- A control held from an explicit Return until 16 s later, so its switch arms late and the Y with it.
        local w=held_return(16000,0)
        local s=w.entry:status()
        check(w.plan and w.armed_at-w.stop_seen_at>=15900 and w.pulse_n==1,"the switch arms once the control is let go")
        check(s.phase=="skateboard" and w.stock==100 and w.placed==0,"the Return ends on the board: "..tostring(s.detail))
    end)
    case(function() -- 12 s in the pause menu right after an explicit Return, when no Y may be sent.
        local w=start({real_ride=true});measured(w)
        check(w.entry:return_to_skateboard() and w.entry:status().return_position~=nil,"the Return measured a placement")
        local from=w.now;w.game_menu=true
        w.on_tick=function() if w.now-from>=12000 then w.game_menu=false end end
        for _=1,4000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
        w.on_tick=nil
        local s=w.entry:status()
        check(s.phase=="skateboard" and w.stock==100 and w.placed==1,"the Return ends on the board after the now-earlier placement: "..tostring(s.detail))
    end)
    case(function() -- The SDK's Try-lock refuses the Follow ACK once.
        local w=Chain.new()
        local real=w.R.world.physics.acknowledge_follow;local refused=false
        w.R.world.physics.acknowledge_follow=function(h)
            if not refused then refused=true;return false,"follow cleanup is incomplete or receipt unavailable" end
            return real(h)
        end
        w.mount_and_ride();w.ride_ms(500);w.tilt_stop(59.7)
        w.tick(math.ceil(60000/16))
        check(refused and player_remounts(w),"a refused ACK is asked again")
    end)
    case(function() -- Ride reports its force ledger unknown at the stop.
        local w=start();w.ride_unknown=true;w.tilt_stop(59.7)
        w.tick(math.ceil(60000/16))
        check(player_remounts(w),"a completed Follow proves the forces are over")
    end)
    case(function() -- Ten crashes in a launch with an SDK that reuses the parked bike: every one gets back on.
        local w=start({create=reusing_sdk})
        falls(w,1,11,check)
        local s=w.entry:status()
        check(s.attempts_used==11 and s.attempt_limit==nil and s.body_reuse==true,"no cap once the SDK says where bodies come from")
        check(#w.creates==11 and asked_reuse(w),"every mount asked for the parked bike")
    end)
    case(function() -- An older SDK that returns the body alone: a crash on the eighth mount brings the board back.
        local w=start({create=older_sdk})
        falls(w,1,8,check)
        w.tilt_stop(59.7)
        for _=1,3000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
        local s=w.entry:status()
        check(s.phase=="skateboard" and w.stock==100,"on the board: "..tostring(s.phase))
        check(s.attempt_limit==8 and s.body_reuse==false and #w.creates==8,"the cap stays at eight")
        local mounted,why=w.entry:mount()
        check(not mounted and why=="All 8 mounts are used: restart the game to ride again.","a ninth Mount says why: "..tostring(why))
    end)
    case(function() -- Twelve Mount and Return cycles in one launch with an SDK that reuses the parked bike.
        local w=start({create=reusing_sdk});measured(w,0) -- The rider goes back where they mounted.
        for used=1,11 do
            check(w.entry:return_to_skateboard(),"Return "..used.." accepted")
            for _=1,3000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
            check(w.entry:status().phase=="skateboard","Return "..used.." reaches the board: "..tostring(w.entry:status().phase))
            check(player_remounts(w,used),"Mount "..(used+1).." rides")
            w.ride_ms(500)
        end
        local s,core=w.entry:status(),w.manager:status()
        check(s.attempts_used==12 and s.attempt_limit==nil,"twelve mounts and no cap")
        check(#w.creates==12 and asked_reuse(w),"every mount asked for the parked bike")
        check(core.spawn.origin=="reused" and core.spawn.reuse_miss==nil,"the twelfth bike is the parked one")
    end)
    case(function() -- The SDK has no body left this launch: a clean refusal, then the board, and the rider is told.
        for _,why in ipairs({"the eight retained body slots are exhausted; native destruction is unproven","body_slots_exhausted"}) do
            local w=Chain.new({create=refusing_sdk(why)})
            check(w.entry:mount(),"Mount accepted")
            until_refusal_settled(w)
            local s,core=w.entry:status(),w.manager:status()
            check(core.spawn.creation_unknown==false and core.spawn.creation_refusal=="restart","no body and nothing to clean up: "..why)
            check(core.cleanup_unknown==false and core.bike_cleanup_complete==true,"cleanup finishes")
            check(s.phase=="spent" and w.stock==100,"back on the board: "..tostring(s.phase).." "..tostring(s.detail))
            local mounted,told_why=w.entry:mount()
            check(not mounted and told_why=="No bike is left this launch: restart the game to ride again.","Mount says why: "..tostring(told_why))
            check(#w.creates==1,"and asks the SDK no more")
        end
    end)
    case(function() -- A world that refuses another body, or a parked bike that could not be re-activated.
        for _,why in ipairs({"body_reactivation_failed","a previous partial allocation in this world prohibits another native allocation",
            "body_allocation_prohibited"}) do
            local w=Chain.new({create=refusing_sdk(why)})
            check(w.entry:mount(),"Mount accepted")
            until_refusal_settled(w)
            local core=w.manager:status()
            check(core.spawn.creation_refusal=="change_level" and core.cleanup_unknown==false,"no body and nothing to clean up: "..why)
            -- Rides do not carry on past a level change in this launch, so only a restart helps.
            local mounted,told_why=w.entry:mount()
            check(not mounted and told_why=="The bike can't be made here: restart the game to ride again.","Mount says why: "..tostring(told_why))
            check(#w.creates==1,"and asks the SDK no more")
        end
    end)
    case(function() -- The SDK is not ready, or the parked bike not settled: a clean refusal, and the next Mount rides.
        for _,why in ipairs({"body_reuse_pending","body_preallocation_unavailable"}) do
            local lines={}
            local w=Chain.new({create=refusing_once(1,why),log=function(line) lines[#lines+1]=line end})
            check(w.entry:mount(),"Mount accepted")
            until_refusal_settled(w)
            local core=w.manager:status()
            check(core.spawn.creation_unknown==false and core.spawn.creation_refusal=="retry" and core.cleanup_unknown==false,
                "no body and nothing to clean up: "..why)
            check(w.entry:status().phase=="skateboard" and w.stock==100,"back on the board: "..tostring(w.entry:status().phase)
                .." "..tostring(w.entry:status().detail))
            check(told(lines,"The bike was not ready: mount again."),"the rider is told to mount again")
            check(player_remounts(w) and #w.creates==2,"and the next Mount rides")
        end
    end)
    case(function() -- Getting back on after a Return before the parked bike has settled: told, and Mount rides it.
        local lines={}
        local w=start({create=refusing_once(2),log=function(line) lines[#lines+1]=line end});measured(w,0)
        check(w.entry:return_to_skateboard(),"Return accepted")
        for _=1,3000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
        check(w.entry:mount(),"Mount 2 accepted")
        until_refusal_settled(w)
        local s=w.entry:status()
        check(s.phase=="skateboard" and #w.creates==2 and told(lines,"The bike was not ready: mount again."),
            "the refused Mount ends on the board and says so: "..tostring(s.phase).." "..tostring(s.detail))
        check(player_remounts(w) and #w.creates==3 and w.manager:status().spawn.origin=="reused","Mount 3 rides the parked bike")
    end)
    case(function() -- Two Mounts in a row before the parked bike has settled: the rider is told each time.
        local lines={}
        local w=start({create=refusing_from(2,3),log=function(line) lines[#lines+1]=line end});measured(w,0)
        check(w.entry:return_to_skateboard(),"Return accepted")
        for _=1,3000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
        for mount=2,3 do
            if mount>2 then w.tick(70) end
            local mounted,why=w.entry:mount()
            check(mounted,"Mount "..mount.." accepted: "..tostring(why))
            until_refusal_settled(w)
            local s=w.entry:status()
            check(s.phase=="skateboard" and #w.creates==mount,"Mount "..mount.." ends on the board: "..tostring(s.phase).." "..tostring(s.detail))
            check(times_told(lines,"The bike was not ready: mount again.")==mount-1,"Mount "..mount.."'s refusal is told: "
                ..times_told(lines,"The bike was not ready: mount again.").." times")
        end
        check(player_remounts(w) and #w.creates==4 and w.manager:status().spawn.origin=="reused","Mount 4 rides the parked bike")
    end)
    case(function() -- The SDK not ready for nine Mounts before the first bike: none of them is a mount used.
        local lines={}
        local w=Chain.new({create=refusing_from(1,9,"body_preallocation_unavailable"),log=function(line) lines[#lines+1]=line end})
        for mount=1,9 do
            if mount>1 then w.tick(70) end
            local mounted,why=w.entry:mount()
            check(mounted,"Mount "..mount.." accepted: "..tostring(why))
            until_refusal_settled(w)
            local s=w.entry:status()
            check(s.phase=="skateboard" and w.stock==100 and #w.creates==mount,
                "Mount "..mount.." is refused and ends on the board: "..tostring(s.phase).." "..tostring(s.detail))
        end
        local s=w.entry:status()
        check(s.attempt_limit==8 and s.body_reuse==nil,"with no body made yet the defensive cap of eight still stands")
        check(times_told(lines,"The bike was not ready: mount again.")==9,"each refusal is told")
        check(player_remounts(w) and #w.creates==10 and w.manager:status().spawn.origin=="allocated","the tenth Mount rides the first bike")
        check(w.entry:status().attempt_limit==nil and w.entry:status().body_reuse==true,"and that body's origin lifts the cap")
    end)
    case(function() -- The automatic remount after a fall refused the same way: back on the board once, and Mount rides.
        local w=start({create=refusing_once(2)})
        w.tilt_stop(59.7)
        until_refusal_settled(w)
        local s=w.entry:status()
        check(s.phase=="skateboard" and #w.creates==2,"the refused remount ends on the board: "..tostring(s.phase).." "..tostring(s.detail))
        w.tick(300)
        check(#w.creates==2 and w.entry:status().phase=="skateboard","and does not ask again by itself")
        check(player_remounts(w) and #w.creates==3,"the next Mount rides")
    end)
    -- Ticks until the Entry rides a mount after `from` or stops, noting each HUD line shown on the way.
    local function until_riding(w,from,limit)
        local shown={}
        for _=1,limit or 4000 do
            w.tick();shown[w.entry:help_line() or "none"]=true
            local p=w.entry:status().phase
            if p=="blocked" or riding(w,from) then break end
        end
        return riding(w,from),shown
    end
    case(function() -- Knocked down mid-ride: the user's beta sessions of 2026-11-02 and 2026-11-04, and loop3 beside an SUV.
        local w=start();w.ragdoll=true
        local stood
        w.on_tick=function()
            if w.stop_seen_at and not stood and w.now-w.stop_seen_at>=8000 then stood=w.now;w.ragdoll=false end
        end
        local rode,shown=until_riding(w,1)
        w.on_tick=nil
        local s=w.entry:status()
        check(s.last_stop=="rider was knocked down","the stop says the rider was knocked down: "..tostring(s.last_stop))
        check(rode and s.attempts_used==2,"and the rider gets back on the bike once they stand: "..tostring(s.phase).." "..tostring(s.detail))
        check(stood and w.pulses[1] and w.pulses[1].at>=stood,"no Y while the rider was down")
        check(shown["Press A to get up."],"while down the HUD says so")
    end)
    case(function() -- A crash that keeps the rider down for over a minute, as beside the SUV in loop3 (2026-11-04).
        for _,down in ipairs({{stock=504,name="on foot, ragdolled"},{stock=300,name="fallen"}}) do
            local w=start();w.tilt_stop(59.7)
            local stood
            w.on_tick=function()
                if not w.stop_seen_at or stood then return end
                if w.now-w.stop_seen_at<65000 then w.ragdoll=true;w.stock=down.stock
                else stood=w.now;w.ragdoll=false;w.stock=504 end
            end
            local rode,shown=until_riding(w,1,8000)
            w.on_tick=nil
            local s=w.entry:status()
            check(rode and s.attempts_used==2,down.name.." 65 s, the rider still gets back on the bike: "..tostring(s.phase).." "..tostring(s.detail))
            check(stood and w.pulses[1] and w.pulses[1].at>=stood,down.name..": no Y while the rider was down")
            check(shown["Press A to get up."] and not shown["That didn't finish. Hold LB and press A to ride again."],
                down.name..": the HUD said why it waited, and never that it gave up")
        end
    end)
    case(function() -- The rider reads off the board as the remount after a crash steps off: the user's crash of 2026-11-02 19:35.
        local w=start();w.tilt_stop(59.7)
        local hit,cleared
        w.on_tick=function()
            if not hit and w.entry:status().phase=="stepping_off" then hit=w.now;w.ragdoll=true end
            if hit and not cleared and w.now-hit>=1100 then cleared=w.now;w.ragdoll=false end
        end
        local rode=until_riding(w,1)
        w.on_tick=nil
        check(hit and cleared and rode and w.entry:status().attempts_used==2,
            "a ragdoll sample in the step-off waits, and the mount still happens: "..tostring(w.entry:status().detail))
        check(w.pulses[2] and w.pulses[2].at>=cleared+300,"the step-off's Y waits a full quiet window after it")
    end)
    -- Ticks to the end of a Return that may give up, noting when each HUD line was first and last shown after `from`.
    local function until_blocked_or_riding(w,limit)
        local first,last={},{}
        for _=1,limit do
            w.tick()
            local h=w.entry:help_line() or "none"
            local at=w.now-(w.stop_seen_at or w.now)
            first[h]=first[h] or at;last[h]=at
            local p=w.entry:status().phase
            if p=="blocked" or riding(w,1) then break end
        end
        return first,last
    end
    local WAITING,LET_GO="Press A to get up.","Going back to the skateboard: let go of the controls."
    case(function() -- Down 10 s after a crash, then standing with the stick held: told to let go, and the 45 s run.
        -- Until 2026-11-04 the last refusal from while the rider was down kept 'Waiting for the rider to get up.' up
        -- and the 45 s stopped, so this Return sat for 3 minutes with the HUD hiding what would unblock it.
        local w=start();w.tilt_stop(59.7)
        local stood
        w.on_tick=function()
            if not w.stop_seen_at or stood then return end
            if w.now-w.stop_seen_at<10000 then w.ragdoll=true
            else stood=w.now-w.stop_seen_at;w.ragdoll=false;w.stock=504;w.pad.left_x=.9 end
        end
        local first,last=until_blocked_or_riding(w,math.ceil(200000/16))
        w.on_tick=nil;w.pad.left_x=0
        local s=w.entry:status()
        check(stood and first[WAITING] and last[WAITING]<stood+100,"the waiting line only while down: "..tostring(last[WAITING]))
        check(first[LET_GO] and first[LET_GO]<=stood+100,"standing with the stick held, the HUD asks to let go")
        local at=w.now-w.stop_seen_at
        check(s.phase=="blocked" and s.detail:find("Return did not finish",1,true) and at>=50000 and at<=57000 and w.pulse_n==0,
            "and the 45 s limit ends it, not the 3-minute cap: "..tostring(at).." ms "..s.phase)
    end)
    case(function() -- Ragdolled 65 s with the stick held all along, then up and let go: still gets back on the bike.
        local w=start();local first_sequence=w.capture.sequence;w.tilt_stop(59.7)
        local stood,debt_seen
        w.on_tick=function()
            if not w.stop_seen_at or stood then return end
            if w.now-w.stop_seen_at<65000 then
                w.ragdoll=true;w.pad.left_x=.9
                if w.now-w.stop_seen_at>5000 and w.capture and w.capture.phase=="releasing" and w.capture.debt then debt_seen=true end
            else stood=w.now;w.ragdoll=false;w.pad.left_x=0 end
        end
        local rode,shown=until_riding(w,1,8000)
        w.on_tick=nil;w.pad.left_x=0
        local s=w.entry:status()
        local source=w.manager:status().source or {}
        check(rode and s.attempts_used==2,"held Return: "..tostring(s.phase).." source="..tostring(source.phase).."/"..tostring(source.reason)
            .." capture="..tostring(w.capture and w.capture.phase).." lease="..tostring(w.passive and w.passive.status))
        check(shown[WAITING] and not shown["That didn't finish. Hold LB and press A to ride again."],
            "the HUD said why it waited, and never that it gave up")
        check(stood and w.pulses[1] and w.pulses[1].at>=stood,"no Y while the rider was down")
        local handback=w.capture_handbacks and w.capture_handbacks[1]
        check(debt_seen and handback and handback.sequence==first_sequence and handback.at>=stood
            and handback.controls_rest and handback.polls_in_flight==0,
            "held capture debt ends only on the original stream's rested, drained handback after65s")
    end)
    case(function() -- An unreadable or non-stock rider pauses the ordinary budget while held capture debt remains.
        for _,kind in ipairs({"unreadable","non-stock"}) do
            local w=start();w.tilt_stop(59.7)
            local telemetry=w.R.skater.telemetry
            local unknown,settled=false,nil
            w.R.skater.telemetry=function()
                if unknown and kind=="unreadable" then return nil end
                return telemetry()
            end
            w.on_tick=function()
                if not w.stop_seen_at or settled then return end
                if w.now-w.stop_seen_at<65000 then
                    unknown=true;w.pad.left_x=.9
                    if kind=="non-stock" then w.stock=403 end
                else settled=w.now;unknown=false;w.stock=504;w.pad.left_x=0 end
            end
            local rode,shown=until_riding(w,1,8000)
            w.on_tick=nil
            check(rode and w.entry:status().attempts_used==2,kind..":65s of unknown stock state does not spend the ordinary45s")
            check(shown["Waiting for the rider to settle."] and not shown[WAITING],kind..": unknown state is not positive fall evidence")
            check(not shown["Your board is sliding along a kerb or ledge. Going back waits for it to stop."]
                and not shown["Your board is held on a kerb or ledge. Press Y to step off it."],kind..": 403 before any Y is not a rider on a kerb")
            check(settled and w.pulses[1] and w.pulses[1].at>=settled,kind..": no stock input before known state and confirmed cleanup")
        end
    end)
    case(function() -- Missing rider observations cannot suspend the independent three-minute Return ceiling.
        local w=start();w.tilt_stop(59.7)
        local telemetry=w.R.skater.telemetry
        w.R.skater.telemetry=function() if w.stop_seen_at then return nil end;return telemetry() end
        w.on_tick=function() if w.stop_seen_at then w.pad.left_x=.9 end end
        local first=until_blocked_or_riding(w,math.ceil(200000/16))
        local s=w.entry:status();local elapsed=w.now-w.stop_seen_at
        check(s.phase=="blocked" and s.detail:find("Return did not finish",1,true) and elapsed>=179000 and elapsed<=181000,
            "unknown state reaches the180s hard bound without burning the ordinary45s: "..tostring(elapsed))
        check(first["Waiting for the rider to settle."] and not first[WAITING],"missing observations never ask for a get-up action")
        check(w.pulse_n==0 and w.capture and w.capture.phase=="releasing" and w.capture.debt and w.handle~=nil,
            "the hard bound sends no stock input and preserves native held-control debt")
    end)
    case(function() -- A level change after the stop: Core refuses every switch, though the rider stands and has let go.
        -- Core's refusal is the same text it gives a rider who is down. Until 2026-11-04 that kept 'Waiting for the rider
        -- to get up.' up and the Return going for 3 minutes; it ends at 45 s, as before 21f2f0a2.
        local w=start();w.tilt_stop(59.7)
        w.on_tick=function() if w.stop_seen_at and w.level~="another" then w.level="another" end end
        local first=until_blocked_or_riding(w,math.ceil(200000/16))
        w.on_tick=nil
        local s=w.entry:status()
        local at=w.now-w.stop_seen_at
        check(s.phase=="blocked" and s.detail:find("Return did not finish",1,true) and at>=43000 and at<=47000,
            "the Return ends at 45 s: "..tostring(at).." ms "..s.phase.." "..tostring(s.detail))
        check(not first[WAITING],"the HUD never says the rider is down")
        check(w.entry:help_line()=="That didn't finish. Hold LB and press A to ride again.",
            "a ride whose Core was made keeps the general blocked line: "..tostring(w.entry:help_line()))
    end)
    case(function() -- The remount after a crash steps off and reads the rider standing on foot: the HUD asks for Y.
        local Y_LINE="Press Y for your skateboard, then let go of the controls."
        local w=start();w.tilt_stop(59.7)
        local hit,boarded
        local first={}
        w.on_tick=function()
            if not hit and w.entry:status().phase=="stepping_off" then hit=w.now;w.stock=504;w.ragdoll=false end
            -- The player presses Y 5 s in.
            if hit and not boarded and w.now-hit>=5000 then boarded=w.now;w.stock=100 end
        end
        for _=1,4000 do
            w.tick()
            if hit then local h=w.entry:help_line() or "none";first[h]=first[h] or w.now-hit end
            if w.entry:status().phase=="blocked" or riding(w,1) then break end
        end
        w.on_tick=nil
        check(hit and first[Y_LINE] and first[Y_LINE]>=1000 and first[Y_LINE]<=1500,
            "standing on foot for a second, the HUD asks for Y: "..tostring(first[Y_LINE]))
        check(boarded and riding(w,1) and w.entry:status().attempts_used==2,
            "Y pressed, the step-off goes on and the rider gets back on the bike: "..tostring(w.entry:status().detail))
        -- One 200 ms read on foot, then the board again: no Y line, and the remount goes on.
        local v=start();v.tilt_stop(59.7)
        local seen,back
        local shown=false
        v.on_tick=function()
            if not seen and v.entry:status().phase=="stepping_off" then seen=v.now;v.stock=504 end
            if seen and not back and v.now-seen>=200 then back=v.now;v.stock=100 end
        end
        for _=1,4000 do
            v.tick();shown=shown or v.entry:help_line()==Y_LINE
            if v.entry:status().phase=="blocked" or riding(v,1) then break end
        end
        v.on_tick=nil
        check(back and not shown and riding(v,1),"a short read on foot never asks for Y: "..tostring(v.entry:status().detail))
    end)
    case(function() -- The game loses focus mid-ride: the same readiness stop as before, and a plain Return to the board.
        local w=start();w.focused=false
        w.on_tick=function() if w.stop_seen_at and w.now-w.stop_seen_at>=5000 then w.focused=true end end
        for _=1,4000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
        w.on_tick=nil
        local s=w.entry:status()
        check(s.last_stop=="fresh sampled upright/focus/context/fall readiness lost" and s.fall_reason==nil,
            "the stop keeps its old text and is not a fall: "..tostring(s.last_stop))
        check(s.phase=="skateboard" and w.stock==100 and s.attempts_used==1 and not s.recovery_pending,
            "the Return ends on the board: "..tostring(s.phase).." "..tostring(s.detail))
        w.tick(300)
        check(w.entry:status().phase=="skateboard" and w.entry:status().attempts_used==1,"and does not get back on the bike by itself")
    end)
    case(function() -- F8 where Core cannot measure where to put the rider: Core stops the bike anyway, and the Return goes on.
        local w=start()
        check(w.entry:return_to_skateboard(),"the Return is accepted")
        local s,core=w.entry:status(),w.manager:status()
        check(s.phase=="returning" and s.return_position==nil and core.stop_latched and type(core.return_capture_issue)=="string",
            "Core stopped the bike and measured nothing: "..tostring(core.return_capture_issue))
        for _=1,3000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
        check(w.entry:status().phase=="skateboard" and w.stock==100 and w.pulse_n==1,
            "one Y after cleanup reaches the board: "..tostring(w.entry:status().detail))
        check(player_remounts(w),"and the next Mount rides")
    end)
    -- Ticks until Core latches a stop, then until the Entry has gone back to the board or settled elsewhere.
    local function until_settled(w)
        for _=1,1000 do if w.manager:status().stop_latched then break end;w.tick() end
        for _=1,4000 do local p=w.entry:status().phase;if p=="skateboard" or p=="spent" or p=="blocked" then break end;w.tick() end
    end
    local REFUSED="capture refusal, exception or malformed result (refused: "
    case(function() -- One authority_lost capture refusal, as at loop10's fourth Mount (2026-11-05 00:55): asked again, and rides.
        local w=Chain.new({create=reusing_sdk})
        w.on_capture=function(n) if n==1 then return {false,"authority_lost",n=2} end end
        check(w.entry:mount(),"Mount accepted")
        local reached,why=w.until_phase("riding")
        check(reached,"the Source asks again on its next observation and rides: "..tostring(why))
        w.ride_ms(500)
        local core=w.manager:status()
        check(core.phase=="following" and not core.stop_latched and core.source.phase=="capturing"
            and core.last_source_step and core.last_source_step.input_ok==true,
            "riding on the captured input: "..tostring(core.phase).." "..tostring(core.stop_reason))
        check(w.capture_calls==2 and w.captures_admitted==1 and core.capture_attempted==true,"one admitted capture: "..w.capture_calls)
        check(core.capture_refusals==1 and core.capture_refusal=="authority_lost","the refusal is kept for the log")
        -- The same at the fourth Mount, a remount after a fall with the parked bike.
        local v=start({create=reusing_sdk})
        falls(v,1,3,check)
        v.on_capture=function(n) if n==4 then return {false,"authority_lost",n=2} end end
        v.tilt_stop(59.7)
        for _=1,3000 do v.tick();if riding(v,3) then break end end
        check(riding(v,3) and v.capture_calls==5 and v.captures_admitted==4,"the fourth Mount rides: "..tostring(v.entry:status().phase)
            .." "..tostring(v.manager:status().stop_reason))
        check(v.manager:status().capture_refusals==1 and not v.manager:status().stop_latched,"after one refusal")
    end)
    case(function() -- Loop10's shape: three rides and Returns, then a fourth Mount the SDK refuses past the bound.
        local lines={}
        local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end});measured(w,0)
        for used=1,3 do
            check(w.entry:return_to_skateboard(),"Return "..used.." accepted")
            for _=1,3000 do w.tick();if w.entry:status().phase=="skateboard" then break end end
            check(w.entry:status().phase=="skateboard","Return "..used.." reaches the board: "..tostring(w.entry:status().phase))
            if used<3 then check(player_remounts(w,used),"Mount "..(used+1).." rides");w.ride_ms(500) end
        end
        w.on_capture=function() return {false,"authority_lost",n=2} end
        w.tick(70)
        check(w.entry:mount(),"Mount 4 accepted")
        until_settled(w)
        local core,s=w.manager:status(),w.entry:status()
        check(core.stop_reason==REFUSED.."authority_lost)","the stop keeps the text trials grep: "..tostring(core.stop_reason))
        check(ride_ended(lines,REFUSED.."authority_lost)"),"and the log says so")
        check(s.phase=="skateboard" and w.stock==100,"back on the board, not spent: "..tostring(s.phase).." "..tostring(s.detail))
        check(w.manager:can_prepare_next_mount()==true,"a clean successor is available")
        check(core.capture_attempted==false,"a refused capture reserved nothing")
        check(w.capture_calls==12 and w.captures_admitted==3 and core.capture_refusals==9 and core.capture_refusal=="authority_lost",
            "nine refusals and no capture: "..w.capture_calls)
        w.on_capture=nil
        check(player_remounts(w,4) and w.captures_admitted==4,"and Mount 5 rides")
        -- Eight retryable refusals are each asked again, and the ninth capture rides.
        for _,why in ipairs({"authority_lost","busy","source_stale"}) do
            local v=Chain.new({create=reusing_sdk})
            v.on_capture=function(n) if n<=8 then return {false,why,n=2} end end
            check(v.entry:mount(),"Mount accepted")
            local reached,detail=v.until_phase("riding")
            check(reached and v.capture_calls==9 and v.captures_admitted==1,"eight "..why.." refusals, then rides: "..tostring(detail))
            check(v.manager:status().capture_refusals==8 and not v.manager:status().stop_latched,"no stop within the bound")
        end
    end)
    case(function() -- A refusal the SDK does not expect retried stops the ride at once, and the next Mount still rides.
        for _,answer in ipairs({{false,"menu_open",n=2},{false,n=1}}) do
            local reason=answer[2] or "no reason given"
            local w=Chain.new({create=reusing_sdk})
            w.on_capture=function() return answer end
            check(w.entry:mount(),"Mount accepted")
            until_settled(w)
            local core,s=w.manager:status(),w.entry:status()
            check(core.stop_reason==REFUSED..reason..")" and w.capture_calls==1,"stopped at the first refusal: "..tostring(core.stop_reason))
            check(s.phase=="skateboard" and w.stock==100,"back on the board, not spent: "..tostring(s.phase).." "..tostring(s.detail))
            check(core.capture_attempted==false and core.capture_refusals==1 and core.capture_refusal==reason,"which reserved nothing")
            w.on_capture=nil
            check(player_remounts(w) and w.captures_admitted==1,"and the next Mount rides")
        end
    end)
    case(function() -- A capture asked for inside another's callback, or after one was admitted, still stops the ride.
        local w=Chain.new()
        local inner
        w.on_capture=function(n,h,issued) if n==1 then inner=table.pack(w.source_api.lease_capture(h,issued)) end end
        check(w.entry:mount(),"Mount accepted")
        for _=1,400 do w.tick();if w.manager and w.manager:status().stop_latched then break end end
        local core=w.manager:status()
        check(inner and inner[1]==false and inner[2]=="one-shot capture only","the reentrant capture is refused")
        check(core.stop_reason=="second or cancelled capture attempt refused" and w.capture_calls==1 and w.captures_admitted==1,
            "and stops the ride without reaching the SDK: "..tostring(core.stop_reason))
        local v=start()
        local again=table.pack(v.source_api.lease_capture(v.handle,{epoch=newproxy()}))
        local c=v.manager:status()
        check(again[1]==false and again[2]=="one-shot capture only" and c.stop_reason=="second or cancelled capture attempt refused",
            "a second capture after one was admitted is refused: "..tostring(c.stop_reason))
        check(v.capture_calls==1 and v.captures_admitted==1,"and never reaches the SDK")
    end)
    case(function() -- A capture whose outcome is unknown, raised or malformed, still spends the chain.
        for _,answer in ipairs({"raise","malformed"}) do
            -- admitted: the SDK took the capture and its answer was lost, so the Source's cleanup can see it end. Without
            -- it nothing was taken, but nothing can show that either, so the cleanup stays retained.
            for _,admitted in ipairs({true,false}) do
                local w=Chain.new({create=reusing_sdk})
                w.on_capture=function(_,h,issued)
                    if admitted then assert(w.admit_capture(h,issued)) end
                    if answer=="raise" then error("constructed capture fault",0) end
                    return {"admitted",n=1}
                end
                check(w.entry:mount(),"Mount accepted")
                until_settled(w)
                local core,s=w.manager:status(),w.entry:status()
                local why=answer=="raise" and "exception: constructed capture fault" or "malformed result: string/2"
                check(core.stop_reason=="capture refusal, exception or malformed result ("..why..")","the same stop: "..tostring(core.stop_reason))
                check(core.capture_attempted==true and (core.capture_refusals or 0)==0,"an unknown capture spends the cycle's one")
                check(w.manager:can_prepare_next_mount()~=true,"no clean successor: "..tostring(s.phase))
                -- With its cleanup seen through, the rider is back on the board and the chain is spent, as before.
                check(not admitted or s.phase=="spent" and w.stock==100 and core.bike_cleanup_complete==true,
                    "spent on the board: "..tostring(s.phase).." "..tostring(s.detail))
                local mounted,told_why=w.entry:mount()
                check(not mounted and (not admitted or told_why=="The bike is stuck: restart the game to ride again."),
                    "the next Mount is refused: "..tostring(told_why))
                for _=1,600 do w.tick() end
                check(w.capture_calls==1 and w.captures_admitted==(admitted and 1 or 0),"and asks the SDK no more")
            end
        end
    end)
    case(function() -- The automatic remount after a fall refused for its input: back on the board once, not remounting for ever.
        -- The fall belongs to the ride that fell. Carried into the remount's stop it read as a second fall, and the mod
        -- got back on by itself again after every refusal (the capture-retry review, 2026-11-05).
        for _,variant in ipairs({"capture","lease"}) do
            local lines={}
            local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
            local base_lease,leases_refused=w.R.input.lease,0
            if variant=="capture" then w.on_capture=function(n) if n>=2 then return {false,"authority_lost",n=2} end end
            else w.R.input.lease=function() leases_refused+=1;return nil,"busy" end end
            w.tilt_stop(59.7)
            local back,mounts={},{}
            for _=1,9000 do
                w.tick()
                local s=w.entry:status()
                mounts[s.attempts_used]=true
                if s.phase=="skateboard" and s.attempts_used==2 and w.manager:status().stop_latched then back[#back+1]=w.now;break end
            end
            for _=1,1500 do w.tick() end
            local s,core=w.entry:status(),w.manager:status()
            check(#back==1 and s.phase=="skateboard" and w.stock==100,
                variant..": the refused remount ends on the board: "..tostring(s.phase).." "..tostring(s.detail))
            -- Core asks for the lease and the capture before the body, so the refused remount makes no bike.
            check(s.attempts_used==2 and not mounts[3] and #w.creates==1,variant..": and does not mount again by itself: "
                ..s.attempts_used.." mounts, "..#w.creates.." creates")
            check(s.fall_reason==nil and s.recovery_pending==false,variant..": the remount's stop is not a fall: "..tostring(s.fall_reason))
            check(times_told(lines,"told: The rider came off. Getting back on the bike.")==1
                and times_told(lines,"told: The ride stopped. Going back to the skateboard.")==1,variant..": the fall is told once, then the stop")
            if variant=="capture" then
                check(core.stop_reason==REFUSED.."authority_lost)" and w.capture_calls==10 and w.captures_admitted==1,
                    "capture: nine refusals, then the stop: "..tostring(core.stop_reason).." "..w.capture_calls)
                w.on_capture=nil
            else
                check(core.stop_latched and leases_refused==1 and w.capture_calls==1 and w.captures_admitted==1,
                    "lease: one refused lease, and no capture asked for: "..leases_refused.." "..w.capture_calls.." "..tostring(core.stop_reason))
                w.R.input.lease=base_lease
            end
            check(player_remounts(w,2),variant..": and the player's next Mount rides")
        end
    end)
    -- Whether the Entry's log has a line with this in it: its lifecycle line carries the SDK's capture and lease receipts.
    local function logged(lines,part)
        for _,line in ipairs(lines) do if string.find(line,part,1,true) then return true end end
        return false
    end
    local function until_board_or_blocked(w)
        for _=1,4000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
    end
    case(function() -- The controller unplugged mid-ride and plugged back in later, as in the trials of 2026-11-13.
        -- There (BmxBeta t2 and t4) the SDK kept the capture releasing and in debt until the game closed, and every
        -- later Mount said to close menus. An SDK that closes a capture whose stream has ended lets the ride's cleanup
        -- finish with the controller still out. The switch back to the board is a pulse on that controller, so it is
        -- refused, and the rider is left on foot with a finished ride that the next Mount reopens.
        for _,kind in ipairs({"lb_a","y"}) do
            local lines={}
            local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
            check(w.entry:set_controls(kind),"controls: "..kind)
            w.unplug()
            until_board_or_blocked(w)
            local s,core=w.entry:status(),w.manager:status()
            -- The stop says why the Source stopped and the lease receipt it read: the pad is gone.
            local lost="input source began cleanup (lease revoked/source_unavailable): fresh input unavailable: source_unavailable"
            check(core.stop_reason==lost and ride_ended(lines,lost),"the lost input ends the ride: "..tostring(core.stop_reason))
            check(not told(lines,"told: The game hitched and the ride stopped. Going back to the skateboard."),
                "a lost pad is not told as a hitch")
            check(core.source.phase=="complete" and core.source.lease_handle_present==false and core.phase=="done"
                and core.bike_cleanup_complete==true and core.cleanup_unknown==false and core.cleanup_pending==false
                and core.stock_toggle_blocked==false,"with the controller still out the whole cleanup finishes: "..tostring(core.phase))
            local c=core.source.capture_state
            check(c.phase=="complete" and c.debt==false and c.quarantined==true and c.reason=="source_changed"
                and c.neutral_releases=="0","on the SDK's stream-ended receipt, which claims no handback")
            check(logged(lines,"capture=complete/source_changed capture_debt=false capture_quarantined=true lease=revoked/source_unavailable"),
                "and the log says what the SDK answered")
            check(s.phase=="blocked" and w.stock==504 and w.pulse_n==0 and w.pulses_refused==5,
                "the switch to the board is refused without a controller and the Return gives up: "..tostring(s.phase).." "..tostring(s.detail))
            check(w.now-w.stop_seen_at<10000,"within seconds, not at the Return's 45 s: "..(w.now-w.stop_seen_at))
            local help=w.entry:help_line()
            -- Round 13: a Return stopped by Ys refused for want of the controller says to check it (stand.pad_lost).
            check(help==(kind=="y" and "Check the controller is connected, then press Y to ride."
                or "Check the controller is connected, then press Y for your board."),
                "the HUD says what gets the rider riding again: "..tostring(help))
            check(not logged(lines,"Close menus"),"and nothing told them to close menus")
            check(w.entry:next_start_state()==504,"a Mount from where the rider stands is open")
            w.replug();w.tick(70)
            check(w.entry:mount(),"with the controller back, Mount is accepted")
            local reached,why=w.until_phase("riding")
            check(reached and w.entry:status().attempts_used==2 and w.lease_n==2 and w.captures_admitted==2,
                "and rides on a new lease and capture: "..tostring(why))
            check(w.capture.source_epoch~="15" and w.manager:status().source.capture_state.phase=="capturing",
                "of the returned controller's stream")
        end
    end)
    -- The SDK ending a live lease under a ride, as Extension/Input/native_input_source.cpp invalidate does it: the
    -- broker's receipt ends with the reason (input_lease_policy.h finish), and a waiting or capturing capture is revoked
    -- with the same reason where the capture has one and authority_lost otherwise. extra advances the clock first, so
    -- the tick that sees it comes that much later than 16 ms after the last (a long frame).
    local CAPTURE_REASON={context_changed="context_changed",stale_epoch="clock_regressed",interference="interference",
        menu_open="menu_open"}
    local function sdk_ends_lease(w,status,reason,extra)
        w.on_tick=function()
            w.on_tick=nil
            w.now+=extra or 0
            w.passive.status,w.passive.reason=status,reason
            local c=w.capture
            if c and (c.phase=="waiting_neutral" or c.phase=="capturing") then
                c.generation=tostring(tonumber(c.generation)+1);c.revision=tostring(tonumber(c.revision)+1)
                c.phase,c.reason=c.debt and "releasing" or "complete",CAPTURE_REASON[reason] or "authority_lost"
                w.capture_release_at=w.now
            end
        end
        w.tick()
    end
    -- What main.lua does after the Entry's step: it reads the HUD's help line, which reads the Entry's clock, and the
    -- tick ends spent ms after it began (bmx_playable_entry.lua frame). spent(n) gives it for the n-th tick of the
    -- chain; the chain's clock reads w.now+clock_offset.
    local function mod_ticks(w,spent)
        w.after_entry=function()
            w.entry:help_line()
            w.clock_offset=spent(w.tick_n);w.entry:tick_done();w.clock_offset=0
        end
    end
    local RETURNING="told: The ride stopped. Going back to the skateboard."
    local HITCHED="told: The game hitched and the ride stopped. Going back to the skateboard."
    case(function() -- Every reason the SDK can end a lease under a ride is in the stop, the log and the status, and only a long frame is a hitch.
        -- Each row: the receipt's status and reason. The SDK's lease_read then answers nil with that reason (Broker::read),
        -- the Source stops on it, and its release latches Core's stop.
        local rows={{"revoked","menu_open"},{"revoked","client_not_ready"},{"revoked","focus_lost"},
            {"revoked","gameplay_inactive"},{"revoked","interference"},{"revoked","context_changed"},{"revoked","stale_epoch"},
            {"revoked","source_unavailable"},{"revoked","source_changed"},{"revoked","capacity"},
            {"expired","deadline"},{"expired","source_stale"}}
        for _,row in ipairs(rows) do
            local status,reason=row[1],row[2]
            local name=status.."/"..reason
            local lines={}
            local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
            mod_ticks(w,function() return 2 end)
            w.tick(70)
            sdk_ends_lease(w,status,reason)
            local core,s=w.manager:status(),w.entry:status()
            local why="input source began cleanup (lease "..name.."): fresh input unavailable: "..reason
            check(core.stop_reason==why,name..": Core's stop names the lease's reason: "..tostring(core.stop_reason))
            check(s.phase=="returning" and s.last_stop==why,name..": the Entry keeps it for the menu page: "..tostring(s.last_stop))
            -- 16 ms ticks: the end's own and the 62 before it in the second up to it; each tick of the mod's took 2 ms.
            check(told(lines,"Ride ended: "..why.." | frame gap=16.0 ms; last 1 s: longest gap 16.0 ms, longest mod tick 2.0 ms, 63 ticks"),
                name..": the end line has the reason and the frame clock")
            check(logged(lines,'stop="'..why..'"') and logged(lines,"lease="..name),name..": and so does the status line")
            check(told(lines,RETURNING) and not told(lines,HITCHED),name..": a 16 ms frame is not a hitch")
            if reason=="menu_open" then
                until_board_or_blocked(w)
                check(w.entry:status().phase=="skateboard" and player_remounts(w,1),name..": back on the board, and the next Mount rides")
            end
        end
    end)
    case(function() -- t23: a frame of 100 ms or more lapses the lease's menu permit, and the ride's end says the game hitched.
        for _,row in ipairs({{"revoked","menu_open"},{"revoked","client_not_ready"},{"expired","deadline"},{"expired","source_stale"}}) do
            local status,reason=row[1],row[2]
            local name=status.."/"..reason
            local lines={}
            local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
            -- 3 ms a tick, and one tick of 41 ms twenty ticks before the end; one of 47 ms over a second before it is
            -- outside the window.
            local from=w.tick_n
            mod_ticks(w,function(n) return n==from+5 and 47 or n==from+120 and 41 or 3 end)
            w.tick(139)
            sdk_ends_lease(w,status,reason,104)
            local core,s=w.manager:status(),w.entry:status()
            local why="input source began cleanup (lease "..name.."): fresh input unavailable: "..reason
            check(core.stop_reason==why,name..": the stop names the lease's reason: "..tostring(core.stop_reason))
            -- The end's tick came 120 ms after the last; the window from it back 1 s holds it and the 55 before it,
            -- 16 ms apart (120+55*16 = 1000).
            check(told(lines,"Ride ended: "..why.." | frame gap=120.0 ms; last 1 s: longest gap 120.0 ms, longest mod tick 41.0 ms, 57 ticks"),
                name..": the end line says the frame was long and the mod's own ticks were not")
            check(told(lines,HITCHED) and not told(lines,RETURNING),name..": the rider is told the game hitched")
            check(w.entry:help_line()=="The game hitched and the ride stopped. Going back to the skateboard.",
                name..": and the HUD says so: "..tostring(w.entry:help_line()))
            check(s.phase=="returning" and s.last_stop==why,name..": the Return starts, as for any other end")
            if reason=="menu_open" then
                -- The ledger outlives the launch: the next launch's first line says why this ride ended.
                local kept=w.records["bmx_bike_lifecycle_v1"]
                local later={}
                Chain.new({storage={bmx_bike_lifecycle_v1=kept},log=function(line) later[#later+1]=line end})
                check(logged(later,'previous launch: core=') and logged(later,'stop="'..why..'"') and logged(later,"lease=revoked/menu_open"),
                    name..": the previous launch line carries the reason")
                until_board_or_blocked(w)
                check(w.entry:status().phase=="skateboard" and player_remounts(w,1),name..": back on the board, and the next Mount rides")
            end
        end
        -- The same long frame where the lease is not ended (the SDK's later builds, or a frame of 99 ms) ends nothing.
        local w=start({create=reusing_sdk})
        w.on_tick=function() w.on_tick=nil;w.now+=80 end
        w.tick(30)
        check(w.entry:status().phase=="riding" and not w.manager:status().stop_latched,"a 96 ms frame alone ends no ride")
    end)
    case(function() -- What the other ends of a ride log: a lost focus, a fall, and an explicit Return.
        local lines={}
        -- Focus lost: Core's own facts see it before the Source's read, so the stop is Core's. The Source reads the
        -- lease's receipt again only once the capture is handed back, which waits for the game in front again; the
        -- status line then has it.
        local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
        w.focused=false;w.tick(20)
        local core=w.manager:status()
        local why="fresh sampled upright/focus/context/fall readiness lost"
        check(core.stop_reason==why and ride_ended(lines,why),"lost focus ends the ride with Core's reason: "..tostring(core.stop_reason))
        check(told(lines,RETURNING) and not told(lines,HITCHED),"and it is not a hitch")
        w.focused=true;until_board_or_blocked(w)
        check(logged(lines,"lease=revoked/focus_lost"),"the status line has the lease's focus_lost once it is read")
        -- A fall: Ride's own reason and the fall's words, with the frame clock's part.
        lines={}
        w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
        w.tilt_stop(59.7);w.tick(3)
        local fall="measured tilt 59.7 deg over the 55 deg Ride stop"
        check(w.entry:status().fall_reason==fall and ride_ended(lines,fall),"a fall's end line is Ride's reason: "..tostring(w.entry:status().fall_reason))
        check(told(lines,"told: The rider came off. Getting back on the bike.") and not told(lines,HITCHED),"a fall is told as a fall")
        -- An explicit Return: the player's own end. It logs no end line; the status line has Core's reason.
        lines={}
        w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end});measured(w,0)
        table.clear(lines)
        check(w.entry:return_to_skateboard(),"the Return is accepted")
        w.tick(3)
        check(w.manager:status().stop_reason=="explicit return to skateboard" and logged(lines,'stop="explicit return to skateboard"'),
            "the status line says it was the Return: "..tostring(w.manager:status().stop_reason))
        check(not logged(lines,"Ride ended:") and not logged(lines,"told: "),"and no end line or notice")
    end)
    case(function() -- Plugged back in while the Return is still trying: the switch goes out and the board comes back.
        local lines={}
        local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
        w.unplug();w.tick(80)
        local s,core=w.entry:status(),w.manager:status()
        check(s.phase=="returning" and core.source.phase=="complete" and (w.pulses_refused or 0)>=1 and w.pulse_n==0,
            "the cleanup is done and the switch has been refused before reconnect: "..tostring(s.phase))
        w.replug()
        until_board_or_blocked(w)
        s=w.entry:status()
        check(s.phase=="skateboard" and w.stock==100 and w.pulse_n==1,"one Y on the returned controller reaches the board: "
            ..tostring(s.phase).." "..tostring(s.detail))
        check(not logged(lines,"Close menus"),"and nothing told the rider to close menus")
        check(player_remounts(w,1) and w.lease_n==2 and w.captures_admitted==2,"and the next Mount rides")
    end)
    case(function() -- The same unplug where the game does not poll the emptied slot: the SDK only sees the reports stop.
        -- The stream keeps its identity, so the capture keeps its debt for that stream's handback and nothing may
        -- acknowledge it meanwhile. The Return runs out its 45 s with no switch sent. A Mount then says what is
        -- missing, the controller, and the same controller back at rest lets the cleanup finish.
        local lines={}
        local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end})
        w.unplug(false)
        until_board_or_blocked(w)
        local s,core=w.entry:status(),w.manager:status()
        check(s.phase=="blocked" and w.now-w.stop_seen_at>=45000 and w.stock==504 and w.pulse_n==0 and w.pulses_refused==nil,
            "the Return runs out with no switch asked for over unfinished cleanup: "..tostring(s.phase).." "..tostring(s.detail))
        check(core.phase=="retained_unknown" and core.cleanup_unknown==true and core.stock_toggle_blocked==true
            and core.source.phase=="cleanup_unknown" and core.source.lease_handle_present==true,"the cleanup stays the SDK's: "..tostring(core.phase))
        local c=core.source.capture_state
        check(c.phase=="releasing" and c.debt==true and c.quarantined==true and w.capture~=nil and w.capture_handbacks==nil,
            "a capture that is only late keeps its debt and is not acknowledged")
        check(logged(lines,"capture=releasing/authority_lost capture_debt=true capture_quarantined=true lease=expired/source_stale"),
            "and the log says what the SDK answered")
        local mounted,why=w.entry:mount()
        check(not mounted and why=="Check the controller is connected and let go of the controls, then hold LB and press A."
            and why==w.entry:help_line(),"a Mount says what is missing: "..tostring(why))
        check(not logged(lines,"Close menus") and w.entry:next_start_state()==nil,"not to close menus, and nothing is started")
        w.replug();w.tick(70)
        core=w.manager:status();c=core.source.capture_state
        check(core.phase=="done" and core.source.phase=="complete" and core.stock_toggle_blocked==false and c.phase=="complete"
            and c.quarantined==false and c.neutral_releases=="1" and #w.capture_handbacks==1,
            "the same controller back at rest hands the stream back and the cleanup finishes: "..tostring(core.phase))
        check(w.entry:mount(),"Mount is accepted then")
        local reached,detail=w.until_phase("riding")
        check(reached and w.lease_n==2 and w.captures_admitted==2,"and rides: "..tostring(detail))
    end)
    -- t12 (2026-11-14 00:53 to 00:55, BmxBeta_20261114_t12): a ride ended with an explicit Return, the rider stepped off
    -- the board in a road junction, and LB + A started a mount where they stood. A truck beside them shoved them 500 ms
    -- later, so that mount stopped as "moved", which was right. They were then run over, and LB + A pressed while they
    -- lay on the road under the HUD's own "Press A to get up." said the bike was stuck and to restart the game.
    -- Nothing was stuck. Core's gate for a mount on foot reads the rider as they are now (cycle_checkpoint in
    -- bike_runtime_core.lua), and a rider who was down got the answer of an old ride that cannot be proven clean.
    local STUCK="The bike is stuck: restart the game to ride again."
    local MOVED_STOP="Moved more than half a metre while preparing the on-foot mount."
    local MOUNT={lb_a="hold LB and press A",y="press Y"}
    local function moved_line(kind)
        return "Stand still while the bike gets ready. "..(kind=="y" and "Press Y again." or "Hold LB and press A again.")
    end
    local function get_up_line(kind) return "Press A to get up, then "..MOUNT[kind].."." end
    local function stand_line(kind) return "Stand still on the ground with menus closed, then "..MOUNT[kind].."." end
    -- What the log keeps for a Mount that could not start: Core's own reason, here the one for a rider who is only
    -- not standing ready.
    local CANNOT="Mount cannot start: "
    local NOT_READY=CANNOT.."Rider is not standing ready"
    -- A ride and an explicit Return that reaches the board, with the controls of `kind` named. w.at is where the
    -- rider is, so a case can move them.
    local function back_on_board(kind,options)
        local lines={}
        options=options or {}
        options.create=reusing_sdk;options.log=function(line) lines[#lines+1]=line end
        local w=start(options)
        check(w.entry:set_controls(kind),"controls: "..kind)
        w.at=vector.create(0,.5,0)
        w.R.skater.get=function()
            if w.no_skater then return nil end
            return {airborne=w.airborne,position=w.at,heading=0}
        end
        local telemetry=w.R.skater.telemetry
        w.R.skater.telemetry=function()
            local t=telemetry()
            if w.no_skater then t.skater=false;t.watch.valid=false end
            return t
        end
        check(w.entry:return_to_skateboard(),"Return accepted")
        until_board_or_blocked(w)
        local s=w.entry:status()
        check(s.phase=="skateboard" and w.stock==100 and s.attempts_used==1,"the Return reaches the board: "..tostring(s.phase).." "..tostring(s.detail))
        return w,lines
    end
    -- The rider steps off the board by themselves and presses Mount on foot, and is shoved 0.6 m: "quiet" is t12's
    -- own timing, 500 ms after the press with the chord still held, before the Mount's 600 ms wait for the
    -- controls at rest and before anything was asked of the old ride. "prepared" is later, once the old ride has
    -- been archived for the new one (prepare_next_onfoot accepted) and the bike is getting ready.
    local function shoved(w,lines,kind,when)
        w.stock=504;w.tick(70)
        check(w.entry:next_start_state()==504,"on foot the next ride starts where the rider stands")
        local from=w.entry:status().attempts_used
        check(w.entry:mount() and w.entry:status().phase=="stepping_off","Mount on foot starts: "..when)
        if when=="quiet" then
            w.pad.buttons.lb,w.pad.buttons.a=true,true;w.tick(31);w.pad.buttons.lb,w.pad.buttons.a=false,false
            check(w.entry:status().phase=="stepping_off" and w.records.bmx_bike_cycle_observed_onfoot_v1==nil,
                "half a second on, with the chord held, nothing has been asked of the old ride")
        else
            for _=1,200 do w.tick();if w.entry:status().phase~="stepping_off" then break end end
            check(w.entry:status().phase=="preparing" and w.records.bmx_bike_cycle_observed_onfoot_v1~=nil,
                "the old ride is archived for the new one and the bike is getting ready: "..tostring(w.entry:status().phase))
            local ok,why=w.manager:can_prepare_next_mount(504)
            check(ok==false and why=="No clean successor available",
                "while that preparation is open the facade offers no other: "..tostring(why))
        end
        w.at=vector.create(w.at.x+.6,.5,0);w.tick()
        local s=w.entry:status()
        check(s.phase=="blocked" and s.attempts_used==from and s.detail==MOVED_STOP,
            "shoved, the mount stops and costs no ride: "..tostring(s.phase).." "..tostring(s.detail))
        check(told(lines,"Stopped: "..MOVED_STOP) and told(lines,moved_line(kind)) and w.entry:help_line()==moved_line(kind),
            "and the rider is told to stand still and mount again: "..tostring(w.entry:help_line()))
    end
    case(function() -- A later Mount pressed on foot keeps its own 600 ms pad and state wait.
        local w=back_on_board("lb_a")
        w.stock=504;w.tick(70)
        check(w.entry:mount(),"on-foot Mount accepted")
        w.tick(38)
        check(w.entry:status().phase=="stepping_off" and w.records.bmx_bike_cycle_observed_onfoot_v1==nil,
            "below 600 ms on foot: no old-ride preparation")
        w.tick(3)
        check(w.entry:status().phase=="surveying" and w.records.bmx_bike_cycle_observed_onfoot_v1~=nil,
            "600 ms on foot: the survey begins")
    end)
    case(function() -- t12: shoved while the mount on foot waits, run over, and Mount pressed lying on the road.
        -- The third run has the Entry as main.lua ships it, with auto_recover=false: a fall leaves the bike parked and
        -- waits for the rider's own Mount. The chain builds its Entry without that option (make_entry in
        -- remount_chain_fixture.lua), and this route has no fall in it, so the answers are the same.
        for _,row in ipairs({{"lb_a"},{"y"},{"lb_a",{entry={auto_recover=false}}}}) do
            local kind=row[1]
            local name=row[2] and kind.." as shipped" or kind
            local w,lines=back_on_board(kind,row[2])
            local pulses=w.pulse_n
            shoved(w,lines,kind,"quiet")
            -- Run over: down on foot, which reads as a bail does, state 504 with the ragdoll set. 47 s in t12.
            w.ragdoll=true;w.tick(300)
            check(w.entry:help_line()=="Press A to get up.","lying on the road the HUD says to get up: "..tostring(w.entry:help_line()))
            check(w.entry:next_start_state()==nil,"and no Mount can start from there")
            local mounted,why=w.entry:mount()
            check(not mounted and why==get_up_line(kind),name..": Mount says to get up first: "..tostring(why))
            check(not told(lines,"told: "..STUCK),name..": and never that the bike is stuck")
            check(told(lines,"told: "..get_up_line(kind)) and w.entry:help_line()==get_up_line(kind),
                "the HUD and the log say the same: "..tostring(w.entry:help_line()))
            local s=w.entry:status()
            check(s.phase=="blocked" and s.attempts_used==1 and s.detail==MOVED_STOP,
                "the stopped mount is as it was: "..tostring(s.phase).." "..tostring(s.detail))
            check(times_told(lines,NOT_READY)==1,"the log says why Core refused, once: "..times_told(lines,NOT_READY))
            w.tick(300)
            check(times_told(lines,NOT_READY)==1 and times_told(lines,"told: "..get_up_line(kind))==1,
                "and nothing more on the ticks after, which ask the same gate")
            check(w.entry:help_line()=="Press A to get up.","after the notice's 4 s the HUD's own line again")
            -- A second press is a second refusal: told and logged again. Then the rider gets up inside its 4 s.
            mounted,why=w.entry:mount()
            check(not mounted and why==get_up_line(kind) and times_told(lines,NOT_READY)==2,"a second press says it again")
            w.ragdoll=false;w.tick(20)
            check(w.entry:help_line()==moved_line(kind),
                "up again, the HUD no longer says to get up but what the stopped mount needs: "..tostring(w.entry:help_line()))
            check(w.entry:next_start_state()==504,"and a Mount can start where the rider stands")
            mounted,why=w.entry:mount()
            check(mounted,name..": standing, Mount is accepted: "..tostring(why))
            local reached,detail=w.until_phase("riding")
            s=w.entry:status()
            check(reached and s.attempts_used==2 and w.stock==504 and w.pulse_n==pulses,
                name..": and rides from where the rider stands, with no board brought out: "..tostring(detail))
            check(not told(lines,"told: "..STUCK),name..": the bike was never said to be stuck")
        end
    end)
    -- t765, t768, t815 and t824 (2026-11-26 and 27): after a Return, a later Mount pressed lying down started the
    -- step-off, its first quiet read stopped it and the HUD said "That didn't finish.".
    local DOWN_STOP="Stopped: Observed on-foot preparation lost its504 baseline."
    for _,kind in ipairs({"lb_a","y"}) do
        case(function() -- A later Mount pressed lying down after a Return is refused as the first ride's is.
            local w,lines=back_on_board(kind)
            local pulses=w.pulse_n
            w.stock=504;w.ragdoll=true;w.tick(70)
            local mounted,why=w.entry:mount()
            check(not mounted and why==get_up_line(kind),kind..": lying down, Mount says to get up first: "..tostring(why))
            local s=w.entry:status()
            check(s.phase=="skateboard" and s.attempts_used==1 and w.records.bmx_bike_cycle_observed_onfoot_v1==nil
                and w.pulse_n==pulses,kind..": nothing started and nothing charged: "..tostring(s.phase).." "..s.attempts_used)
            check(not told(lines,DOWN_STOP),kind..": no step-off was stopped")
            local cannot=0
            for _,line in ipairs(lines) do if string.sub(line,1,#("[BMX] "..CANNOT))=="[BMX] "..CANNOT then cannot+=1 end end
            check(cannot==1,kind..": the log says once why the Mount did not start: "..cannot)
            check(w.entry:help_line()==get_up_line(kind),kind..": the HUD says to get up: "..tostring(w.entry:help_line()))
            w.ragdoll=false;w.tick(70)
            mounted,why=w.entry:mount()
            check(mounted and w.entry:status().phase=="stepping_off",kind..": standing, the Mount is accepted: "..tostring(why))
            local reached,detail=w.until_phase("riding")
            check(reached and w.entry:status().attempts_used==2,kind..": and rides as the second mount: "..tostring(detail))
        end)
        case(function() -- A rider who goes down after the later on-foot Mount started is still stopped by the quiet's guard.
            local w,lines=back_on_board(kind)
            w.stock=504;w.tick(70)
            check(w.entry:mount() and w.entry:status().phase=="stepping_off",kind..": standing, the Mount starts")
            w.tick(3);w.ragdoll=true
            for _=1,60 do w.tick();if w.entry:status().phase~="stepping_off" then break end end
            check(told(lines,DOWN_STOP),kind..": down during the step-off, the quiet's guard stops it: "..w.entry:status().phase)
        end)
    end
    case(function() -- Shoved, then Mount straight away standing still: nothing of the stopped mount is left in the way.
        -- A guess after t12 was that the facade's open preparation (next_preparation in bike_runtime.lua) outlives
        -- the "moved" stop and refuses every later Mount. It does not: the stop goes through request_stop, which
        -- closes it, and before the old ride is archived it was never open.
        for _,when in ipairs({"quiet","prepared"}) do
            local w,lines=back_on_board("lb_a")
            local pulses=w.pulse_n
            shoved(w,lines,"lb_a",when)
            local ok,why=w.manager:can_prepare_next_mount(504)
            check(ok==true,when..": the stopped mount leaves the facade's and Core's gate open: "..tostring(why))
            check(w.entry:next_start_state()==504,when..": a Mount can start where the rider now stands")
            local mounted,told_why=w.entry:mount()
            check(mounted,when..": Mount pressed on the same tick is accepted: "..tostring(told_why))
            local reached,detail=w.until_phase("riding")
            local s=w.entry:status()
            check(reached and s.attempts_used==2 and w.stock==504 and w.pulse_n==pulses,
                when..": and rides, on foot all along: "..tostring(detail))
            check(not told(lines,"told: "..STUCK) and times_told(lines,NOT_READY)==0,when..": with nothing refused on the way")
        end
    end)
    case(function() -- The same Mount with the rider in the air, or the game not in play or not in front.
        -- Core's gate needs the rider on the ground and the game in front and in play, and each of those is over in a
        -- moment. None of them is a rider who is down, so the line says where to be rather than to get up.
        local away={{"in the air",function(w,on) w.airborne=on end},
            {"not in play",function(w,on) w.gameplay=not on end},
            {"not in front",function(w,on) w.focused=not on end},
            -- Between one skater and the next the SDK answers skater.get with nil, and the last state read stays.
            {"no live skater",function(w,on) w.no_skater=on end}}
        for _,kind in ipairs({"lb_a","y"}) do
            for _,row in ipairs(away) do
                local name=kind..", "..row[1]
                local w,lines=back_on_board(kind)
                shoved(w,lines,kind,"quiet")
                row[2](w,true);w.tick(5)
                check(w.entry:next_start_state()==nil,name..": no Mount can start")
                local mounted,why=w.entry:mount()
                check(not mounted and why==stand_line(kind),name..": Mount says what it needs: "..tostring(why))
                check(not told(lines,"told: "..STUCK) and times_told(lines,NOT_READY)==1,name..": not that the bike is stuck, and the log says why")
                local s=w.entry:status()
                check(s.phase=="blocked" and s.attempts_used==1,name..": the stopped mount is as it was: "..tostring(s.phase))
                row[2](w,false);w.tick(5)
                mounted,why=w.entry:mount()
                check(mounted,name..": standing on the ground in play, Mount is accepted: "..tostring(why))
                local reached,detail=w.until_phase("riding")
                check(reached and w.entry:status().attempts_used==2,name..": and rides: "..tostring(detail))
            end
        end
    end)
    case(function() -- A refusal that is not the rider's: the old ride cannot be proven clean, and the bike is stuck.
        -- The Follow's acknowledgement gone from Core's own record, as a cleanup that never finished would leave it.
        local w,lines=back_on_board("lb_a")
        shoved(w,lines,"lb_a","quiet")
        w.T.completed_ack=false
        check(w.entry:next_start_state()==nil,"no Mount can start")
        local mounted,why=w.entry:mount()
        check(not mounted and why==STUCK,"standing ready, Mount still says the bike is stuck: "..tostring(why))
        check(times_told(lines,CANNOT.."Prior lifecycle is not fully clean")==1 and times_told(lines,NOT_READY)==0,
            "and the log says what could not be proven")
        -- The rider down as well changes nothing: what is missing is not theirs to give.
        w.ragdoll=true;w.tick(20)
        mounted,why=w.entry:mount()
        check(not mounted and why==STUCK and times_told(lines,CANNOT.."Prior lifecycle is not fully clean")==2,
            "down too, it is still stuck: "..tostring(why))
        w.ragdoll=false;w.T.completed_ack=true;w.tick(5)
        check(w.entry:mount() and w.until_phase("riding"),"with that one proof back the same Mount rides")
        -- Another level than the old ride's: rides do not carry on past a level change in this launch.
        local v,vl=back_on_board("lb_a")
        shoved(v,vl,"lb_a","quiet")
        v.level="elsewhere";v.tick(5)
        mounted,why=v.entry:mount()
        check(not mounted and why==STUCK,"in another level the bike is stuck: "..tostring(why))
        check(times_told(vl,CANNOT.."Cycle archive/readiness changed or storage failed")==1 and times_told(vl,NOT_READY)==0,
            "and Core's reason is not the rider's")
        v.ragdoll=true;v.tick(20)
        mounted,why=v.entry:mount()
        check(not mounted and why==STUCK,"down in another level, still stuck: "..tostring(why))
        -- No live skater in another level is another level too. Before this was pinned that Mount was told to stand
        -- still, and that the bike was stuck only once the skater was back.
        v.ragdoll=false;v.no_skater=true;v.tick(5)
        mounted,why=v.entry:mount()
        check(not mounted and why==STUCK,"with no skater in another level, stuck as well: "..tostring(why))
        v.no_skater=false;v.tick(5)
        mounted,why=v.entry:mount()
        check(not mounted and why==STUCK,"and with the skater back there: "..tostring(why))
        check(times_told(vl,CANNOT.."Cycle archive/readiness changed or storage failed")==4 and times_told(vl,NOT_READY)==0,
            "each time for Core's own reason and never the rider's")
    end)
    case(function() -- A rider down where the next ride starts from the board: that gate reads no rider, so it is never "stuck".
        -- The board's gate (can_archive_return, Core's cycle_ready) proves the old ride from Core's own records and
        -- the equipment's, and reads nothing of the rider. Fallen (state 300) is neither stock state, so the next
        -- ride starts from the board.
        local w,lines=back_on_board("lb_a")
        shoved(w,lines,"lb_a","quiet")
        w.stock,w.ragdoll=300,true;w.tick(20)
        check(w.manager:can_prepare_next_mount(100)==true,"the board's gate holds with the rider fallen")
        local mounted,why=w.entry:mount()
        check(not mounted and why~=STUCK and not told(lines,"told: "..STUCK) and times_told(lines,NOT_READY)==0,
            "fallen, Mount asks for the board and does not say stuck: "..tostring(why))
        check(w.entry:status().phase=="blocked","and the stopped mount is as it was")
        -- An SDK without the on-foot lane starts every later ride from the board, however the rider reads. Its
        -- step-off stopped by the rider's own Y, then the rider down on foot as a bail reads.
        local v,vl=back_on_board("lb_a",{observed_onfoot=false})
        v.tick(70)
        check(v.entry:mount() and v.entry:status().phase=="stepping_off","the step-off starts")
        v.stock=504;v.tick(5)
        check(v.entry:status().phase=="blocked" and v.entry:next_start_state()==100,"stopped on foot, the next ride starts from the board")
        v.ragdoll=true;v.tick(20)
        check(v.manager:can_prepare_next_mount(100)==true,"the board's gate holds with the rider down")
        mounted,why=v.entry:mount()
        check(not mounted and why~=STUCK and not told(vl,"told: "..STUCK),"down, Mount asks for the board and does not say stuck: "..tostring(why))
    end)
    case(function() -- Nothing else going wrong: the mod remounts by itself.
        local w=start();w.tilt_stop(59.7)
        for _=1,3000 do w.tick();if riding(w,1) then break end end
        check(riding(w,1),"a plain fall gets back on the bike")
    end)
    -- t24 (2026-11-14 23:58:14): a Mount from the board with a button held once the bike was getting ready. The
    -- capture was admitted and waited for the controller to be at rest, the Mount stopped 4 s later, and its cleanup
    -- finished. The log names no reason for the stop; the capture watchdog is inferred from the timing (the first
    -- capture=waiting_neutral line 23:58:20.136, the stop 23:58:24.136, exactly capture_ms=4000, pad=held on every line
    -- between). No bike had been asked for, but every later Mount in that launch said the bike was stuck.
    local UNRESTED={lb_a="Let go of the controls while the bike gets ready. Hold LB and press A again.",
        y="Let go of the controls while the bike gets ready. Press Y again."}
    -- A Mount whose button is held from the moment it starts getting on the bike until the capture watchdog has
    -- ended it, and let go once it is going back to the board, as t24's pad did.
    local function unrested_mount(w,button)
        button=button or "a"
        for _=1,2000 do w.tick();if w.entry:status().phase=="mounting" then break end end
        local mounting=w.entry:status().phase=="mounting"
        w.pad.buttons[button]=true
        for _=1,1000 do if w.manager:status().stop_latched then break end;w.tick() end
        for _=1,4000 do
            local p=w.entry:status().phase
            if p=="skateboard" or p=="spent" or p=="blocked" then break end
            if p=="returning" then w.pad.buttons[button]=false end
            w.tick()
        end
        w.pad.buttons[button]=false
        return mounting
    end
    -- What a Mount whose capture timed out leaves: the capture admitted and ended by its watchdog, cleanly, no bike.
    -- The stop names the Source's own reason, with the lease receipt it read last, still live: only the capture waited.
    local WATCHDOG_END="input source began cleanup (lease active/none): capture watchdog expired"
    local function timed_out(w,name,creates,admitted)
        local core,s=w.manager:status(),w.entry:status()
        check(core.stop_reason==WATCHDOG_END and core.source.reason=="capture watchdog expired",
            name..": the capture watchdog ended it: "..tostring(core.stop_reason).." / "..tostring(core.source.reason))
        check(core.capture_attempted==true and w.captures_admitted==admitted and #w.creates==creates,
            name..": the capture admitted and no bike asked for: "..w.captures_admitted.." "..#w.creates)
        check(core.source.phase=="complete" and core.source.cleanup_unknown==false and core.bike_cleanup_complete==true,
            name..": the Source's cleanup finished: "..tostring(core.source.phase))
        check(s.phase=="skateboard" and w.stock==100,name..": back on the board, not spent: "..tostring(s.phase).." "..tostring(s.detail))
        check(w.manager:can_prepare_next_mount()==true,name..": a clean successor is available")
    end
    -- The Source's last capture and lease receipts, as the status line prints them: capture=phase/reason lease=status/reason.
    local function ended(w)
        local src=w.manager:status().source or {}
        local c,l=src.capture_state or {},src.lease_state or {}
        return tostring(c.phase).."/"..tostring(c.reason).." "..tostring(l.status).."/"..tostring(l.reason)
    end
    -- The chain's board fake reports restored after any stop. The real one (board_drop.lua Dropper:restore) restores only
    -- a board it dropped: one never dropped stays held, which a ride's pose and board check would refuse.
    local HeldBoard={new=function()
        local board={state="held"}
        function board:drop() self.state="dropped";return {called=true} end
        function board:restore()
            if self.state~="dropped" then return {called=false} end
            self.state="restored";return {called=true}
        end
        function board:status() return {state=self.state,clear_result=self.state=="restored" and "cleared" or nil} end
        return board
    end}
    case(function() -- t24's sequence: controls never at rest, the capture watchdog, back on the board, and the next Mount rides.
        for _,row in ipairs({{"board","lb_a"},{"board","y"},{"on foot","lb_a"},{"on foot","y"}}) do
            local where,kind=row[1],row[2]
            local name=where..", "..kind
            local w,lines,from
            if where=="board" then
                -- t24's own case: a later Mount, from the skateboard.
                w,lines=back_on_board(kind,{overrides={["./board_drop"]=HeldBoard}});from=1
                w.tick(70)
                check(w.entry:mount() and w.entry:status().phase=="stepping_off",name..": Mount from the board steps off")
            else
                lines={}
                w=Chain.new({create=reusing_sdk,overrides={["./board_drop"]=HeldBoard},
                    log=function(line) lines[#lines+1]=line end});from=0
                check(w.entry:set_controls(kind),name..": controls")
                check(w.entry:mount(),name..": the first Mount, on foot, is accepted")
            end
            check(unrested_mount(w),name..": A held from the mount on")
            timed_out(w,name,from,from+1)
            -- t24's own receipts after the stop (23:58:24.152): the SDK's capture release ends the live lease.
            check(ended(w)=="complete/cancelled revoked/cancelled",name..": t24's receipts: "..ended(w))
            check(ride_ended(lines,WATCHDOG_END) and told(lines,"told: "..UNRESTED[kind])
                and not told(lines,"told: The ride stopped. Going back to the skateboard."),
                name..": the rider is told to let go and mount again")
            check(not told(lines,"told: "..STUCK) and times_told(lines,CANNOT.."Prior lifecycle is not fully clean")==0,
                name..": and not that the bike is stuck")
            check(player_remounts(w,from+1) and w.captures_admitted==from+2,name..": the next Mount rides: "..tostring(w.entry:status().phase))
            check(#w.creates==from+1,name..": with the one bike it asked for")
        end
    end)
    case(function() -- Two timed-out Mounts in a row, then one that rides; a held stick or another button is the same.
        local w,lines=back_on_board("lb_a")
        for i,hold in ipairs({"a","x","stick"}) do
            w.tick(70)
            check(w.entry:mount(),"Mount "..(i+1).." accepted")
            if hold=="stick" then
                for _=1,2000 do w.tick();if w.entry:status().phase=="mounting" then break end end
                w.pad.left_x=.9
                for _=1,1000 do if w.manager:status().stop_latched then break end;w.tick() end
                for _=1,4000 do
                    local p=w.entry:status().phase
                    if p=="skateboard" or p=="spent" or p=="blocked" then break end
                    if p=="returning" then w.pad.left_x=0 end
                    w.tick()
                end
                w.pad.left_x=0
            else check(unrested_mount(w,hold),"held "..hold) end
            timed_out(w,"timed out "..i,1,1+i)
            check(times_told(lines,"told: "..UNRESTED.lb_a)==i,"told to let go "..i.." times")
        end
        check(player_remounts(w,4) and w.captures_admitted==5 and #w.creates==2,"Mount 5 rides: "..tostring(w.entry:status().phase))
        check(times_told(lines,CANNOT.."Prior lifecycle is not fully clean")==0,"and none said the bike was stuck")
    end)
    -- The Source and Spawn as the chain builds them, with what their status() answers changed by edit[name] while set.
    local LeaseSource,BikeSpawn=require("./lease_source"),require("./bike_spawn")
    local function editable(module,edit,key)
        return setmetatable({new=function(...)
            local real=module.new(...)
            if not real then return real end
            return setmetatable({},{__index=function(_,k)
                local v=real[k]
                if type(v)~="function" then return v end
                return function(_,...)
                    local out=table.pack(v(real,...))
                    if k=="status" and edit[key] and type(out[1])=="table" then out[1]=edit[key](table.clone(out[1])) end
                    return table.unpack(out,1,out.n)
                end
            end})
        end},{__index=module})
    end
    local function receipt(part,field,value)
        return function(row)
            if row[part]==nil then return row end
            local r=table.clone(row[part]);r[field]=value;row[part]=r
            return row
        end
    end
    case(function() -- Each fact the timed-out Mount's gate needs, taken away on its own, leaves the bike stuck.
        local edit={}
        local w,lines=back_on_board("lb_a",{overrides={["./lease_source"]=editable(LeaseSource,edit,"source"),
            ["./bike_spawn"]=editable(BikeSpawn,edit,"spawn")}})
        w.tick(70)
        check(w.entry:mount(),"Mount accepted")
        check(unrested_mount(w),"A held")
        timed_out(w,"before",1,2)
        -- The rider steps off by themselves, so each Mount is answered at the press (Core's on-foot gate). The gate
        -- from the board asks the same of the old ride, but only once its step-off has finished.
        w.stock=504;w.tick(70)
        check(w.entry:next_start_state()==504 and w.manager:can_prepare_next_mount(504)==true,"on foot, a clean successor")
        local T=w.T
        local function field(name,value)
            return function() local old=T[name];T[name]=value;return function() T[name]=old end end
        end
        local function status(key,change)
            return function() edit[key]=change;return function() edit[key]=nil end end
        end
        local facts={
            {"capture admitted",field("capture_admitted",nil)},
            {"no input permitted",field("input_seen",true)},
            {"no bike asked for",field("spawn_requested",true)},
            {"nothing reserved",field("reserve_attempted",true)},
            {"nothing handed off",field("handoff_attempted",true)},
            {"nothing published",field("publish_attempted",true)},
            {"pose never mounted",field("pose_mount_ms",w.now)},
            {"board never dropped",field("board_drop_tried",true)},
            {"a capture receipt",status("source",function(row) row.capture_state=nil;return row end)},
            {"capture complete",status("source",receipt("capture_state","phase","releasing"))},
            {"capture out of debt",status("source",receipt("capture_state","debt",true))},
            {"capture not quarantined",status("source",receipt("capture_state","quarantined",true))},
            {"capture not orphaned",status("source",receipt("capture_state","orphaned",true))},
            {"capture callbacks known",status("source",receipt("capture_state","callbacks_unknown",true))},
            {"no capture poll in flight",status("source",receipt("capture_state","polls_in_flight",1))},
            {"capture published nothing",status("source",receipt("capture_state","publications","1"))},
            {"a lease receipt",status("source",function(row) row.lease_state=nil;return row end)},
            {"lease ended",status("source",receipt("lease_state","status","active"))},
            {"lease source released",status("source",receipt("lease_state","source_released",false))},
            {"lease reserves no capture",status("source",receipt("lease_state","capture_reserved",true))},
            {"lease not orphaned",status("source",receipt("lease_state","orphaned",true))},
            {"no lease poll in flight",status("source",receipt("lease_state","polls_in_flight",1))},
            {"a Spawn status",status("spawn",function() return nil end)},
            {"no create made",status("spawn",function(row) row.creation_attempts=1;return row end)},
            {"no body",status("spawn",function(row) row.body=true;return row end)},
            -- These three are refused by the gate's other checks (force_clear, stock_blocked), and stay so.
            {"no Ride made",field("ride_construct_attempted",true)},
            {"Spawn's creation known",status("spawn",function(row) row.creation_unknown=true;return row end)},
            {"Spawn's cleanup known",status("spawn",function(row) row.cleanup_unknown=true;return row end)},
        }
        for i,fact in ipairs(facts) do
            local restore=fact[2]()
            local ok=w.manager:can_prepare_next_mount(504)
            -- From the board phase a Mount starts and is refused once Core is asked; from a stopped one, at the press.
            local mounted,why=w.entry:mount()
            for _=1,300 do local p=w.entry:status().phase;if p~="stepping_off" and p~="preparing" then break end;w.tick() end
            local s=w.entry:status()
            restore()
            -- The first is refused as its step-off asks Core for the old ride, the rest at the press.
            check(ok~=true and s.phase=="blocked" and (i==1 and mounted and s.detail=="Prior lifecycle is not fully clean"
                or i>1 and not mounted and why==STUCK and times_told(lines,CANNOT.."Prior lifecycle is not fully clean")==i-1),
                "without '"..fact[1].."' the bike is stuck: "..tostring(why).." "..tostring(s.phase).." "..tostring(s.detail))
            check(w.manager:can_prepare_next_mount(504)==true,"with '"..fact[1].."' back the successor is available again")
        end
        check(w.entry:mount(),"with every fact in place the Mount on foot is accepted")
        local reached,detail=w.until_phase("riding")
        check(reached and w.entry:status().attempts_used==3,"and rides: "..tostring(detail))
    end)
    case(function() -- A timed-out capture whose cleanup is not seen through still leaves the bike stuck.
        local w,lines=back_on_board("lb_a")
        -- The SDK refuses every acknowledgement of the capture: the Source cannot prove it handed back.
        w.R.input.lease_acknowledge_capture=function() return false,"busy" end
        w.tick(70)
        check(w.entry:mount(),"Mount accepted")
        check(unrested_mount(w),"A held")
        for _=1,600 do w.tick() end
        local core,s=w.manager:status(),w.entry:status()
        check(core.source.reason=="capture watchdog expired",
            "the watchdog ended it: "..tostring(core.source.reason))
        check(core.source.phase=="cleanup_unknown" and core.source.cleanup_unknown==true and core.bike_cleanup_complete~=true,
            "its cleanup is unknown: "..tostring(core.source.phase))
        check(w.manager:can_prepare_next_mount()~=true and w.manager:can_prepare_next_mount(504)~=true,
            "no clean successor: "..tostring(s.phase))
        local mounted,why=w.entry:mount()
        for _=1,300 do local p=w.entry:status().phase;if p~="stepping_off" and p~="preparing" then break end;w.tick() end
        check(w.entry:status().phase~="riding" and w.entry:status().phase~="mounting","and the next Mount does not start: "
            ..tostring(mounted).." "..tostring(why).." "..w.entry:status().phase)
        check(w.captures_admitted==2 and #w.creates==1,"nor asks the SDK for anything")
    end)
    case(function() -- A mount that made a body and then stopped is still accounted for as before.
        -- The menu opens as the SDK makes the body. That ride's end is accounted for through its Follow, as any ride's
        -- is: with the Follow's acknowledgement gone from Core's record, the bike is stuck, as it was before.
        local lines={}
        local w=Chain.new({create=function(v,...) v.game_menu=true;return reusing_sdk(v,...) end,
            log=function(line) lines[#lines+1]=line end})
        check(w.entry:mount(),"Mount accepted")
        for _=1,1000 do if w.manager:status().stop_latched then break end;w.tick() end
        w.game_menu=false
        for _=1,4000 do local p=w.entry:status().phase;if p=="skateboard" or p=="spent" or p=="blocked" then break end;w.tick() end
        for _=1,200 do w.tick() end
        local core,T=w.manager:status(),w.T
        check(#w.creates==1 and core.capture_attempted==true and T.spawn_requested==true and T.handoff_attempted==true,
            "a body was made and handed to a Follow: "..#w.creates.." "..tostring(core.stop_reason))
        check(T.completed_ack==true and w.manager:can_prepare_next_mount()==true,"its Follow completed and was acknowledged")
        check(not told(lines,"told: "..UNRESTED.lb_a),"and the rider is not told to let go")
        T.completed_ack=false
        check(w.manager:can_prepare_next_mount()~=true,"without that acknowledgement there is no clean successor")
        w.stock=100;w.tick(70)
        w.entry:mount()
        for _=1,300 do local p=w.entry:status().phase;if p~="stepping_off" and p~="preparing" then break end;w.tick() end
        local s=w.entry:status()
        check(s.phase=="blocked" and s.detail=="Prior lifecycle is not fully clean","and the next Mount stops for it: "
            ..tostring(s.phase).." "..tostring(s.detail))
    end)
    -- A Mount stopped while its capture waited for rest by something other than the watchdog. Each ends with the
    -- receipts the SDK gives on that path (native_input_pulse.cpp, input_lease_policy.h, as the fixture copies them),
    -- and is clean for the next Mount as the timed-out one is. From the lifecycle-safety review of a1fcb1bf, which
    -- drove these and found nothing native left held (night1 cases X2, X7, X9).
    local RIDE_RETURNING="The ride stopped. Going back to the skateboard."
    -- From the board: Mount, then hold `button` once it is getting on the bike, until the capture waits for rest.
    local function waiting_capture(w,button)
        w.tick(70)
        local mounted=w.entry:mount()
        for _=1,2000 do w.tick();if w.entry:status().phase=="mounting" then break end end
        w.pad.buttons[button or "a"]=true
        for _=1,200 do w.tick();if w.capture and w.capture.phase=="waiting_neutral" then break end end
        local src=w.manager:status().source
        return mounted and w.capture~=nil and w.capture.phase=="waiting_neutral" and src~=nil and src.phase=="waiting_neutral"
    end
    local function until_stop(w) for _=1,1000 do if w.manager:status().stop_latched then break end;w.tick() end end
    local function settle(w)
        for _=1,4000 do
            local p=w.entry:status().phase
            if p=="skateboard" or p=="spent" or p=="blocked" then break end
            w.tick()
        end
    end
    -- What such a stop leaves: one more capture admitted, no bike, the SDK holding no capture or lease, back on the
    -- board and a clean successor.
    local function stopped_clean(w,name)
        local core,s=w.manager:status(),w.entry:status()
        check(core.source.phase=="complete" and core.source.cleanup_unknown==false and core.bike_cleanup_complete==true,
            name..": its cleanup finished: "..tostring(core.source.phase).." "..tostring(core.source.reason))
        check(w.captures_admitted==2 and #w.creates==1 and w.capture==nil and w.passive==nil,
            name..": no bike asked for and the SDK holds nothing: "..w.captures_admitted.." "..#w.creates)
        check(s.phase=="skateboard" and w.stock==100,name..": back on the board, not spent: "..tostring(s.phase).." "..tostring(s.detail))
        check(w.manager:can_prepare_next_mount()==true,name..": a clean successor is available")
    end
    local function rides_next(w,lines,name)
        check(not told(lines,"told: "..UNRESTED.lb_a) and not told(lines,"told: "..STUCK)
            and times_told(lines,CANNOT.."Prior lifecycle is not fully clean")==0,
            name..": not told to let go, nor that the bike is stuck")
        check(player_remounts(w,1) and w.captures_admitted==3 and #w.creates==2,
            name..": the next Mount rides: "..tostring(w.entry:status().phase).." "..tostring(w.entry:status().detail))
    end
    case(function() -- The controller unplugged while the capture waits, plugged back in, and the next Mount rides.
        -- Seen: a game poll of the empty slot ends the stream, and the lease is revoked as source_unavailable. Not seen:
        -- the slot is not polled, and the lease runs out as expired, source_stale (input_lease_policy.h advance). Either
        -- way the SDK ends the waiting capture (capture_sync, authority_lost), and it owed nothing.
        for _,row in ipairs({{true,"complete/authority_lost revoked/source_unavailable"},
            {false,"complete/authority_lost expired/source_stale"}}) do
            local seen,receipts=row[1],row[2]
            local name="unplugged, "..(seen and "seen" or "not seen")
            local w,lines=back_on_board("lb_a")
            check(waiting_capture(w),name..": the capture waits for rest")
            w.unplug(seen)
            until_stop(w)
            check(w.manager:status().source.reason~="capture watchdog expired",name..": not the watchdog: "
                ..tostring(w.manager:status().source.reason))
            w.tick(60)
            w.replug()
            settle(w)
            stopped_clean(w,name)
            check(ended(w)==receipts,name..": the SDK's receipts: "..ended(w))
            rides_next(w,lines,name)
        end
    end)
    case(function() -- A menu opened while the capture waits, closed, and the next Mount rides.
        local w,lines=back_on_board("lb_a")
        check(waiting_capture(w),"menu: the capture waits for rest")
        w.game_menu=true
        until_stop(w)
        check(w.manager:status().source.reason~="capture watchdog expired","menu: not the watchdog: "
            ..tostring(w.manager:status().source.reason))
        w.tick(60);w.game_menu=false;w.pad.buttons.a=false
        settle(w)
        stopped_clean(w,"menu")
        check(ended(w)=="complete/menu_open revoked/menu_open","menu: the SDK's receipts: "..ended(w))
        check(told(lines,"told: "..RIDE_RETURNING),"menu: told the ride stopped")
        rides_next(w,lines,"menu")
    end)
    case(function() -- The SDK ends the waiting capture itself with the lease live, so the Source's release ends it released.
        -- Constructed: Capture::plan revokes for another filter's report (interference) without touching the lease.
        local w,lines=back_on_board("lb_a")
        check(waiting_capture(w),"capture ended: the capture waits for rest")
        check(w.revoke_capture("interference"),"capture ended: the SDK ends it")
        until_stop(w)
        check(w.manager:status().source.reason=="capture authority lost: interference","capture ended: the Source stops for it: "
            ..tostring(w.manager:status().source.reason))
        w.pad.buttons.a=false
        settle(w)
        stopped_clean(w,"capture ended")
        check(ended(w)=="complete/interference released/cancelled","capture ended: the SDK's receipts: "..ended(w))
        rides_next(w,lines,"capture ended")
    end)
    case(function() -- The capture watchdog with the controls at rest says only that the ride stopped.
        -- Constructed (w.capture_waits): the admitted capture never sees the rest the pad reads. Entry tells the rider
        -- to let go only when the pad is away from rest as the stop is told.
        local w,lines=back_on_board("lb_a")
        w.capture_waits=true
        w.tick(70)
        check(w.entry:mount(),"at rest: Mount accepted")
        for _=1,2000 do w.tick();if w.entry:status().phase=="mounting" then break end end
        until_stop(w)
        w.capture_waits=false
        settle(w)
        timed_out(w,"at rest",1,2)
        check(ended(w)=="complete/cancelled revoked/cancelled","at rest: the receipts: "..ended(w))
        check(told(lines,"told: "..RIDE_RETURNING) and not told(lines,"told: "..UNRESTED.lb_a),
            "at rest: told the ride stopped, not to let go")
        rides_next(w,lines,"at rest")
    end)
    case(function() -- A level change while the capture waits: the Mount in the other level is still refused, as before.
        -- What happens today, pinned. Core stops for the readiness it lost, the Source's cleanup finishes, and the
        -- Return to the board is refused in the other level. The cycle itself now counts as clean (at 9f871dae it did
        -- not), but the Mount is refused by the level and readiness Core reads at the press (cycle_checkpoint: rides do
        -- not carry on past a level change in this launch), as at 9f871dae. That is safe: the refusal comes before
        -- any lease is asked, and the SDK holds no capture or lease of the old cycle. The fixture's level change is
        -- only the level's name; it does not change the input context as the game's would.
        local w,lines=back_on_board("lb_a")
        check(waiting_capture(w),"level: the capture waits for rest")
        w.level="elsewhere"
        until_stop(w)
        w.pad.buttons.a=false
        settle(w)
        local core,s=w.manager:status(),w.entry:status()
        check(core.stop_reason=="fresh sampled upright/focus/context/fall readiness lost" and core.source.phase=="complete"
            and core.bike_cleanup_complete==true,"level: stopped for readiness and cleaned up: "..tostring(core.stop_reason))
        check(ended(w)=="complete/cancelled revoked/cancelled" and w.capture==nil and w.passive==nil,
            "level: the SDK holds nothing: "..ended(w))
        check(s.phase=="blocked" and s.detail=="Return did not finish: Stock request refused by fresh readiness or cancelled intent."
            and w.stock==504,"level: the Return is refused in the other level: "..tostring(s.phase).." "..tostring(s.detail))
        check(w.manager:can_prepare_next_mount()==true,"level: the cycle itself is clean")
        local leases,admitted=w.lease_n,w.captures_admitted
        local mounted,why=w.entry:mount()
        w.tick(300)
        check(not mounted and why==STUCK and w.entry:status().phase=="blocked"
            and times_told(lines,CANNOT.."Cycle archive/readiness changed or storage failed")==1,
            "level: the Mount in the other level is refused at the press: "..tostring(mounted).." "..tostring(why))
        check(w.lease_n==leases and w.captures_admitted==admitted and #w.creates==1 and w.capture==nil and w.passive==nil,
            "level: and asks the SDK for nothing")
    end)
    -- t53 (2026-11-15, BmxBeta_20261115_t53): the first Mount of the launch, on foot on a pavement beside a mailbox, two
    -- concrete blocks and a tree grate. 11:23:04.201 entry=preparing, .301 entry=surveying, .351 "Stopped: Survey floor
    -- changed; attempt ended." and entry=blocked attempts=1 core=idle bike_clean=nil. Nothing had been asked of the
    -- SDK: no lease, capture, body, Follow, pose or board. The next Mount, 9 s later in the same place, was told the
    -- bike was stuck, and so was every Mount after it. The log does not say which closing ray disagreed.
    local GROUND={lb_a="The ground here won't do for the bike. Move to open ground, then hold LB and press A.",
        y="The ground here won't do for the bike. Move to open ground, then press Y."}
    local FLOOR_STOP="Survey floor changed; attempt ended."
    local FLOOR_DETAIL="Survey floor changed; no mount requested. Move to open ground, then choose Mount again."
    local SURVEYS={{"older survey",nil},{"mount_surface",require("./mount_surface")}}
    -- Flat ground under every vertical ray and nothing in the way, as the chain's own probe, with the fraction
    -- world.probe gives on a hit (mount_surface.lua reads it). A closing check is the vertical ray, or the first of
    -- three, cast after an obstacle tick's horizontal ones (survey_step): while w.bad_closings is above zero, the
    -- next one reads the ground 1 m below the floor the survey measured, and w.closings_failed counts them.
    -- w.poses counts what is asked of the rider's pose.
    local function closing_ground(w)
        local after_obstacle=false
        w.bad_closings,w.closings_failed,w.poses=0,0,0
        w.R.world.probe=function(from,to)
            if from.y-to.y<=1 then after_obstacle=true;return {status="clear"} end
            local y=0
            if after_obstacle and w.bad_closings>0 then w.bad_closings-=1;w.closings_failed+=1;y=-1 end
            after_obstacle=false
            return {status="hit",position=vector.create(from.x,y,from.z),fraction=(from.y-y)/(from.y-to.y)}
        end
        local pose=w.R.skater.pose
        w.R.skater.pose=function(...) w.poses+=1;return pose(...) end
    end
    -- What the SDK has been asked for so far: leases, captures, Y pulses, bodies, Follows and poses.
    local function asked(w)
        return string.format("leases=%d captures=%d admitted=%d pulses=%d creates=%d follow=%s poses=%d",w.lease_n,
            w.capture_calls,w.captures_admitted,w.pulse_n,w.creates and #w.creates or 0,tostring(w.follow~=nil),w.poses)
    end
    local function survey_chain(survey,kind,options)
        local lines={}
        options=options or {}
        options.survey=survey;options.log=function(line) lines[#lines+1]=line end
        local w=Chain.new(options)
        closing_ground(w)
        check(w.entry:set_controls(kind),"controls: "..kind)
        return w,lines
    end
    -- Ticks until the Entry rides a mount after `from`, or stops for good.
    local function until_rides(w,from)
        for _=1,3000 do
            w.tick()
            if riding(w,from) or w.entry:status().phase=="blocked" then break end
        end
        return riding(w,from)
    end
    case(function() -- t53: the first Mount's survey reads its floor changed, then a Mount on good ground rides.
        for _,row in ipairs(SURVEYS) do for _,kind in ipairs({"lb_a","y"}) do
            local name=row[1].." "..kind
            local w,lines=survey_chain(row[2],kind)
            w.bad_closings=1
            check(w.entry:mount(),"t53: the first Mount starts: "..name)
            until_refused(w)
            local s,core=w.entry:status(),w.manager:status()
            check(w.closings_failed==1,"t53: its survey's closing check read the floor changed: "..name)
            check(s.phase=="preflight_refused" and s.attempts_used==1 and s.detail==FLOOR_DETAIL,
                "t53: the attempt waits for the next Mount rather than block: "..name.." "..s.phase.." "..tostring(s.detail))
            check(told(lines,"told: "..GROUND[kind]) and w.entry:help_line()==GROUND[kind] and not told(lines,"Stopped: "..FLOOR_STOP),
                "t53: the rider is told to move, not that anything broke: "..name.." "..tostring(w.entry:help_line()))
            check(w.lease_n==0 and w.capture_calls==0 and w.pulse_n==0 and w.follow==nil and w.poses==0 and w.session_owner==nil,
                "t53: the SDK was asked for nothing: "..name.." "..asked(w))
            check(core.phase=="idle" and core.used==false and core.startup.core_ready==false and next(w.records)==nil,
                "t53: no Core was made and nothing was stored: "..name.." "..tostring(core.phase))
            check(w.entry:next_start_state()==504,"t53: bike mode hands the next Y to the Mount: "..name)
            w.tick(math.ceil(9000/16))
            check(w.entry:help_line()==GROUND[kind],"t53: the line stays until a Mount starts again: "..name)
            local mounted,why=w.entry:mount()
            check(mounted and w.entry:status().phase=="preparing","t53: the next Mount surveys afresh: "..name.." "..tostring(why))
            check(until_rides(w,0),"t53: and rides: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            s=w.entry:status()
            check(s.attempts_used==1 and w.lease_n==1 and w.captures_admitted==1 and w.closings_failed==1,
                "t53: as the launch's first mount: "..name.." attempts="..s.attempts_used.." "..asked(w))
        end end
    end)
    case(function() -- The same after a ride and a Return, mounting on foot and from the board, the survey failing twice.
        for _,row in ipairs(SURVEYS) do for _,lane in ipairs({"on foot","from the board"}) do
            local name=row[1].." "..lane
            local w,lines=survey_chain(row[2],"lb_a",{create=reusing_sdk})
            w.mount_and_ride();w.ride_ms(500)
            check(w.entry:return_to_skateboard(),"Return accepted: "..name)
            until_board_or_blocked(w)
            check(w.entry:status().phase=="skateboard" and w.stock==100,"the Return reaches the board: "..name)
            if lane=="on foot" then w.stock=504 end
            w.tick(70)
            local before,pulses,from=asked(w),w.pulse_n,w.entry:status().attempts_used
            local fails=lane=="on foot" and 2 or 1
            w.bad_closings=fails
            check(w.entry:mount(),"Mount 2 starts: "..name)
            for attempt=1,fails do
                until_refused(w)
                local s=w.entry:status()
                check(w.closings_failed==attempt and s.phase=="preflight_refused" and s.attempts_used==from+1,
                    "survey "..attempt.." refused, and the cycle waits for the next Mount: "..name.." "..s.phase.." "..tostring(s.detail))
                check(times_told(lines,"told: "..GROUND.lb_a)==attempt and w.entry:help_line()==GROUND.lb_a,
                    "and the rider is told to move each time: "..name.." "..tostring(w.entry:help_line()))
                check(w.pulse_n==pulses+(lane=="on foot" and 0 or 1),"the only pulse is the step-off's own: "..name)
                check(asked(w)==(before:gsub("pulses=%d+","pulses="..w.pulse_n)),
                    "nothing else was asked of the SDK: "..name.." "..asked(w).." / "..before)
                w.tick(60)
                local mounted,why=w.entry:mount()
                check(mounted and w.entry:status().phase=="preparing","the next Mount surveys afresh: "..name.." "..tostring(why))
            end
            check(until_rides(w,from),"and rides: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            check(w.entry:status().attempts_used==from+1 and #w.creates==2 and w.captures_admitted==2,
                "as the launch's second mount: "..name.." "..asked(w))
        end end
    end)
    case(function() -- A refused survey uses none of the launch's mounts, and the cap of eight still holds for real ones.
        -- An older SDK that returns the body alone keeps the defensive cap (attempt_limit).
        local w=survey_chain(nil,"lb_a",{create=older_sdk})
        for used=1,8 do
            if used>1 then
                check(w.entry:return_to_skateboard(),"Return "..(used-1).." accepted")
                until_board_or_blocked(w)
                check(w.entry:status().phase=="skateboard","Return "..(used-1).." reaches the board")
                w.stock=504;w.tick(70)
            end
            w.bad_closings=1
            check(w.entry:mount(),"Mount "..used.." starts")
            until_refused(w)
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.attempts_used==used and #w.creates==used-1,
                "Mount "..used.."'s survey is refused before a body: "..s.phase.." attempts="..s.attempts_used)
            w.tick(60)
            check(w.entry:mount(),"Mount "..used.." is pressed again")
            check(until_rides(w,used-1) and w.entry:status().attempts_used==used and #w.creates==used,
                "and rides as mount "..used..": "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            w.ride_ms(300)
        end
        local s=w.entry:status()
        check(s.attempt_limit==8 and s.body_reuse==false and w.closings_failed==8,"eight refused surveys and eight rides")
        check(w.entry:return_to_skateboard(),"the eighth Return accepted")
        until_board_or_blocked(w)
        w.stock=504;w.tick(70)
        local leases=w.lease_n
        local mounted,why=w.entry:mount()
        check(not mounted and why=="All 8 mounts are used: restart the game to ride again." and w.lease_n==leases,
            "a ninth Mount is refused before anything is asked: "..tostring(why))
    end)
    case(function() -- A real fault in the same survey still ends the attempt, and the next Mount still refuses.
        for _,row in ipairs(SURVEYS) do
            local name=row[1]
            -- A record the first ride's proof does not allow, appearing while the survey runs: no ride writes one
            -- before its bike is asked for, so the floor change is no longer the only thing wrong.
            local w,lines=survey_chain(row[2],"lb_a")
            w.bad_closings=1
            w.on_tick=function()
                if w.entry:status().phase=="surveying" then w.records.bmx_bike_lifecycle_v1={schema=1,phase="following"} end
            end
            check(w.entry:mount(),"marker: the first Mount starts: "..name)
            until_refused(w)
            w.on_tick=nil
            local s=w.entry:status()
            check(w.closings_failed==1 and s.phase=="blocked" and s.detail==FLOOR_STOP and told(lines,"Stopped: "..FLOOR_STOP),
                "marker: the floor change with a record the proof refuses ends the attempt: "..name.." "..s.phase.." "..tostring(s.detail))
            check(not told(lines,"told: "..GROUND.lb_a),"marker: and is not told as somewhere to move: "..name)
            w.records.bmx_bike_lifecycle_v1=nil
            w.tick(60)
            local mounted,why=w.entry:mount()
            check(not mounted and why==STUCK and w.lease_n==0,"marker: the next Mount is refused: "..name.." "..tostring(why))
            -- The clock read backwards while the survey runs: the attempt ends there, before any closing check.
            w,lines=survey_chain(row[2],"lb_a")
            w.on_tick=function() if w.entry:status().phase=="surveying" then w.clock_offset=-1000 end end
            check(w.entry:mount(),"clock: the first Mount starts: "..name)
            until_refused(w)
            w.on_tick=nil
            s=w.entry:status()
            check(s.phase=="blocked" and s.detail=="Clock unavailable or reversed; attempt ended." and w.closings_failed==0,
                "clock: ends the attempt: "..name.." "..s.phase.." "..tostring(s.detail))
            mounted,why=w.entry:mount()
            check(not mounted and why==STUCK and w.lease_n==0,"clock: the next Mount is refused: "..name.." "..tostring(why))
        end
    end)
    -- The launch's first Mount with the rider down or in the air. The survey retry's reviewer constructed it (cases V10
    -- and V13, 2026-11-15; not a game trial): pressed ragdolled or airborne, the Mount went through its survey, the
    -- facade refused the bike for the rider ("Startup intent refused, cancelled or readiness lost"), and every later
    -- Mount of that launch was told the bike was stuck, though nothing had been asked of the SDK but storage. On foot the
    -- Mount chord is LB held and A pressed, and A is the game's jump. The rider can also go down or leave the ground
    -- after the bike was asked for, while the facade stages its modules one a tick (Core is made with the 26th).
    local KEY="bmx_bike_lifecycle_v1"
    local DOWN={{"knocked down","get_up",function(w,on) w.ragdoll=on;if on then w.wipeouts+=1 end end},
        {"in the air","not_standing",function(w,on) w.airborne=on end}}
    local function down_line(key,kind) return key=="get_up" and get_up_line(kind) or stand_line(kind) end
    -- Nothing asked of the SDK but storage, nothing stored, and the facade as it was before the first press.
    local function untouched(w)
        local s=w.manager:status()
        return w.lease_n==0 and w.capture_calls==0 and w.pulse_n==0 and w.follow==nil and w.poses==0
            and w.session_owner==nil and next(w.records)==nil and s.phase=="idle" and s.used==false and s.stop_latched~=true
            and s.startup.pending==false and s.startup.loaded==0 and s.startup.core_ready==false
    end
    -- Calls fn once the facade has staged `at` modules of the first Mount's startup, before Core is made.
    local function during_startup(w,at,fn)
        local done=false
        w.on_tick=function()
            local st=w.manager:status().startup
            if not done and type(st)=="table" and st.pending==true and st.core_ready==false and (st.loaded or 0)>=at then
                done=true;fn()
            end
        end
    end
    -- A wrapper over the facade (remount_chain_fixture's wrap_owner): w.answer(name,m,...) may answer a call itself.
    local function answering(m,w)
        return setmetatable({},{__index=function(_,k)
            local v=m[k]
            if type(v)~="function" then return v end
            return function(_,...)
                if w.answer then local out=w.answer(k,m,...);if out then return table.unpack(out,1,out.n) end end
                return v(m,...)
            end
        end})
    end
    case(function() -- V10/V13: the launch's first Mount pressed knocked down or in the air, again and again, then standing.
        for _,row in ipairs(SURVEYS) do for _,down in ipairs(DOWN) do for _,kind in ipairs({"lb_a","y"}) do
            local name=row[1]..", "..down[1]..", "..kind
            local line=down_line(down[2],kind)
            local w,lines=survey_chain(row[2],kind)
            down[3](w,true);w.tick(5)
            check(w.entry:mount() and w.entry:status().phase=="preparing","down: the first Mount starts its survey as before: "..name)
            until_refused(w)
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.attempts_used==1,
                "down: the Mount ends as a refusal the next Mount retries: "..name.." "..s.phase.." "..tostring(s.detail))
            check(told(lines,"told: "..line) and w.entry:help_line()==line and not told(lines,"told: "..STUCK),
                "down: the rider is told what to do: "..name.." "..tostring(w.entry:help_line()))
            check(times_told(lines,NOT_READY)==1,"down: the log says why, once: "..name)
            check(untouched(w),"down: nothing was asked of the SDK, nothing is stored and the facade is as before: "..name.." "..asked(w))
            check(w.entry:next_start_state()==504,"down: bike mode hands the next Y to the Mount: "..name)
            for again=1,3 do
                w.tick(30)
                check(w.entry:mount() and w.entry:status().phase=="preparing","down: pressed again, still down, a new survey starts: "..name)
                until_refused(w)
                s=w.entry:status()
                check(s.phase=="preflight_refused" and s.attempts_used==1 and times_told(lines,"told: "..line)==again+1 and untouched(w),
                    "down: and is refused the same way, using nothing: "..name.." press "..again.." "..s.phase)
            end
            down[3](w,false);w.tick(30)
            check(w.entry:mount(),"down: standing still, Mount starts: "..name)
            check(until_rides(w,0),"down: and rides: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            s=w.entry:status()
            check(s.attempts_used==1 and w.lease_n==1 and w.captures_admitted==1 and not told(lines,"told: "..STUCK),
                "down: as the launch's first mount: "..name.." attempts="..s.attempts_used.." "..asked(w))
        end end end
    end)
    case(function() -- Down or off the ground after the bike was asked for, before Core is made; and the chord's own jump.
        local rows={}
        for _,survey in ipairs(SURVEYS) do for _,at in ipairs({2,12,24}) do for _,down in ipairs(DOWN) do
            rows[#rows+1]={survey=survey,down=down,name=survey[1]..", "..down[1].." with "..at.." modules staged",
                arm=function(w) during_startup(w,at,function() down[3](w,true) end) end}
        end end end
        -- t14 (2026-11-14): the rider left the ground about 490 ms after A. In this chain (16 ms ticks) the shipped
        -- survey asks for the bike 128 ms after the press, and Core would be made 528 ms after it.
        rows[#rows+1]={survey=SURVEYS[2],down=DOWN[2],name="mount_surface, the chord's jump 490 to 1090 ms after the press",
            arm=function(w) local at=w.now;w.on_tick=function() w.airborne=w.now-at>=490 and w.now-at<1090 end end,
            timed=true}
        for _,row in ipairs(rows) do
            local w,lines=survey_chain(row.survey[2],"lb_a")
            local name=row.name
            local line=down_line(row.down[2],"lb_a")
            row.arm(w)
            check(w.entry:mount(),"startup: the first Mount starts: "..name)
            until_refused(w)
            if not row.timed then w.on_tick=nil end
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.attempts_used==1,
                "startup: the Mount ends as a refusal the next Mount retries: "..name.." "..s.phase.." "..tostring(s.detail))
            check(told(lines,"told: "..line) and times_told(lines,NOT_READY)==1 and not told(lines,"told: "..STUCK),
                "startup: the rider is told what to do: "..name.." "..tostring(w.entry:help_line()))
            check(untouched(w),"startup: nothing was asked of the SDK, nothing is stored and the facade is as before: "..name.." "..asked(w))
            w.tick(70)
            check(untouched(w),"startup: and it stays so: "..name)
            w.on_tick=nil;row.down[3](w,false);w.tick(5)
            -- The retry's admission stores its own record, not the given-back intent's.
            local stored
            w.on_tick=function()
                if stored==nil and w.manager:status().startup.pending==true then stored=w.records[KEY] or false end
            end
            check(w.entry:mount(),"startup: standing, Mount starts: "..name)
            check(until_rides(w,0),"startup: and rides: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            w.on_tick=nil
            check(type(stored)=="table" and stored.phase=="armed" and stored.used==true and stored.stop_latched==false,
                "startup: the retry stored its own record: "..name.." "..tostring(stored and stored.phase))
            s=w.entry:status()
            check(s.attempts_used==1 and w.lease_n==1 and w.captures_admitted==1,"startup: as the launch's first mount: "..name.." "..asked(w))
        end
    end)
    case(function() -- Off the ground once Core is made: that Core is stopped and cleaned up as before, never given back.
        for _,survey in ipairs(SURVEYS) do
            local name=survey[1]
            local w,lines=survey_chain(survey[2],"lb_a")
            local armed,phases=false,{}
            w.on_tick=function()
                local s=w.manager:status()
                if not armed and type(s.startup)=="table" and s.startup.core_ready==true then armed=true;w.airborne=true end
                phases[w.entry:status().phase]=true
            end
            check(w.entry:mount(),"core: the first Mount starts: "..name)
            for _=1,300 do w.tick();if armed then break end end
            for _=1,3 do w.tick() end
            check(armed and w.session_owner~=nil and w.manager:status().stop_latched==true,
                "core: a Core was made, and the rider leaving the ground stops it: "..name.." "..tostring(w.manager:status().stop_reason))
            -- Landed again: the cleanup does not wait on the rider. It ends blocked, or spent with the rider back on the
            -- board, as Mounts stopped after Core already did.
            w.airborne=false
            for _=1,6000 do w.tick();local p=w.entry:status().phase;if p=="blocked" or p=="spent" then break end end
            w.on_tick=nil
            local s=w.entry:status()
            check((s.phase=="blocked" or s.phase=="spent" and w.stock==100) and not phases.preflight_refused and times_told(lines,NOT_READY)==0
                and not told(lines,"told: "..stand_line("lb_a")),
                "core: it ends as before, never as a retry: "..name.." "..s.phase.." "..tostring(s.detail))
            w.airborne=false;w.tick(30)
            local mounted=w.entry:mount()
            check(not mounted and w.lease_n==0,"core: and the next Mount is still refused: "..name)
        end
    end)
    case(function() -- Mounts given back use none of the launch's mounts, and the cap of eight still holds for real ones.
        local w,lines=survey_chain(nil,"lb_a",{create=older_sdk})
        w.airborne=true;w.tick(5)
        for again=1,3 do
            check(w.entry:mount(),"cap: pressed in the air "..again)
            until_refused(w)
            check(w.entry:status().phase=="preflight_refused" and w.entry:status().attempts_used==1 and #w.creates==0,
                "cap: given back with no body: "..again)
            w.tick(30)
        end
        w.airborne=false;w.tick(30)
        check(w.entry:mount() and until_rides(w,0) and w.entry:status().attempts_used==1 and #w.creates==1,"cap: then rides as mount 1")
        w.ride_ms(300)
        for used=2,8 do
            check(w.entry:return_to_skateboard(),"cap: Return "..(used-1).." accepted")
            until_board_or_blocked(w)
            check(w.entry:status().phase=="skateboard","cap: Return "..(used-1).." reaches the board")
            w.stock=504;w.tick(70)
            check(w.entry:mount() and until_rides(w,used-1) and w.entry:status().attempts_used==used and #w.creates==used,
                "cap: rides as mount "..used..": "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            w.ride_ms(300)
        end
        check(w.entry:status().attempt_limit==8 and times_told(lines,NOT_READY)==3,"cap: eight rides after three Mounts given back")
        check(w.entry:return_to_skateboard(),"cap: the eighth Return accepted")
        until_board_or_blocked(w)
        w.stock=504;w.tick(70)
        local leases=w.lease_n
        local mounted,why=w.entry:mount()
        check(not mounted and why=="All 8 mounts are used: restart the game to ride again." and w.lease_n==leases,
            "cap: a ninth Mount is refused before anything is asked: "..tostring(why))
    end)
    case(function() -- A real fault at the same point is not the rider's: the first Mount still ends, and so do the next.
        for _,row in ipairs(SURVEYS) do
            local name=row[1]
            -- The facade's read of the game out of its shape (the level unreadable), with the rider in the air.
            local w,lines=survey_chain(row[2],"lb_a")
            local level=w.R.level.current
            w.airborne=true
            w.on_tick=function()
                if w.entry:status().phase=="awaiting_mount" then w.R.level.current=function() error("level unreadable",0) end end
            end
            check(w.entry:mount(),"fault: starts: "..name)
            until_refused(w);w.on_tick=nil;w.R.level.current=level
            local s=w.entry:status()
            check(s.phase=="blocked" and not told(lines,"told: "..stand_line("lb_a")) and w.manager:status().used==true
                and w.records[KEY]~=nil,"fault: a read out of shape ends the first Mount: "..name.." "..s.phase)
            local mounted,why=w.entry:mount()
            check(not mounted and why==STUCK,"fault: and the next Mount is refused: "..name.." "..tostring(why))
            -- The facade's stock request with the rider in the air never gives back a Mount that ended.
            w.manager:request_stock_toggle(0)
            check(w.manager:status().used==true and w.records[KEY]~=nil,"fault: a stock request does not give it back: "..name)
            -- The level changes while the facade stages its modules, with the rider in the air.
            w,lines=survey_chain(row[2],"lb_a")
            during_startup(w,12,function() w.level="elsewhere";w.airborne=true end)
            check(w.entry:mount(),"level: starts: "..name)
            until_refused(w);w.on_tick=nil
            s=w.entry:status()
            check(s.phase=="blocked" and times_told(lines,NOT_READY)==0,"level: a level change is not the rider's: "..name.." "..s.phase)
            mounted=w.entry:mount()
            check(not mounted,"level: and the next Mount is refused: "..name)
            -- Removing the given-back intent's record raises.
            w,lines=survey_chain(row[2],"lb_a")
            local set=w.R.storage.set
            w.R.storage.set=function(k,v) if k==KEY and v==nil then error("storage refused",0) end;return set(k,v) end
            w.airborne=true
            check(w.entry:mount(),"storage: starts: "..name)
            until_refused(w)
            s=w.entry:status()
            check(s.phase=="blocked" and w.manager:status().cleanup_unknown==true and times_told(lines,"told: "..stand_line("lb_a"))==0,
                "storage: a record that cannot be removed ends the Mount, with the fault kept: "..name.." "..s.phase)
            mounted,why=w.entry:mount()
            check(not mounted and why==STUCK,"storage: and the next Mount is refused: "..name.." "..tostring(why))
            -- Another record appears while the survey runs: the facade gives the Mount back, the Entry's proof refuses.
            w,lines=survey_chain(row[2],"lb_a")
            w.airborne=true
            w.on_tick=function() if w.entry:status().phase=="surveying" then w.records.other={schema=1} end end
            check(w.entry:mount(),"record: starts: "..name)
            until_refused(w);w.on_tick=nil
            s=w.entry:status()
            check(s.phase=="blocked" and s.mount_requested==true and not told(lines,"told: "..stand_line("lb_a")),
                "record: the Entry's own proof refuses, and the Mount stays counted as asked for: "..name.." "..s.phase)
            -- The same record appearing while the facade stages its modules, and the rider leaving the ground then.
            w,lines=survey_chain(row[2],"lb_a")
            during_startup(w,12,function() w.records.other={schema=1};w.airborne=true end)
            check(w.entry:mount(),"record in startup: starts: "..name)
            until_refused(w);w.on_tick=nil
            s=w.entry:status()
            check(s.phase=="blocked" and not told(lines,"told: "..stand_line("lb_a")),
                "record in startup: the Entry's own proof refuses: "..name.." "..s.phase.." "..tostring(s.detail))
            mounted=w.entry:mount()
            check(not mounted,"record in startup: and the next Mount is refused: "..name)
        end
        -- Answers the Entry gets, not the facade's: another refusal, and the rider's reason over an owner not as before.
        local function wrapped(answer)
            local lines={}
            local w=Chain.new({survey=SURVEYS[2][2],log=function(line) lines[#lines+1]=line end,wrap_owner=answering})
            closing_ground(w)
            w.answer=answer(w)
            w.airborne=true
            check(w.entry:mount(),"answer: starts")
            until_refused(w)
            return w,lines,w.entry:status()
        end
        local w,lines,s=wrapped(function()
            return function(k) if k=="request_mount" then return table.pack(false,"Closed immutable playable grade required") end end
        end)
        check(s.phase=="blocked" and not told(lines,"told: "..stand_line("lb_a")) and times_told(lines,NOT_READY)==0,
            "answer: a refusal that is not the rider's ends the Mount: "..s.phase)
        w,lines,s=wrapped(function(v)
            return function(k,m,...)
                if k=="request_mount" then
                    local out=table.pack(m:request_mount(...))
                    v.answer=function(name,owner) if name=="status" then local t=table.clone(owner:status());t.used=true;return table.pack(t) end end
                    return out
                end
            end
        end)
        check(s.phase=="blocked" and s.mount_requested==true and not told(lines,"told: "..stand_line("lb_a")),
            "answer: the rider's reason with an owner that is not as before ends the Mount: "..s.phase)
        -- An owner that reads as before the press again, during its startup, with a reason the Entry has no words for.
        w,lines,s=wrapped(function(v)
            local before=table.clone(v.manager:status())
            before.detail="constructed reason"
            return function(k,m,...)
                if k=="request_mount" then
                    v.airborne=false
                    local out=table.pack(m:request_mount(...))
                    v.answer=function(name) if name=="status" or name=="step" then return table.pack(table.clone(before)) end end
                    return out
                end
            end
        end)
        check(s.phase=="blocked" and times_told(lines,NOT_READY)==0 and not told(lines,"told: "..stand_line("lb_a"))
            and s.detail=="The first Mount was given back, but the owner or storage is not clear; no retry."
            and times_told(lines,CANNOT.."constructed reason")==0,
            "answer: an owner as before again, with a reason the Entry has no words for, ends the Mount: "..s.phase.." "
            ..tostring(s.detail))
        -- The clock read backwards inside the facade's admission, with the rider in the air.
        w,lines,s=wrapped(function(v)
            return function(k,m,...)
                if k=="request_mount" then
                    local now,reads=v.R.time.now,0
                    v.R.time.now=function() reads+=1;return reads>=2 and v.now-1000 or v.now end
                    local out=table.pack(m:request_mount(...))
                    v.R.time.now=now
                    return out
                end
            end
        end)
        check(s.phase=="blocked" and times_told(lines,NOT_READY)==0,"answer: a clock that read backwards ends the Mount: "..s.phase)
        -- A stock request staged by the facade, with the rider then leaving the ground, ends as before.
        w=survey_chain(nil,"lb_a")
        check(w.manager:request_stock_toggle(0)==true and w.manager:status().startup.pending==true,"stock: the facade stages a stock request")
        w.airborne=true;w.tick(3)
        check(w.manager:status().stock_toggle_blocked==true and w.manager:status().startup.pending==false,
            "stock: and that request, losing the rider, is not given back")
    end)
    -- The review of the first-Mount give-back (2026-11-15, constructed cases R1 to R3; not a game trial) found Mounts
    -- given back that something other than the rider had ended, and a given-back Mount whose words were not true of
    -- the rider. Each case below ends as before the give-back when anything but the rider went wrong.
    local function until_settled(w)
        for _=1,3000 do
            w.tick();local p=w.entry:status().phase
            if p=="preflight_refused" or p=="blocked" or p=="riding" or p=="spent" or p=="skateboard" then break end
        end
        return w.entry:status().phase
    end
    local GIVEN=" given back before the game was asked for a bike. "
    case(function() -- R1: the record the facade's admission writes for a rider standing ready cannot be written.
        for _,row in ipairs(SURVEYS) do for _,mode in ipairs({"raises","answers false"}) do
            local name=row[1]..", the second write "..mode
            local w,lines=survey_chain(row[2],"lb_a")
            local set,writes=w.R.storage.set,0
            w.R.storage.set=function(k,v)
                if k==KEY and v~=nil then
                    writes+=1
                    if writes==2 then if mode=="raises" then error("storage refused",0) end;return false end
                end
                return set(k,v)
            end
            check(w.entry:mount(),"write: starts: "..name)
            until_refused(w)
            w.R.storage.set=set
            local s,m=w.entry:status(),w.manager:status()
            -- The admission writes its record a second time only once it has read the rider standing ready.
            check(writes==2,"write: the admission read the rider standing ready and wrote its record again: "..name.." "..writes)
            check(s.phase=="blocked" and m.phase=="blocked" and m.used==true and m.cleanup_unknown==true,
                "write: a record that cannot be written ends the Mount, with the fault kept: "..name.." "..s.phase.." "
                ..tostring(m.phase).." cleanup_unknown="..tostring(m.cleanup_unknown))
            check(times_told(lines,NOT_READY)==0 and not told(lines,"told: "..stand_line("lb_a"))
                and not told(lines,"told: "..get_up_line("lb_a")),"write: and nothing is said about standing: "..name)
            local mounted,why=w.entry:mount()
            check(not mounted and why==STUCK,"write: and the next Mount is refused: "..name.." "..tostring(why))
        end end
    end)
    case(function() -- R2: removing the record answers false, without raising, at admission and during startup.
        for _,row in ipairs(SURVEYS) do for _,at in ipairs({"admission","startup"}) do
            local name=row[1]..", at "..at
            local w,lines=survey_chain(row[2],"lb_a")
            local set=w.R.storage.set
            w.R.storage.set=function(k,v) if k==KEY and v==nil then return false end;return set(k,v) end
            if at=="admission" then w.airborne=true else during_startup(w,12,function() w.airborne=true end) end
            check(w.entry:mount(),"removal: starts: "..name)
            until_refused(w);w.on_tick=nil
            local s,m=w.entry:status(),w.manager:status()
            check(w.records[KEY]~=nil and m.phase=="blocked" and m.used==true and m.cleanup_unknown==true,
                "removal: an answer other than none is a removal that failed, and the facade keeps the fault: "..name.." "
                ..tostring(m.phase).." cleanup_unknown="..tostring(m.cleanup_unknown))
            check(s.phase=="blocked" and times_told(lines,NOT_READY)==0 and not told(lines,"told: "..stand_line("lb_a")),
                "removal: and the Mount ends: "..name.." "..s.phase)
            w.R.storage.set=set;w.airborne=false;w.tick(30)
            local mounted,why=w.entry:mount()
            check(not mounted and why==STUCK,"removal: and the next Mount is refused: "..name.." "..tostring(why))
        end end
    end)
    case(function() -- A Stop or an unload that comes inside the facade's own SDK calls, with the rider then in the air.
        for _,row in ipairs(SURVEYS) do for _,at in ipairs({"admission","startup"}) do for _,how in ipairs({"Stop","unload"}) do
            local name=row[1]..", "..how.." inside the "..at
            local w,lines=survey_chain(row[2],"lb_a",{wrap_owner=answering})
            local inside,done=false,false
            -- request_mount is the facade's admission; step runs its startup. Only a call made from inside one counts.
            w.answer=function(k,m,...)
                if at=="admission" and k=="request_mount" or at=="startup" and k=="step" then
                    inside=true;local out=table.pack(m[k](m,...));inside=false;return out
                end
            end
            local telemetry=w.R.skater.telemetry
            w.R.skater.telemetry=function(...)
                local st=w.manager:status()
                if inside and not done and (at=="admission" and st.phase=="armed"
                    or at=="startup" and st.phase=="startup" and (st.startup.loaded or 0)>=12) then
                    done=true;w.airborne=true
                    if how=="Stop" then w.manager:request_stop("constructed Stop") else w.manager:unload() end
                end
                return telemetry(...)
            end
            check(w.entry:mount(),"inside: starts: "..name)
            local p=until_settled(w)
            local m=w.manager:status()
            check(done,"inside: the "..how.." came inside the "..at..": "..name)
            check(m.stop_latched==true and m.phase~="idle" and (how~="unload" or m.unloaded==true),
                "inside: the facade keeps the "..how.." and does not give the Mount back: "..name.." "..tostring(m.phase)
                .." stop="..tostring(m.stop_reason).." unloaded="..tostring(m.unloaded))
            check(p~="preflight_refused" and times_told(lines,NOT_READY)==0 and not told(lines,"told: "..stand_line("lb_a")),
                "inside: and the Entry is not told the rider was the reason: "..name.." "..p)
        end end end
    end)
    -- A rider still standing ready whose bound facts changed while the facade staged its modules: they got on the board
    -- (stock state 504 to 100), or the game counted a wipeout. Nothing native is owed, so the Mount is given back, in
    -- words true of what was read. Any other change of those facts is not known to be the rider's and ends the Mount.
    local CHANGED={
        {"onto the board","Rider got on the skateboard while the bike got ready","step_off",
            {lb_a="Step off your skateboard with Y, then hold LB and press A.",y="Press Y to get on the bike."},
            "Step off the skateboard, then choose Mount again.",function(w) w.stock=100 end},
        {"a wipeout counted","Rider wiped out while the bike got ready","moved",
            {lb_a=moved_line("lb_a"),y=moved_line("y")},"Stand still, then choose Mount again.",function(w) w.wipeouts+=1 end}}
    case(function() -- R3: still standing ready, on the board or with a wipeout counted during startup.
        for _,row in ipairs(SURVEYS) do for _,change in ipairs(CHANGED) do for _,kind in ipairs({"lb_a","y"}) do
            local name=row[1]..", "..change[1]..", "..kind
            local w,lines=survey_chain(row[2],kind)
            during_startup(w,12,function() change[6](w) end)
            check(w.entry:mount(),"changed: starts: "..name)
            until_refused(w);w.on_tick=nil
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.attempts_used==1 and s.detail==change[2]..";"..GIVEN..change[5],
                "changed: the Mount ends as a refusal the next Mount retries, saying what was read: "..name.." "..s.phase
                .." "..tostring(s.detail))
            check(times_told(lines,CANNOT..change[2])==1 and times_told(lines,NOT_READY)==0,"changed: the log says why, once: "..name)
            check(told(lines,"told: "..change[4][kind]) and w.entry:help_line()==change[4][kind] and not told(lines,"told: "..stand_line(kind))
                and not told(lines,"told: "..STUCK),"changed: the rider is told what to do: "..name.." "..tostring(w.entry:help_line()))
            check(untouched(w),"changed: nothing was asked of the SDK and nothing is stored: "..name.." "..asked(w))
            w.stock=504;w.tick(30)
            check(w.entry:mount() and until_rides(w,0),"changed: on foot again, the next Mount rides: "..name.." "..w.entry:status().phase)
            check(w.entry:status().attempts_used==1 and w.lease_n==1,"changed: as the launch's first mount: "..name.." "..asked(w))
        end end end
    end)
    case(function() -- A rider not standing ready, at admission and during startup: the detail says the Mount was given back.
        for _,row in ipairs(SURVEYS) do for _,at in ipairs({"admission","startup"}) do
            local name=row[1]..", in the air at "..at
            local w=survey_chain(row[2],"lb_a")
            if at=="admission" then w.airborne=true else during_startup(w,12,function() w.airborne=true end) end
            check(w.entry:mount(),"not ready: starts: "..name)
            until_refused(w);w.on_tick=nil
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.detail=="Rider is not standing ready;"..GIVEN.."Stand on the ground, then choose Mount again.",
                "not ready: the detail says the Mount was given back: "..name.." "..tostring(s.detail))
        end end
    end)
    case(function() -- Changes not known to be the rider's: the count going down, and on the board with a wipeout counted too.
        local OTHER={{"the wipeout count going down",function(w) w.wipeouts-=1 end,function(w) w.wipeouts=2 end},
            {"onto the board with a wipeout counted",function(w) w.stock=100;w.wipeouts+=1 end},
            {"the wipeout count unreadable at the press, then read",function(w) w.wipeouts=1 end,function(w) w.wipeouts=nil end},
            {"the wipeout count read at the press, then unreadable",function(w) w.wipeouts=nil end}}
        for _,row in ipairs(SURVEYS) do for _,other in ipairs(OTHER) do
            local name=row[1]..", "..other[1]
            local w,lines=survey_chain(row[2],"lb_a")
            if other[3] then other[3](w) end
            during_startup(w,12,function() other[2](w) end)
            check(w.entry:mount(),"other change: starts: "..name)
            until_refused(w);w.on_tick=nil
            local s,m=w.entry:status(),w.manager:status()
            check(s.phase=="blocked" and m.used==true and m.stop_latched==true and times_told(lines,NOT_READY)==0
                and times_told(lines,CANNOT..CHANGED[1][2])==0 and times_told(lines,CANNOT..CHANGED[2][2])==0
                and m.stop_reason=="sampled startup readiness or bound direction changed",
                "other change: a change not known to be the rider's ends the Mount as before: "..name.." "..s.phase.." "
                ..tostring(m.stop_reason))
        end end
    end)
    -- t61 (2026-11-15, BmxBeta_20261115_t61): the trial copy pressed the launch's first Mount at 15:56:27.815 while the
    -- opening hub was still up (the launch log's "Front page: drawn over the Hub" at 15:56:15.584; the trial script sends
    -- Escape about 74 s after it starts) and the rider, lifted 12 m, was falling and then ragdolled. The Entry stayed
    -- "preparing" until "Stopped: Preparation timed out; no mount was requested." at 15:56:57.832, 30 s after the
    -- entry=preparing line of 15:56:27.832, and every later Mount, also once the rider stood, was told the bike was stuck.
    -- prep_step reads nothing of the rider. It waits for environment(true), and for world.physics.prepare, which it
    -- asks at most 20 times; 20 refusals 100 ms apart end it in about 2 s, so a 30 s end is environment(true) answering
    -- no on all but at most 19 ticks. The log does not say which of its facts (focused, in play, no game menu) was false.
    -- Nothing but prepare, the clock, focus, menu and storage reads had been asked of the SDK, and the SDK's prepare
    -- keeps no owner, definition, slot or body (owned_bodies.cpp prepare). Reproduced here as constructed cases only.
    local PREP_STOP="Preparation timed out; no mount was requested."
    local MENU_WAIT={lb_a="The bike can't get ready while a menu or loading screen is up or the game is in the background. Close menus, then hold LB and press A.",
        y="The bike can't get ready while a menu or loading screen is up or the game is in the background. Close menus, then press Y."}
    local PREP_LATE={lb_a="The bike wasn't ready in time. Hold LB and press A to try again.",
        y="The bike wasn't ready in time. Press Y to try again."}
    -- The SDK's PREP_PHASE refusal (owned_bodies.cpp eligible() false): a multiplayer session or a lobby being
    -- joined, but also a level loading, a context not ready or a late tick, so the line does not say the rider is online.
    local PREP_ONLINE={lb_a="The game wasn't ready for the bike. Leave any online session, wait, then hold LB and press A.",
        y="The game wasn't ready for the bike. Leave any online session, wait, then press Y."}
    local STALE={lb_a="The bike waited too long. Close menus and let go of the controls, then hold LB and press A.",
        y="The bike waited too long. Close menus and let go of the controls, then press Y."}
    local MENU_HELP="Getting the bike ready once menus are closed."
    local WAIT_HELP="Close menus and let go of the controls."
    -- A Mount that waits only for a button the mod keeps has read no menu open (mount_step), so its line names none.
    local HOLD_HELP="Let go of the controls to get on the bike."
    local STALE_STOP="survey older than 45 s"
    local PREP_REASONS={"native body producer setup pending; call prepare again explicitly",
        "waiting for a fresh qualified 60 Hz physics step","owned bodies require the current local client phase outside multiplayer"}
    -- What keeps the game out of plain play: the hub reads not in play in the SDK's focus (gameplay), a game menu
    -- reads open in menu.game, and another window in front reads not focused.
    local AWAY={{"the opening hub",function(w,on) w.gameplay=not on end},{"a game menu",function(w,on) w.game_menu=on end},
        {"the game in the background",function(w,on) w.focused=not on end}}
    -- Counts the Entry's world.physics.prepare calls; the next w.not_ready of them answer with the SDK's `reason`.
    local function counting_prepare(w,reason)
        w.prepares,w.not_ready=0,0
        w.R.world.physics.prepare=function()
            w.prepares+=1
            if w.not_ready>0 then w.not_ready-=1;return false,reason or PREP_REASONS[2] end
            return true
        end
    end
    -- Ticks while the Entry stays in `phase`, at most limit ticks.
    local function until_leaves(w,phase,limit)
        for _=1,limit or 2500 do if w.entry:status().phase~=phase then break end;w.tick() end
    end
    local function starts_with(s,prefix) return type(s)=="string" and string.sub(s,1,#prefix)==prefix end
    case(function() -- t61: the first Mount pressed with the opening hub, a game menu or another window in front.
        for _,row in ipairs(SURVEYS) do for i,away in ipairs(AWAY) do for _,kind in ipairs({"lb_a","y"}) do
            local name=row[1]..", "..away[1]..", "..kind
            -- t61's own shape: the hub up and the rider down. The others stand, so the HUD's line can be read after the notice.
            local down=i==1
            local w,lines=survey_chain(row[2],kind)
            counting_prepare(w)
            away[2](w,true);if down then DOWN[1][3](w,true) end;w.tick(5)
            local pressed=w.now
            check(w.entry:mount() and w.entry:status().phase=="preparing","t61: the first Mount starts preparing: "..name)
            w.tick(30)
            check(w.entry:help_line()==MENU_HELP,"t61: the HUD says the bike waits for menus to close: "..name.." "..tostring(w.entry:help_line()))
            until_leaves(w,"preparing")
            local s=w.entry:status()
            check(w.prepares==0 and s.prepare_calls==0,"t61: prepare was never asked while the game was not in plain play: "..name)
            check(w.now-pressed>=30000 and w.now-pressed<30032,"t61: the wait ends at the 30 s limit: "..name.." "..(w.now-pressed))
            check(s.phase=="preflight_refused" and s.attempts_used==1 and starts_with(s.detail,"Preparation timed out; no mount requested."),
                "t61: the Mount ends as a refusal the next Mount retries: "..name.." "..s.phase.." "..tostring(s.detail))
            check(told(lines,"told: "..MENU_WAIT[kind]) and w.entry:help_line()==MENU_WAIT[kind]
                and not told(lines,"Stopped: "..PREP_STOP) and not told(lines,"told: "..STUCK),
                "t61: the rider is told what held the bike and what to do: "..name.." "..tostring(w.entry:help_line()))
            check(untouched(w),"t61: nothing was asked of the SDK, nothing is stored and the facade is as before: "..name.." "..asked(w))
            check(w.entry:next_start_state()==504,"t61: bike mode hands the next Y to the Mount: "..name)
            w.tick(math.ceil(5000/16))
            check(w.entry:help_line()==(down and "Press A to get up." or MENU_WAIT[kind]),
                "t61: once the notice is gone the line stays, or asks a rider who is down to get up: "..name.." "..tostring(w.entry:help_line()))
            if kind=="lb_a" then
                -- Pressed again with the game still away: a fresh 30 s, not what was left of the first.
                pressed=w.now
                check(w.entry:mount() and w.entry:status().phase=="preparing" and w.entry:status().prepare_calls==0,
                    "t61: pressed again, a new preparation starts: "..name)
                w.tick(math.ceil(29000/16))
                check(w.entry:status().phase=="preparing","t61: with its own 30 s: "..name.." "..w.entry:status().phase)
                until_leaves(w,"preparing")
                s=w.entry:status()
                check(s.phase=="preflight_refused" and w.now-pressed>=30000 and w.now-pressed<30032 and times_told(lines,"told: "..MENU_WAIT[kind])==2
                    and untouched(w),"t61: and is refused the same way, using nothing: "..name.." "..s.phase)
            end
            away[2](w,false);if down then DOWN[1][3](w,false) end;w.tick(30)
            check(w.entry:mount() and w.entry:help_line()~=MENU_HELP,"t61: back in the game, Mount starts, and the HUD no longer names a menu: "..name)
            check(until_rides(w,0),"t61: and rides: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            s=w.entry:status()
            check(s.attempts_used==1 and w.lease_n==1 and w.captures_admitted==1 and w.prepares==1 and not told(lines,"told: "..STUCK),
                "t61: as the launch's first mount: "..name.." attempts="..s.attempts_used.." prepares="..w.prepares.." "..asked(w))
        end end end
    end)
    case(function() -- The first Mount's preparation that the SDK does not answer ready: by its 20 calls, or past 30 s after one.
        for _,row in ipairs(SURVEYS) do for i,reason in ipairs(PREP_REASONS) do for _,kind in ipairs(i==3 and {"lb_a","y"} or {i==2 and "y" or "lb_a"}) do
            local name=row[1]..", "..reason..", "..kind
            local words=i==3 and PREP_ONLINE or PREP_LATE
            local w,lines=survey_chain(row[2],kind)
            counting_prepare(w,reason)
            w.not_ready=25
            -- One case with the rider down while it prepares: the HUD asks them to get up, as the Mount will need.
            local down=i==1
            if down then DOWN[1][3](w,true) end
            local pressed=w.now
            check(w.entry:mount(),"calls: the first Mount starts: "..name)
            w.tick(math.ceil(600/16))
            check(w.entry:help_line()==(down and "Press A to get up." or "Getting the bike ready: stand still."),
                "calls: the HUD line while it prepares: "..name.." "..tostring(w.entry:help_line()))
            until_leaves(w,"preparing")
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.attempts_used==1 and s.prepare_calls==20 and w.prepares==20 and w.now-pressed<30000,
                "calls: twenty answers not ready end it as a refusal: "..name.." "..s.phase.." calls="..s.prepare_calls.." "..tostring(s.detail))
            check(told(lines,"told: "..words[kind]) and w.entry:help_line()==words[kind] and not told(lines,"Stopped: "..PREP_STOP),
                "calls: the rider is told what held the bike: "..name.." "..tostring(w.entry:help_line()))
            check(untouched(w),"calls: nothing else was asked: "..name.." "..asked(w))
            w.tick(100)
            check(w.prepares==20,"calls: and no prepare goes on once it ended: "..name)
            if down then DOWN[1][3](w,false);w.tick(30) end
            check(w.entry:mount() and w.entry:status().prepare_calls==0 and w.entry:status().survey_state=="not_started",
                "calls: the next Mount starts its own preparation: "..name)
            check(until_rides(w,0),"calls: and rides once the SDK is ready: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            s=w.entry:status()
            check(s.attempts_used==1 and s.prepare_calls==6 and w.prepares==26 and w.lease_n==1,
                "calls: as the launch's first mount, with its own count of calls: "..name.." calls="..s.prepare_calls)
        end end end
        -- A prepare answered ready, but the clock read after it is past the 30 s: the second test of the limit. In the
        -- first, a Mount before it was refused for the multiplayer phase, which says nothing about this one.
        for j,row in ipairs(SURVEYS) do
            local name=row[1]
            local w,lines=survey_chain(row[2],"lb_a")
            counting_prepare(w,PREP_REASONS[3])
            if j==1 then
                w.not_ready=20
                check(w.entry:mount(),"late: an earlier Mount starts: "..name)
                until_leaves(w,"preparing")
                check(w.entry:status().phase=="preflight_refused" and w.entry:help_line()==PREP_ONLINE.lb_a,
                    "late: the earlier Mount is told the PREP_PHASE line: "..name.." "..tostring(w.entry:help_line()))
                w.prepares=0
            end
            local ready=w.R.world.physics.prepare
            w.R.world.physics.prepare=function() w.clock_offset=31000;return ready() end
            check(w.entry:mount(),"late: the first Mount starts: "..name)
            until_leaves(w,"preparing")
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.attempts_used==1 and w.prepares==1 and told(lines,"told: "..PREP_LATE.lb_a)
                and w.entry:help_line()==PREP_LATE.lb_a and untouched(w),"late: a clock past the limit after the call ends it as a refusal: "..name.." "..s.phase.." "..tostring(s.detail))
            w.R.world.physics.prepare=ready
            check(w.entry:mount() and until_rides(w,0) and w.entry:status().attempts_used==1,"late: the next Mount rides: "..name)
        end
    end)
    case(function() -- A passing survey that goes stale while the Mount waits for a menu, the overlay or a button the mod keeps.
        local WAITS={{"a game menu",function(w,on) w.game_menu=on end},{"the overlay",function(w,on) w.interface_open=on end},
            {"a held button",function(w,on) w.held=on end}}
        for _,row in ipairs(SURVEYS) do for j,hold in ipairs(WAITS) do
            local kind=j==1 and "y" or "lb_a"
            local name=row[1]..", "..hold[1]..", "..kind
            local w,lines=survey_chain(row[2],kind)
            w.held=false
            check(w.entry:set_input_hold(function() return w.held end),"stale: the hold is set: "..name)
            local opened
            w.on_tick=function() if not opened and w.entry:status().phase=="awaiting_mount" then opened=w.now;hold[2](w,true) end end
            check(w.entry:mount(),"stale: the first Mount starts: "..name)
            for _=1,200 do w.tick();if opened then break end end
            w.on_tick=nil
            w.tick(math.ceil(44000/16))
            check(opened and w.entry:status().phase=="awaiting_mount" and w.entry:help_line()==(j==3 and HOLD_HELP or WAIT_HELP),
                "stale: the Mount waits, saying what for: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:help_line()))
            if j~=3 then w.tick(math.ceil(2000/16));hold[2](w,false) end
            until_leaves(w,"awaiting_mount",400)
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.attempts_used==1 and starts_with(s.detail,STALE_STOP.."; no mount requested."),
                "stale: the old survey ends as a refusal the next Mount retries: "..name.." "..s.phase.." "..tostring(s.detail))
            check(told(lines,"told: "..STALE[kind]) and w.entry:help_line()==STALE[kind] and not told(lines,"Stopped: "..STALE_STOP)
                and not told(lines,"told: "..STUCK),"stale: the rider is told what to do: "..name.." "..tostring(w.entry:help_line()))
            check(untouched(w),"stale: nothing was asked of the SDK: "..name.." "..asked(w))
            hold[2](w,false);w.tick(30)
            check(w.entry:mount() and w.entry:status().survey_state=="not_started","stale: the next Mount surveys afresh: "..name)
            check(until_rides(w,0) and w.entry:status().attempts_used==1 and w.lease_n==1,
                "stale: and rides as the launch's first mount: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
        end end
    end)
    case(function() -- A held button and a game menu together at the Mount's request: the menu is named only while it is open.
        -- t741, t743 and t748 (2026-11-26) showed 'Close menus' for the held chord's wait with no menu open.
        for _,row in ipairs(SURVEYS) do for _,kind in ipairs({"lb_a","y"}) do
            local name=row[1]..", "..kind
            local w=survey_chain(row[2],kind)
            w.held=false
            check(w.entry:set_input_hold(function() return w.held end),"hold and menu: the hold is set: "..name)
            local opened
            w.on_tick=function() if not opened and w.entry:status().phase=="awaiting_mount" then opened=true;w.held=true;w.game_menu=true end end
            check(w.entry:mount(),"hold and menu: the first Mount starts: "..name)
            for _=1,200 do w.tick();if opened then break end end
            w.on_tick=nil;w.tick(10)
            local s=w.entry:status()
            check(opened and s.phase=="awaiting_mount" and not s.hold_waiting and w.entry:help_line()==WAIT_HELP,
                "hold and menu: with the menu open the line names it: "..name.." "..s.phase.." "..tostring(w.entry:help_line()))
            w.game_menu=false;w.tick(10)
            s=w.entry:status()
            check(s.phase=="awaiting_mount" and s.hold_waiting and w.entry:help_line()==HOLD_HELP,
                "hold and menu: the menu closed, the hold still on: "..name.." "..s.phase.." "..tostring(w.entry:help_line()))
            w.held=false
            check(until_rides(w,0) and w.entry:status().attempts_used==1 and w.lease_n==1,
                "hold and menu: let go, it mounts and rides: "..name.." "..w.entry:status().phase)
        end end
    end)
    case(function() -- A menu opened while the survey runs: the HUD names it, and once it closes the survey goes on and rides.
        for _,row in ipairs(SURVEYS) do
            local name=row[1]
            local w,lines=survey_chain(row[2],"lb_a")
            local opened
            w.on_tick=function() if not opened and w.entry:status().phase=="surveying" then opened=true;w.game_menu=true end end
            check(w.entry:mount(),"survey menu: the first Mount starts: "..name)
            for _=1,200 do w.tick();if opened then break end end
            w.on_tick=nil;w.tick(60)
            check(opened and w.entry:status().phase=="surveying" and w.entry:help_line()==MENU_HELP,
                "survey menu: the survey waits, and the HUD says for what: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:help_line()))
            w.game_menu=false;w.tick()
            check(w.entry:help_line()~=MENU_HELP,"survey menu: closed, the HUD no longer names it: "..name.." "..tostring(w.entry:help_line()))
            check(until_rides(w,0) and w.entry:status().attempts_used==1 and not told(lines,"told: "..STUCK),"survey menu: and rides: "..name)
        end
    end)
    case(function() -- Several such ends in a row use none of the launch's mounts, and the cap of eight still holds.
        local w,lines=survey_chain(nil,"lb_a",{create=older_sdk})
        counting_prepare(w)
        w.game_menu=true
        check(w.entry:mount(),"row: Mount 1 with a menu open")
        until_leaves(w,"preparing")
        check(w.entry:status().phase=="preflight_refused" and w.prepares==0,"row: the menu's wait ends as a refusal")
        w.tick(100)
        check(w.entry:status().phase=="preflight_refused" and w.prepares==0,"row: and nothing of it goes on")
        w.game_menu=false;w.not_ready=20
        check(w.entry:mount(),"row: Mount 2 with the SDK not ready")
        until_leaves(w,"preparing")
        check(w.entry:status().phase=="preflight_refused" and w.prepares==20,"row: twenty calls end it as a refusal")
        local opened
        w.on_tick=function() if not opened and w.entry:status().phase=="awaiting_mount" then opened=true;w.game_menu=true end end
        check(w.entry:mount(),"row: Mount 3, whose survey then waits for a menu")
        for _=1,math.ceil(47000/16) do w.tick();if w.entry:status().phase~="awaiting_mount" and opened then break end end
        w.on_tick=nil;w.game_menu=false
        until_leaves(w,"awaiting_mount",400)
        local s=w.entry:status()
        check(s.phase=="preflight_refused" and starts_with(s.detail,STALE_STOP) and s.attempts_used==1 and #w.creates==0 and w.lease_n==0,
            "row: the stale survey ends as a refusal, and no mount is used: "..s.phase.." "..tostring(s.detail))
        check(times_told(lines,"told: "..MENU_WAIT.lb_a)==1 and times_told(lines,"told: "..PREP_LATE.lb_a)==1
            and times_told(lines,"told: "..STALE.lb_a)==1,"row: each told once")
        w.tick(30)
        check(w.entry:mount() and until_rides(w,0) and w.entry:status().attempts_used==1 and #w.creates==1,"row: then rides as mount 1")
        w.ride_ms(300)
        for used=2,8 do
            check(w.entry:return_to_skateboard(),"row: Return "..(used-1).." accepted")
            until_board_or_blocked(w)
            check(w.entry:status().phase=="skateboard","row: Return "..(used-1).." reaches the board")
            w.stock=504;w.tick(70)
            check(w.entry:mount() and until_rides(w,used-1) and w.entry:status().attempts_used==used and #w.creates==used,
                "row: rides as mount "..used..": "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
            w.ride_ms(300)
        end
        check(w.entry:status().attempt_limit==8,"row: the cap is still eight")
        check(w.entry:return_to_skateboard(),"row: the eighth Return accepted")
        until_board_or_blocked(w)
        w.stock=504;w.tick(70)
        local leases=w.lease_n
        local mounted,why=w.entry:mount()
        check(not mounted and why=="All 8 mounts are used: restart the game to ride again." and w.lease_n==leases,
            "row: a ninth Mount is refused before anything is asked: "..tostring(why))
    end)
    case(function() -- Faults at the same points are not the rider's: the first Mount still ends, and the next is still refused.
        local function first(label,arm,detail,extra)
            local w,lines=survey_chain(SURVEYS[2][2],"lb_a")
            counting_prepare(w)
            arm(w)
            check(w.entry:mount(),label..": the first Mount starts")
            for _=1,4000 do w.tick();local p=w.entry:status().phase;if p=="blocked" or p=="preflight_refused" or p=="riding" then break end end
            w.on_tick=nil
            local s=w.entry:status()
            check(s.phase=="blocked" and (detail==nil or starts_with(s.detail,detail)) and not told(lines,"told: "..MENU_WAIT.lb_a)
                and not told(lines,"told: "..PREP_LATE.lb_a) and not told(lines,"told: "..STALE.lb_a),
                label..": ends the attempt: "..s.phase.." "..tostring(s.detail))
            if extra then extra(w) end
            w.records.bmx_bike_lifecycle_v1=nil;w.records.other=nil
            w.game_menu=false;w.tick(30)
            local mounted,why=w.entry:mount()
            check(not mounted and why==STUCK and w.lease_n==0,label..": the next Mount is refused: "..tostring(why))
        end
        first("raised",function(w) w.R.world.physics.prepare=function() error("prepare raised",0) end end,
            "Preparation failed or returned an unknown result.")
        first("shape",function(w) w.R.world.physics.prepare=function() return true,"extra" end end,
            "Preparation failed or returned an unknown result.")
        first("refused",function(w) w.R.world.physics.prepare=function() return false,"native body ABI or producer hook unavailable; another producer may own it" end end,
            "native body ABI or producer hook unavailable")
        first("failed closed",function(w) w.R.world.physics.prepare=function() return false,"native body preparation failed closed" end end,
            "native body preparation failed closed")
        first("focus",function(w) w.R.input.focus=function() error("focus raised",0) end end,"Focus or menu readiness unavailable.")
        first("clock",function(w) w.game_menu=true;w.on_tick=function() if w.now>=2000 then w.clock_offset=-1000 end end end,
            "Clock unavailable or reversed; attempt ended.")
        first("menu shape",function(w)
            w.on_tick=function() if w.entry:status().phase=="awaiting_mount" then w.R.menu.game=function() return {} end end end
        end,"Focus or menu readiness unavailable.",function(w) w.R.menu.game=function() return {open=w.game_menu} end end)
        -- A record the first ride's proof does not allow, appearing while the Mount waits: the time out still ends it.
        first("record, preparing",function(w)
            w.game_menu=true
            w.on_tick=function() if w.entry:status().phase=="preparing" then w.records.bmx_bike_lifecycle_v1={schema=1,phase="following"} end end
        end,PREP_STOP)
        -- A survey the freshness check refuses for any reason but its age or where the rider is still ends the attempt.
        do
            local Surface=SURVEYS[2][2]
            local odd=setmetatable({survey_fresh=function() return false,"no passing survey" end},{__index=Surface})
            local w,lines=survey_chain(odd,"lb_a")
            check(w.entry:mount(),"unfresh: the first Mount starts")
            until_refused(w)
            local s=w.entry:status()
            check(s.phase=="blocked" and s.detail=="no passing survey" and told(lines,"Stopped: no passing survey")
                and not told(lines,"told: "..STALE.lb_a),"unfresh: ends the attempt: "..s.phase.." "..tostring(s.detail))
            w.tick(30)
            local mounted,why=w.entry:mount()
            check(not mounted and why==STUCK,"unfresh: the next Mount is refused: "..tostring(why))
        end
        first("record, stale",function(w)
            local opened
            w.on_tick=function()
                if not opened and w.entry:status().phase=="awaiting_mount" then opened=true;w.game_menu=true;w.records.other={schema=1} end
                if opened and w.now>=60000 then w.game_menu=false end
            end
        end,STALE_STOP)
    end)
    case(function() -- A later cycle keeps its outcome at the same two points: the 30 s and the stale survey still end it.
        for _,point in ipairs({"preparing","awaiting_mount"}) do
            local w,lines=survey_chain(nil,"lb_a",{create=reusing_sdk})
            w.mount_and_ride();w.ride_ms(500)
            check(w.entry:return_to_skateboard(),"later: Return accepted: "..point)
            until_board_or_blocked(w)
            check(w.entry:status().phase=="skateboard","later: the Return reaches the board: "..point)
            w.stock=504;w.tick(70)
            -- The menu opens as the cycle reaches `point`, and closes 46 s later, inside the cycle's own 60 s.
            local opened
            w.on_tick=function()
                local s=w.entry:status()
                if not opened and s.attempts_used==2 and s.phase==point then opened=w.now;w.game_menu=true end
                if opened and w.now-opened>=46000 then w.game_menu=false end
            end
            check(w.entry:mount(),"later: Mount 2 starts: "..point)
            for _=1,4000 do w.tick();local p=w.entry:status().phase;if p=="blocked" or p=="preflight_refused" or p=="riding" then break end end
            w.on_tick=nil
            local s=w.entry:status()
            local detail=point=="preparing" and PREP_STOP or STALE_STOP
            -- fail() gives back the mount of a cycle that never asked for a bike, so one mount reads used.
            check(opened and s.phase=="blocked" and s.attempts_used==1 and s.detail==detail and told(lines,"Stopped: "..detail)
                and not told(lines,"told: "..MENU_WAIT.lb_a) and not told(lines,"told: "..STALE.lb_a),
                "later: Mount 2 ends as before: "..point.." "..s.phase.." "..tostring(s.detail))
        end
    end)
    -- t60, t75 and t76 (2026-11-15, pad trials with trial copies of the mod, one controller): a ride, a Return to the
    -- board, and LB + A on the board 18, 18 and 11 s later. Each time the step-off's quiet passed and its stock switch
    -- armed, and then, with nothing pressed, the game had the rider in the air for about 115 ms: TRIAL_DOWN read state
    -- 200 on the ground, 200 and 201 in the air, 100 in the air and 100 on the ground (t76, 19:37:44.512 to .641). In
    -- t60 and t76 that came on the tick after the switch's baseline began (gear=done/failed/baseline_changed attempt=2),
    -- in t75 on the tick after it armed, before its baseline (gear stayed done/target_observed attempt=1). Each ended
    -- "Stopped: Fresh target and equipment ACK required" with no Y sent, and the same chord 8 s later stepped off and
    -- rode. The hop below is t76's, a tick for each read: 1, 1, 5 and 1 ticks of 16 ms.
    local STEP_STOP="Fresh target and equipment ACK required"
    local STEP_AGAIN="Step-off asked for again, once:"
    local HOP={{stock=200,airborne=false},{stock=200,airborne=true},{stock=201,airborne=true},{stock=201,airborne=true},
        {stock=201,airborne=true},{stock=201,airborne=true},{stock=201,airborne=true},{stock=100,airborne=true}}
    local LANDED={stock=100,airborne=false}
    local function times_logged(lines,part)
        local count=0
        for _,line in ipairs(lines) do if string.find(line,part,1,true) then count+=1 end end
        return count
    end
    local function gear_phase(w)
        local c=w.manager and w.manager:status()
        return c and c.equipment and c.equipment.phase
    end
    -- Plays frames on the rider (fields of w), one a tick, from the tick after the switch is first seen in `phase`,
    -- then holds `final`; up to `limit` times (once by default). Returns a counter of the times it played.
    local function at_gear(w,phase,frames,final,limit)
        local n,count=0,0
        local before=w.on_tick
        w.on_tick=function()
            if before then before() end
            if n==0 and count<(limit or 1) and gear_phase(w)==phase then n=1;count+=1 end
            if n>0 then
                local f=frames[n] or final or LANDED
                for k,v in pairs(f) do w[k]=v end
                n=frames[n] and n+1 or 0
            end
        end
        return function() return count end
    end
    -- The pad script's chord (chop-twice): LB, A added 240 ms later, which is the Mount, and both let go 240 ms after
    -- that. after(w) runs before the let-go, for a press that pushes or steers on.
    local function chord(w,after)
        w.pad.buttons.lb=true;w.tick(15)
        w.pad.buttons.a=true
        local ok=w.entry:mount()
        w.tick(15)
        if after then after(w) end
        w.pad.buttons.lb,w.pad.buttons.a,w.pad.left_x=false,false,0
        return ok
    end
    -- A ride, the Return to the board, `gap` ms there, and the chord. With roll set the rider rolls at 5 m/s while on
    -- the board, and stops once stepped off.
    local function board_press(name,o)
        o=o or {}
        local w,lines=back_on_board(o.kind or "lb_a",{wrap_owner=o.wrap_owner})
        if o.roll then w.on_tick=function() if w.stock~=504 then w.at=w.at+vector.create(0,0,.08) end end end
        w.tick(math.max(1,math.ceil((o.gap or 11000)/16)))
        local played=o.phase~=false and at_gear(w,o.phase or "baseline",o.frames or HOP,o.final,o.limit) or nil
        local pulses=w.pulse_n
        check(chord(w,o.after) and w.entry:status().phase=="stepping_off",name..": the Mount from the board steps off")
        return w,lines,pulses,played
    end
    local function until_ends(w,limit)
        for _=1,limit or 6000 do
            w.tick()
            local p=w.entry:status().phase
            if p=="riding" or p=="blocked" or p=="skateboard" or p=="spent" then return p end
        end
        return w.entry:status().phase
    end
    -- One press rides: one Y for the step-off, one mount, the launch's mount count as for any ride.
    local function one_press(name,w,lines,pulses,retried)
        local p=until_ends(w)
        local s=w.entry:status()
        check(p=="riding",name..": one press rides: "..tostring(p).." "..tostring(s.detail))
        check(s.attempts_used==2 and w.pulse_n==pulses+1 and w.captures_admitted==2 and #w.creates==2,
            name..": with one Y and one mount: "..s.attempts_used.." "..(w.pulse_n-pulses).." "..w.captures_admitted)
        check(times_logged(lines,STEP_AGAIN)==(retried and 1 or 0) and times_logged(lines,"Stopped:")==0,
            name..": the step-off was asked again "..(retried and "once" or "never")..": "..times_logged(lines,STEP_AGAIN))
    end
    -- Ends as before the fix: blocked with Core's reason (or `detail`), the mount given back and no Y sent. retried:
    -- the step-off was asked again once first (a second fault in it), else never.
    local function as_before(name,w,lines,pulses,detail,retried)
        local p=until_ends(w)
        local s=w.entry:status()
        check(p=="blocked" and s.detail==(detail or STEP_STOP) and told(lines,"Stopped: "..(detail or STEP_STOP)),
            name..": ends as before: "..tostring(p).." "..tostring(s.detail))
        check(s.attempts_used==1 and w.pulse_n==pulses,name..": no Y and no mount spent: "..s.attempts_used.." "..(w.pulse_n-pulses))
        check(times_logged(lines,STEP_AGAIN)==(retried and 1 or 0),
            name..": the step-off was asked again "..(retried and "once" or "never")..": "..times_logged(lines,STEP_AGAIN))
        return s
    end
    -- After a stop the player's next Mount from the board rides, as t76's second press did.
    local function next_press_rides(name,w)
        w.stock,w.airborne,w.ragdoll,w.focused,w.interface_open=100,false,false,true,false
        w.on_tick=nil;w.tick(70)
        check(chord(w) and until_ends(w)=="riding" and w.entry:status().attempts_used==2,name..": the next press rides")
    end
    case(function() -- The logged sequence, at the gaps seen and some longer, and with the hop where t75 had it.
        for _,gap in ipairs({50,3000,11000,18000,300000}) do for _,phase in ipairs({"baseline","armed"}) do
            local name="hop at "..phase.." after "..gap.." ms on the board"
            local w,lines,pulses,played=board_press(name,{gap=gap,phase=phase})
            one_press(name,w,lines,pulses,true)
            check(played()==1,name..": the game hopped once")
            local said=STEP_AGAIN.." the stock switch ended before its Y ("..(phase=="armed" and "its arm ended" or "baseline_changed").."), state "
            check(times_logged(lines,said)==1 and times_logged(lines,"; no Y was sent.")==1,name..": the log says which end it was")
        end end
    end)
    case(function() -- Rolling, pushing or steering on at the press, the hop coming as t76's did; and in bike mode.
        local styles={
            {"rolling",{roll=true}},
            {"pushing",{after=function(w) w.pad.buttons.lb=false;w.tick(62) end}},
            {"steering",{after=function(w) w.pad.buttons.lb,w.pad.buttons.a=false,false;w.pad.left_x=.8;w.tick(38) end}},
            {"rolling and steering",{roll=true,after=function(w) w.pad.left_x=-.8;w.tick(38) end}},
            {"bike mode's words",{kind="y"}}}
        for _,row in ipairs(styles) do for _,phase in ipairs({"baseline","armed"}) do
            local name=row[1].." at "..phase
            local o=table.clone(row[2]);o.phase=phase
            local w,lines,pulses=board_press(name,o)
            one_press(name,w,lines,pulses,true)
        end end
    end)
    case(function() -- t70 and t74's shape: the hop before the quiet has passed delays the step-off, as before.
        local w,lines,pulses=board_press("hop in the quiet",{phase=false})
        w.tick(10)
        for _,f in ipairs(HOP) do for k,v in pairs(f) do w[k]=v end;w.tick() end
        w.stock,w.airborne=100,false
        one_press("hop in the quiet",w,lines,pulses,false)
        -- And no hop at all.
        local v,vlines,vpulses=board_press("no hop",{phase=false})
        one_press("no hop",v,vlines,vpulses,false)
    end)
    case(function() -- A second hop in the step-off asked again ends as before: it is asked again once only.
        for _,phase in ipairs({"baseline","armed"}) do
            local name="two hops at "..phase
            local w,lines,pulses,played=board_press(name,{phase=phase,limit=2})
            as_before(name,w,lines,pulses,nil,true)
            check(played()==2,name..": both hops played")
            next_press_rides(name,w)
        end
    end)
    -- What the switch's baseline protects: a Y sent on a rider in a state the mod did not see would toggle from there.
    -- The game's own Y stepping the rider off, a fall, a menu or another window, a lost or refusing controller, and an
    -- answer from Core other than the missing target each end the step-off as they did before, with no Y.
    case(function() -- In the other stock state, down, or ragdolled on the board, at the switch's baseline or its arm.
        local rows={
            {"the game's own Y",{{stock=504}},{stock=504}},
            {"a fall",{{stock=300,ragdoll=true}},{stock=300,ragdoll=true}},
            {"ragdolled on the board",{{stock=100,ragdoll=true}},{stock=100,ragdoll=true}}}
        for _,row in ipairs(rows) do for _,phase in ipairs({"baseline","armed"}) do
            local name=row[1].." at "..phase
            local w,lines,pulses,played=board_press(name,{phase=phase,frames=row[2],final=row[3]})
            as_before(name,w,lines,pulses)
            check(played()==1,name..": played")
            next_press_rides(name,w)
        end end
    end)
    case(function() -- A menu at the baseline; the game losing focus with the hop at the arm, back 2 s later.
        local w,lines,pulses=board_press("menu at baseline",{frames={{interface_open=true}},final={interface_open=true}})
        as_before("menu at baseline",w,lines,pulses)
        next_press_rides("menu at baseline",w)
        local frames={}
        for i,f in ipairs(HOP) do frames[i]=table.clone(f);frames[i].focused=false end
        local v,vlines,vpulses,played=board_press("focus lost at the arm",{phase="armed",frames=frames,final={stock=100,airborne=false}})
        local base,lost=v.on_tick,nil
        v.on_tick=function()
            base()
            if played()==1 then lost=lost or v.now;if v.now-lost>=2000 then v.focused=true end end
        end
        as_before("focus lost at the arm",v,vlines,vpulses)
        next_press_rides("focus lost at the arm",v)
    end)
    case(function() -- The controller unplugged at the baseline, and a pulse the SDK refuses with the controller there.
        for _,row in ipairs({{"unplugged",function(w) w.unplug() end,function(w) w.replug() end},
                {"refused",function(w) w.pulse_mode="refuse" end,function(w) w.pulse_mode="neutral" end}}) do
            local name=row[1].." at baseline"
            local w,lines,pulses=board_press(name,{phase=false})
            local done=false
            w.on_tick=function() if not done and gear_phase(w)=="baseline" then done=true;row[2](w) end end
            as_before(name,w,lines,pulses)
            check(done and w.pulses_refused==1,name..": the one pulse asked for was refused: "..tostring(w.pulses_refused))
            row[3](w)
            next_press_rides(name,w)
        end
    end)
    case(function() -- Asked again, the step-off still ends as before if the rider does not come back to the board in 3 s.
        local long={}
        for i=1,2 do long[i]=HOP[i] end
        for i=3,252 do long[i]={stock=201,airborne=true} end
        local rows={{"in the air 4 s",long,nil},{"landing on foot",HOP,{stock=504,airborne=false}}}
        for _,row in ipairs(rows) do for _,phase in ipairs({"baseline","armed"}) do
            local name=row[1].." at "..phase
            local w,lines,pulses=board_press(name,{phase=phase,frames=row[2],final=row[3]})
            as_before(name,w,lines,pulses,nil,true)
            next_press_rides(name,w)
        end end
    end)
    case(function() -- Any other answer from Core ends the step-off with that answer, the hop or not.
        local OTHER="Prior lifecycle is not fully clean"
        for _,phase in ipairs({"baseline","armed"}) do
            local name="Core answers otherwise at "..phase
            local w,lines,pulses
            w,lines,pulses=board_press(name,{phase=phase,wrap_owner=answering})
            local swapped=false
            w.answer=function(k,m,...)
                if k~="next_mount_ready" then return nil end
                local out=table.pack(m.next_mount_ready(m,...))
                if not swapped and out[1]==false and out[2]==STEP_STOP then swapped=true;return table.pack(false,OTHER) end
                return out
            end
            as_before(name,w,lines,pulses,OTHER)
            check(swapped,name..": answered")
            w.answer=nil
            next_press_rides(name,w)
        end
    end)
    -- The review of 17764517 found three of the retry's tests open to a one-line change of the Entry: the overlay
    -- allowed at the decision, 103 left out of BOARD_SIDE, and the 3 s bound moved by 100 ms. These pin each. at_stop
    -- runs fn(w) once, on the tick Core first answers STEP_STOP, after that answer and before the Entry reads the
    -- game for its decision, so what fn sets is what the decision sees and the switch before it did not.
    local function at_stop(w,fn)
        local at=nil
        w.answer=function(k,m,...)
            if k~="next_mount_ready" then return nil end
            local out=table.pack(m.next_mount_ready(m,...))
            if not at and out[1]==false and out[2]==STEP_STOP then at=w.now;fn(w) end
            return out
        end
        return function() return at end
    end
    case(function() -- The overlay up at the decision: no retry, and the Mount ends as before with no Y.
        for _,phase in ipairs({"baseline","armed"}) do
            local name="overlay at the decision at "..phase
            local w,lines,pulses,played=board_press(name,{phase=phase,wrap_owner=answering})
            local stopped=at_stop(w,function(w) w.interface_open=true end)
            as_before(name,w,lines,pulses,nil,false)
            check(stopped()~=nil and played()==1,name..": Core answered STEP_STOP after the hop")
            w.answer=nil
            next_press_rides(name,w)
        end
    end)
    case(function() -- The rider reading 103 at the decision is on the board: the retry happens and one press rides.
        for _,phase in ipairs({"baseline","armed"}) do
            local name="103 at the decision at "..phase
            local w,lines,pulses=board_press(name,{phase=phase,wrap_owner=answering})
            local stopped=at_stop(w,function(w) w.stock=103 end)
            -- Back to 100 on the next tick, unless the hop's frames have already set the state there.
            local before=w.on_tick
            w.on_tick=function() if before then before() end;if stopped() and w.stock==103 then w.stock=100 end end
            one_press(name,w,lines,pulses,true)
            check(stopped()~=nil and times_logged(lines,"), state 103; no Y was sent.")==1,
                name..": the decision read 103: "..times_logged(lines,"state 103"))
        end
    end)
    case(function() -- The 3 s bound, to within one tick: still in the air at 2992 ms the retry waits; at 3008 ms it ends.
        local air={}
        for i=1,2 do air[i]=HOP[i] end
        for i=3,400 do air[i]={stock=201,airborne=true} end
        for _,phase in ipairs({"baseline","armed"}) do
            local name="the bound at "..phase
            local w,lines,pulses=board_press(name,{phase=phase,frames=air,wrap_owner=answering})
            local stopped=at_stop(w,function() end)
            for _=1,400 do if stopped() then break end;w.tick() end
            local at=stopped()
            check(at~=nil and times_logged(lines,STEP_AGAIN)==1,name..": asked again with the rider in the air")
            while w.now-at<2992 do w.tick() end
            local s=w.entry:status()
            check(w.now-at==2992 and s.phase=="stepping_off" and w.stock==201 and w.airborne,
                name..": at "..(w.now-at).." ms, still in the air, it still waits: "..s.phase.." "..tostring(s.detail))
            w.tick()
            s=w.entry:status()
            check(w.now-at==3008 and s.phase=="blocked" and s.detail==STEP_STOP and told(lines,"Stopped: "..STEP_STOP),
                name..": at "..(w.now-at).." ms it ends as before: "..s.phase.." "..tostring(s.detail))
            check(s.attempts_used==1 and w.pulse_n==pulses and times_logged(lines,STEP_AGAIN)==1,
                name..": with no Y and no mount spent: "..s.attempts_used.." "..(w.pulse_n-pulses))
            w.answer=nil
            next_press_rides(name,w)
        end
    end)
    case(function() -- The launch's cap of eight, with an SDK that cannot reuse a parked body: a hop spends no mount.
        local lines={}
        local w=start({create=older_sdk,log=function(line) lines[#lines+1]=line end})
        for used=1,7 do
            check(w.entry:return_to_skateboard(),"cap: Return "..used)
            until_board_or_blocked(w)
            check(w.entry:status().phase=="skateboard","cap: Return "..used.." reaches the board")
            w.on_tick=nil;w.tick(70)
            local played=at_gear(w,used%2==0 and "armed" or "baseline",HOP)
            check(chord(w) and until_ends(w)=="riding" and played()==1,"cap: mount "..(used+1).." rides after a hop")
            w.ride_ms(500)
        end
        local s=w.entry:status()
        check(s.attempts_used==8 and s.attempt_limit==8 and #w.creates==8 and times_logged(lines,STEP_AGAIN)==7
            and times_logged(lines,"Stopped:")==0,"cap: eight mounts, the step-off asked again seven times: "
            ..s.attempts_used.." "..tostring(s.attempt_limit).." "..#w.creates.." "..times_logged(lines,STEP_AGAIN))
        check(w.entry:return_to_skateboard(),"cap: the last Return")
        until_board_or_blocked(w);w.on_tick=nil;w.tick(70)
        local mounted,why=w.entry:mount()
        check(not mounted and why=="All 8 mounts are used: restart the game to ride again.","cap: a ninth Mount says why: "..tostring(why))
    end)
    -- The first review of 28d7a429: the get-up line while a first Mount waits to ask for the bike had no test
    -- (awaiting_mount in DOWN_WAITS), and a later ride's preparation began with the menu line of one before it.
    case(function() -- Knocked down while the Mount waits, for a button the mod keeps, to ask for the bike.
        for _,row in ipairs(SURVEYS) do
            local name=row[1]
            local w=survey_chain(row[2],"lb_a")
            w.held=false
            check(w.entry:set_input_hold(function() return w.held end),"waiting down: the hold is set: "..name)
            local held
            w.on_tick=function() if not held and w.entry:status().phase=="awaiting_mount" then held=true;w.held=true end end
            check(w.entry:mount(),"waiting down: the first Mount starts: "..name)
            for _=1,400 do w.tick();if held then break end end
            w.on_tick=nil
            DOWN[1][3](w,true);w.tick(math.ceil(600/16))
            check(held and w.entry:status().phase=="awaiting_mount" and w.entry:help_line()=="Press A to get up.",
                "waiting down: the HUD asks the rider to get up: "..name.." "..w.entry:status().phase.." "..tostring(w.entry:help_line()))
            DOWN[1][3](w,false);w.tick(math.ceil(600/16))
            check(w.entry:help_line()~="Press A to get up.","waiting down: and stops once they stand: "..name.." "..tostring(w.entry:help_line()))
        end
    end)
    case(function() -- The multiplayer phase answered, then a menu kept the game out of play to the 30 s: the menu is told.
        local w,lines=survey_chain(SURVEYS[1][2],"lb_a")
        counting_prepare(w,PREP_REASONS[3])
        w.not_ready=1000
        local pressed=w.now
        check(w.entry:mount(),"online then menu: the first Mount starts")
        for _=1,400 do w.tick();if w.prepares>=2 then break end end
        w.game_menu=true
        until_leaves(w,"preparing")
        check(w.prepares==2 and w.now-pressed>=30000 and w.entry:status().phase=="preflight_refused"
            and w.entry:help_line()==MENU_WAIT.lb_a and not told(lines,"told: "..PREP_ONLINE.lb_a),
            "online then menu: the menu read last is what is told: "..w.prepares.." "..tostring(w.entry:help_line()))
    end)
    -- The review of 17764517: no case had PREP_PHASE followed by another not-ready answer, so keeping the first
    -- answer instead of the last went unseen. The last answer is the one told, both ways round.
    case(function() -- PREP_PHASE then another not-ready answer to the 20 calls, and the other way round.
        for _,row in ipairs({{"PREP_PHASE first",PREP_REASONS[3],PREP_REASONS[2],PREP_LATE},
                {"PREP_PHASE last",PREP_REASONS[2],PREP_REASONS[3],PREP_ONLINE}}) do for _,kind in ipairs({"lb_a","y"}) do
            local name=row[1]..", "..kind
            local w,lines=survey_chain(SURVEYS[1][2],kind)
            counting_prepare(w)
            w.R.world.physics.prepare=function()
                w.prepares+=1
                return false,w.prepares<=10 and row[2] or row[3]
            end
            check(w.entry:mount(),"last answer: the first Mount starts: "..name)
            until_leaves(w,"preparing")
            local s=w.entry:status()
            check(s.phase=="preflight_refused" and s.prepare_calls==20 and w.prepares==20,
                "last answer: twenty answers not ready end it as a refusal: "..name.." "..s.phase.." "..s.prepare_calls)
            check(told(lines,"told: "..row[4][kind]) and w.entry:help_line()==row[4][kind]
                and not told(lines,"told: "..(row[4]==PREP_LATE and PREP_ONLINE or PREP_LATE)[kind]),
                "last answer: the last answer's line is told: "..name.." "..tostring(w.entry:help_line()))
        end end
    end)
    case(function() -- A later ride's preparation that waited under a menu until its 30 s ran out, then the next Mount.
        local w,lines=board_press("menu at a later preparation",{phase=false})
        for _=1,400 do w.tick();if w.entry:status().phase=="preparing" then break end end
        check(w.entry:status().phase=="preparing" and w.stock==504,"menu later: the step-off is done and the bike prepares")
        w.game_menu=true
        w.tick(math.ceil(1000/16))
        check(w.entry:help_line()==MENU_HELP,"menu later: the HUD names the menu: "..tostring(w.entry:help_line()))
        until_leaves(w,"preparing",5000)
        check(w.entry:status().phase=="blocked" and told(lines,"Stopped: "..PREP_STOP),
            "menu later: its 30 s ends it as before: "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
        w.game_menu=false;w.tick(70)
        check(w.entry:mount(),"menu later: the next Mount on foot starts")
        local seen=false
        for _=1,400 do
            w.tick()
            if w.entry:status().phase=="preparing" then seen=true;break end
        end
        check(seen and w.entry:help_line()~=MENU_HELP,
            "menu later: its preparation does not begin with the menu line: "..tostring(seen).." "..tostring(w.entry:help_line()))
        w.on_tick=nil
    end)
    -- A Return beside a kerb (t87's: the rider set down on foot 0.35 m in front of a 0.196 m kerb's face, facing away)
    -- through the real Core, and one on open ground, side by side. The kerb Return gives the board by one placement
    -- with on_board=true, which the constructed game carries out as t92's act 2 was seen to: pending for 27 ticks, then
    -- the rider on the board where it was sent. The rider's reported height is t101's: 0.950 m over the ground under
    -- them on foot and 1.029 m on the board, not the ground itself, and a ray down sees the ground only between its ends.
    local function stand_world(w,kerb)
        local function ground(z) return kerb and z<-.35 and .196 or 0 end
        local position,heading=vector.create(0,.950,0),0
        w.sent,w.placed={},0
        w.R.world.probe=function(from,to)
            if from.y-to.y>1 then
                local y=ground(from.z)
                if y>from.y or y<to.y then return {status="clear"} end
                return {status="hit",position=vector.create(from.x,y,from.z),fraction=(from.y-y)/(from.y-to.y)}
            end
            -- A level line: it hits the kerb when it is lower than its top and reaches past its face.
            if kerb and from.y<.196 and math.min(from.z,to.z)<-.35 then return {status="hit",position=vector.create(from.x,from.y,-.35),fraction=.5} end
            return {status="clear"}
        end
        local P=w.R.world.physics
        local base=P.probe_batch
        P.probe_batch=function(body,epoch,rays,settings)
            if #rays~=4 then return base(body,epoch,rays,settings) end
            local from=rays[1].from
            local batch={status="available",epoch=epoch,native_casts=4,budget_exhausted=false,local_actor_excluded=false,
                owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true,rays={}}
            batch.rays[1]={status="hit",fraction=from.y/(from.y-rays[1].to.y),position=vector.create(from.x,0,from.z),normal_available=true,
                normal=vector.create(0,1,0),motion="measured",surface_velocity_available=true,surface_velocity=vector.create(0,0,0)}
            for i=2,4 do batch.rays[i]={status="clear"} end
            return batch
        end
        local queued
        w.R.skater.teleport=function(p,h,options)
            w.sent[#w.sent+1]={at=p,heading=h,on_board=options and options.on_board,stock=w.stock}
            if w.stock==100 then position,heading=p,h;w.placed+=1;return true end
            queued={at=p,heading=h,ticks=27};return true
        end
        w.R.skater.get=function() return {airborne=w.airborne,position=position,heading=heading} end
        local telemetry=w.R.skater.telemetry
        w.R.skater.telemetry=function() local t=telemetry();t.teleport_pending=queued~=nil;return t end
        w.on_tick=function()
            if queued then
                queued.ticks-=1
                if queued.ticks<=0 then
                    local at=queued.at
                    position,heading=vector.create(at.x,ground(at.z)+1.029,at.z),queued.heading;w.stock=100;queued=nil
                end
            end
        end
    end
    case(function() -- t87's kerb, through the real Core: a placement, then a Mount, a ride and a second Return as after any Return.
        local status={}
        for _,kerb in ipairs({false,true}) do
            local lines={}
            local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end});stand_world(w,kerb)
            local pulses=w.pulse_n
            check(w.entry:return_to_skateboard() and w.entry:status().return_position~=nil,"the Return measured a placement")
            for _=1,3000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
            local s=w.entry:status()
            local where=kerb and "beside the kerb" or "on open ground"
            check(s.phase=="skateboard" and w.stock==100,where..": the Return ends on the board: "..tostring(s.detail))
            if kerb then
                check(w.pulse_n==pulses and #w.sent==1 and w.sent[1].on_board==true and w.sent[1].stock==504 and w.placed==0,
                    where..": by one placement from on foot and no Y: "..(w.pulse_n-pulses).." Y, "..#w.sent.." teleports")
                check(math.abs(w.sent[1].at.z-1.05)<1e-6 and math.abs(w.sent[1].at.y-.950)<1e-6,
                    where..": 1.05 m ahead of the kerb, at the rider's own height over the road")
                check(told(lines,"Return look: the game is done with the placement; the rider is on the board at 0.000,1.029,1.050, 0.000 m from it."),
                    where..": the log says the game was done with it")
            else
                check(w.pulse_n==pulses+1 and #w.sent==1 and w.sent[1].stock==100 and w.placed==1,
                    where..": one Y and the measured placement once on the board, as before")
            end
            status[kerb]={s.phase,s.detail,s.attempts_used,s.return_requested,s.recovery_pending,w.entry:next_start_state(),
                w.entry:help_line(),w.manager:status().phase}
            -- On flat ground again: a Mount from the board, a ride, and a second Return with its own Y.
            w.on_tick=nil;stand_world(w,false)
            check(player_remounts(w,1),where..": the next Mount rides")
            w.ride_ms(500)
            pulses=w.pulse_n
            check(w.entry:return_to_skateboard(),where..": the second Return is accepted")
            for _=1,3000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
            check(w.entry:status().phase=="skateboard" and w.pulse_n==pulses+1 and w.stock==100,
                where..": the second Return gets the board with one Y: "..tostring(w.entry:status().detail))
        end
        for i=1,8 do
            check(status[true][i]==status[false][i],"after the placement the Entry and Core read as after an ordinary Return, field "..i
                ..": "..tostring(status[true][i]).." / "..tostring(status[false][i]))
        end
    end)
    -- Round 4, through the real Core: a rider whose height over the ground under them is outside 0.90 to 1.00 m. A world
    -- of boxes over ground 0, as two_cycle_entry_tests' kerb world, and the game's answer to each Return Y in turn:
    -- "give" (the board, as the chain flips it), "fall" (t126's first: state 300 and a wipeout counted at the press,
    -- standing on foot again 1.5 s later), "keep" (on foot to the settle's deadline) or "glide" (t87's: onto the kerb's
    -- top, 0.10 m past its face, then on foot to the deadline). A placement is carried out 27 ticks after it is sent,
    -- with the rider on the board over the target's ground.
    local function box_world(w,at,solids,answers)
        local position,heading=at,0
        w.sent,w.placed,w.answers_given={},0,0
        local function hit(from,to)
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
        local function ground_at(x,z) local a=hit(vector.create(x,20,z),vector.create(x,-1,z));return a.position and a.position.y or 0 end
        w.R.world.probe=function(from,to) return hit(from,to) end
        local P=w.R.world.physics
        local base=P.probe_batch
        P.probe_batch=function(body,epoch,rays,settings)
            if #rays~=4 then return base(body,epoch,rays,settings) end
            local from=rays[1].from
            local batch={status="available",epoch=epoch,native_casts=4,budget_exhausted=false,local_actor_excluded=false,
                owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true,rays={}}
            batch.rays[1]={status="hit",fraction=from.y/(from.y-rays[1].to.y),position=vector.create(from.x,0,from.z),normal_available=true,
                normal=vector.create(0,1,0),motion="measured",surface_velocity_available=true,surface_velocity=vector.create(0,0,0)}
            for i=2,4 do batch.rays[i]={status="clear"} end
            return batch
        end
        local queued,up_at
        w.R.skater.teleport=function(p,h,options)
            w.sent[#w.sent+1]={at=p,heading=h,on_board=options and options.on_board,stock=w.stock}
            if w.stock==100 then position,heading=p,h;w.placed+=1;return true end
            queued={at=p,heading=h,ticks=27};return true
        end
        w.R.skater.get=function() return {airborne=w.airborne,position=position,heading=heading} end
        local telemetry=w.R.skater.telemetry
        w.R.skater.telemetry=function() local t=telemetry();t.teleport_pending=queued~=nil;return t end
        w.on_tick=function()
            if queued then
                queued.ticks-=1
                if queued.ticks<=0 then
                    local q=queued.at
                    position,heading=vector.create(q.x,ground_at(q.x,q.z)+1.029,q.z),queued.heading;w.stock=100;queued=nil
                end
            end
            if up_at and w.now>=up_at then up_at=nil;w.stock=504 end
            local p=w.pulse
            if p and p.flip_at and not p.answered then
                p.answered=true;w.answers_given+=1
                local a=answers[w.answers_given] or "give"
                if a=="fall" then p.flip_at=nil;w.stock=300;w.wipeouts+=1;up_at=w.now+1500
                elseif a=="keep" then p.flip_at=nil
                elseif a=="glide" then p.flip_at=nil;position=vector.create(position.x+.05,.196+.950,-.45) end
            end
        end
    end
    -- t126 and t119 through the real Core: placed on the board by the look, with no Y first. Round 5: t119's rider,
    -- facing the road on the kerb's very edge, is placed on the pavement they stand on, 1.05 m at +135 deg.
    local A135=math.rad(135)
    case(function()
        local T126={{.75,1.35,-1,.80,-3.3,-.30},{.75,1.35,-1,.80,.30,3.3},{-3.5,-1.0,-1,3.0,-4,4}}
        for _,row in ipairs({
            {"t126, every Y a fall",vector.create(0,1.014,0),T126,{"fall","fall","fall","fall","fall"},{0,.950,1.05}},
            {"t126, every Y kept on foot to its deadline",vector.create(0,1.014,0),T126,{"keep","keep","keep","keep","keep"},{0,.950,1.05}},
            {"t119, a kerb's very edge",vector.create(0,.196+.950,-.34),{{-50,50,-1,.196,-50,-.35}},{"glide","keep","keep","keep","keep"},{1.05*math.sin(A135),.196+.950,-.34+1.05*math.cos(A135)}},
        }) do
            local lines={}
            local w=start({create=reusing_sdk,log=function(line) lines[#lines+1]=line end});box_world(w,row[2],row[3],row[4])
            local pulses=w.pulse_n
            check(w.entry:return_to_skateboard(),row[1]..": the Return is accepted")
            for _=1,8000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
            local s=w.entry:status()
            local said={}
            for _,line in ipairs(lines) do if line:find("Return look",1,true) or line:find("Return's Y",1,true) or line:find("on foot after",1,true) then said[#said+1]=line end end
            check(s.phase=="skateboard" and w.stock==100,row[1]..": the Return ends with the rider on the board: "..tostring(s.phase).." "
                ..tostring(s.detail)..", stock "..w.stock..", "..(w.pulse_n-pulses).." Y, "..#w.sent.." teleports: "..table.concat(said," | "))
            check(w.pulse_n==pulses and #w.sent==1 and w.sent[1].on_board==true and w.sent[1].stock==504 and w.placed==0,
                row[1]..": by one placement from on foot and no Y: "..(w.pulse_n-pulses).." Y, "..#w.sent.." teleports")
            local q,want=w.sent[1].at,row[5]
            check(math.abs(q.x-want[1])<1e-6 and math.abs(q.y-want[2])<1e-6 and math.abs(q.z-want[3])<1e-6,
                row[1]..": placed at its ground and 0.950 m, where the look says: "..q.x..","..q.y..","..q.z)
        end
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
