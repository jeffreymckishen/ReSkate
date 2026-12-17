-- A step-off whose one Y request ReSkate refused, from game trial t141 (2026-11-16): after a ride and a Return the
-- rider stood on the board, LB + A was pressed at 21:20:20.154, the step-off's stock switch armed at 21:20:21.272 and
-- asked for its Y at 21:20:21.891 (gear=watching/pending/none attempt=1), and ReSkate answered the request with no
-- handle and "busy" (21:20:21.908 gear=done/failed/request_refused:busy). The Mount ended "Stopped: Fresh target and
-- equipment ACK required" and blocked, with no Y sent. Here the pulse answers nil, "busy" in place of ReSkate.
-- Constructed services through the real Entry, facade, Core, Equipment and Source (remount_chain_fixture.lua). t141's
-- Return gave the board by placement; this one asks with Y, which the step-off after it does not depend on.
local Chain=require("./remount_chain_fixture")
local T={}
local STEP_STOP="Fresh target and equipment ACK required"
local STEP_AGAIN="Step-off asked for again, once:"
local BUSY={lb_a="The game was busy, so the bike didn't start. Hold LB and press A again.",
    y="The game was busy, so the bike didn't start. Press Y again."}
-- Every reason ReSkate's pulse request can give (Engine/Game/Input/game_input_pulse.h reason_name), with the two
-- strings the plugin layer gives on its own (plugin_api_input_pulse.cpp request), and Core's own refusals before it asks
-- (bike_runtime_core.lua gear_api). Only the first three are asked again (bmx_playable_entry.lua STEP_REFUSED_AGAIN).
local AGAIN={"busy","client_tick_stale","rate_limited"}
local TOLD={"none","invalid_owner","invalid_source","invalid_button","capacity","unavailable","unsupported_transport",
    "source_unavailable","source_changed","actor_changed","focus_lost","menu_open","gameplay_inactive","interference",
    "clock_unavailable","clock_regressed","deadline","cancelled","publication_unconfirmed","cleanup_pending",
    "sequence_exhausted","client_not_ready","wrong_thread","actor_unavailable","asked more than 4 times in a second",
    "input pulse handle unavailable","bound stock direction or fresh readiness refused before pulse"}
local function reusing_sdk(w,...)
    local n,definition,options=select("#",...),...
    assert(n==2 and type(definition)=="table" and type(options)=="table" and options.reuse==true,
        "Spawn asks the SDK to reuse its parked bike")
    if w.body==nil then return newproxy(),nil,"allocated","none_parked" end
    return newproxy(),nil,"reused"
end
local function times_logged(lines,part)
    local count=0
    for _,line in ipairs(lines) do if string.find(line,part,1,true) then count+=1 end end
    return count
