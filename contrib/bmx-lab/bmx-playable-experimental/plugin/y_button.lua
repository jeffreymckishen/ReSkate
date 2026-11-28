-- Bike mode: Y alone gets on the bike and off it (main.lua). Every reskate call comes in through R, so the suites run
-- it with constructed services (Test/y_button_tests.lua). When a Mount can start, and from which state, is Entry's
-- rule (next_start_state in bmx_playable_entry.lua); this module decides only what one Y press means and when the game
-- must not see it, and when the game must not see the Mount chord's A (below).
--
-- In the game Y on foot brings out the skateboard and Y on the board steps off it. Entry can accept a later ride
-- directly on foot, or keep the guarded board step-off when the rider starts on the board. A Y the game took too
-- would change that starting state. So while the mod is idle with the rider in the state the next ride
-- starts from, Y is kept from the game (reskate.input.game_buttons) and a press asks for the bike. It stays kept while
-- that Mount waits with nothing asked of the game's input (Entry's hold_state), so a second press, which players make
-- when nothing seems to happen, does not undo it.
-- While any button is hidden the SDK refuses every input lease, capture and pulse (input_capture.cpp
-- input_pulse_available), and a change of the mask revokes them. So Entry asks this module before it hands the game's
-- input on (set_input_hold) and waits until Y is given back, and the mask changes only where Entry holds none of them.
-- It changes only while the real Y is up: hiding a held Y hands the game a release, and giving it back hands it a
-- press. A menu or overlay opening, the game losing focus, bike mode switched off and unload give it back at once.
--
-- The mask covers XInput reads only. A PlayStation pad the SDK reads natively, without Steam Input, still passes Y to
-- the game: the press then sees the rider reach the other stock state, and is dropped with a word to press Y again,
-- which then waits for the game's Y as it does from that state.
--
-- This module also keeps the Mount chord's A from the game, with bike mode on or off, since game_buttons has one owner
-- and the Entry one hold. On the skateboard A is the game's push, and a bind only reports a press: it reads the raw
-- controller sample, and the game has polled the pad before the plugin is told. In t76, t83 and t85 (2026-11-15 and 16,
-- chop-twice at the plaza spot: LB, then A 240 ms later) the chord's A pushed the board. The rider's root, still
-- through LB alone, moved off 0.15 to 0.5 s after the A, reached about 5 m/s and dropped 0.3 to 0.4 m off the raised
-- pavement as the step-off's switch armed. In t83 and t85 the step-off's Y landed about 2.5 s after the chord with the
-- rider 11 m away in the road. In t76 the first chord's step-off sent no Y at all ("Stopped: Fresh target and
-- equipment ACK required") while the board rolled on, 34.5 m in the 8 s to the second chord, whose Y came 1.73 s after
-- it. So while a Mount from the board could start now, LB held hides A, and the chord's A, which the bind still sees
-- in the raw sample, never reaches the game. It stays hidden through that step-off's wait on the board, so a second A
-- there does not push a rider told to stand still, and goes back for the step-off's Y (the hold), once the rider moves
-- or touches another control, or once the attempt moves on. Like Y it changes only while the real A is up. Unlike Y
-- it is not given back at once when a game menu or a ReSkate surface opens or the game leaves play: a held A given
-- back then is a press the menu sees, and A confirms in a menu. It goes back there once A is up. The game out of front
-- is not like that: the SDK reads no pad while the game is not the foreground window (gamepad in
-- plugin_game_runtime.cpp), so A goes back at once, held or not. A chord held while switching windows can then still
-- push the board once, which leaves it to the step-off's retry (below). In front again, A is not taken while it is
-- held, and the step-off's wait never takes it again.
-- With LB still held after the bind has fired (a chord that was refused, or LB held through the ReSkate overlay or a
-- switch of windows), the SDK's bind does not fire again until every button of the chord has been let go
-- (ControllerComboLatch in controller_bindings.h), while A stays kept on the board, so A does nothing until LB is let
-- go. That is meant: a second A under a held LB is meant as a Mount, and a dead press is nearer to that than a push.
-- Game trial t91 (2026-11-16, chop-chord at the same spot, bike mode off, on a trial copy with these plugin files) saw
-- it: three Mounts from the board after a ride and a Return, with LB 240, 40 and 20 ms ahead of A, each logged "A kept"
-- 250, 50 and 34 ms before the press and "A given back" 0.83 s after it, the step-off's Y 1.72 to 1.73 s after it with
-- no second ask, and the rider's root within 0.13 m from the chord to the ride. LB held alone on the board there is
-- the game's emote layer for the D-pad (t91's screenshots), and A alone still pushed the board.
-- It cannot cover LB and A reaching the same sample (the margin is the one plugin tick after LB, by the SDK's order
-- as read in its source, not measured), nor a pad the SDK does not read through XInput; the step-off's own retry
-- (bmx_playable_entry.lua, STEP_STOP) stays for those. Those, a lost focus and menus have constructed tests only
-- (Test/y_button_tests.lua).
-- On foot the chord's A is the game's jump: the rider rose about 0.95 m and was back down after about 0.87 s (t636,
-- t637, 2026-11-26), with neither airborne flag set; t693's lines show the rise after each of its two refused Mounts,
-- vertical speed up to +3.6 m/s. Core waits for a level rider (bike_runtime_core.lua, ARM_LEVEL_MPS), so in t691 to
-- t720 the 25 first Mounts pressed on foot with round nine's files took 1534 to 1553 ms, 647 to 682 ms of it in
-- Core's armed stage (the two launches there with the waits before round nine, t707 and t708, took 1504 and 1503 ms
-- with 633 and 616 ms armed), against 1103 and 1120 ms with 231 and 230 ms armed in bike mode, where the Mount is Y
-- alone (t713, t714). Later Mounts pressed on foot took 1370 to 1386 ms, 264 to 297 ms armed (t705, t706): the
-- 600 ms on-foot quiet before them had used up most of the jump, and their survey read the rider 0.27 to 0.33 m up
-- and falling. So A is kept while LB is held on foot where a Mount can start, and then through Entry's on-foot wait
-- until it asks for the bike. With LB held there A does nothing in the game until LB is let go, as on the board.
-- Whether the game uses LB + A on foot for anything of its own is not known.
-- Game trials t734 to t748 (2026-11-26, both runtimes, this rule before its second pass): with LB first the A was
-- kept in 26 of 26 chords pressed on foot (leads of 20 to 240 ms; 20 ms once, t740), and the rider did not rise in
-- the 24 that have height rows. First Mounts took 1102 to 1120 ms (n=10), 215 to 232 ms of it armed; later ones
-- 1302 to 1320 ms (t736, t737). With LB and A in one sample (t738, t739) or A first (t742) the game got the A and
-- the rider jumped 0.95 m as before; those Mounts rode. A chord held on holds the Mount until it is let go: 1.0 s
-- held made a first Mount 1853 to 1887 ms (n=3). LB held alone took A and gave it back with no Mount, and A alone
-- still jumped (t741, t743, t748). The exception for a natively read pad and the hold's end after a raised call
-- have constructed tests only.
local Y={}
local Y_BIT,A_BIT=0x8000,0x1000
local function has(mask,bit) return bit32.band(mask,bit)~=0 end
-- Where the game's own Y takes the rider from each stock state: off the board (504) from it (100), and back.
local OTHER={[100]=504,[504]=100}
-- After the press is let go the start state must hold this long before the bike is asked for: a Y the game took
-- moves the rider within it.
local GUARD_MS,GUARD_SAMPLES=300,5
-- A guard press still pending this long after the press is dropped, with Y still kept until it is let go. One whose
-- Y is still down then, or that was told to let go of it (LET_GO), says HELD_LONG; any other is dropped with no word
-- and a log line. Game trial t882 (2026-11-27) held Y 4 s: the guard's line stayed up and the Mount came 320 ms after
-- the release. One whose rider has not arrived and stood still by then is dropped with NO_BIKE. One whose rider the
-- game has down is dropped at once, with no word.
local PRESS_LIMIT_MS,ARRIVE_MS=6000,6000
-- A guard press whose Y has been down this long says to let go of it (LET_GO) until Y reads up. The guard taps
-- recorded in t611 to t886 were 200 to 242 ms (31 presses), and 1000 ms is the chord's own "held" cut in
-- Test/y_button_tests.lua, so a tap never shows the line.
local HOLD_TELL_MS=1000
-- Arrival onto the board waits 300 ms before the step-off's own admission. Arrival on foot keeps 600 ms before
-- an on-foot Mount with no switch settle; no game trial ran the arrival on foot with either number. Gaps restart either wait.
local QUIET_MS,FOOT_QUIET_MS,QUIET_SAMPLES,GAP_MS=300,600,10,250
local NOTICE_MS=4000
-- Where the mod is idle: nothing is being prepared, surveyed, mounted, ridden, stepped off or returned.
local IDLE={idle=true,skateboard=true,preflight_refused=true,blocked=true,spent=true}
-- The rider is then back in the state the game's Y took them to, where a press waits for the game's Y again.
local LEAK="The game got the Y, as it can on some controllers. Press Y again."
-- A guard press dropped at PRESS_LIMIT_MS with Y still down, or after LET_GO was due: the 6 s runs from the press
-- and the Mount needs Y up 300 ms, so a rider who lets go after about 5.7 s, as told, is dropped anyway. Without a
-- word they let go and nothing came. Y stays kept, so the next press is a guard press again.
local HELD_LONG="Y was held too long. Let go of Y, then press Y again."
-- The HUD's line while a press is being carried out, by its kind and the state the ride starts from. Entry is still
-- idle then, and its own line is blank or one that asks for Y ("Press Y to ride again."), so a player who sees nothing
-- happen presses again. Under the guard that second Y is kept from the game, but while a press waits for the game's
-- own Y it is not: the game then puts the rider back on the board or puts the board away, and the press ends with
-- SECOND_Y.
-- The guard's lines are the ones Entry shows once the Mount starts from there (HELP.preparing and the step-off's
-- line in bmx_playable_entry.lua), so the line does not change when it does. A later ride's terrain retry is the
-- exception: Entry's line there says to let go of the controls as well (round twelve, 2026-11-27).
local PENDING={guard={[504]="Getting the bike ready: stand still.",
        [100]="Stepping off the board for the bike: stand still and don't press Y."},
    arrive={[504]="Stepping off the board for the bike: stand still and don't press Y.",
        [100]="Getting your board out for the bike: stand still and don't press Y."}}
