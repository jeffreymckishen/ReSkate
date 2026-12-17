-- The lifecycle owns game input, body motion and cleanup. The rider
-- controls the skateboard through Skate's normal on-foot transition.
local Equipment=require("./equipment_transition")
local Entry={}
local PREP_COLD="native body producer setup pending; call prepare again explicitly"
local PREP_CLOCK="waiting for a fresh qualified 60 Hz physics step"
local PREP_PHASE="owned bodies require the current local client phase outside multiplayer"
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function text(v,fallback) return type(v)=="string" and string.sub(v,1,180) or fallback end
local function call(fn,...)
    if type(fn)~="function" then return table.pack(false,"required method unavailable") end
    return table.pack(pcall(fn,...))
end
local settings_valid=require("./y_button").settings_valid
local function clean(s)
    return plain(s) and s.phase=="done" and s.bike_cleanup_complete==true
        and s.bike_authority==false and s.cleanup_pending==false and s.cleanup_unknown==false
        and s.stock_toggle_blocked==false and s.unloaded~=true
end
local function nonzero_u64(v)
    return type(v)=="string" and #v<=20 and v:match("^[1-9][0-9]*$")~=nil
        and (#v<20 or v<="18446744073709551615")
end
local function grind_help(ride)
    if not plain(ride) or ride.phase~="observing" or ride.stop_requested~=false or ride.unknown~=false then return nil end
    local g,accepted=ride.grind,ride.model_history
    if not plain(g) or g.active~=true or g.native_grind~=false or g.wheel_grounded~=false
        or g.prediction_only~=true or g.scope~="measured_peg_support"
        or (g.side~="left" and g.side~="right") or not finite(g.support_steps)
        or g.support_steps<3 or g.support_steps%1~=0 or not nonzero_u64(g.serial)
        or g.serial~=ride.last_serial or not nonzero_u64(g.accepted_sequence)
        or not plain(accepted) or accepted.kind~="predictive_accepted" or accepted.serial~=g.serial
        or accepted.sequence~=g.accepted_sequence then return nil end
    -- Only the current measured pair and its accepted response name a grind.
    -- An approach, old prediction or native trick name says nothing about it.
    if g.phase=="double_peg" then return "Double-peg grind: B to slow, R3 to hop off." end
    if g.phase=="peg_stall" then return "Double-peg stall: R3 to hop off." end
    return nil
end
-- A display/intent classification only. The lifecycle still proves all cleanup.
local function fall_cause(s)
    local ride=plain(s) and s.stop_latched==true and s.ride or nil
    local issue=plain(ride) and ride.stop_requested==true and ride.issue or nil
    if type(issue)=="string" and (issue:match("^measured tilt [%d%.]+ deg over the %d+ deg Ride stop$")
        or issue:match("^measured roll rate [%d%.]+ rad/s over the %d+ rad/s Ride stop$")
        or issue:match("^hit something at [%d%.]+ m/s$")
        or issue=="rider came off the bike"
        -- Core's own stop when the game bails the hidden on-foot rider mid-ride (bike_runtime_core.lua knocked_down).
        or issue=="rider was knocked down") then return text(issue) end
    return nil
end
-- One line of what the lifecycle says, for the log. The ledger is cleared at the next load, so this is what outlives a launch.
local function lifecycle_line(s)
    local ride=plain(s.ride) and s.ride or {}
    local source=plain(s.source) and s.source or {}
    local spawn=plain(s.spawn) and s.spawn or {}
    local ready=plain(s.readiness) and s.readiness or {}
    local initial=plain(s.initial_readiness) and s.initial_readiness or {}
    -- The SDK's last capture and lease receipts as the Source read them. source= alone says only that cleanup is
    -- waiting: after the unplugs of 2026-11-13 it read cleanup_unknown for the rest of the launch and the log could
    -- not say what the SDK still held. nil before a capture or lease was read, and after a new arm.
    local capture=plain(source.capture_state) and source.capture_state or {}
    local lease=plain(source.lease_state) and source.lease_state or {}
    -- Spawn's own last words once it has closed, and its count of creates: in the user's session of 2026-11-16 the
    -- third Mount's Spawn stopped before any create (22:20:32.507), and the log could not say why. Left out while Spawn
    -- runs, where its detail changes each tick of the asset check and would print a line for each.
    local spawn_closed=spawn.phase=="closed" or spawn.phase=="cleanup_unknown"
    return string.format("core=%s detail=%q stop=%q ride_issue=%q bike_clean=%s pending=%s unknown=%s blocked=%s gear_unknown=%s late=%s closed=%s"
        .." source=%s origin=%s miss=%s refusal=%s ready_state=%s ready_ragdoll=%s ready_wipeouts=%s/%s"
        .." capture=%s/%s capture_debt=%s capture_quarantined=%s lease=%s/%s spawn_creates=%s spawn_detail=%q",
        tostring(s.phase),text(s.detail,""),text(s.stop_reason,""),text(ride.issue,""),tostring(s.bike_cleanup_complete),tostring(s.cleanup_pending),
        tostring(s.cleanup_unknown),tostring(s.stock_toggle_blocked),tostring(s.gear_unknown),tostring(s.cleanup_expired),tostring(s.startup_closed),
        tostring(source.phase),
        tostring(spawn.origin),tostring(spawn.reuse_miss),tostring(spawn.creation_refusal),
        tostring(ready.state),tostring(ready.ragdoll),tostring(ready.wipeouts),tostring(initial.wipeouts),
        tostring(capture.phase),tostring(capture.reason),tostring(capture.debt),tostring(capture.quarantined),
        tostring(lease.status),tostring(lease.reason),tostring(spawn.creation_attempts),spawn_closed and text(spawn.detail,"") or "")
end
function Entry.new(R,Runtime,Survey,options)
    assert(type(R)=="table" and type(Runtime)=="table" and type(Survey)=="table","entry dependencies required")
    local slot=type(options)=="table" and options.slot or 0
    assert(finite(slot) and slot%1==0 and slot>=0 and slot<=3,"controller slot required")
    local two_cycle=type(options)=="table" and options.experimental_two_cycle==true
    local auto_return=type(options)=="table" and options.auto_return==true
    local auto_recover=type(options)~="table" or options.auto_recover~=false
    local parked_bike=type(options)=="table" and options.parked_bike or nil
    local session_renewable=type(options)=="table" and options.session_renewable==true
    -- The one storage key a load keeps, main.lua's bike mode switch: fresh_namespace clears every other key, and the
    -- first ride's proof (preflight_clear) accepts it as the only one. Core and the equipment owner never write it.
    local settings_key=type(options)=="table" and type(options.settings_key)=="string" and #options.settings_key<=64
        and string.match(options.settings_key,"^[%w_]+$") and options.settings_key or nil
    -- main.lua's tick cost (tick_cost.lua): told this Entry's phase as each step begins, its lifecycle changes, and the
    -- survey's read of the rider; Spawn tells it its rider checks. Without it nothing here changes.
    local timing=type(options)=="table" and type(options.tick_cost)=="table" and options.tick_cost or nil
    local ride_settings=type(options)=="table" and plain(options.ride_settings) and options.ride_settings or nil
    local made=call(two_cycle and Runtime.new_experimental_two_cycle or Runtime.new,R,{qualification_only=true,
        session_renewable=session_renewable,parked_bike=parked_bike,tick_cost=timing,ride_settings=ride_settings})
    assert(made[1] and made.n==2 and type(made[2])=="table","one inert lifecycle owner required")
    local owner=made[2] -- Constructed exactly once; never replaced or rearmed here.
    local admitted=type(options)=="table" and options.admitted==true
    local direct_policy=call(owner.observed_onfoot_policy,owner)
    local direct_onfoot=admitted and session_renewable and direct_policy[1] and direct_policy.n==2
        and direct_policy[2]=="observed_onfoot_v1"
    local capability=call(owner.playable_grade_policy,owner)
    local gentle_grade=admitted and session_renewable and capability[1] and capability.n==2
        and capability[2]==Survey.PLAYABLE_GRADE_POLICY and type(Survey.playable_survey_judge)=="function"
        and type(Survey.playable_survey_plane)=="function" and type(Survey.playable_survey_on_plane)=="function"
    -- A closed/non-session caller keeps the old survey, rather than inheriting the new packet shape.
    if not gentle_grade and type(Survey.legacy_v2)=="table" then Survey=Survey.legacy_v2 end
    local long_platform=gentle_grade and Survey.PLAYABLE_SURFACE_POLICY=="long_platform_support_v3"
    local function judge(...)
        if gentle_grade then return Survey.playable_survey_judge(...) end
        return Survey.survey_judge(...)
    end
    local phase,detail="idle",admitted and "Choose Mount where you want to ride." or "BMX is disabled."
    local used,mount_issued,return_pending=false,false,false
    local attempts_used=0
    local NOTICE_MS=4000
    -- Whether the game has the rider ragdolled while Entry waits on the player outside a Return (DOWN_WAITS), read at
    -- most every 250 ms in step(). help_line runs every frame and reads nothing itself.
    -- A Mount that waits to prepare, survey or ask for the bike is in it too, on any ride, not only a launch's first:
    -- the rider has to be standing for the bike to be asked for (on a first ride a rider who is down is given back
    -- then, given_back), so getting up is what that rider has to do next.
    local DOWN_WAITS={dismounted=true,blocked=true,spent=true,fallen=true,stopped=true,preflight_refused=true,
        preparing=true,surveying=true,awaiting_mount=true}
    local rider_down,down_read_at=false,nil
    local notice,notice_until,last_clock=nil,0,nil
    local mount_charged,last_stop,logged_phase,logged_line=false,nil,nil,nil
    local logged_help_phase,logged_help_text=nil,nil
    -- What this Mount's stop has told the rider, so a stop is told once and not every tick it stays latched. Each
    -- accepted Mount clears it: the same refusal twice in a row is two refusals, and each is told.
    local stop_told=nil
    -- The frame clock: how long the game's frames are, and how much of each the mod's own tick took, so a ride's end
    -- line can say whether the frame it ended on was long and whether the mod made it long. The SDK's input lease trusts
    -- its "no menu is open" reading for lease::maximum_age_ms, 100 ms, after its last client tick (Engine/Game/Input/
    -- input_lease.h, Extension/Input/native_input_source.cpp native_menu_closed): in game trial t23 (2026-11-14) a 100 ms
    -- stall in the plugin's tick ended all three rides 12 ms later with the lease revoked/menu_open, and 40 and 70 ms
    -- stalls did not. The clock is reskate.time.now, the SDK's steady_clock in milliseconds as a double (Extension/
    -- Plugins/plugin_runtime.cpp now_ms), the clock Core and the plugin limits use. at[i] is when the Entry's step of
    -- tick i began, which main.lua calls first in its tick, and spent[i] how long from there to main.lua's tick_done at
    -- the end of the same tick: the mod's own time in that tick. A ring of 256 ticks, made once, so a riding tick grows no
    -- table, builds no string and logs nothing: it reads the clock twice and stores two numbers. 256 ticks is a whole
    -- second at up to 255 frames a second; past that the window is the last 255 ticks, and the line says how many.
    local frame={n=256,i=0,open=false,gap=nil,at=table.create(256,-1),spent=table.create(256,-1)}
    function frame.now()
        local now=R.time and R.time.now
        if type(now)~="function" then return nil end
        local ok,v=pcall(now)
        return ok and finite(v) and v>=0 and v or nil
    end
    function frame.mark()
        local now=frame.now()
        frame.open=false
        if not now then frame.gap=nil;return end
        local last=frame.i>0 and frame.at[frame.i] or -1
        frame.i=frame.i%frame.n+1
        frame.at[frame.i],frame.spent[frame.i]=now,-1
        frame.gap=last>=0 and now>=last and now-last or nil
        frame.open=true
    end
    function frame.done()
        if not frame.open then return end
        frame.open=false
        local now=frame.now()
        local at=frame.at[frame.i]
        if now and now>=at then frame.spent[frame.i]=now-at end
    end
    -- For the end line only: this tick's gap (from the start of the last tick's step to the start of this one), and over
    -- the ticks that began in the second up to this one the longest gap and the longest of the mod's own ticks. This
    -- tick's own time is not known yet, so the mod's longest is of the ticks before it.
    function frame.line()
        if frame.i==0 then return "frame unmeasured" end
        local newest=frame.at[frame.i]
        local longest_gap,longest_tick,ticks=-1,-1,0
        local i=frame.i
        for _=1,frame.n-1 do
            local before=i==1 and frame.n or i-1
            local t,p=frame.at[i],frame.at[before]
            if t<0 or newest-t>1000 then break end
            ticks+=1
            if p>=0 and t>=p and t-p>longest_gap then longest_gap=t-p end
            if frame.spent[i]>longest_tick then longest_tick=frame.spent[i] end
            i=before
        end
        local function ms(v) return v>=0 and string.format("%.1f ms",v) or "unmeasured" end
        return string.format("frame gap=%s; last 1 s: longest gap %s, longest mod tick %s, %d ticks",
            ms(frame.gap or -1),ms(longest_gap),ms(longest_tick),ticks)
    end
    -- Whether a ride's end is the game's long frame, for what the rider is told. All of these hold:
    -- - the tick the end was seen on came 90 ms or more after the one before. The lease's permit runs 100 ms on the
    --   SDK's tick clock, which this reads a little later each tick, so 90 leaves room for the difference.
    -- - the facts Core read last (status().readiness) had the game focused, in play, and no game menu or ReSkate
    --   interface open: a real menu is not a hitch even when opening it took a long frame. For a lease loss those facts
    --   are this tick's, read before the Source's step; for the stalled tick below they are the tick's before.
    -- - and either the Source stopped itself on a lease the SDK ended for a reason a stalled frame gives (Core's
    --   SOURCE_STOP prefix): menu_open (the permit lapsed), client_not_ready (no client tick for lease::lifetime_ms,
    --   250 ms), deadline (no renewal for 250 ms) or source_stale (no fresh pad report for 100 ms); or Core stopped on
    --   a tick longer than its own 250 ms (bike_runtime_core.lua MAX_TICK_MS).
    -- A lost pad (source_unavailable, source_changed), lost focus, a context change and the rest are never a hitch.
    frame.hitch_ms=90
    frame.hitch_reasons=table.freeze({menu_open=true,client_not_ready=true,deadline=true,source_stale=true})
    function frame.hitch(s)
        if not frame.gap or frame.gap<frame.hitch_ms or not plain(s) then return false end
        local ready=plain(s.readiness) and s.readiness or {}
        if ready.focused~=true or ready.gameplay~=true or ready.interface_closed~=true or ready.game_menu_closed~=true then
            return false
        end
        if s.stop_reason=="invalid, stalled or reversed wall tick" then return true end
        local source=plain(s.source) and s.source or {}
        local lease=plain(source.lease_state) and source.lease_state or {}
        return (lease.status=="revoked" or lease.status=="expired") and frame.hitch_reasons[lease.reason]==true
            and type(s.stop_reason)=="string" and string.sub(s.stop_reason,1,27)=="input source began cleanup "
    end
    local function trace(line) call(R.log,"[BMX] "..line) end
    -- Shown without reading the clock. A reason given with it is what the log keeps: the lifecycle's own words,
    -- which say why to someone reading the log but nothing a rider can act on, so the rider is told the message.
    -- The time it is shown from is the later of the Entry's last clock read and the frame clock's read at the start of
    -- this tick (frame.mark), which has no side effect. The Entry reads its own clock only in some phases and, through
    -- help_line, only while a notice is up, so through a ride last_clock stays at the Mount's last read: with it alone a
    -- ride's end notice on a ride over 4 s long was already out of date when it was set, and the HUD showed the phase's
    -- own line in its place (found in the chain tests of this change, Test/remount_routes_tests.lua; not seen in game).
    local function announce(message,reason)
        if reason then trace(reason);trace("told: "..message) else trace(message) end
        local from=last_clock or 0
        if frame.open and frame.at[frame.i]>from then from=frame.at[frame.i] end
        notice,notice_until=text(message,""),from+NOTICE_MS
    end
    local WORDS={
        lb_a={ride_stopped="The ride stopped. Hold LB and press A to ride again.",
            step_off="Step off your skateboard with Y, then hold LB and press A.",
            moved="Stand still while the bike gets ready. Hold LB and press A again.",
            unrested="Let go of the controls while the bike gets ready. Hold LB and press A again.",
            ground="The ground here won't do for the bike. Move to open ground, then hold LB and press A.",
            off_board="Press Y for your skateboard, then hold LB and press A.",
            board="Get on your skateboard, then hold LB and press A.",
            ride_again="Hold LB and press A to ride again.",
            let_go="Let go of every control for a moment, then hold LB and press A.",
            close_menus="Close menus and let go of the controls, then hold LB and press A.",
            controller="Check the controller is connected and let go of the controls, then hold LB and press A.",
            get_up="Press A to get up, then hold LB and press A.",
            not_standing="Stand still on the ground with menus closed, then hold LB and press A.",
            menu_wait="The bike can't get ready while a menu or loading screen is up or the game is in the background. Close menus, then hold LB and press A.",
            prep_late="The bike wasn't ready in time. Hold LB and press A to try again.",
            prep_online="The game wasn't ready for the bike. Leave any online session, wait, then hold LB and press A.",
            stale="The bike waited too long. Close menus and let go of the controls, then hold LB and press A.",
            help={fallen="The ride ended. Hold LB and press A to ride again.",
                preflight_refused="No room here or too steep: move, then hold LB and press A.",
                blocked="That didn't finish. Get on your skateboard, then hold LB and press A.",
                spent="That didn't finish. Get on your skateboard, then hold LB and press A."}},
        y={ride_stopped="The ride stopped. Press Y to ride again.",
            step_off="Press Y to get on the bike.",
            moved="Stand still while the bike gets ready. Press Y again.",
            unrested="Let go of the controls while the bike gets ready. Press Y again.",
            ground="The ground here won't do for the bike. Move to open ground, then press Y.",
            off_board="Press Y to ride again.",
            board="Press Y to ride again.",
            ride_again="Press Y to ride again.",
            let_go="Let go of every control for a moment, then press Y.",
            close_menus="Close menus and let go of the controls, then press Y.",
            controller="Check the controller is connected and let go of the controls, then press Y.",
            get_up="Press A to get up, then press Y.",
            not_standing="Stand still on the ground with menus closed, then press Y.",
            menu_wait="The bike can't get ready while a menu or loading screen is up or the game is in the background. Close menus, then press Y.",
            prep_late="The bike wasn't ready in time. Press Y to try again.",
            prep_online="The game wasn't ready for the bike. Leave any online session, wait, then press Y.",
            stale="The bike waited too long. Close menus and let go of the controls, then press Y.",
            help={fallen="The ride ended. Press Y to ride again.",
                preflight_refused="No room here or too steep: move, then press Y.",
                blocked="That didn't finish. Press Y to ride again.",
                spent="That didn't finish. Press Y to ride again.",
                mounting="Getting on the bike. Let go of the controls and don't press Y."}}}
    if direct_onfoot then
        WORDS.lb_a.help.blocked="That didn't finish. Hold LB and press A to ride again."
        WORDS.lb_a.help.spent=WORDS.lb_a.help.blocked
    end
    WORDS.lb_a.hitched="The game hitched and the ride stopped. Hold LB and press A to ride again."
    WORDS.y.hitched="The game hitched and the ride stopped. Press Y to ride again."
    local words=WORDS.lb_a
    local INPUT_INTERFERENCE="lease refused: interference"
    local CONTROLLER_IN_USE="Controller in use. End manual flight or other input modes, then press LB + A on foot."
    local RIDE_RETURNING="The ride stopped. Let go of the controls."
    local HITCH_RETURNING="The game hitched and the ride stopped. Let go of the controls."
    local MOVED_RETURNING="You moved while the bike got ready. Let go of the controls."
    local SOURCE_GONE={source_unavailable=true,source_stale=true,source_changed=true}
    local second_prepare_pending,second_terrain_pending=false,false
    local SECOND_ONFOOT_QUIET_MS=600
    local second_admitted_at,second_quiet_at,second_quiet_last,second_quiet_samples=nil,nil,nil,0
    -- The SDK has eight native body slots a game launch, shared by every plugin; input leases are cleared at their
    -- acknowledgement and cost nothing. An SDK that cannot reuse a parked body spends a slot on every mount, so the
    -- cap stays at eight. Spawn asks to re-activate this VM's parked bike instead, and the first create that says where
    -- its body came from (Spawn's origin) lifts the cap: the SDK's own refusal then says when no body is left. The
    -- cap is a defensive check: a ReSkate without world.physics.reuse refuses the manifest, so never loads the mod.
    local attempt_limit=two_cycle and 8 or 1
    -- Whether the SDK reports an origin: nil until a create has made a body.
    local body_reuse=nil
    -- Mounts whose create the SDK refused for a retry, or whose Spawn closed before any create (uncreated): they made
    -- no body and reserved nothing, so they spend none of the cap. attempts_used still counts them, since it also says
    -- which cycle comes next. One a Mount at most.
    local unspent,mount_refunded=0,false
    local function mount_left() return attempt_limit==nil or attempts_used-unspent<attempt_limit end
    local fallen,recover_pending=nil,false
    local second_onfoot=false
    local second_origin=nil
    -- What the HUD says while blocked when the failure knows more than the general line does. Both are keys of words,
    -- so a line still up says the controls picked since.
    local blocked_help=nil
    -- What the HUD says while a first ride's Mount waits on where the rider is, in place of the terrain line.
    local refused_help=nil
    local surface_help=nil
    -- A held mask would interfere with the public controller lease. Wait
    -- for Y and A to be released before handing input to the ride.
    local input_hold,hold_waiting=nil,false
    local stopped,cancel_sent,cancelled,unloaded,ticking=false,false,false,false,false
    local generation,latest,known=0,nil,false
    local prep_at,prep_last,prep_calls,survey=nil,nil,0,nil
    -- A first ride's wait for a rider still moving at the Mount (rest_step), in one table because this closure is near
    -- Luau's limit of locals: from (the gate's first read, moved on across a gap), moved (the wait has begun), still_at
    -- and samples (the window at rest), last (the last read), told (its end was logged), unread (an unreadable speed
    -- was logged). Each first-ride preparation starts it empty.
    local rest={}
    -- Whether the last tick that read the game for a preparation or a survey found it out of plain play (environment):
    -- a game menu open, the game not in front, or not in play, as in the opening hub. help_line and prep_timed_out
    -- read it. Each preparation clears it as it starts, so its HUD line does not name a menu from the attempt before
    -- (the first review of 28d7a429 saw a later ride's preparation start with the line from one that ended in a menu).
    -- prep_why is the SDK's last not-ready answer to this preparation's prepare, which prep_timed_out reads.
    local env_waiting,prep_why=false,nil
    local object={}
    -- Terrain refusals of one Mount intent: each new intent starts a new list.
    local MAX_TERRAIN_REFUSALS=8
    local terrain_refusals={}
    -- These exact fields exist in the pinned facade's pre-admission status.
    -- No Core, Source, body, Follow or equipment owner exists in this state.
    local function inert(s)
        return plain(s) and s.schema==1 and s.kind=="bike-lifecycle-v1" and s.phase=="idle"
            and s.qualification_only==true and s.mount_enabled==false and s.used==false
            and s.bike_authority==false and s.cleanup_pending==false and s.cleanup_unknown==false
            and s.stock_toggle_blocked==false and s.unloaded==false
            and plain(s.equipment) and s.equipment.phase=="idle"
            and s.equipment.retained==false and s.equipment.unloaded==false
            and plain(s.startup) and s.startup.pending==false and s.startup.loaded==0
            and s.startup.core_ready==false and s.startup.backend_ready==false
    end
    -- What to tell the rider when the SDK made no body and left nothing to clean up (bike_spawn.lua create_refusal).
    -- A level change does not help the "change_level" refusals here: rides do not carry on past one in this launch.
    local NO_BODY={restart="No bike is left this launch: restart the game to ride again.",
        change_level="The bike can't be made here: restart the game to ride again."}
    -- A retry refusal is told only as the ride stops: the chain stays clean, so the next Mount asks again.
    local NOT_READY="The bike was not ready: mount again."
    local function refusal()
        local b=known and plain(latest) and latest.spawn
        return plain(b) and b.creation_refusal or nil
    end
    local function no_body() local class=refusal();return class and NO_BODY[class] or nil end
    -- Whether this Mount's Spawn was asked for the bike and closed before any create, as the third Mount's did in the
    -- user's session of 2026-11-16 (22:20:32.507). It made no body and took no body slot, so like a retry refusal it
    -- spends none of the cap. Whether that Mount owes anything is Core's to prove (cycle_ready's uncreated).
    local function uncreated()
        local b=known and plain(latest) and latest.spawn
        return plain(b) and b.used==true and b.phase=="closed" and b.creation_attempts==0 and b.body==false
            and b.creation_refusal==nil
    end
    -- Whether Spawn stopped because the rider moved or turned from where the survey measured the ground
    -- (bike_spawn.lua grade_actor), before any create.
    local function moved_before_bike()
        local b=known and plain(latest) and latest.spawn
        return uncreated() and type(b.detail)=="string"
            and string.find(b.detail,"^Grade actor/heading/freshness changed[%w ]*: rider moved ")~=nil
    end
    -- Whether the hold is on now. Only a plain true holds, so an Entry no one set a hold on is as before.
    local function held_input()
        if input_hold==nil then return false end
        local out=call(input_hold)
        return out[1] and out[2]==true
    end
    -- Y and A may be hidden only until the lease is needed.
    local function hold_state()
        if hold_waiting or cancelled or unloaded or mount_issued or return_pending then return nil end
        if phase=="stepping_off" then return second_prepare_pending and 504 or nil end
        if phase=="preparing" or phase=="surveying" or phase=="awaiting_mount" then return 504 end
        return nil
    end
    -- Whether the settings key holds the setting main.lua writes, read now.
    local function settings_kept()
        local stored=call(R.storage and R.storage.get,settings_key)
        return stored[1] and stored.n==2 and settings_valid(stored[2])
    end
    local function preflight_clear()
        if attempts_used>=2 and two_cycle then
            if not used or mount_issued or return_pending or second_prepare_pending
                or stopped or cancel_sent or cancelled or unloaded or not known or not clean(latest)
                or not finite(second_admitted_at) then return false end
            local observed=call(owner.status,owner)
            if not observed[1] or observed.n~=2 or not clean(observed[2]) then return false end
            local ready=call(owner.second_preflight_ready,owner,second_admitted_at)
            local proof=second_onfoot and ready[3]=="observed_onfoot"
            return ready[1] and ready.n==3 and ready[2]==true and proof
        end
        if attempts_used~=1 or not used or mount_issued or return_pending
            or stopped or cancel_sent or cancelled or unloaded or not known or not inert(latest) then return false end
        local out=call(owner.status,owner)
        if not out[1] or out.n~=2 or not inert(out[2]) then return false end
        local keys=call(R.storage and R.storage.keys)
        if not keys[1] or keys.n~=2 or not plain(keys[2]) then return false end
        local first,name=next(keys[2])
        if first==nil then return true end
        -- Only the rider's settings can survive a restart. No ride writes them.
        -- Any other key, or a second one beside it, still refuses.
        if type(first)=="string" then name=first end
        if settings_key==nil or name~=settings_key or next(keys[2],first)~=nil then return false end
        return settings_kept()
    end
    local function stop_once(why,cancel)
        if cancel then if cancel_sent then return end;cancel_sent=true
        else if stopped then return end;stopped=true end
        local out=call(owner.request_stop,owner,why)
        if not out[1] or out[2]~=true then detail="Stop requested; cleanup status must remain visible." end
    end
    local function fail(why)
        phase,detail="blocked",text(why,"Operation failed; no retry in this session.")
        blocked_help=nil
        return_pending=false;second_prepare_pending=false;second_terrain_pending=false;recover_pending=false;generation+=1
        -- A preparation that never asked for a bike used none of the launch's mounts.
        if mount_charged and not mount_issued then attempts_used-=1 end
        mount_charged=false
        -- The log keeps why. The rider is shown the blocked help line, which says what to do next, and a notice still
        -- up from before, such as a ride's end, is cleared so that it cannot hide that line.
        trace("Stopped: "..detail)
        notice=nil
        stop_once("BMX entry: "..detail,false)
    end
    local function clock()
        local out=call(R.time and R.time.now)
        local now=out[2]
        if not out[1] or out.n~=2 or not finite(now) or now<0 or last_clock and now<last_clock then
            fail("Clock unavailable or reversed; attempt ended.");return nil
        end
        last_clock=now;return now
    end
    -- A Mount that cannot start says why on the HUD for a few seconds, rather than doing nothing. The log says it
    -- too, so a report that Mount did nothing can be read from it.
    local function tell(message)
        trace("told: "..message)
        notice,notice_until=message,(clock() or 0)+NOTICE_MS
        return false,message
    end
    local function environment(overlay_allowed)
        local f=call(R.input and R.input.focus)
        local m=call(R.menu and R.menu.game)
        if not f[1] or f.n~=2 or not plain(f[2]) or type(f[2].focused)~="boolean"
            or type(f[2].gameplay)~="boolean" or type(f[2].interface_open)~="boolean"
            or not m[1] or m.n~=2 or not plain(m[2]) or type(m[2].open)~="boolean" then
            fail("Focus or menu readiness unavailable.");return false
        end
        return f[2].focused and f[2].gameplay and m[2].known==true and not m[2].open
            and (overlay_allowed or not f[2].interface_open)
    end
    local function actor()
        local out=call(R.skater and R.skater.get)
        local a=out[2]
        if not out[1] or out.n~=2 or not plain(a) or typeof(a.position)~="vector"
            or not finite(a.position.x) or not finite(a.position.y) or not finite(a.position.z) or not finite(a.heading) then
            fail("Rider position or heading unavailable.");return nil
        end
        return a
    end
    -- Every button up and both sticks and triggers at rest. An unreadable pad delays nothing.
    local function pad_released()
        local pad=call(R.input and R.input.gamepad)
        local p=pad[2]
        if not pad[1] or pad.n~=2 or not plain(p) or not plain(p.buttons) then return true end
        for _,name in {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"} do
            if p.buttons[name]==true then return false end
        end
        for _,name in {"left_x","left_y","right_x","right_y","left_trigger","right_trigger"} do
            if not finite(p[name]) then return true end
        end
        return p.left_x^2+p.left_y^2<=(7849/32767)^2 and p.right_x^2+p.right_y^2<=(8689/32767)^2
            and p.left_trigger<=30/255 and p.right_trigger<=30/255
    end
    local function state()
        local out=call(R.skater and R.skater.telemetry)
        if out[1] and out.n==2 then return Equipment.state(out[2]) end
        return nil
    end
    -- Whether the game has the rider ragdolled, read now. The HUD's "Press A to get up." and what a Mount pressed by
    -- a rider who is down is told both come from this one read, so they agree.
    -- The flag is not only for a rider lying on the ground. In t17 (2026-11-14 08:38) a rider hanging from a planter
    -- ledge read state 504 with ragdoll true, under the game's own prompt "A Climb". A Mount pressed there logged
    -- "Mount cannot start: Rider is not standing ready" and was told "Press A to get up, then hold LB and press A.",
    -- and the next Mount, pressed once they stood, was accepted. A climbs, so the words held; a line written for
    -- this flag should not assume the rider is lying down.
    local function ragdolled()
        local out=call(R.skater and R.skater.telemetry)
        return out[1] and out.n==2 and plain(out[2]) and plain(out[2].watch) and out[2].watch.ragdoll==true
    end
    local function fresh_namespace()
        local out=call(R.storage and R.storage.keys)
        if not out[1] or out.n~=2 or not plain(out[2]) then
            phase,detail="blocked","Unreadable lifecycle storage; no Mount in this session."
            return false
        end
        -- Records from an earlier launch describe a ride that ended with that game. Left here they would refuse
        -- every later Mount, here and in Core's marker check. What they say goes to the log first, the one place it lasts.
        local previous=call(R.storage and R.storage.get,"bmx_bike_lifecycle_v1")
        if previous[1] and plain(previous[2]) then trace("previous launch: "..lifecycle_line(previous[2])) end
        for key,value in pairs(out[2]) do
            local name=type(key)=="string" and key or value
            -- A malformed setting is cleared so the package defaults apply.
            if settings_key==nil or name~=settings_key or not settings_kept() then
                local cleared=call(R.storage.set,name,nil)
                if not cleared[1] then
                    phase,detail="blocked","Earlier lifecycle storage could not be cleared; no Mount in this session."
                    return false
                end
            end
        end
        return true
    end
    local namespace_clear=fresh_namespace()
    -- now is the clock prep_step read just before this, after the SDK's prepare answered ready.
    local function start_survey(now)
        local version=generation
        local a=actor();if not a or generation~=version or cancelled or unloaded then return end
        -- This read of the rider is the one the survey and the grade Spawn checks against are made from.
        if timing then timing:survey_read(now) end
        local p={a.position.x,a.position.y,a.position.z}
        survey={state="running",phase="floor",p=p,heading=a.heading,next=1,ticks=0,floor={},misses=0,hits=0,unavailable=0,
            rays=Survey.survey_floor_rays(p,a.heading)}
        if long_platform then survey.closing={};survey.obstacle_ticks=0;survey.clearance_count=0 end
        phase,detail="surveying","Checking the full clear area; stay still."
    end
    local function terrain_only(verdict,displayed)
        -- Something in the way is somewhere to move away from, the same as a slope: no mount has been asked for.
        if plain(verdict) and verdict.pass==false and survey and (survey.misses~=0 or survey.hits~=0
            or survey.unavailable~=0 or verdict.blocked~=0) then return true end
        if not plain(verdict) or type(verdict.pass)~="boolean" or not survey
            or survey.misses~=0 or survey.hits~=0 or survey.unavailable~=0
            or verdict.floor_misses~=0 or verdict.floor_rays~=#survey.floor or verdict.blocked~=0
            or not plain(survey.plane) or not finite(survey.plane.residual) or survey.plane.residual<0
            or not finite(verdict.slope_deg) or verdict.slope_deg<0
            or not finite(verdict.downhill_deg) or not finite(verdict.downhill_dir_deg)
            or not finite(verdict.residual_mm) or verdict.residual_mm<0 then return false end
        if verdict.pass then return not gentle_grade and displayed~=nil and displayed>.05 end
        if gentle_grade then
            return long_platform and verdict.optional_terrain_raised==true
                or survey.plane.residual>Survey.PLAYABLE_GRADE_RESIDUAL_M
                or verdict.slope_deg>Survey.PLAYABLE_GRADE_SLOPE_DEG
                or finite(verdict.outer_residual_mm) and verdict.outer_residual_mm>Survey.SURVEY_RESIDUAL_M*1000
        end
        return survey.plane.residual>Survey.SURVEY_RESIDUAL_M
            or verdict.slope_deg>Survey.SURVEY_SLOPE_DEG
            or verdict.downhill_deg>Survey.SURVEY_DOWNHILL_DEG
            or -verdict.downhill_deg>Survey.SURVEY_UPHILL_DEG
    end
    local function terrain_refused(verdict,now,displayed,why)
        if not terrain_only(verdict,displayed) then return false end
        local version=generation
        local clear=preflight_clear()
        if generation~=version or cancelled or unloaded then return true end
        if not clear then return false end
        local count=#terrain_refusals>0 and terrain_refusals[#terrain_refusals].index+1 or 1
        terrain_refusals[#terrain_refusals+1]=table.freeze({index=count,at=now,reason=why,
            residual_mm=verdict.residual_mm,slope_deg=verdict.slope_deg,downhill_deg=verdict.downhill_deg})
        trace(string.format("Mount refused by the ground: %s slope=%s downhill=%s residual=%s count=%d",
            tostring(why),tostring(verdict.slope_deg),tostring(verdict.downhill_deg),tostring(verdict.residual_mm),count))
        if Survey.PLAYABLE_SURFACE_POLICY then
            -- A blocked spot consumed no native mount. Keep a bounded history
            -- without locking the player out for trying other places.
            if #terrain_refusals>MAX_TERRAIN_REFUSALS then table.remove(terrain_refusals,1) end
            surface_help=why
        elseif count>=MAX_TERRAIN_REFUSALS then return false end
        generation+=1;refused_help=nil
        phase,detail="preflight_refused","Terrain preflight "..tostring(count)..": "..why
            ..(Survey.PLAYABLE_SURFACE_POLICY and ". Move a little, then choose Mount again."
                or ". No mount requested. Move to a flat clear area, then choose Mount again.")
        return true
    end
    -- On the first ride nothing is asked of the game before request_mount, and preflight_clear proves the owner still
    -- holds nothing, so a Mount undone only by where the rider is (on the board, or off the spot the survey checked)
    -- waits for their next Mount and a new survey, as a terrain refusal does, rather than ending the launch's rides.
    -- A later cycle keeps its own proof: either the guarded step-off's ACK or
    -- the direct lane's current on-foot observation with clean prior ownership.
    -- message is a key of words, kept so the HUD line follows a change of controls.
    -- any_cycle lets a later cycle retry too, for a refusal that comes where a terrain refusal does (survey_step):
    -- preflight_clear then takes that cycle's own proof, as terrain_refused does.
    local function first_ride_retry(why,message,any_cycle)
        if attempts_used~=1 and not any_cycle then return false end
        local version=generation
        local clear=preflight_clear()
        if generation~=version or cancelled or unloaded then return true end
        if not clear then return false end
        generation+=1;refused_help=message;surface_help=nil
        phase,detail="preflight_refused",why
        tell(words[message])
        return true
    end
    -- Core's reason when the old ride is proven clean and only the rider, read at that moment, is not standing ready
    -- (RIDER_NOT_READY in bike_runtime_core.lua, passed on by bike_runtime.lua). The two are the same text, and
    -- Test/remount_routes_tests.lua runs them together. Only a mount on foot is refused this way: the board's gate
    -- reads nothing of the rider. The facade gives the same reason when it gives back the launch's first Mount.
    local RIDER_NOT_READY="Rider is not standing ready"
    -- The facade gives back a first Mount for what the rider did, before any Core (give_back in bike_runtime.lua): at
    -- its admission, when request_mount answers RIDER_NOT_READY, or during its startup, when its status turns inert
    -- again with the reason as its detail. That Mount then waits for the next one, as a terrain refusal does, told
    -- what to do in the words a later ride uses: to get up or to stand still for a rider not standing ready, to step
    -- off for one who got on the board, to stand still for one the game counted a wipeout for. A reason the facade
    -- has no words for here ends the Mount. The facade's word is not the proof: first_ride_retry's preflight_clear
    -- reads the owner inert and storage holding nothing of a ride, and without that the Mount ends as before. Before
    -- this, every Mount after such a first one was told the bike was stuck (the survey retry's review, constructed
    -- cases V10 and V13, 2026-11-15; not seen in a game trial). request_mount was asked, so the detail says the Mount
    -- was given back rather than that none was requested.
    -- Each reason: what the detail asks for, and the words told (for RIDER_NOT_READY, chosen by the ragdoll read).
    local GIVEN_BACK={[RIDER_NOT_READY]={"Stand on the ground, then choose Mount again."},
        ["Rider got on the skateboard while the bike got ready"]={"Step off the skateboard, then choose Mount again.","step_off"},
        ["Rider wiped out while the bike got ready"]={"Stand still, then choose Mount again.","moved"}}
    local function given_back(why)
        local row=type(why)=="string" and GIVEN_BACK[why]
        if not row then return false end
        trace("Mount cannot start: "..why)
        mount_issued=false
        if first_ride_retry(why.."; given back before the game was asked for a bike. "..row[1],
            row[2] or ragdolled() and "get_up" or "not_standing") then return true end
        mount_issued=true
        return false
    end
    local function survey_finish(verdict,now)
        -- Keep S2d's display rule for lab owners. The closed playable owner
        -- instead requires a measured gentle plane and aligned Spawn placement.
        local slope=plain(verdict) and verdict.slope_deg
        local displayed=finite(slope) and tonumber(string.format("%.2f",slope)) or nil
        survey.state="done";survey.verdict=verdict;survey.at=now
        survey.pass=plain(verdict) and verdict.pass==true and displayed~=nil and (gentle_grade or displayed<=.05)
        if not survey.pass then
            local why=text(plain(verdict) and verdict.pass==true and "Survey slope must display 0.05 degrees or less for this profile."
                or plain(verdict) and verdict.why,"Clear-area survey refused.")
            if not terrain_refused(verdict,now,displayed,why) then fail(why) end
            return
        end
        phase,detail="awaiting_mount","Survey passed. Close menus and release all controls."
    end
    -- A closing check of the survey read the ground off the floor it had just measured: the same rays cast again
    -- answered differently, so the spot, or something crossing it, is what to move away from. A probe that cannot be
    -- read lands here too, as an unreadable obstacle ray lands in a terrain refusal. It comes in the middle of the
    -- same survey whose end a terrain refusal comes at, with only world.probe asked since, so preflight_clear's proof
    -- covers it as it does that refusal, and the next Mount surveys afresh. A proof that does not hold still ends the
    -- attempt. Until t53 (2026-11-15 11:23:04.351, the first
    -- Mount of the launch beside a mailbox, concrete blocks and a tree grate) this always ended it, and every later
    -- Mount was told the bike was stuck: the Core had never been asked for anything, so it was never clean to reopen.
    local function floor_changed()
        if not first_ride_retry("Survey floor changed; no mount requested. Move to open ground, then choose Mount again.",
            "ground",true) then
            fail("Survey floor changed; attempt ended.")
        end
    end
    local function cast(ray)
        local out=call(R.world and R.world.probe,vector.create(ray.from[1],ray.from[2],ray.from[3]),vector.create(ray.to[1],ray.to[2],ray.to[3]))
        if not out[1] or out.n~=2 or not plain(out[2]) then return "unavailable" end
        return out[2].status,out[2].status=="hit" and out[2].position or nil,out[2]
    end
    local function survey_step(now)
        local version=generation
        local cap=Survey.SURVEY_RAYS_PER_TICK
        survey.ticks+=1
        if survey.phase=="floor" then
            local last=math.min(#survey.rays,survey.next+cap-1)
            for i=survey.next,last do
                local ray=survey.rays[i];local status,at,raw=cast(ray)
                if generation~=version or cancelled or unloaded then return end
                if long_platform then
                    local row=Survey.floor_observation(ray,raw);survey.floor[i]=row
                    if row.status=="unavailable" or ray.required and row.status~="hit" then survey.misses+=1 end
                else
                    local v=status=="hit" and Survey.survey_floor_hit(ray,at) or nil
                    if v then survey.floor[#survey.floor+1]={dx=ray.dx,dz=ray.dz,y=v[2]} else survey.misses+=1 end
                end
            end
            survey.next=last+1;if survey.next<=#survey.rays then return end
            if gentle_grade then survey.plane=Survey.playable_survey_plane(survey.floor,survey.p,survey.heading)
            else survey.plane=Survey.survey_plane(survey.floor) end
            local floor=judge(survey.heading,survey.floor,survey.misses,survey.plane,0,survey.p)
            if floor.pass~=true then survey_finish(floor,now);return end
            survey.phase="obstacles";survey.rays=Survey.survey_obstacle_rays(survey.p,survey.heading,survey.plane);survey.next=1
            return
        end
        local closing_count=long_platform and 3 or 1
        local last=math.min(#survey.rays,survey.next+cap-closing_count-1)
        for i=survey.next,last do
            local status,_,raw=cast(survey.rays[i])
            if generation~=version or cancelled or unloaded then return end
            if long_platform and status=="clear" then
                if Survey.clear_result(raw) then survey.clearance_count+=1 else status="unavailable" end
            end
            if status=="hit" then survey.hits+=1 elseif status~="clear" then survey.unavailable+=1 end
        end
        survey.next=last+1
        if long_platform then
            survey.obstacle_ticks+=1
            local rows={}
            for i,ray in ipairs(Survey.survey_check_rays(survey.p,survey.heading,survey.obstacle_ticks)) do
                local _,_,raw=cast(ray)
                if generation~=version or cancelled or unloaded then return end
                rows[i]=Survey.floor_observation(ray,raw)
            end
            if not Survey.check_closing(survey.plane,rows,survey.p,survey.heading,survey.obstacle_ticks) then
                floor_changed();return
            end
            survey.closing[survey.obstacle_ticks]=rows
        else
            local ray=Survey.survey_check_ray(survey.p,survey.heading);local status,at=cast(ray)
            if generation~=version or cancelled or unloaded then return end
            local checked=status=="hit" and Survey.survey_floor_hit(ray,at) or nil
            local on_plane=gentle_grade and Survey.playable_survey_on_plane or Survey.survey_on_plane
            if not on_plane(survey.plane,ray,checked) then
                floor_changed();return
            end
        end
        if survey.next>#survey.rays then
            survey_finish(judge(survey.heading,survey.floor,survey.misses,survey.plane,survey.hits+survey.unavailable,survey.p),now)
        end
    end
    -- A first ride's Mount pressed while the rider still walks or slows waits here, before each prepare call, for them to
    -- stop, so the survey is taken where they stand: in t742 (2026-11-26) a chord pressed at 4.7 m/s was refused 233 ms
    -- after it, and the standing chord 5 s later rode. It only reads: nothing is asked of the SDK or of the game's input,
    -- so a kept A or Y costs nothing. Only the left stick pushed or a speed over 0.05 m/s starts the wait, so a rider
    -- who stands still but is down or in the air at the Mount keeps the facade's give-back and its words
    -- (Test/remount_routes_tests.lua). Once it has begun, at rest is the board switch's still rule
    -- (0.05 m/s, 0.1 m/s up or down) on foot in 504, not in the air, with the
    -- stick let go, as the rows lag the stick by about 300 ms (round nine's walks, t651 to t707), for 300 ms and
    -- three reads with no gap over 250 ms. A field that cannot be read is
    -- not moving, as for the pad (pad_released) and unlike still_speed: a telemetry that cannot be read must not hold
    -- a Mount that went on before, and mount_step still refuses a move after the survey. A game so slow that every
    -- read follows a gap over 250 ms never fills the window; the preparation's own 30 s then end the Mount with its
    -- words (found in review, not seen in a trial). A rider still at the first read goes on that tick, as before. The
    -- bound, 2.5 s from the gate's first read, does not run across a gap such as a menu, so a rider who stands still
    -- while it is up goes on once it closes: round nine's walks came to rest 577 to 780 ms after the stick was let go
    -- (t651, t683, t653, t660, t707), so with the 300 ms window a stick let go up to about 1.4 s into the wait goes
    -- (t742's, let go 760 ms after the chord's A, would have gone at about 1.6 to 1.8 s).
    -- A rider who goes down or gets on the board during the wait is told what they are told after a survey. Later
    -- cycles keep their own waits (first_ride_retry refuses them, and their step-off already waits for a still rider).
    local function rest_step(now)
        if attempts_used~=1 then return true end
        local gap=rest.last and now-rest.last or 0
        if rest.from and gap>250 then rest.from+=gap end
        rest.from=rest.from or now;rest.last=now
        local t=call(R.skater and R.skater.telemetry)
        local w=t[1] and t.n==2 and plain(t[2]) and t[2] or nil
        local watch=w and plain(w.watch) and w.watch or nil
        local pad=call(R.input and R.input.gamepad)
        local p=pad[1] and pad.n==2 and plain(pad[2]) and pad[2] or nil
        local stick=p~=nil and finite(p.left_x) and finite(p.left_y) and p.left_x^2+p.left_y^2>(7849/32767)^2
        local speed=w and finite(w.speed) and w.speed or nil
        local vertical=w and finite(w.vertical) and w.vertical or nil
        local function read() return string.format("speed=%s vertical=%s stick=%s",tostring(speed),tostring(vertical),stick and "pushed" or "rest") end
        if (speed==nil or vertical==nil) and not rest.unread then
            rest.unread=true
            trace("Mount's rest check could not read the rider's "..(speed==nil and "speed" or "vertical speed")
                .."; it counts as not moving, so only what can be read starts or holds the wait.")
        end
        local walking=stick or speed~=nil and speed>.05
        if walking and not rest.moved then rest.moved=true;trace("Mount waits for the rider to stop: "..read()) end
        if not rest.moved then return true end
        -- Down by state()'s own rule.
        if w and w.skater==true and watch and watch.valid==true
            and (watch.state==300 or watch.ragdoll_known==true and watch.ragdoll==true) then
            if not first_ride_retry("Rider went down while the Mount waited for them to stop; no mount requested.","get_up") then
                fail("Rider went down while the Mount waited; attempt ended.")
            end
            return false
        end
        if watch and watch.state==100 then
            if not first_ride_retry("Rider got on the skateboard while the Mount waited for them to stop; no mount requested."
                .." Step off the skateboard, then choose Mount again.","step_off") then
                fail("Start on foot to ride.")
            end
            return false
        end
        local still=not walking and (vertical==nil or math.abs(vertical)<=.1)
            and not (w and (w.airborne==true or w.teleport_pending==true))
            and not (watch and finite(watch.state) and watch.state~=504)
        if not still then
            if rest.told then rest.told=false;trace("Mount waits again: the rider moved before the survey; "..read()) end
            rest.still_at,rest.samples=nil,0
        elseif not rest.still_at or gap>250 then rest.still_at,rest.samples=now,1
        else rest.samples+=1 end
        if rest.still_at and now-rest.still_at>=300 and rest.samples>=3 then
            if not rest.told then
                rest.told=true;trace(string.format("Rider at rest %d ms after the Mount waited; preparing.",math.floor(now-rest.from)))
            end
            return true
        end
        if now-rest.from>=2500 then
            if not first_ride_retry("Rider still moving 2500 ms after the Mount; no mount requested."
                .." Stand still, then choose Mount again.","moved") then
                fail("Rider did not stop for the Mount; attempt ended.")
            end
            return false
        end
        detail="Waiting for the rider to stop; nothing requested yet."
        return false
    end
    -- A preparation that ran out of its 30 s or its 20 calls. On the launch's first ride nothing has been asked of the
    -- SDK by then but reads and world.physics.prepare, and the SDK's prepare keeps no owner, definition, slot or body
    -- (owned_bodies.cpp prepare: it only asks once for the process's producer setup), so the Mount waits for the next
    -- one, as a terrain refusal does, once first_ride_retry's own proof holds. What held it is a game menu, the game
    -- out of play or out of front, or the SDK not ready yet: in t61 (2026-11-15 15:56:27.832 to 15:56:57.832) the first
    -- Mount was pressed under the opening hub and the timeout made every later Mount of the launch say the bike was
    -- stuck. Its log has no line for prepare (the SDK's prepare logs nothing), so how often it was asked is not known;
    -- a 30 s end means the game read out of plain play on all but at most 19 of the preparation's ticks. A Mount whose
    -- last not-ready answer from the SDK was PREP_PHASE is told prep_online, not that the bike was late; PREP_PHASE
    -- can mean an online session or a game not yet ready, as the words above WORDS list. A later cycle keeps its end.
    local function prep_timed_out()
        local menu=env_waiting
        local online=prep_why==PREP_PHASE
        if not first_ride_retry("Preparation timed out; no mount requested. "
            ..(menu and "A menu was open, or the game was not in play or in front."
                or online and "The native body service answered that bodies need the local client outside multiplayer."
                or "The native body service did not answer ready.")
            .." Choose Mount again.",menu and "menu_wait" or online and "prep_online" or "prep_late") then
            fail("Preparation timed out; no mount was requested.")
        end
    end
    local function prep_step(now)
        if now-prep_at>=30000 or prep_calls>=20 then prep_timed_out();return end
        if prep_last and now-prep_last<100 then return end
        local version=generation
        local ready=environment(true)
        if generation~=version or cancelled or unloaded or phase~="preparing" then return end
        env_waiting=not ready
        if not ready then return end
        -- Before prepare, so the wait spends none of its twenty calls.
        if not rest_step(now) then return end
        if generation~=version or cancelled or unloaded or phase~="preparing" then return end
        prep_calls+=1;prep_last=now
        local out=call(R.world and R.world.physics and R.world.physics.prepare)
        if generation~=version or cancelled or unloaded then return end
        if not out[1] or type(out[2])~="boolean" or out[2] and out.n~=2 or not out[2] and out.n~=3 then
            fail("Preparation failed or returned an unknown result.");return
        end
        local returned=clock()
        if not returned or generation~=version or cancelled or unloaded then return end
        if returned-prep_at>=30000 then prep_timed_out();return end
        if out[2] then start_survey(returned);return end
        if out[3]~=PREP_COLD and out[3]~=PREP_CLOCK and out[3]~=PREP_PHASE then
            fail(text(out[3],"Native preparation refused."));return
        end
        prep_why=out[3]
        detail="Preparing the native body service; no body has been requested."
    end
    local function mount_step(now)
        local version=generation
        -- With a menu open the request waits for the menu, not for the hold, so hold_waiting ends as the step-off's
        -- does. Nothing waits here once the menu closes: the request is asked for on that tick, before y_button.lua
        -- could keep Y again.
        if not environment(false) then hold_waiting=false;return end
        if state()~=504 then
            if phase~="blocked" and not first_ride_retry("Mount needs the rider on foot; no mount requested."
                .." Step off the skateboard, then choose Mount again.","step_off") then
                fail("Start on foot to ride.")
            end
            return
        end
        local a=actor();if not a then return end
        local fresh,why=Survey.survey_fresh(survey,a,now)
        if not fresh then
            -- Moved or turned since the survey is only where the rider is. A survey too old to trust, or one that
            -- cannot be read, is not, and still ends the attempt.
            local moved=type(why)=="string" and (string.find(why,"^rider moved")~=nil or string.find(why,"^rider turned")~=nil)
            -- A passing survey grows too old only while this step waits: above for a menu, the overlay or the game out of
            -- play or front, below for a button the mod keeps from the game, or across a stall of the game's clock. The
            -- first ride has asked nothing of the SDK by then but reads, prepare and world.probe, so it waits for the next
            -- Mount and a new survey, as a rider who moved does. Before this it ended the launch's rides.
            local stale=type(why)=="string" and string.find(why,"^survey older than ")~=nil
            if not (moved and first_ride_retry(text(why).."; no mount requested. Stand still, then choose Mount again.","moved")
                or stale and first_ride_retry(text(why).."; no mount requested. Close menus and let go of the controls, then choose Mount again.","stale")) then
                fail(text(why,"Survey is no longer fresh."))
            end
            return
        end
        if generation~=version or cancelled or unloaded then return end
        -- The mount's lease and capture would be refused under a hidden button: wait until it is given back, which
        -- y_button.lua does once Y is up. The survey's own age limit still applies.
        if held_input() then hold_waiting=true;return end
        hold_waiting=false
        local support
        if long_platform then
            support=Survey.support_packet(survey.floor,survey.closing,survey.p,survey.heading,survey.plane,survey.clearance_count)
            if not support then fail("The support could not be checked before mounting. Try again.");return end
        end
        mount_issued=true -- Burn before callback, even if the owner refuses or raises.
        mount_charged=false
        local grade
        if gentle_grade and survey.verdict.grade_required==true then
            grade=table.freeze({policy=Survey.PLAYABLE_GRADE_POLICY,
                origin=table.freeze({survey.p[1],survey.plane.a,survey.p[3]}),
                actor_position=table.freeze({survey.p[1],survey.p[2],survey.p[3]}),
                b=survey.plane.b,c=survey.plane.c,residual=survey.plane.residual,heading=survey.heading,
                surface=Survey.PLAYABLE_SURFACE_POLICY,
                support=support,
                at_ms=survey.at,expires_ms=survey.at+Survey.SURVEY_MAX_AGE_MS})
        end
        local out
        if grade then out=call(owner.request_mount,owner,slot,grade)
        else out=call(owner.request_mount,owner,slot) end
        if generation~=version or cancelled or unloaded then return end
        if not out[1] or out[2]~=true then
            if out[3]==RIDER_NOT_READY and given_back(out[3]) then return end
            fail(text(out[3],"Mount refused; no retry in this session."));return
        end
        phase,detail="mounting","Mount armed. Keep controls released while the lifecycle takes ownership."
    end
    -- Do not send a synthetic button, change the skater's position or
    -- claim the rider is on the board. Wait for real controller, pose,
    -- visual, body and follow cleanup before admitting another attempt.
    local function return_step()
        if not known or not clean(latest) then
            detail="Getting off the bike. Let go of the controls."
            if known and latest.cleanup_expired then
                fail("Bike cleanup did not finish. Restart the game before riding again.")
            end
            return
        end
        return_pending=false
        phase,detail="dismounted","Bike released. Use the game's Y for the board or LB + A on foot to ride."
        -- Leave Y with Skate and keep the refusal visible. Only a new mount
        -- action can start another lease request after the other mode ends.
        if latest.stop_reason==INPUT_INTERFERENCE then
            detail=CONTROLLER_IN_USE
            return
        end
        if not mount_left() then
            recover_pending=false
            announce("No mounts left this launch. Restart the game to ride again.")
        elseif not recover_pending then
            local state_now,down=state()
            if state_now==504 and not down then announce("Y for your skateboard or LB + A to ride again.") end
        end
    end
    local function reset_second_quiet()
        second_quiet_at,second_quiet_last,second_quiet_samples=nil,nil,0
    end
    local function second_quiet(now)
        -- This pad read only delays admission. Core verifies the selected
        -- controller independently before it claims or uses the stream.
        local pad=call(R.input and R.input.gamepad)
        local a=call(R.skater and R.skater.get)
        local telemetry=call(R.skater and R.skater.telemetry)
        local p,w=pad[2],telemetry[2]
        local watch=plain(w) and w.watch or nil
        if not pad[1] or pad.n~=2 or not plain(p) or not plain(p.buttons)
            or not a[1] or a.n~=2 or not plain(a[2]) or type(a[2].airborne)~="boolean"
            or not telemetry[1] or telemetry.n~=2 or not plain(w) or w.skater~=true
            or type(w.airborne)~="boolean" or type(w.teleport_pending)~="boolean"
            or not plain(watch) or watch.valid~=true or not finite(watch.state)
            or watch.state<0 or watch.state%1~=0 or watch.state>4294967295
            or watch.ragdoll_known~=true or type(watch.ragdoll)~="boolean" then
            fail("Fresh released controls and grounded stock readiness unavailable.");return false
        end
        local released=true
        for _,name in {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"} do
            if type(p.buttons[name])~="boolean" then fail("Pad release observation is malformed.");return false end
            released=released and not p.buttons[name]
        end
        for _,name in {"left_x","left_y","right_x","right_y"} do
            if not finite(p[name]) or math.abs(p[name])>32768/32767 then fail("Pad stick observation is malformed.");return false end
        end
        for _,name in {"left_trigger","right_trigger"} do
            if not finite(p[name]) or p[name]<0 or p[name]>1 then fail("Pad trigger observation is malformed.");return false end
        end
        -- Match the SDK's circular XInput rest thresholds, including noise.
        released=released and p.left_x^2+p.left_y^2<=(7849/32767)^2
            and p.right_x^2+p.right_y^2<=(8689/32767)^2
            and p.left_trigger<=30/255 and p.right_trigger<=30/255
        if watch.state~=504 or watch.ragdoll then
            fail("The rider must remain on foot while the bike gets ready.")
            return false
        end
        if not released or a[2].airborne or w.airborne or w.teleport_pending then
            reset_second_quiet();return false
        end
        if not second_quiet_last or now<=second_quiet_last or now-second_quiet_last>250 then
            second_quiet_at,second_quiet_samples=now,1
        else second_quiet_samples+=1 end
        second_quiet_last=now
        return now-second_quiet_at>=SECOND_ONFOOT_QUIET_MS and second_quiet_samples>=10
    end
    local function second_terrain_step(now)
        local version=generation
        if not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000 then
            fail("Second Mount admission deadline expired; no terrain retry.");return
        end
        if now-prep_at>=30000 then fail("Preparation timed out; no mount was requested.");return end
        if not environment(false) then reset_second_quiet();return end
        if generation~=version or cancelled or unloaded then return end
        local quiet=second_quiet(now)
        if generation~=version or cancelled or unloaded then return end
        if not quiet then
            if phase~="blocked" then detail="Release controls and settle on observed on-foot before the new full terrain survey." end
            return
        end
        local clear=preflight_clear()
        if generation~=version or cancelled or unloaded then return end
        if not clear then fail("Second preflight owner or observed on-foot proof lost; no retry.");return end
        local checked=clock()
        if not checked or generation~=version or cancelled or unloaded then return end
        if checked<second_admitted_at or checked-second_admitted_at>=60000 then
            fail("Second Mount admission deadline expired; no terrain retry.");return
        end
        second_terrain_pending=false -- no Y, archive or admission callback here
        prep_step(checked)
    end
    -- Repeat rides always use a freshly observed on-foot state. No input
    -- is sent on the player's behalf, even after a fall or a terrain retry.
    local function step_off(now)
        local version=generation
        if second_prepare_pending then
            if not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000 then
                fail("Mount request expired.")
                return
            end
            if not environment(false) then reset_second_quiet();hold_waiting=false;return end
            if generation~=version or cancelled or unloaded then return end
            if not known or not clean(latest) then fail("The previous ride is still closing.");return end
            local quiet=second_quiet(now)
            if generation~=version or cancelled or unloaded then return end
            if not quiet then hold_waiting=false;return end
            if held_input() then hold_waiting=true;return end
            hold_waiting=false
            second_prepare_pending=false
            local prepared=call(owner.prepare_next_onfoot,owner,slot,second_admitted_at)
            if generation~=version or cancelled or unloaded then return end
            if not prepared[1] or prepared[2]~=true then fail(text(prepared[3],"On-foot preparation refused."));return end
            detail="Keep controls released while the bike gets ready."
            return
        end
        local out=call(owner.next_mount_ready,owner)
        if generation~=version or cancelled or unloaded then return end
        if not out[1] or out.n~=3 or type(out[2])~="boolean" then fail("On-foot preparation status unavailable.");return end
        if not out[2] then
            if out[3]~="pending" then fail(text(out[3],"On-foot preparation failed.")) end
            return
        end
        local observed,down=state()
        if generation~=version or cancelled or unloaded then return end
        if observed~=504 or down then fail("Stand on foot before mounting.");return end
        prep_at=now;prep_last=nil;prep_calls=0;survey=nil;env_waiting=false
        phase,detail="preparing","Checking for room around the bike."
    end
    -- What the player can do about cleanup that has not finished, or that nothing they do will help.
    local function waiting_text()
        local e=known and plain(latest) and latest.equipment
        local s=known and plain(latest) and latest.source
        if plain(e) and e.retained==true and e.phase~="done" then return words.let_go end
        if plain(s) and s.phase~="complete" and s.phase~="idle" then
            -- A release still waiting after the controller went away waits for that controller back and at rest, and
            -- no menu is in its way. After the unplugs of 2026-11-13 this said to close menus. A stream the SDK saw
            -- end closes by itself (lease_source.lua drain) and never gets here.
            local lease=plain(s.lease_state) and s.lease_state or nil
            if lease and SOURCE_GONE[lease.reason] then return words.controller end
            return words.close_menus
        end
        return "The bike is stuck: restart the game to ride again."
    end
    -- What decides a Mount outside a terrain retry before anything is asked of the rider: whether a ride that ended
    -- can be reopened, whether a mount is left, whether the mod is free, and which state the ride starts from. It
    -- changes nothing, so next_start_state() can ask it every tick, and mount() acts on its answers: nil and the
    -- start state, or a refusal, "waiting" (cleanup has not finished), "stuck" (no clean successor), "not_ready" (a
    -- clean successor, and a rider who is down, in the air or out of play for the moment), "spent" (no mount left)
    -- or "busy". The third answer says the phase is one a Mount reopens. The fourth, with "stuck" and "not_ready", is
    -- the lifecycle's own reason, for mount() to log.
    -- Until t12 (2026-11-14) every refusal of a reopened ride was "stuck". There a mount on foot had stopped because
    -- the rider was shoved, they were then run over, and LB + A pressed lying on the road under "Press A to get up."
    -- said to restart the game: Core's on-foot gate had read them ragdolled and refused.
    local function mount_gate()
        local start=504
        if attempts_used>=1 and not direct_onfoot then return "stuck",nil,false,"On-foot remount unavailable" end
        local reopen=(phase=="blocked" or phase=="spent" or phase=="fallen") and attempts_used>=1 and two_cycle
        if reopen then
            if not known or not clean(latest) then return "waiting" end
            local ready=call(owner.can_prepare_next_mount,owner,start)
            if not ready[1] or ready[2]~=true then
                local why=ready[1] and text(ready[3],"no reason given") or "readiness check raised: "..text(ready[2],"unknown error")
                -- Only a plain refusal with exactly that reason is the rider's: anything else stays stuck.
                return ready[1] and ready[2]==false and ready[3]==RIDER_NOT_READY and "not_ready" or "stuck",nil,reopen,why
            end
        end
        if not mount_left() then return "spent",nil,reopen end
        if unloaded or ticking or cancelled or not namespace_clear
            or used and (not two_cycle or not reopen and phase~="dismounted") then return "busy",nil,reopen end
        return nil,start,reopen
    end
    -- Whether a terrain retry can be asked for at all; mount() and next_start_state() share it.
    local function retry_open() return not (unloaded or ticking or cancelled or not namespace_clear) end
    function object:mount()
        if not admitted then return false,"BMX is disabled." end
        surface_help=nil
        -- Riding the board to a better spot ends that step-off: this Mount starts again from the board.
        if phase=="preflight_refused" and attempts_used>=2 and state()==100 then fail("Moved on the board after the step-off.") end
        if phase=="preflight_refused" then
            if not retry_open() then return false,"Preflight retry unavailable." end
            local version=generation
            -- In a later cycle this press is a new Mount intent with its own 60 s: finding a flat spot can take a
            -- rider longer than the press that began the cycle allowed. The proof below then reads the new time.
            if attempts_used>=2 and two_cycle then
                local pressed=clock()
                if not pressed or generation~=version or cancelled or unloaded then return false,detail end
                pressed=math.floor(pressed)
                local renewed=call(owner.renew_second_admission,owner,second_admitted_at,pressed)
                if generation~=version or cancelled or unloaded then return false,detail end
                if not renewed[1] or renewed[2]~=true then
                    fail(text(renewed[3],"Terrain retry could not renew its Mount time."));return false,detail
                end
                second_admitted_at=pressed
            end
            local clear=preflight_clear()
            if generation~=version or cancelled or unloaded then return false,detail end
            if not clear then fail("Preflight owner or storage proof lost; no retry.");return false,detail end
            local current=state()
            if generation~=version or cancelled or unloaded then return false,detail end
            if current~=504 then
                -- Riding the board to a better spot is what a refusal asks for. On the first ride nothing has been
                -- asked of the game yet (the proof above), so this says to step off first and the retry stays open.
                if attempts_used==1 then refused_help="step_off";return tell(words.step_off) end
                fail("Preflight retry requires on-foot504; no retry.");return false,detail
            end
            local now=clock()
            if not now or generation~=version or cancelled or unloaded then return false,detail end
            if attempts_used>=2 and (not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000) then
                fail("Second Mount admission deadline expired; no terrain retry.");return false,detail
            end
            -- Keep the reserved attempt; the deadline is this press's (above).
            -- Only a NEW survey/preparation is allowed; no old-owner Y repeats.
            if second_onfoot then
                local here=actor();if not here then return false,detail end
                second_origin={here.position.x,here.position.z}
            end
            generation+=1;prep_at=now;prep_last=nil;prep_calls=0;survey=nil;hold_waiting=false;env_waiting=false;prep_why=nil;rest={}
            -- A notice still up said why an earlier Mount or retry did not start, and this one has (as below).
            notice=nil
            second_terrain_pending=attempts_used>=2
            if second_terrain_pending then reset_second_quiet() end
            phase,detail="preparing","Retrying terrain preflight; stay on foot and still. Prior refusals remain recorded."
            return true
        end
        -- A new attempt always needs a clean owner and an observed on-foot rider.
        local refused,start,_,why=mount_gate()
        if refused=="waiting" then return tell(waiting_text()) end
        if refused=="stuck" or refused=="not_ready" then
            -- The log keeps the lifecycle's reason, once for this press: next_start_state() asks the same gate every
            -- tick and logs nothing. In t12 the log said only what the rider was told, and not why.
            trace("Mount cannot start: "..why)
            if refused=="stuck" then return tell(no_body() or "The bike is stuck: restart the game to ride again.") end
            -- Nothing is wrong with the bike, and nothing of the stopped ride changes: its phase, its mounts and its
            -- help line stay, and the same Mount goes once the rider stands. A rider the game has down has to get
            -- up first, which only they can do; anyone else is told where to be.
            return tell(ragdolled() and words.get_up or words.not_standing)
        end
        if refused=="spent" then return tell("All "..attempt_limit.." mounts are used. Restart the game to ride again.") end
        if refused then return false,"Mount unavailable." end
        local observed,down=state()
        if observed~=504 then return tell(words.step_off) end
        if down then return tell(ragdolled() and words.get_up or words.not_standing) end
        local origin
        if attempts_used>=1 and direct_onfoot and start==504 then
            local here=actor();if not here then return false,detail end
            origin={here.position.x,here.position.z}
        end
        attempts_used+=1;used=true;generation+=1;stop_told=nil;mount_refunded=false;hold_waiting=false
        -- A notice still up said why an earlier Mount did not start, or how the last ride ended, and often what to
        -- press: in bike mode "Press Y to ride again." This Mount has started, and its phase's own line says what is
        -- under way. Left up for its 4 s, it asked for Y while the step-off's own Y went out, where a Y the game sees
        -- ends the attempt. fail() clears it for the same reason.
        notice=nil
        -- A fall belongs to the ride that fell. Kept into this one, a stop before it rides, such as a refused capture or
        -- lease, read as a second fall and the mod got back on by itself after every refusal (the capture-retry review,
        -- 2026-11-05).
        fallen=nil
        terrain_refusals={}
        mount_charged=attempts_used>=2
        local version=generation
        if attempts_used>=2 then
            second_onfoot=true
            second_origin=origin
            phase,detail="stepping_off","Let go of the controls to mount here on foot."
            mount_issued=false;return_pending=false;stopped=false;cancel_sent=false
            if not known or not clean(latest) then fail("Previous Return is not fully clean.");return false,detail end
            local current=state()
            if generation~=version or cancelled or unloaded then return false,detail end
            if current~=504 then fail("Stand on foot while the bike gets ready.");return false,detail end
            local now=clock()
            if not now or generation~=version or cancelled or unloaded then return false,detail end
            second_admitted_at=math.floor(now);reset_second_quiet()
            second_prepare_pending=true
            return true
        end
        phase,detail="preparing","Checking for room. Stand still on foot."
        prep_at=clock();rest={}
        if not prep_at or cancelled or unloaded or phase~="preparing" then return false,detail end
        return true
    end
    -- A press on the board must first let the game's Y bring the rider to their feet.
    function object:next_start_state()
        if not admitted then return nil end
        if phase=="preflight_refused" then return retry_open() and 504 or nil end
        local refused,start=mount_gate()
        if refused then return nil end
        return start
    end
    -- Which controls the rider's lines name: "lb_a", the default, or "y" for main.lua's bike mode.
    function object:set_controls(kind)
        if type(kind)~="string" or not WORDS[kind] then return false end
        words=WORDS[kind]
        return true
    end
    -- fn() answers true while the mod keeps a game button from the game (y_button.lua); nil takes the hold away.
    -- Nothing is handed the game's input while it answers true, and status().hold_state says where a hold costs nothing.
    function object:set_input_hold(fn)
        if fn~=nil and type(fn)~="function" then return false end
        input_hold=fn
        return true
    end
    function object:return_to_skateboard()
        if unloaded or ticking or cancelled or not mount_issued or return_pending or phase=="dismounted" then
            return false,"Dismount unavailable."
        end
        return_pending=true
        generation+=1
        phase,detail="returning","Getting off the bike. Let go of the controls."
        stop_once("explicit dismount",false)
        return true
    end
    local function recoverable()
        return admitted and two_cycle and attempts_used>=1 and mount_left() and mount_issued and fallen~=nil
            and not recover_pending and not return_pending and not unloaded and not ticking and not cancelled
            and namespace_clear and known and latest.cleanup_unknown==false
            and (phase=="fallen" or phase=="dismounted")
    end
    function object:recover()
        if not recoverable() then return false,"Recovery needs a known fall, a cleanable attempt and a mount left." end
        recover_pending=true -- One explicit intent before any Return callback can reenter.
        if phase=="dismounted" then return true end
        local out=call(self.return_to_skateboard,self)
        if not out[1] or out[2]~=true or cancelled or unloaded then
            recover_pending=false;return false,text(out[3],"Recovery Return was refused or cancelled.")
        end
        return true
    end
    function object:cancel()
        if unloaded then return false,"Entry is unloaded." end
        cancelled=true;return_pending=false;second_prepare_pending=false;second_terrain_pending=false;recover_pending=false;generation+=1
        phase,detail="cancelled","Cancelled. The lifecycle continues cleanup; this session cannot remount."
        stop_once("explicit playable cancel",true)
        return true
    end
    function object:step(dt_ms)
        if unloaded then return end
        if ticking then self:cancel();return end
        frame.mark()
        -- The phase this tick began in: a string the Entry already holds, so nothing is made for it.
        if timing then timing:began(phase) end
        ticking=true
        local function advance()
            local out=call(owner.step,owner,dt_ms)
            if out[1] and out.n==2 and plain(out[2]) then latest=out[2];known=true
            else known=false;fail("Lifecycle step unavailable; cleanup remains required.") end
            -- The first body made settles it for the launch: an origin lifts the cap, a body without one keeps it.
            local b=known and two_cycle and body_reuse==nil and plain(latest.spawn) and latest.spawn or nil
            if b and type(b.origin)=="string" then body_reuse=true;attempt_limit=nil
            elseif b and (b.body==true or b.follow_handed_off==true) then body_reuse=false end
            if not cancelled and phase~="blocked" then
            if return_pending then
                return_step()
            elseif phase=="stepping_off" or phase=="preparing" or phase=="surveying" or phase=="awaiting_mount" then
                local now=clock()
                if now then
                    if second_onfoot and second_origin then
                        local here=actor();if not here then return end
                        local dx,dz=here.position.x-second_origin[1],here.position.z-second_origin[2]
                        if dx*dx+dz*dz>.5*.5 then
                            fail("Moved more than half a metre while preparing the on-foot mount.")
                            blocked_help="moved";announce(words.moved);return
                        end
                    end
                    if attempts_used>=2 and (not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000) then
                        fail("Second Mount admission deadline expired; no new survey or mount.");return
                    end
                    if phase=="stepping_off" then step_off(now)
                    elseif phase=="preparing" then
                        if second_terrain_pending then second_terrain_step(now) else prep_step(now) end
                    elseif phase=="surveying" then
                        local version=generation
                        local ready=environment(true)
                        if generation==version and not cancelled and not unloaded and phase=="surveying" then
                            env_waiting=not ready
                            if ready then survey_step(now) end
                        end
                    elseif phase=="awaiting_mount" then mount_step(now) end
                end
            elseif mount_issued and known and phase~="dismounted" and phase~="spent" then
                -- Only the facade's give_back turns an asked-for owner inert again.
                if inert(latest) then
                    if not given_back(latest.detail) then fail("The first Mount was given back, but the owner or storage is not clear; no retry.") end
                elseif latest.phase=="following" and latest.stop_latched~=true then
                    -- Recovery keeps the reason for the crash. Clear it only once
                    -- a ride the player asked for has actually started.
                    fallen=nil
                    if not second_recovering then last_stop=nil end
                    phase,detail="riding","Riding. Press F8 or LB + RB + R3 to get off."
                elseif latest.stop_latched==true or latest.phase=="done" then
                    -- A refused create is not a fall, even on the remount after one: the board comes back, and a
                    -- retry refusal waits for the rider's Mount rather than asking again by itself.
                    fallen=fall_cause(latest) or not refusal() and fallen or nil
                    local input_busy=latest.stop_reason==INPUT_INTERFERENCE
                    if two_cycle and (input_busy or refusal()=="retry" or uncreated()) and not mount_refunded then
                        mount_refunded=true;unspent+=1
                    end
                    local refused=not fallen and (input_busy and CONTROLLER_IN_USE or no_body()
                        or refusal()=="retry" and NOT_READY) or nil
                    local why=fallen or refused or text(latest.stop_reason,"Ride stopped")
                    if why~=stop_told then
                        stop_told,last_stop=why,why
                        -- The Source's capture watchdog (lease_source.lua advance) stops a cycle whose capture has
                        -- not reached capturing 4 s after its first capture attempt, admitted or not, so it also
                        -- stops admissions refused or retried for that long. Only the pad away from rest on the stop
                        -- tick is told to let go. t24 (2026-11-14) is taken to be the watchdog from its timing, as its
                        -- log names no reason: the first capture=waiting_neutral line is 23:58:20.136, the stop
                        -- 23:58:24.136, exactly the 4000 ms, and every status line from 23:58:20.117 to the stop read
                        -- pad=held (a line is printed only when it changes).
                        local unrested=not fallen and not refused and plain(latest.source)
                            and latest.source.reason=="capture watchdog expired" and not pad_released()
                        -- A fall or knock-down says the rider came off and what comes next; a refusal already says
                        -- what to do. Core's reason goes to the log, the menu page and the dedupe above.
                        local hitched=not fallen and not refused and not unrested and frame.hitch(latest)
                        -- A Spawn that stopped because the rider moved or turned after the survey says so: the bike
                        -- was not made, and standing still is what makes the next one.
                        local moved=not fallen and not refused and not unrested and not hitched and moved_before_bike()
                        local told=refused or fallen and "The rider came off. "..(not auto_return and words.ride_again
                            or auto_recover and mount_left() and "Getting back on the bike."
                            or "Let go of the controls.")
                            or unrested and words.unrested
                            or moved and (auto_return and MOVED_RETURNING or words.moved)
                            or hitched and (auto_return and HITCH_RETURNING or words.hitched)
                            or auto_return and RIDE_RETURNING or words.ride_stopped
                        -- The frame part goes to the log only: the dedupe, the menu page's "Last ride ended" and the
                        -- stopped detail keep Core's reason alone.
                        announce(told,not refused and "Ride ended: "..why.." | "..frame.line() or nil)
                    end
                    if fallen then phase,detail="fallen","Bike stopped after a fall: "..fallen
                        ..(mount_left() and ". Recover can return and mount again."
                            or ". No mounts are left; Return remains available.")
                    else phase,detail="stopped",refused or text(latest.stop_reason,"Ride stopped. Let go of the controls.") end
                end
            end
            end
        end
        local advanced=pcall(advance)
        ticking=false
        -- One line for each change of what Entry and Core say, and none for the ticks of a ride.
        if known and not (phase=="riding" and logged_phase=="riding") then
            local line="entry="..phase.." attempts="..attempts_used.." "..lifecycle_line(latest)
            if line~=logged_line then
                logged_line=line;trace(line.." pad="..(pad_released() and "rest" or "held"))
                -- The phases this line shows date the stages of a Mount and a ride's start and end (tick_cost.lua).
                if timing then timing:lifecycle(phase,latest.phase) end
            end
        end
        logged_phase=phase
        -- A crash can leave the rider lying after the mod has stopped waiting for them: in loop5 (2026-11-04) the
        -- board rolled away on a grade, the Return blocked, and the rider lay on the road under 'Get on your
        -- skateboard' for four minutes. A down rider reads state 504 with ragdoll set (chain2); only the ragdoll is
        -- used, so a rider in the air or mid grind is not told to get up.
        if DOWN_WAITS[phase] and not cancelled and not unloaded then
            local now=clock()
            if now and (not down_read_at or now<down_read_at or now-down_read_at>=250) then
                down_read_at=now
                rider_down=ragdolled()
                -- A Mount pressed lying down is told to get up first (mount). Once the rider is up that notice is
                -- stale, and the phase's own line says what comes next.
                if not rider_down and (notice==WORDS.lb_a.get_up or notice==WORDS.y.get_up) then notice=nil end
            end
        else rider_down,down_read_at=false,nil end
        if not advanced then known=false;fail("Entry step failed; cleanup remains required.")
        elseif auto_return and auto_recover and phase=="fallen" and recoverable() then call(self.recover,self)
        elseif auto_return and (phase=="stopped" or phase=="fallen" and (not auto_recover or not mount_left()))
            and not return_pending and not recover_pending and not cancelled and not unloaded then
            call(self.return_to_skateboard,self)
        elseif recover_pending and not cancelled and not unloaded and phase=="dismounted" then
            recover_pending=false -- Consume before fresh Mount callbacks; no automatic retry.
            local out=call(self.mount,self)
            if not out[1] then fail("Recovery could not start.") end
        end
        if phase=="blocked" or phase=="preflight_refused" then
            local help=self:help_line()
            if help and (phase~=logged_help_phase or help~=logged_help_text) then
                logged_help_phase,logged_help_text=phase,help;trace("help: "..help)
            end
        else logged_help_phase,logged_help_text=nil,nil end
    end
    -- Core already detached this small score view in the last normal step.
    -- HUD reads never poll the lifecycle or turn presentation into evidence.
    -- What the player should be doing while the mod is busy, in plain words for the HUD. The lines for a ride that
    -- ended or a Mount that did not start name the controls, so they are in words.help.
    local HELP={preparing="Getting the bike ready: stand still.",surveying="Checking for room: stand still.",
        awaiting_mount="Close menus and let go of the controls.",mounting="Getting on the bike: let go of the controls.",
        stepping_off="Getting the bike ready. Stand still and let go of the controls.",
        returning="Getting off the bike. Let go of the controls."}
    function object:help_line()
        if rider_down and DOWN_WAITS[phase] then return "Press A to get up." end
        if notice then
            local now=clock()
            if now and now<notice_until then return notice end
            notice=nil
        end
        if phase=="stepping_off" then return HELP.stepping_off end
        -- A preparation or survey that waits for the game says so: a menu, the opening hub or another window is in
        -- front, and getting up cannot happen there. env_waiting is the last such read (prep_step, step).
        if env_waiting and (phase=="preparing" or phase=="surveying") then return "Getting the bike ready once menus are closed." end
        -- The later ride's terrain retry waits in second_quiet, every control at rest, as its step-off on foot (above)
        -- did; its first try said so and the retry said only to stand still.
        if phase=="preparing" and second_terrain_pending then return "Getting the bike ready here: stand still and let go of the controls." end
        -- A first ride that ended before Core was made leaves nothing a Mount can reopen: mount() never finds a
        -- finished cleanup on the facade's own status (bike_runtime.lua status, bike_admission.lua snapshot), so it
        -- answers that the bike is stuck. The HUD says the same rather than asking for a Mount that cannot start.
        -- Core's own status reports core_ready, so later rides keep their lines.
        if phase=="blocked" and attempts_used>=1 and known and plain(latest) and plain(latest.startup)
            and latest.startup.core_ready==false and latest.startup.pending==false then
            return "The bike is stuck: restart the game to ride again."
        end
        if phase=="blocked" and blocked_help then return words[blocked_help] end
        if phase=="preflight_refused" and refused_help then return words[refused_help] end
        if phase=="preflight_refused" and surface_help then return surface_help end
        if phase=="riding" and known and latest.phase=="following" and latest.stop_latched==false
            and latest.bike_authority==true and latest.cleanup_unknown==false and latest.unloaded==false then
            local help=grind_help(latest.ride)
            if help then return help end
            if plain(latest.ride) then
                local turn,balance,tricks=latest.ride.spin_notice,latest.ride.balance_notice,latest.ride.trick_notice
                if type(tricks)=="string" then
                    turn=type(turn)=="string" and turn.."  /  "..tricks or tricks
                end
                local result=latest.ride.landing_notice
                if type(result)=="string" then
                    turn=type(turn)=="string" and turn.."  /  "..result or result
                end
                local held=latest.ride.held_score
                if not balance and plain(held) and held.active and
                    (held.kind_name=="Manual" or held.kind_name=="Nose Manual") then
                    turn=type(turn)=="string" and turn.."  +  "..held.kind_name or held.kind_name
                end
                if type(balance)=="string" then
                    return type(turn)=="string" and balance.."  /  "..turn or balance
                end
                if type(turn)=="string" then return turn end
            end
        end
        -- A request that waits only for a button the mod keeps from the game (mount_step, hold_waiting) is reached
        -- with the game focused, in play and no menu or overlay open (environment(false) first), so the line names
        -- no menu: t741, t743 and t748 (2026-11-26) showed 'Close menus' for about 0.8 s with the chord's A held.
        if phase=="awaiting_mount" and hold_waiting then return "Let go of the controls to get on the bike." end
        return words.help[phase] or HELP[phase]
    end
    -- main.lua calls this last in its tick: the mod's own time in the tick, for the ride's end line (frame above).
    function object:tick_done() frame.done() end
    function object:score_view()
        local ride=known and plain(latest) and latest.ride or nil
        if not plain(ride) then return nil,"ride_unavailable","unavailable" end
        -- The fourth value is the held-trick ledger's view (held_score.lua), nil when the ride has none.
        return ride.mod_score,ride.mod_score_issue,ride.mod_landing_phase,ride.held_score
    end
    function object:status()
        local history=table.clone(terrain_refusals);table.freeze(history)
        return table.freeze({phase=phase,detail=detail,admitted=admitted,slot=slot,mount_intent_used=used,
            terrain_refusal_count=#history,terrain_refusal_limit=MAX_TERRAIN_REFUSALS,terrain_refusals=history,
            preflight_retry_available=phase=="preflight_refused" and not cancelled and not unloaded,
            mount_requested=mount_issued,return_requested=return_pending,stock_attempted=false,cancelled=cancelled,
            fall_reason=fallen,last_stop=last_stop,recovery_pending=recover_pending,recovery_available=recoverable(),
            prepare_calls=prep_calls,survey_state=survey and survey.state or "not_started",
            core_phase=known and latest.phase or "unknown",
            lifecycle_detail=known and (plain(latest.spawn) and text(latest.spawn.detail,nil) or text(latest.detail,nil)
                or text(latest.stop_reason,"Lifecycle status observed.")) or "Lifecycle status is unknown; no stock switch is allowed.",
            bike_authority=not known or latest.bike_authority~=false,
            attempts_used=attempts_used,attempt_limit=attempt_limit,body_reuse=body_reuse,
            new_allocation_each_cycle=two_cycle and body_reuse~=true,
            cleanup_pending=not known or latest.cleanup_pending~=false,cleanup_unknown=not known or latest.cleanup_unknown~=false,
            stock_toggle_blocked=not known or latest.stock_toggle_blocked~=false,session_reusable=false,
            hold_state=hold_state(),hold_waiting=hold_waiting})
    end
    function object:unload()
        if unloaded then return end
        unloaded=true;cancelled=true;return_pending=false;second_prepare_pending=false;second_terrain_pending=false;recover_pending=false;generation+=1
        local out=call(owner.unload,owner)
        if out[1] and out.n==2 and plain(out[2]) then latest=out[2];known=true else known=false end
        phase,detail="unloaded","Unloaded; native cleanup remains with the lifecycle and SDK."
    end
    return table.freeze(object)
end
return table.freeze(Entry)