end
local function told(lines,message)
    for _,line in ipairs(lines) do if line=="[BMX] "..message then return true end end
    return false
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
function T.run()
    local n,cases=0,0
    local function check(v,why) n+=1;assert(v,why) end
    local function case(body) cases+=1;body() end
    -- A ride, then an explicit Return that reaches the board, with the controls of `kind` named. The pulse ReSkate
    -- gives Core is wrapped: w.asks counts every call of it, refused or not, and each answer queued in w.refuse is
    -- given in place of the next call's, in order. w.pulse_n counts the pulses the fixture accepted: the Ys.
    local function back_on_board(kind,return_modes)
        local lines={}
        local w=Chain.new({create=reusing_sdk,log=function(line) lines[#lines+1]=line end,wrap_owner=answering})
        w.pulse_modes={}
        local base=w.R.input.pulse
        w.asks,w.refuse=0,{}
        w.R.input.pulse=function(...)
            w.asks+=1
            local answer=table.remove(w.refuse,1)
            if answer then
                if answer.raise then error(answer.raise,0) end
                return table.unpack(answer,1,answer.n)
            end
            return base(...)
        end
        w.mount_and_ride();w.ride_ms(500)
        -- return_modes: the modes of the Return's own pulses, in order (remount_chain_fixture's w.pulse_modes).
        for i,mode in ipairs(return_modes or {}) do w.pulse_modes[w.pulse_n+i]=mode end
        check(w.entry:set_controls(kind),"controls: "..kind)
        check(w.entry:return_to_skateboard(),"Return accepted")
        for _=1,4000 do w.tick();local p=w.entry:status().phase;if p=="skateboard" or p=="blocked" then break end end
        local s=w.entry:status()
        check(s.phase=="skateboard" and w.stock==100 and s.attempts_used==1,"the Return reaches the board: "..tostring(s.phase))
        -- t141: the Mount 11.3 s after the Return's end.
        w.tick(700)
        return w,lines
    end
    -- The chord as the pad script plays it: LB, A 240 ms later (the Mount), both let go 240 ms after that.
    local function chord(w)
        w.pad.buttons.lb=true;w.tick(15)
        w.pad.buttons.a=true
        local ok=w.entry:mount()
        w.tick(15)
        w.pad.buttons.lb,w.pad.buttons.a=false,false
        return ok
    end
    local function until_ends(w,limit)
        for _=1,limit or 6000 do
            w.tick()
            local p=w.entry:status().phase
            if p=="riding" or p=="blocked" or p=="skateboard" or p=="spent" then return p end
        end
        return w.entry:status().phase
    end
    -- A t141 Mount from the board: the chord, its step-off under way, and `answers` given to the next pulse calls.
    local function press(name,kind,answers)
        local w,lines=back_on_board(kind or "lb_a")
        for _,a in ipairs(answers or {}) do w.refuse[#w.refuse+1]=a end
        local asks,ys=w.asks,w.pulse_n
        check(chord(w) and w.entry:status().phase=="stepping_off",name..": the Mount from the board steps off")
        return w,lines,asks,ys
    end
    local function refusal(why) return table.pack(nil,why) end
    -- One Mount rode with one Y in all; `calls` pulse calls (refused ones too) for that Mount.
    local function rode(name,w,lines,asks,ys,calls)
        local p=until_ends(w)
        local s=w.entry:status()
        check(p=="riding" and s.attempts_used==2,name..": the Mount rides: "..tostring(p).." "..tostring(s.detail))
        check(w.pulse_n-ys==1 and w.asks-asks==calls,name..": with one Y and "..calls.." pulse calls: "
            ..(w.pulse_n-ys).." Y, "..(w.asks-asks).." calls")
        check(times_logged(lines,"Stopped:")==0,name..": nothing stopped")
    end
    -- After a stop, the next chord from the board rides with one Y.
    local function next_press_rides(name,w,lines)
        w.stock,w.airborne,w.ragdoll,w.focused,w.interface_open,w.game_menu=100,false,false,true,false,false
        w.on_tick=nil;w.answer=nil;w.tick(70)
        local asks,ys=w.asks,w.pulse_n
        check(chord(w),name..": the next Mount starts")
        check(until_ends(w)=="riding" and w.entry:status().attempts_used==2 and w.pulse_n-ys==1 and w.asks-asks==1,
            name..": the next press rides with one Y: "..w.entry:status().phase.." "..(w.pulse_n-ys).." "..(w.asks-asks))
    end
    -- Ended without blocking: back on the skateboard, no Y, the mount given back, and the HUD's busy line.
    local function ended_busy(name,w,lines,asks,ys,calls,kind,reason)
        local p=until_ends(w)
        local s=w.entry:status()
        check(p=="skateboard" and s.attempts_used==1 and w.pulse_n==ys and w.asks-asks==calls,
            name..": back on the skateboard with no Y: "..tostring(p).." "..s.attempts_used.." "..(w.pulse_n-ys).." Y, "
            ..(w.asks-asks).." calls")
        check(told(lines,"Stopped: ReSkate refused the step-off's Y request ("..(reason or "busy").."); no Y was sent."),
            name..": the log says why")
        check(w.entry:help_line()==BUSY[kind or "lb_a"] and #BUSY[kind or "lb_a"]<=96,name..": the HUD says the game was busy: "
            ..tostring(w.entry:help_line()))
        check(times_logged(lines,BUSY[kind or "lb_a"])==1,name..": told once")
        w.tick(260)
        check(w.entry:help_line()~=BUSY[kind or "lb_a"],name..": the line goes after its 4 s: "..tostring(w.entry:help_line()))
        check(w.stock==100,name..": the rider is where the game had them")
    end
    case(function() -- t141: refused once as busy; the step-off asks again once, and one press rides with one Y.
        for _,kind in ipairs({"lb_a","y"}) do
            local name="t141 "..kind
            local w,lines,asks,ys=press(name,kind,{refusal("busy")})
            rode(name,w,lines,asks,ys,2)
            check(times_logged(lines,"Step-off's Y request refused by ReSkate: busy; no Y was sent.")==1,name..": the refusal is logged")
            check(times_logged(lines,STEP_AGAIN.." ReSkate refused its request (busy), state 100; no Y was sent.")==1
                and times_logged(lines,STEP_AGAIN)==1,name..": the ask-again is logged once")
            check(w.entry:help_line()~=BUSY[kind],name..": no busy line for a Mount that rode")
        end
    end)
    case(function() -- Refused twice: no Y, no block, the HUD line, and a later Mount rides.
        for _,kind in ipairs({"lb_a","y"}) do
            local name="twice "..kind
            local w,lines,asks,ys=press(name,kind,{refusal("busy"),refusal("busy")})
            ended_busy(name,w,lines,asks,ys,2,kind)
            check(times_logged(lines,"Step-off's Y request refused by ReSkate: busy; no Y was sent.")==2
                and times_logged(lines,STEP_AGAIN)==1,name..": both refusals and the one ask-again are logged")
            next_press_rides(name,w,lines)
        end
    end)
    case(function() -- Refused as busy, then the ask-again refused for another reason: no Y, and that ends as before.
        local w,lines,asks,ys=press("busy then menu",nil,{refusal("busy"),refusal("menu_open")})
        local p=until_ends(w)
        local s=w.entry:status()
        check(p=="blocked" and s.detail==STEP_STOP and s.attempts_used==1 and w.pulse_n==ys and w.asks-asks==2,
            "busy then menu: ends as before with no Y: "..tostring(p).." "..tostring(s.detail))
        check(times_logged(lines,"Step-off's Y request refused by ReSkate: menu_open; no Y was sent.")==1,"busy then menu: logged")
        next_press_rides("busy then menu",w,lines)
    end)
    -- Runs fn(w) once, on the tick Core first answers STEP_STOP, after that answer and before the Entry reads the game
    -- for its decision.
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
    case(function() -- The rider no longer on the board, or the game not in plain play, when the ask-again is due: no Y.
        local rows={{"on foot at the decision",function(w) w.stock=504 end},
            {"down at the decision",function(w) w.stock,w.ragdoll=300,true end},
            {"a menu at the decision",function(w) w.game_menu=true end},
            {"another window at the decision",function(w) w.focused=false end}}
        for _,row in ipairs(rows) do
            local name=row[1]
            local w,lines,asks,ys=press(name,nil,{refusal("busy")})
            local stopped=at_stop(w,row[2])
            local p=until_ends(w)
            local s=w.entry:status()
            check(stopped()~=nil and p=="skateboard" and s.attempts_used==1 and w.pulse_n==ys and w.asks-asks==1
                and times_logged(lines,STEP_AGAIN)==0,name..": not asked again, no Y, not blocked: "..tostring(p).." "
                ..(w.pulse_n-ys).." "..(w.asks-asks))
            check(w.entry:help_line()==BUSY.lb_a,name..": the HUD says the game was busy")
            next_press_rides(name,w,lines)
        end
    end)
    case(function() -- Off the board while the ask-again waits for its quiet, or no quiet in 3 s: no Y, not blocked.
        local rows={{"stepped off in the wait",function(w) w.stock=504 end},
            {"held a control for 4 s",function(w) w.pad.buttons.x=true end}}
        for _,row in ipairs(rows) do
            local name=row[1]
            local w,lines,asks,ys=press(name,nil,{refusal("busy")})
            local stopped=at_stop(w,function() end)
            for _=1,600 do if stopped() then break end;w.tick() end
            check(stopped()~=nil,name..": refused and asked again")
            w.tick(3);row[2](w)
            local p=until_ends(w)
            local s=w.entry:status()
            check(p=="skateboard" and s.attempts_used==1 and w.pulse_n==ys and w.asks-asks==1 and times_logged(lines,STEP_AGAIN)==1,
                name..": ends on the skateboard with no Y: "..tostring(p).." "..(w.pulse_n-ys).." "..(w.asks-asks))
            check(w.entry:help_line()==BUSY.lb_a,name..": the HUD says the game was busy")
            w.pad.buttons.x=false
            next_press_rides(name,w,lines)
        end
    end)
    case(function() -- An unknown outcome is never asked again: as before, with one call and no Y.
        local rows={{"raised",{raise="constructed pulse fault"}},{"nil and nil",table.pack(nil,nil)},
            {"a number for a reason",table.pack(nil,42)},{"an empty reason",table.pack(nil,"")},
            {"a handle that is not one, with a reason",table.pack(true,"busy")}}
        for _,row in ipairs(rows) do
            local name="unknown: "..row[1]
            local w,lines,asks,ys=press(name,nil,{row[2]})
            local p=until_ends(w)
            local s=w.entry:status()
            check(p=="blocked" and w.pulse_n==ys and w.asks-asks==1 and times_logged(lines,STEP_AGAIN)==0
                and times_logged(lines,"Step-off's Y request refused")==0,
                name..": blocked as before, one call, no Y, not asked again: "..tostring(p).." "..tostring(s.detail))
            check(w.entry:help_line()~=BUSY.lb_a,name..": no busy line")
            local gear=w.manager:status().equipment
            check(gear.retained==true,name..": the switch keeps its unknown duty")
            w.tick(400)
            check(w.asks-asks==1 and w.pulse_n==ys,name..": still one call and no Y later")
        end
    end)
    case(function() -- Each reason ReSkate can give: the three that clear by themselves are asked again once.
        for _,why in ipairs(AGAIN) do
            local w,lines,asks,ys=press(why,nil,{refusal(why)})
            rode(why,w,lines,asks,ys,2)
            check(times_logged(lines,STEP_AGAIN.." ReSkate refused its request ("..why.."), state 100; no Y was sent.")==1,
                why..": asked again once")
            local v,vlines,vasks,vys=press(why.." twice",nil,{refusal(why),refusal(why)})
            ended_busy(why.." twice",v,vlines,vasks,vys,2,nil,why)
        end
        -- Every other one ends as before, told at once: blocked with Core's answer, no Y, and the next press rides.
        for _,why in ipairs(TOLD) do
            local w,lines,asks,ys=press(why,nil,{refusal(why)})
            local p=until_ends(w)
            local s=w.entry:status()
            check(p=="blocked" and s.detail==STEP_STOP and told(lines,"Stopped: "..STEP_STOP) and s.attempts_used==1
                and w.pulse_n==ys and w.asks-asks==1 and times_logged(lines,STEP_AGAIN)==0,
                why..": ends as before with no Y: "..tostring(p).." "..tostring(s.detail).." "..(w.asks-asks))
            check(times_logged(lines,"Step-off's Y request refused by ReSkate: "..why.."; no Y was sent.")==1,why..": logged")
            check(w.entry:help_line()~=BUSY.lb_a,why..": no busy line")
            next_press_rides(why,w,lines)
        end
    end)
    case(function() -- Core answering otherwise after a busy refusal ends with that answer, not asked again.
        local OTHER="Prior lifecycle is not fully clean"
        local w,lines,asks,ys=press("Core answers otherwise",nil,{refusal("busy")})
        local swapped=false
        w.answer=function(k,m,...)
            if k~="next_mount_ready" then return nil end
            local out=table.pack(m.next_mount_ready(m,...))
            if not swapped and out[1]==false and out[2]==STEP_STOP then swapped=true;return table.pack(false,OTHER) end
            return out
        end
        local p=until_ends(w)
        local s=w.entry:status()
        check(swapped and p=="blocked" and s.detail==OTHER and w.pulse_n==ys and w.asks-asks==1 and times_logged(lines,STEP_AGAIN)==0,
            "Core answers otherwise: blocked with its answer: "..tostring(p).." "..tostring(s.detail))
        next_press_rides("Core answers otherwise",w,lines)
    end)
    -- The existing ask-again after a switch that ended before its Y, mixed with a refusal: still once a Mount.
    local HOP={{stock=200,airborne=false},{stock=200,airborne=true},{stock=201,airborne=true},{stock=201,airborne=true},
        {stock=201,airborne=true},{stock=201,airborne=true},{stock=201,airborne=true},{stock=100,airborne=true}}
    local function gear_phase(w)
        local c=w.manager and w.manager:status()
        return c and c.equipment and c.equipment.phase
    end
    -- Plays HOP on the rider from the tick after the switch is first seen in `phase` for the `nth` time it arms.
    local function hop_at(w,phase,nth)
        local seen,last,i=0,nil,0
        local before=w.on_tick
        w.on_tick=function()
            if before then before() end
            local g=gear_phase(w)
            if g==phase and last~=phase then seen+=1;if seen==nth then i=1 end end
            last=g
            if i>0 then
                local f=HOP[i] or {stock=100,airborne=false}
                for k,v in pairs(f) do w[k]=v end
                i=HOP[i] and i+1 or 0
            end
        end
    end
    case(function() -- A hop then a busy refusal, and a busy refusal then a hop.
        for _,phase in ipairs({"baseline","armed"}) do
            -- The first switch ends before its Y (asked again), and the ask-again's request is refused as busy: no Y,
            -- and not blocked.
            local name="hop at "..phase.." then busy"
            local w,lines,asks,ys=press(name,nil,{refusal("busy")})
            hop_at(w,phase,1)
            ended_busy(name,w,lines,asks,ys,1)
            check(times_logged(lines,STEP_AGAIN)==1,name..": asked again once")
            next_press_rides(name,w,lines)
            -- The first request refused as busy (asked again), and the ask-again's switch ends before its Y: as before.
            name="busy then a hop at "..phase
            w,lines,asks,ys=press(name,nil,{refusal("busy")})
            hop_at(w,phase,2)
            local p=until_ends(w)
            local s=w.entry:status()
            check(p=="blocked" and s.detail==STEP_STOP and s.attempts_used==1 and w.pulse_n==ys and w.asks-asks==1
                and times_logged(lines,STEP_AGAIN)==1,name..": ends as before with no Y: "..tostring(p).." "..tostring(s.detail)
                .." "..(w.asks-asks))
            next_press_rides(name,w,lines)
        end
    end)
    -- t905 (22:38:22.170): the second Mount's step-off was accepted, and the SDK revoked its Y before any press
    -- (revoked, clock_unavailable, press 0, mask 256); the switch ended no_confirmed_report_pair and the Mount stopped
    -- "Stopped: Fresh target and equipment ACK required", blocked. Here remount_chain_fixture's pulse modes give the
    -- step-off's pulses `modes`, in order, and `answers` go to its pulse calls as in press() (false: the SDK's own).
    local REVOKED_AGAIN=STEP_AGAIN.." the SDK ended its Y before any press (revoked, mask 256), state 100; no Y was sent."
    local BLOCKED={lb_a="That didn't finish. Hold LB and press A to ride again.",y="That didn't finish. Press Y to ride again."}
    local function revoked_press(name,kind,modes,answers)
        local w,lines=back_on_board(kind or "lb_a")
        for i,mode in ipairs(modes) do w.pulse_modes[w.pulse_n+i]=mode end
        for _,a in ipairs(answers or {}) do w.refuse[#w.refuse+1]=a end
        local asks,ys=w.asks,w.pulse_n
        check(chord(w) and w.entry:status().phase=="stepping_off",name..": the Mount from the board steps off")
        return w,lines,asks,ys
    end
    -- The pulses after `ys` that published a press.
    local function presses(w,ys)
        local count=0
        for i=ys+1,w.pulse_n do if w.pulses[i].pressed then count+=1 end end
        return count
    end
    -- Stopped as today: blocked with Core's answer, the Mount given back, `ys` pulses with `pressed` presses, not
    -- asked again, and the next press rides with one Y.
    local function stopped_as_today(name,w,lines,asks,ys,pulses,pressed,kind)
        local p=until_ends(w)
        local s=w.entry:status()
        check(p=="blocked" and s.detail==STEP_STOP and told(lines,"Stopped: "..STEP_STOP) and s.attempts_used==1
            and w.pulse_n-ys==pulses and w.asks-asks==pulses and presses(w,ys)==pressed and times_logged(lines,STEP_AGAIN)==0,
            name..": stops as today: "..tostring(p).." "..tostring(s.detail).." "..(w.pulse_n-ys).." pulses, "
            ..presses(w,ys).." presses, "..times_logged(lines,STEP_AGAIN).." ask-agains")
        check(w.entry:help_line()==BLOCKED[kind or "lb_a"],name..": the HUD's blocked line: "..tostring(w.entry:help_line()))
        next_press_rides(name,w,lines)
    end
    case(function() -- 1. t905: revoked before any press, asked again once, and the second pulse rides.
        for _,kind in ipairs({"y","lb_a"}) do
            local name="t905 "..kind
            local w,lines,asks,ys=revoked_press(name,kind,{"revoked","neutral"})
            local p=until_ends(w)
            local s=w.entry:status()
            check(p=="riding" and s.attempts_used==2,name..": the Mount rides, charged once: "..tostring(p).." "..tostring(s.detail)
                .." "..tostring(s.attempts_used))
            check(w.pulse_n-ys==2 and w.asks-asks==2 and presses(w,ys)==1 and w.pulses[ys+1].pressed~=true,
                name..": two pulses, one press, from the second: "..(w.pulse_n-ys).." "..presses(w,ys))
            check(times_logged(lines,REVOKED_AGAIN)==1 and times_logged(lines,STEP_AGAIN)==1,name..": the ask-again is logged once")
            check(times_logged(lines,"Stopped:")==0,name..": nothing stopped")
        end
    end)
    case(function() -- 2. Revoked twice: asked again once, then blocked with the existing line, refunded, no press.
        for _,kind in ipairs({"y","lb_a"}) do
            local name="revoked twice "..kind
            local w,lines,asks,ys=revoked_press(name,kind,{"revoked","revoked"})
            local p=until_ends(w)
            local s=w.entry:status()
            check(p=="blocked" and s.detail==STEP_STOP and told(lines,"Stopped: "..STEP_STOP) and s.attempts_used==1,
                name..": blocked with Core's answer and refunded: "..tostring(p).." "..tostring(s.detail).." "..s.attempts_used)
            check(w.pulse_n-ys==2 and w.asks-asks==2 and presses(w,ys)==0,name..": two pulses, no press: "..(w.pulse_n-ys))
            check(times_logged(lines,REVOKED_AGAIN)==1 and times_logged(lines,STEP_AGAIN)==1,name..": asked again once")
            check(w.entry:help_line()==BLOCKED[kind] and #BLOCKED[kind]<=93,name..": the existing blocked line: "
                ..tostring(w.entry:help_line()))
            next_press_rides(name,w,lines)
        end
    end)
    case(function() -- 3. Revoked after a press: never asked again; a second Y could put the rider back on the board.
        local w,lines,asks,ys=revoked_press("revoked after a press",nil,{"revoked_after"})
        stopped_as_today("revoked after a press",w,lines,asks,ys,1,1)
    end)
    case(function() -- 3b. Revoked for the clock after a press: the press count alone refuses it (the round fourteen review).
        local w,lines,asks,ys=revoked_press("revoked for the clock after a press",nil,{"revoked_after"})
        w.revoke_reason="clock_unavailable"
        stopped_as_today("revoked for the clock after a press",w,lines,asks,ys,1,1)
    end)
    case(function() -- 4. Revoked before a press for the pad touched in the warmup (interference): the player's own input.
        local w,lines,asks,ys=revoked_press("revoked for interference",nil,{"revoked_touch"})
        stopped_as_today("revoked for interference",w,lines,asks,ys,1,0)
    end)
    case(function() -- 5. Revoked before a press, but at the decision the rider is not on the board or a menu is open.
        local rows={{"revoked, on foot at the decision",function(w) w.stock=504 end},
            {"revoked, down at the decision",function(w) w.stock,w.ragdoll=300,true end},
            {"revoked, a menu at the decision",function(w) w.game_menu=true end},
            {"revoked, another window at the decision",function(w) w.focused=false end}}
        for _,row in ipairs(rows) do
            local w,lines,asks,ys=revoked_press(row[1],nil,{"revoked"})
            local stopped=at_stop(w,row[2])
            local p=until_ends(w)
            local s=w.entry:status()
            check(stopped()~=nil and p=="blocked" and s.detail==STEP_STOP and s.attempts_used==1 and w.pulse_n-ys==1
                and presses(w,ys)==0 and times_logged(lines,STEP_AGAIN)==0,
                row[1]..": not asked again, stops as today: "..tostring(p).." "..tostring(s.detail).." "..(w.pulse_n-ys))
            next_press_rides(row[1],w,lines)
        end
    end)
    case(function() -- 6. An expired pulse (held: the pad kept it warming to its deadline) still stops as today.
        local w,lines,asks,ys=revoked_press("expired",nil,{"held"})
        stopped_as_today("expired",w,lines,asks,ys,1,0)
    end)
    case(function() -- 7. Revoked, then the ask-again's own request refused busy: no second ask-again, no Y.
        local name="revoked then busy"
        local w,lines,asks,ys=revoked_press(name,nil,{"revoked"},{false,refusal("busy")})
        local p=until_ends(w)
        local s=w.entry:status()
        check(p=="skateboard" and s.attempts_used==1 and w.pulse_n-ys==1 and w.asks-asks==2 and presses(w,ys)==0,
            name..": back on the skateboard, refunded, no press: "..tostring(p).." "..(w.pulse_n-ys).." "..(w.asks-asks))
        check(times_logged(lines,REVOKED_AGAIN)==1 and times_logged(lines,STEP_AGAIN)==1,name..": asked again only once")
        check(told(lines,"Stopped: ReSkate refused the step-off's Y request (busy); no Y was sent."),name..": the log says why")
        check(w.entry:help_line()==BUSY.lb_a,name..": the HUD's busy line: "..tostring(w.entry:help_line()))
        next_press_rides(name,w,lines)
    end)
    case(function() -- 8. The same revoke on a Return goes through the Return's own retry, not the step-off's.
        local w,lines=back_on_board("lb_a",{"revoked"})
        check(w.pulse_n==2 and w.pulses[1].mode=="revoked" and w.pulses[1].pressed~=true and w.pulses[2].pressed==true,
            "Return revoked: its own retry asked again and pressed: "..w.pulse_n)
        check(times_logged(lines,STEP_AGAIN)==0 and times_logged(lines,"Stopped:")==0,"Return revoked: no step-off trace, nothing stopped")
        local asks,ys=w.asks,w.pulse_n
        check(chord(w),"Return revoked: the next Mount starts")
        check(until_ends(w)=="riding" and w.entry:status().attempts_used==2 and w.pulse_n-ys==1 and w.asks-asks==1,
            "Return revoked: the next Mount rides with one Y")
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