-- The guard's line once its Y has been down HOLD_TELL_MS: the guard's line never said to let go, and in t882 a rider
-- held Y 4 s under it. Once Y reads up, or the pad cannot be read, the line is the guard's again, the same words
-- Entry shows on the Mount tick.
local LET_GO={[504]="Let go of Y to get on the bike.",[100]="Let go of Y to step off the board for the bike."}
-- A press that waited for the game's own Y and ran out. The rider is then where the ride starts, with Y kept from the
-- game, or where the game's Y is needed again, and either way the next Y works once they stand still.
local NO_BIKE="The bike didn't come. Stand still, then press Y again."
-- A press whose rider had arrived in the start state and then, not down, read the other stock state again: the game
-- saw a second Y and put the rider back on the board or put the board away. Kept waiting, the HUD said for the rest of
-- the 6 s that the first was still under way. The rider is then where a press waits for the game's Y, so the next Y
-- works from there.
local SECOND_Y="The game took a second Y. Stand still, then press Y again."
local BUTTONS={"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"}
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function call(fn,...)
    if type(fn)~="function" then return table.pack(false,"required method unavailable") end
    return table.pack(pcall(fn,...))
end
-- Every button up and both sticks and triggers at rest, by the SDK's circular XInput thresholds that Entry's
-- second_quiet uses. An unreadable pad is not at rest.
local function at_rest(p)
    if not plain(p) or not plain(p.buttons) then return false end
    for _,name in BUTTONS do if p.buttons[name]~=false then return false end end
    for _,name in {"left_x","left_y","right_x","right_y","left_trigger","right_trigger"} do
        if not finite(p[name]) then return false end
    end
    return p.left_x^2+p.left_y^2<=(7849/32767)^2 and p.right_x^2+p.right_y^2<=(8689/32767)^2
        and p.left_trigger<=30/255 and p.right_trigger<=30/255
end
-- at_rest, but LB may be down: the chord's own button, which a player standing still after it may still hold. A held
-- needs no leave here: A's bit never changes while the real A is down.
local function only_chord(p)
    if not plain(p) or not plain(p.buttons) then return false end
    local rest=table.clone(p)
    rest.buttons=table.clone(p.buttons)
    rest.buttons.lb=false
    return at_rest(rest)
end
function Y.new(R,bike,key)
    assert(type(R)=="table" and type(bike)=="table","services and the Entry required")
    local function trace(line) call(R.log,"[BMX] "..line) end
    -- The mask this module last set: Y_BIT, A_BIT, both or 0. game_buttons has one owner, the last plugin to call it,
    -- so it is called only when this changes. broken: a call raised, or the Entry cannot wait for Y, and no mask is
    -- asked for again.
    local applied,broken,unloaded=0,false,false
    -- Entry asks this before it hands the game's input on, and waits while any button is kept. Once a call raised the
    -- mask is never asked for again and applied keeps the value before it, so the hold let go of nothing and every
    -- Mount waited out its 45 or 60 s deadline. Off then: the Mount goes on, and the SDK refuses with a reason if a
    -- button is still kept.
    local hooked=call(bike.set_input_hold,bike,function() return applied~=0 and not broken end)
    if not hooked[1] or hooked[2]~=true then broken=true;trace("Y will not be kept from the game: the Entry cannot wait for it.") end
    -- Bike mode is kept in storage under key, the one key Entry keeps at load. Entry clears anything else under it
    -- first (fresh_namespace), so what is read here is main.lua's own record or nothing, and nothing is off.
    local enabled=false
    if type(key)=="string" then
        local stored=call(R.storage and R.storage.get,key)
        enabled=stored[1] and stored.n==2 and plain(stored[2]) and stored[2].schema==1 and stored[2].bike_mode==true
    end
    if enabled then call(bike.set_controls,bike,"y") end
    -- One press being carried out: "guard" waits for Y up and the start state to hold, "arrive" for the game's own Y
    -- to bring the rider to the start state (arrived, once they have read it). notice is a line told when a press
    -- ended without the bike. It goes once Entry is busy, once the rider goes down, and with any other BMX control or
    -- bike mode switched off: kept up once a Mount was under way another way, a word that asks for Y covered Entry's
    -- own line for the rest of its 4 s, and asked for Y while the mod's own step-off ran.
    local pending,retry_start=nil,nil
    local notice,notice_until=nil,0
    -- The log gets the first hide and the first give-back while Entry stays in one phase, and how many more there were
    -- at the first change after it leaves it (or at unload), so a rider bailing again and again between rides does not
    -- fill it.
    -- A is logged the same way, except that a chord's own lines always go: the A pressed under the mask, and the
    -- give-back after it, so a game trial can read each chord. chord_seen: the A was pressed while kept.
    local last_phase,log_phase,logged,unlogged,unlogged_a,chord_seen,kept_a_state=nil,nil,{},0,0,false,nil
    local rider
    local function log_unlogged()
        for _,row in {{"Y",unlogged},{"A",unlogged_a}} do
            local n=row[2]
            if n>0 then trace(row[1].." kept and given back "..n..(n==1 and " more time" or " more times").." in "..tostring(log_phase)..".") end
        end
        unlogged,unlogged_a=0,0
    end
    local object={}
    local function clock()
        local out=call(R.time and R.time.now)
        return out[1] and out.n==2 and finite(out[2]) and out[2] or nil
    end
    local function set_mask(mask)
        if applied==mask then return true end
        if broken then return false end
        local was=applied
        local out=call(R.input and R.input.game_buttons,mask,0,false)
        if not out[1] then
            broken=true
            trace((has(was,Y_BIT)~=has(mask,Y_BIT) and "Y" or "A").." could not be kept from the game: "..tostring(out[2]))
            return false
        end
        applied=mask
        if last_phase~=log_phase then log_unlogged();log_phase,logged=last_phase,{} end
        if has(was,Y_BIT)~=has(mask,Y_BIT) then
            local kept=has(mask,Y_BIT)
            local which=kept and "y1" or "y0"
            if logged[which] then unlogged+=1
            else logged[which]=true;trace(kept and "Y kept from the game for the bike." or "Y given back to the game.") end
        end
        if has(was,A_BIT)~=has(mask,A_BIT) then
            local kept=has(mask,A_BIT)
            local which=kept and "a1" or "a0"
            if kept then local r=rider();kept_a_state=r and r.state or nil end
            local place=kept_a_state and " Chord rider state "..kept_a_state.."." or ""
            if not kept and chord_seen or not logged[which] then
                logged[which]=true;trace((kept and "A kept from the game for the Mount." or "A given back to the game.")..place)
            else unlogged_a+=1 end
            if not kept then kept_a_state=nil end
            chord_seen=false
        end
        return true
    end
    -- The game in front and in play, with no game menu and no ReSkate surface open. An unreadable answer is no.
    local function in_front()
        local f=call(R.input and R.input.focus)
        local m=call(R.menu and R.menu.game)
        return f[1] and f.n==2 and plain(f[2]) and f[2].focused==true and f[2].gameplay==true
            and f[2].interface_open==false and m[1] and m.n==2 and plain(m[2]) and m[2].open==false
    end
    local function pad()
        local out=call(R.input and R.input.gamepad)
        return out[1] and out.n==2 and plain(out[2]) and plain(out[2].buttons) and out[2] or nil
    end
    -- Where the rider is; whether they are down (ragdolled, or that cannot be told); and whether they stand: upright,
    -- not ragdolled, on the ground and not being placed.
    rider=function()
        local w=call(R.skater and R.skater.telemetry)
        local a=call(R.skater and R.skater.get)
        local t=w[1] and w.n==2 and plain(w[2]) and w[2] or nil
        local watch=t and plain(t.watch) and t.watch or nil
        if not watch or not finite(watch.state) then return nil end
        local p=a[1] and a.n==2 and plain(a[2]) and a[2] or nil
        local down=watch.ragdoll_known~=true or watch.ragdoll~=false
        return {state=watch.state,down=down,standing=t.skater==true and watch.valid==true and not down
            and t.airborne==false and t.teleport_pending==false and p~=nil and p.airborne==false}
    end
    local function status()
        local out=call(bike.status,bike)
        local s=out[1] and plain(out[2]) and out[2] or nil
        if s then last_phase=s.phase end
        return s
    end
    local function idle(s)
        return s~=nil and IDLE[s.phase]==true and s.recovery_pending~=true and s.return_requested~=true
    end
    local function next_start()
        local out=call(bike.next_start_state,bike)
        return out[1] and (out[2]==100 or out[2]==504) and out[2] or nil
    end
    local function tell(message,now)
        trace("told: "..message)
        notice,notice_until=message,(now or 0)+NOTICE_MS
    end
    -- One sample of a wait that needs its condition to hold: true once it has held for ms over samples reads.
    local function held(p,now,ok,ms,samples)
        if not ok then p.since,p.last,p.samples=nil,nil,0;return false end
        if not p.last or now<=p.last or now-p.last>GAP_MS then p.since,p.samples=now,0 end
        p.last=now;p.samples+=1
        return now-p.since>=ms and p.samples>=samples
    end
    local function advance(now,s,read)
        local p=pending
        -- A guard press's Y: down since down_at, or up (nil). Not p.since, which held() restarts on every Y-down read.
        -- An unreadable pad leaves down_at as it was but is not a Y seen down (y_down): a tap whose pad stops answering
        -- before its release is read keeps the guard's own line and is never told it held Y. told: LET_GO has been
        -- due, so a drop at the limit says HELD_LONG.
        if p.kind=="guard" then
            if read~=nil then
                if read.buttons.y==false then p.down_at=nil elseif read.buttons.y==true and p.down_at==nil then p.down_at=now end
            end
            p.y_down=read~=nil and read.buttons.y==true
            if p.y_down and p.down_at and now-p.down_at>=HOLD_TELL_MS then p.told=true end
        end
        local limit=p.kind=="guard" and PRESS_LIMIT_MS or ARRIVE_MS
        if not idle(s) or now<p.at then pending=nil;return end
        local r=rider()
        local next_state=next_start()
        if next_state~=p.start and not (p.native_retry and p.kind=="arrive" and not p.arrived
            and next_state==OTHER[p.start]) then
            -- A direct on-foot start may follow a changed stock state. Keep
            -- this press latched so a leaked Y is explained, never retargeted.
            pending=nil
            if p.kind=="guard" and r and not r.down and r.state==OTHER[p.start] then
                retry_start=p.start;tell(LEAK,now)
            end
            return
        end
        -- A rider the game has down cannot arrive or stand still. Kept waiting, the press's line hid Entry's "Press A to
        -- get up.", and at 6 s NO_BIKE asked a rider still lying there to stand still and press Y, which does nothing
        -- for them. Ended here with no word, the HUD is Entry's again.
        if p.kind=="arrive" and r and r.down then pending=nil;return end
        if now-p.at>=limit then
            pending=nil
            -- The HUD said to stand still and not press Y for all of it. Dropped with no word, it went back to
            -- Entry's line, blank or asking for Y, and nothing said the bike was not coming. A guard press with Y
            -- still down, or told to let go, says why it ended (HELD_LONG); a tap whose pad stopped answering ends
            -- with a log line only, since nothing on the HUD asked anything of it.
            if p.kind=="arrive" then tell(NO_BIKE,now)
            elseif read~=nil and read.buttons.y==true or p.told then
                tell(HELD_LONG,now)
                trace("A held Y ran past 6 s and was dropped before the bike was asked for; Y stays kept until it is let go.")
            else trace("A Y press ran past 6 s and was dropped before the bike was asked for.") end
            return
        end
        if p.kind=="guard" then
            -- Y was kept from the game, so the rider stays where they were. In the state the game's own Y leads to,
            -- the game had the Y after all, from a pad the mask does not cover. Any other way out of the start state,
            -- a crouch, a jump, a grind or a bail, only ends the press, with no word.
            if r and not r.down and r.state==OTHER[p.start] then
                pending=nil;retry_start=p.start;tell(LEAK,now);return
            end
            if not r or not r.standing or r.state~=p.start or not has(applied,Y_BIT) then pending=nil;return end
            if not held(p,now,read~=nil and read.buttons.y==false,GUARD_MS,GUARD_SAMPLES) then return end
            pending=nil
            -- Y stays kept: the Mount's first steps ask nothing of the game's input, and Entry asks before it hands
            -- the game's input on, then waits for Y to come back.
            call(bike.mount,bike)
            return
        end
        if r and r.state==p.start then p.arrived=true
        elseif p.arrived and r and r.state==OTHER[p.start] then
            -- Back in the state the press began in, after the start state: the game's own Y again, which reaches the
            -- game because Y is the game's while the press waits.
            pending=nil;tell(SECOND_Y,now);return
        end
        if not held(p,now,r~=nil and r.standing and r.state==p.start and at_rest(read),p.start==504 and FOOT_QUIET_MS or QUIET_MS,QUIET_SAMPLES) then return end
        pending=nil
        call(bike.mount,bike)
    end
    -- Whether Y should be kept from the game now, and for which state of the rider: the one the next ride starts from
    -- while the mod is idle, or the one Entry names while a Mount waits with nothing asked of the game's input
    -- (hold_state). It is hidden once the rider stands there. It stays hidden through the board's own states, a
    -- crouch, the air or a grind, so skating the board between rides costs no change: the state read is the game's
    -- physics state, which an ollie alone takes from 100 to 103 (crouched, Engine/Game/Build/20260929/no_bail.h) and
    -- to 200 or 201 (in the air, skater_state.h). Each change is a publication change that revokes every plugin's
    -- input leases, captures and pulses, and goes to the log. It goes back when the rider reaches the other stock
    -- state, where a press needs the game's Y, or goes down. A guarded press keeps the mask it was pressed under until
    -- it ends; one waiting for the rider to arrive needs the game to have Y.
    local function wanted(s)
        if broken or s==nil then return 0 end
        if pending then return pending.kind=="guard" and bit32.band(applied,Y_BIT) or 0 end
        local where
        if idle(s) then
            where=next_start()
            if where~=nil and retry_start then where=retry_start end
        elseif s.hold_state==100 or s.hold_state==504 then where=s.hold_state end
        if where==nil then return 0 end
        local r=rider()
        if not r then return 0 end
        if not has(applied,Y_BIT) then return r.standing and r.state==where and Y_BIT or 0 end
        return not r.down and r.state~=OTHER[where] and Y_BIT or 0
    end
    -- Whether the chord's A should be kept from the game now. Entry must be idle with no Recover or Return owed,
    -- name 100 or 504 as the next start (nil where Mount would refuse), and read the rider standing in that state.
    -- The game must be in front without a menu, with LB held on a readable pad. With LB up and A not kept, nothing
    -- else is read. There is no speed check: a chord on a rolling board still asks for Mount, not the game's push.
    -- Kept after either start only while Entry names that stock state's wait (hold_state 100 or 504), the rider
    -- stays in that state and not down, and nothing but LB and A is touched.
    -- The wait never takes A itself, so once given back it stays back for that attempt.
    -- On foot a pad the SDK reads natively (playstation true: no XInput pad connected, read from its own HID reports,
    -- overlay_input.cpp read_gamepad) is not taken: the mask does not reach that pad's reports, so the game jumps
    -- anyway and a kept A would only hold the Mount until A is let go. The board rule stays as it has been in play
    -- since 2026-11-16.
    local function wanted_a(read)
        local kept=has(applied,A_BIT)
        if broken or read==nil or not kept and read.buttons.lb~=true then return 0 end
        if not in_front() then return 0 end
        local s=status()
        if s==nil then return 0 end
        local masked=read.playstation~=true
        if idle(s) then
            if read.buttons.lb~=true then return 0 end
            local start=next_start()
            local r=rider()
            return r~=nil and r.standing and ((start==100 and r.state==100) or (masked and start==504 and r.state==504)) and A_BIT or 0
        end
        if not kept or not only_chord(read) then return 0 end
        local r=rider()
        return r~=nil and not r.down and ((s.hold_state==100 and r.state==100)
            or (masked and s.hold_state==504 and r.state==504)) and A_BIT or 0
    end
    function object:enabled() return enabled end
    -- The switch on the BMX page. The key is written only when it changes, and switching off clears it.
    function object:set_enabled(on)
        on=on==true
        if unloaded or on==enabled then return false end
        if type(key)=="string" then
            local out=call(R.storage and R.storage.set,key,on and {schema=1,bike_mode=true} or nil)
            if not out[1] then trace("Bike mode could not be kept for later launches: "..tostring(out[2])) end
        end
        enabled=on
        call(bike.set_controls,bike,on and "y" or "lb_a")
        if not on then pending=nil;retry_start=nil;notice=nil;set_mask(bit32.band(applied,A_BIT)) end
        return true
    end
    -- The bmx_y bind's press. It reaches here with or without the mask: a bind does not take the press from the game.
    function object:press()
        if unloaded or not enabled then return false end
        local now=clock()
        if not now or not in_front() then return false end
        local s=status()
        if not s then return false end
        -- The ride's capture already hands the game a neutral pad, and the ride reads no Y.
        if s.phase=="riding" then
            pending=nil;call(bike.return_to_skateboard,bike)
            return true
        end
        if pending or not (idle(s) or s.phase=="fallen") then return false end
        local start=next_start()
        if start==nil then
            -- No Mount can start. Asked anyway, Entry says why on the HUD, as it does for LB + A; the mask is off, so
            -- the game has had the Y too. After a fall this is the only thing Y does: Recover owns that phase.
            if s.recovery_pending~=true and s.return_requested~=true then call(bike.mount,bike) end
            return true
        end
        if s.phase=="fallen" then return false end
        local r=rider()
        if not r or not r.standing then return false end
        -- A pad outside the mask must get one native Y to finish. Keep the
        -- leaked press's target for this retry, rather than alternating targets
        -- as Entry follows the rider between the board and on foot.
        local native_retry=retry_start~=nil
        if retry_start then start=retry_start;retry_start=nil end
        -- A line told for an earlier press, such as the leak's "Press Y again.", is answered by this one, and kept up
        -- it would ask for Y while this press waits.
        if r.state==start then
            -- With the mask off here the game had this Y and is acting on it.
            if not has(applied,Y_BIT) then return false end
            -- The bind fires on the sample Y goes down, so Y is down from the press.
            pending={kind="guard",start=start,at=now,samples=0,down_at=now,y_down=true};notice=nil
            return true
        end
        if not has(applied,Y_BIT) and r.state==OTHER[start] then
            -- The game takes this Y and brings the rider to the start state: off the board for the first ride of a
            -- launch, onto it for a later one. Then the bike is asked for.
            pending={kind="arrive",start=start,at=now,samples=0,native_retry=native_retry};notice=nil
            return true
        end
        return false
    end
    -- Another BMX control was pressed: a Y press being carried out is dropped, so the two do not both ask Entry. The
    -- mask stays as it is, since Entry waits for Y to come back before it hands the game's input on. A word told for an
    -- earlier press goes too: it asked for Y, and Entry's own line answers this control.
    function object:drop_press() pending=nil;retry_start=nil;notice=nil end
    -- Bike mode's part of the step: the Y bit to keep now, where y is the one kept. Bike mode off, a menu or the game
    -- out of front give Y back at once, as before.
    local function step_y(y,read)
        if not enabled then pending=nil;return 0 end
        local now=clock()
        if not now or not in_front() then pending=nil;return 0 end
        local s=status()
        if pending then
            advance(now,s,read)
            if not pending then s=status() end
        end
        -- A word for a press that did not bring the bike is about the mod being idle. Once Entry is busy its own line
        -- says what is under way.
        if not idle(s) then retry_start=nil end
        if notice and not idle(s) then notice=nil
        elseif notice then
            -- Each word asks the rider to stand still and press Y, which press() refuses for a rider not standing. One
            -- who went down after it was told (a bail while skating on after NO_BIKE, say) was asked for Y for the rest
            -- of its 4 s, over Entry's "Press A to get up.". By advance()'s rule for a waiting press, a rider who reads
            -- down ends it here, and one who cannot be read keeps it.
            local r=rider()
            if r and r.down then notice=nil;retry_start=nil end
        end
        local mask=wanted(s)
        -- An unreadable pad is taken as Y up for giving Y back, since it is most likely gone, but not for hiding it.
        if mask~=y and (read and read.buttons.y==false or mask==0 and read==nil) then return mask end
        return y
    end
    -- Each tick, after Entry's step. Each bit follows its own rule, and the combined mask goes out once, if it changed.
    function object:step()
        if unloaded then return end
        local read=pad()
        local y=step_y(bit32.band(applied,Y_BIT),read)
        local a=bit32.band(applied,A_BIT)
        local want=wanted_a(read)
        -- The same rule for A as for Y: it changes only with the real A up, and an unreadable pad gives it back.
        if want~=a and (read and read.buttons.a==false or want==0 and read==nil) then a=want end
        set_mask(bit32.bor(y,a))
        if has(applied,A_BIT) and not chord_seen and read and read.buttons.a==true then
            chord_seen=true;trace("The chord's A was pressed and kept from the game."..(kept_a_state and " Chord rider state "..kept_a_state.."." or ""))
        end
    end
    -- A short line for the HUD in place of Entry's (main.lua): what a press being carried out waits for, or, for a
    -- few seconds, why a press did not bring the bike.
    function object:notice()
        if pending and not unloaded then
            if pending.kind=="guard" and pending.y_down and pending.down_at then
                local now=clock()
                if now and now-pending.down_at>=HOLD_TELL_MS then return LET_GO[pending.start] end
            end
            return PENDING[pending.kind][pending.start]
        end
        if not notice then return nil end
        local now=clock()
        if now and now<notice_until then return notice end
        notice=nil
        return nil
    end
    function object:status()
        return table.freeze({enabled=enabled,mask=applied,pending=pending and pending.kind or nil,broken=broken,unloaded=unloaded})
    end
    function object:unload()
        if unloaded then return end
        unloaded=true;pending=nil
        if applied~=0 then call(R.input and R.input.game_buttons,0,0,false);applied=0 end
        log_unlogged()
    end
    return table.freeze(object)
end
return table.freeze(Y)
