-- A Mount whose bike was asked for and whose Spawn stopped before it made any body, and the Mounts after it.
-- In the user's play session of 2026-11-16 (ReSkate-20261116-222150.log) the third Mount's Spawn stopped on its first
-- update, in the tick the bike was asked for (22:20:32.507 "Ride ended: spawn stopped; no retry", origin=nil, no
-- core=spawning line), its cleanup finished, and every later Mount said "The bike is stuck: restart the game to ride
-- again." until the game was restarted. The log does not say which of Spawn's stops it was.
-- REAL here: the Entry, facade, Core, Equipment, Source, Spawn (bike_spawn.lua), the parked bike and the survey main.lua
-- uses (mount_surface.lua). CONSTRUCTED: the SDK and the game (remount_chain_fixture.lua), and the rider's movement.
local Chain=require("./remount_chain_fixture")
local BikeSpawn=require("./bike_spawn")
local LeaseSource=require("./lease_source")
local ParkedBike=require("./parked_bike")
local MountSurface=require("./mount_surface")
local T={}
local STUCK="The bike is stuck: restart the game to ride again."
local CANNOT="Mount cannot start: Prior lifecycle is not fully clean"
local MOVED_RETURNING="You moved while the bike got ready. Going back to the skateboard."
local RIDE_RETURNING="The ride stopped. Going back to the skateboard."
local MOVED={lb_a="Stand still while the bike gets ready. Hold LB and press A again.",
    y="Stand still while the bike gets ready. Press Y again."}
local STOPPED="spawn stopped; no retry: "
local MOVED_STOP=STOPPED.."Grade actor/heading/freshness changed before assets: rider moved "
local busy={stepping_off=true,preparing=true,surveying=true,awaiting_mount=true,mounting=true}
local function riding(w,from) local s=w.entry:status();return s.phase=="riding" and s.attempts_used>from end
-- What a player does on the board: presses Mount, waits, and tries again a few times (as remount_routes_tests.lua).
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
-- The SDK's create: one that reuses allocates the first body and re-activates the parked one after it; an older one
-- returns the body alone (no origin, so the Entry keeps its cap of eight mounts).
local function reusing_sdk(w,...)
    if w.create_raises then w.create_raises=false;error("constructed create exception",0) end
    if w.refuse_create then local why=w.refuse_create;w.refuse_create=nil;return nil,why end
    if w.body==nil then return newproxy(),nil,"allocated","none_parked" end
    return newproxy(),nil,"reused"
end
local function older_sdk(w)
    if w.refuse_create then local why=w.refuse_create;w.refuse_create=nil;return nil,why end
    return newproxy()
end
-- The real Source and Spawn, with what status() answers changed by ctx.edit[name] while set, and Spawn's update able
-- to run a case's hook first (ctx.before_update(real)), which may stop it with its own stop().
local function wrapped(module,ctx,key)
    return setmetatable({new=function(...)
        local real=module.new(...)
        if not real then return real end
        ctx[key.."_real"]=real
        return setmetatable({},{__index=function(_,k)
            local v=real[k]
            if type(v)~="function" then return v end
            return function(_,...)
                if k=="update" and key=="spawn" then
                    ctx.updating=true
                    if ctx.before_update then ctx.before_update(real) end
                    local out=table.pack(v(real,...))
                    ctx.updating=false
                    return table.unpack(out,1,out.n)
                end
                local out=table.pack(v(real,...))
                if k=="status" and ctx.edit[key] and type(out[1])=="table" then out[1]=ctx.edit[key](table.clone(out[1])) end
                return table.unpack(out,1,out.n)
            end
        end})
    end},{__index=module})
end
-- The world main.lua runs in, as far as the chain gives it: bike mode's controls, the shipped Entry options
-- (auto_return, auto_recover=false, a parked bike), mount_surface's survey over flat ground, a rider a case can move or
-- turn, and a count of what was drawn, removed and reserved.
local function session(kind,options)
    options=options or {}
    local lines,ctx={}, {edit={}}
    local holder={}
    local parked=setmetatable({},{__index=function(_,k) return function(_,...) return holder.p[k](holder.p,...) end end})
    local w=Chain.new({create=options.create or reusing_sdk,survey=MountSurface,
        entry={auto_recover=false,parked_bike=parked,auto_return=options.auto_return~=false},
        overrides={["./bike_spawn"]=wrapped(BikeSpawn,ctx,"spawn"),["./lease_source"]=wrapped(LeaseSource,ctx,"source")},
        log=function(line) lines[#lines+1]=line end})
    w.ctx,w.lines,w.parked=ctx,lines,ParkedBike.new(w.R)
    holder.p=w.parked
    local R=w.R
    R.world.probe=function(from,to)
        if from.y-to.y<=1 then return {status="clear"} end
        return {status="hit",position=vector.create(from.x,0,from.z),fraction=from.y/(from.y-to.y)}
    end
    w.at,w.heading=vector.create(0,.5,0),0
    R.skater.get=function()
        if ctx.updating and w.actor_nil_once then w.actor_nil_once=false;return nil end
        return {airborne=w.airborne,position=w.at,heading=w.heading}
    end
    w.drawn,w.reserves,w.removes_raise={},0,{}
    local set,remove=R.entities.set,R.entities.remove
    R.entities.set=function(id,...) local ok=set(id,...);if ok then w.drawn[id]=true end;return ok end
    R.entities.remove=function(id)
        if w.removes_raise[id] then w.removes_raise[id]=nil;error("constructed remove exception",0) end
        w.drawn[id]=nil;return remove(id)
    end
    local status=R.entities.status
    R.entities.status=function(id) if w.part_state and w.part_state[id] then return w.part_state[id] end;return status(id) end
    local reserve=R.world.physics.reserve_follow
    R.world.physics.reserve_follow=function(...) w.reserves+=1;return reserve(...) end
    -- The cases here stop Spawn at points of its whole check of the bike's model, on a later Mount too, so the parked
    -- bike's checked set is forgotten each tick and every Mount checks every part, as each did when they were written.
    -- held_bounds_tests.lua covers a later Mount that holds the set.
    w.after_entry=function() pcall(w.parked.step,w.parked);w.parked:forget_bounds() end
    assert(w.entry:set_controls(kind),"controls: "..kind)
    return w,lines,ctx
end
local function told(lines,message)
    for _,line in ipairs(lines) do if line=="[BMX] "..message then return true end end
    return false
end
local function times_told(lines,message)
    local n=0
    for _,line in ipairs(lines) do if line=="[BMX] "..message then n+=1 end end
    return n
end
local function logged(lines,part)
    for _,line in ipairs(lines) do if string.find(line,part,1,true) then return true end end
    return false
end
local function settled(w,limit)
    for _=1,limit or 4000 do
        w.tick()
        local p=w.entry:status().phase
        if p=="skateboard" or p=="spent" or p=="blocked" then return p end
    end
    return w.entry:status().phase
end
-- The ride's crash and the Return after it as the session had them (22:20:15 to 22:20:22): the Return's Y is
-- pressed and taken, the rider reads neither on the board nor on foot for 2 s, then on the board in the air past the
-- switch's 6 s settle bound, so the switch ends settle_deadline, and the Return then reads the rider on the board.
local function crash_and_return(w)
    local flipped,before=nil,w.pulse_n
    w.on_tick=function()
        local p=w.pulses[w.pulse_n]
        if not flipped and p and p.n>before and p.pressed and w.stock==100 then flipped=w.now;w.stock=201;w.flip_seen=true end
        if flipped and w.stock==201 and w.now-flipped>=2000 then w.stock=100;w.airborne=true end
        if flipped and w.now-flipped>=6400 then w.airborne=false;w.on_tick=nil end
    end
    w.ride_issue="hit something at 4.8 m/s"
    return settled(w)
end
-- Two rides as the session had them: the first from on foot with an explicit Return, the second from the board,
-- ended by a crash, its Return's switch ending settle_deadline with the rider then on the board.
local function two_rides(w,check)
    w.mount_and_ride();w.ride_ms(500)
    check(w.entry:return_to_skateboard(),"the first Return is accepted")
    check(settled(w)=="skateboard" and w.stock==100,"the first Return reaches the board")
    w.tick(70)
    check(w.entry:mount(),"the second Mount starts on the board")
    local reached,why=w.until_phase("riding")
    check(reached and #w.creates==2,"the second Mount rides: "..tostring(why))
    w.ride_ms(500)
    local phase=crash_and_return(w)
    local e=w.manager:status().equipment
    check(w.flip_seen and phase=="skateboard" and w.stock==100 and e.outcome=="failed" and e.reason=="settle_deadline",
        "the crash's Return switch ends settle_deadline and Return reads the rider on the board: "..tostring(phase)
        .." "..tostring(e.outcome).."/"..tostring(e.reason))
    check(told(w.lines,"told: The rider came off. Going back to the skateboard."),"the crash was told as tonight")
    check(logged(w.lines,"spawn_creates=1 spawn_detail=\"") and logged(w.lines,"spawn_creates=0 spawn_detail=\"\""),
        "the status lines count each ride's create, and give Spawn's detail once it has closed")
end
-- What the SDK and the mod hold now, beside what they held before the Mount (mark).
local function mark(w)
    return {creates=#w.creates,captures=w.captures_admitted,leases=w.lease_n,pulses=w.pulse_n,reserves=w.reserves,
        attempts=w.entry:status().attempts_used}
end
-- The proof that a stopped Mount owes nothing: no create, one capture and lease admitted and both acknowledged
-- (the SDK holds neither), only the Return's Y pulses (pulses) and each acknowledged, no Follow reserved, none of the
-- bike's eight visuals still drawn and every removal asked for accepted, no body or authority or unknown cleanup in
-- Core, Spawn with no body and no create, and the parked bike owing no removal.
local function owes_nothing(w,before,pulses,check,name)
    local core=w.manager:status()
    local b=core.spawn or {}
    check(#w.creates==before.creates,name..": no create was made: "..#w.creates-before.creates)
    check(w.captures_admitted==before.captures+1 and w.lease_n==before.leases+1,
        name..": one capture and one lease: "..w.captures_admitted-before.captures.." "..w.lease_n-before.leases)
    check(w.capture==nil and w.passive==nil and w.handle==nil,name..": the SDK holds no capture or lease")
    check(w.pulse==nil and w.pulse_n==before.pulses+pulses,name..": the Return's Y alone, acknowledged: "..w.pulse_n-before.pulses)
    check(w.reserves==before.reserves,name..": no Follow reserved")
    local drawn={}
    for id=1,8 do if w.drawn[id] then drawn[#drawn+1]=id end end
    check(#drawn==0,name..": none of the bike's visuals left drawn: "..table.concat(drawn,","))
    local asked,accepted=0,0
    for id=1,8 do
        if core.visual_remove_attempted[id] then asked+=1 end
        if core.visual_remove_call_accepted[id] then accepted+=1 end
    end
    check(asked==accepted and (asked==0 or asked==8) and (asked==8)==(b.visual_requested==true),
        name..": every removal asked for was accepted: "..asked.." "..accepted.." "..tostring(b.visual_requested))
    check(core.bike_authority==false and core.cleanup_unknown==false and core.cleanup_pending==false
        and core.stock_toggle_blocked==false and core.bike_cleanup_complete==true and w.T.body==nil and w.T.follow==nil,
        name..": Core holds no body, Follow or unknown cleanup")
    check(b.phase=="closed" and b.used==true and b.creation_attempts==0 and b.body==false and b.cleanup_unknown==false,
        name..": Spawn closed with no create or body: "..tostring(b.phase).." "..tostring(b.creation_attempts))
    check(w.parked:status().cleanup_pending==false,name..": the parked bike owes no removal")
end
-- A Mount on foot whose rider moves (dz metres) or turns (degrees) while the capture waits for the controls at rest:
-- the left stick is pushed for 400 ms, as the game still has the pad then, and the rider walks or turns over it.
local function moving_mount(w,dz,turn,until_phase)
    local held_at
    w.on_tick=function()
        if not held_at and w.capture and w.capture.phase=="waiting_neutral" then held_at=w.now;w.pad.left_x=.8 end
        if held_at and w.pad.left_x~=0 then
            local f=math.min(1,(w.now-held_at)/400)
            w.at=vector.create(0,.5,(w.base_z or 0)+dz*f);w.heading=(w.base_heading or 0)+math.rad(turn)*f
            if w.now-held_at>=400 then w.pad.left_x=0;w.base_z=w.at.z;w.base_heading=w.heading end
        end
    end
    local ok=w.entry:mount()
    local phase
    if until_phase then
        for _=1,2000 do w.tick();if w.entry:status().phase==until_phase then break end end
        phase=w.entry:status().phase
    else phase=settled(w) end
    w.on_tick=nil
    return ok,phase
end
-- The player's own Y on the board, which the game takes: the rider steps off (22:20:22 to 22:20:30).
local function game_steps_off(w)
    w.tick(34);w.stock=504;w.tick(490)
end
-- After a stopped Mount: back on the board with a clean successor, and none of the stuck lines.
local function recovered(w,check,name)
    local s=w.entry:status()
    check(s.phase=="skateboard" and w.stock==100,name..": the Return ends on the board, not spent: "..s.phase.." "..tostring(s.detail))
    local ok,why=w.manager:can_prepare_next_mount()
    check(ok==true,name..": a clean successor: "..tostring(why))
    check(times_told(w.lines,CANNOT)==0 and not told(w.lines,"told: "..STUCK),name..": nothing said the bike was stuck")
end
-- The next Mount, from the board, rides on one more create, capture and step-off Y.
local function next_rides(w,check,name)
    local before=mark(w)
    check(player_remounts(w),name..": the next Mount rides: "..w.entry:status().phase.." "..tostring(w.entry:status().detail))
    check(#w.creates==before.creates+1 and w.captures_admitted==before.captures+1 and w.pulse_n==before.pulses+1,
        name..": on exactly one more create, capture and step-off Y: "..#w.creates-before.creates.." "
        ..w.captures_admitted-before.captures.." "..w.pulse_n-before.pulses)
end
-- Ticks until the Mount just pressed has stopped: its own lifecycle (a new w.T, as the last ride's stays latched until
-- the next Mount replaces it) latched a stop. on_tick(w) runs before each tick.
local function until_new_stop(w,old,each)
    for _=1,1500 do
        if each then each() end
        w.tick()
        if w.T~=old and w.T.stop_latched then return true end
    end
    return false
end
-- The stopped Mount's stop text, Spawn's detail and the Entry's line for it.
local function stop_reason(w) return tostring(w.manager:status().stop_reason) end
local function starts(s,prefix) return string.sub(s,1,#prefix)==prefix end

function T.run()
    local n,cases=0,0
    local function check(v,why) n+=1;assert(v,why) end
    local function case(body) cases+=1;body() end

    case(function() -- The session replayed: two rides, the crash's Return, the game's Y, and a Mount on foot moved 0.3 m.
        for _,kind in ipairs({"y","lb_a"}) do
            for _,move in ipairs({{"moved",.3,0},{"turned",0,6}}) do
                local name=kind.." "..move[1]
                local w,lines=session(kind)
                two_rides(w,check)
                local before_y=w.pulse_n
                game_steps_off(w)
                check(w.entry:next_start_state()==504 and w.pulse_n==before_y,name..": on foot by the game's Y, no Y of the mod's")
                local before=mark(w)
                local parked_visible=w.parked:status().visible
                local ok,phase=moving_mount(w,move[2],move[3])
                local why=stop_reason(w)
                -- The session's own end first: the stop, then the Return, which there ended spent, and the Mount after it.
                check(ok and starts(why,"spawn stopped; no retry"),name..": Spawn stopped itself: "..why)
                check(w.manager:status().spawn.creation_attempts==0 and w.manager:status().spawn.used==true,name..": before any create")
                if phase~="skateboard" then
                    local ready,gate=w.manager:can_prepare_next_mount()
                    w.tick(70)
                    local mounted,said=w.entry:mount()
                    check(false,name..": the Return ends "..tostring(phase).." ("..tostring(w.entry:status().detail).."); successor "
                        ..tostring(ready).." "..tostring(gate).."; the next Mount: "..tostring(mounted).." "..tostring(said))
                end
                recovered(w,check,name)
                owes_nothing(w,before,1,check,name)
                check(w.parked:status().visible==parked_visible and parked_visible==true,name..": the parked bike stays where it was")
                check(starts(why,MOVED_STOP),name..": Spawn's own reason is in the stop: "..why)
                check(string.find(why,move[1]=="moved" and "moved 0.30 m and turned 0.0 deg" or "moved 0.00 m and turned 6.0 deg",1,true)~=nil,
                    name..": with what it measured: "..why)
                check(logged(lines,"[BMX] Ride ended: "..why.." | frame gap="),name..": the end line names it")
                check(told(lines,"told: "..MOVED_RETURNING) and not told(lines,"told: "..RIDE_RETURNING),
                    name..": the rider is told they moved")
                check(logged(lines,"spawn_creates=0 spawn_detail=\"Grade actor/heading/freshness changed before assets: rider moved"),
                    name..": the status line has Spawn's detail and its creates")
                check(w.manager:status().spawn.visual_requested==false,name..": Spawn drew nothing")
                next_rides(w,check,name)
                check(w.entry:status().attempts_used==4,name..": as the fourth Mount")
            end
        end
    end)

    case(function() -- The same Mount started on the board: the mod's own step-off, then the move.
        for _,kind in ipairs({"y","lb_a"}) do
            local name=kind.." from the board"
            local w=session(kind)
            two_rides(w,check)
            local before=mark(w)
            w.tick(70)
            local ok,phase=moving_mount(w,0,7)
            check(ok and starts(stop_reason(w),MOVED_STOP),name..": "..stop_reason(w))
            owes_nothing(w,before,2,check,name)
            recovered(w,check,name)
            next_rides(w,check,name)
        end
    end)

    case(function() -- Without the automatic Return the rider is told to stand still, and a Mount on foot rides.
        for _,kind in ipairs({"y","lb_a"}) do
            local w,lines=session(kind,{auto_return=false})
            w.mount_and_ride();w.ride_ms(500)
            check(w.entry:return_to_skateboard(),"Return accepted")
            check(settled(w)=="skateboard","on the board")
            game_steps_off(w)
            local ok,phase=moving_mount(w,.4,0,"stopped")
            check(ok and phase=="stopped" and told(lines,"told: "..MOVED[kind]) and w.entry:help_line()==MOVED[kind],
                kind..": told to stand still: "..tostring(phase).." "..tostring(w.entry:help_line()))
            -- With no automatic Return the stopped ride waits for one, as any stopped ride does.
            check(w.entry:return_to_skateboard(),kind..": the Return is accepted")
            check(settled(w)=="skateboard",kind..": on the board")
            recovered(w,check,kind.." without the automatic Return")
            next_rides(w,check,kind.." without the automatic Return")
        end
    end)

    -- Every other point a Spawn can stop before a body exists. Each row: its name, what sets it up (after the two
    -- rides, on the board), the start of the stop's reason, and whether its visuals were drawn.
    local ROWS={
        {"rider unreadable on Spawn's first update",function(w) w.actor_nil_once=true end,STOPPED.."local actor placement unavailable",false},
        {"bounds raising",function(w) local b=w.R.entities.bounds;w.R.entities.bounds=function(...) w.R.entities.bounds=b;error("constructed bounds exception",0) end end,
            STOPPED.."spawn adapter exception",false},
        {"invalid bounds",function(w) local b=w.R.entities.bounds;w.R.entities.bounds=function() w.R.entities.bounds=b;return vector.create(0,0,0),vector.create(0,0,0) end end,
            STOPPED.."invalid loaded mesh bounds",false},
        {"rider moved before the floor rays",function(w)
            w.ctx.before_update=function(real) if real.phase=="loading_assets" and real.asset_part==8 then w.at=vector.create(.4,.5,0);w.ctx.before_update=nil end end
        end,STOPPED.."Grade actor/heading/freshness changed: rider moved 0.40 m",false,MOVED_RETURNING},
        {"no ground under the wheels",function(w)
            -- The centre ray finds the floor; the first wheel's ray misses.
            local r,calls=w.R.world.raycast,0
            w.R.world.raycast=function(...) calls+=1;if calls==2 then w.R.world.raycast=r;return nil end;return r(...) end
        end,STOPPED.."No ground under both wheels",false},
        {"part hidden",function(w) w.part_state={[3]="hidden"} end,STOPPED.."bike part is unavailable: 3",true},
        {"part missing",function(w) w.part_state={[6]="missing"} end,STOPPED.."bike part is unavailable: 6",true},
        {"floor hit expired",function(w) w.part_state={[1]="loading"} end,STOPPED.."floor hit expired before body creation",true},
        -- Not reachable through the chain's services in time (the floor hit expires first, and the grade lasts 45 s):
        -- Spawn's own stop at that point, with that text.
        {"entity readiness timed out",function(w)
            w.ctx.before_update=function(real) if real.phase=="waiting_visuals" then real:stop("bike entity readiness timed out");w.ctx.before_update=nil end end
        end,STOPPED.."bike entity readiness timed out",true},
        {"grade expired",function(w)
            w.ctx.before_update=function(real) if real.phase=="waiting_visuals" then real:stop("Measured grade expired before body creation");w.ctx.before_update=nil end end
        end,STOPPED.."Measured grade expired before body creation",true},
        {"parked bike removal raising before the create",function(w)
            for id=9,16 do w.removes_raise[id]=true end
        end,STOPPED.."spawn adapter exception: parked visual removal unavailable before mount",true},
        -- Core's own stops while Spawn gets ready close it the same way.
        {"focus lost while Spawn gets ready",function(w)
            -- Lost in the game before Core's next tick reads it, as a window switch would.
            w.ctx.before_update=function(real)
                if real.phase=="loading_assets" then
                    w.ctx.before_update=nil
                    w.on_tick=function() w.on_tick=nil;w.focused=false;w.refocus=true end
                end
            end
        end,"fresh sampled upright/focus/context/fall readiness lost",false},
    }
    case(function()
        for _,row in ipairs(ROWS) do
            local name,setup,prefix,drew,said=row[1],row[2],row[3],row[4],row[5] or RIDE_RETURNING
            local w,lines=session("y")
            two_rides(w,check)
            local before=mark(w)
            setup(w)
            w.tick(70)
            local old=w.T
            check(w.entry:mount(),name..": Mount starts")
            check(until_new_stop(w,old),name..": the Mount stops")
            if w.refocus then w.refocus=false;w.tick(5);w.focused=true end
            w.part_state=nil
            local phase=settled(w)
            check(starts(stop_reason(w),prefix),name..": the stop: "..stop_reason(w))
            check(w.manager:status().spawn.visual_requested==drew,name..": visuals drawn: "..tostring(drew))
            check(told(lines,"told: "..said),name..": told: "..said)
            owes_nothing(w,before,2,check,name)
            check(phase=="skateboard",name..": recovered")
            recovered(w,check,name)
            next_rides(w,check,name)
        end
    end)

    case(function() -- The controller pulled out while Spawn gets ready: the stream ends, and it owes nothing either.
        local w=session("y")
        two_rides(w,check)
        local before=mark(w)
        w.ctx.before_update=function(real) if real.phase=="loading_assets" then w.ctx.before_update=nil;w.unplug_now=true end end
        w.tick(70)
        local old=w.T
        check(w.entry:mount(),"Mount starts")
        check(until_new_stop(w,old,function() if w.unplug_now then w.unplug_now=false;w.unplug(true) end end),"the Mount stops")
        w.tick(60);w.replug()
        local phase=settled(w)
        local c=w.manager:status().source.capture_state
        check(c.quarantined==true and c.reason=="source_changed" and c.neutral_releases=="0" and c.publications~="0",
            "the capture closed with its stream: "..tostring(c.reason).." "..tostring(c.publications))
        check(phase=="skateboard","recovered: "..tostring(phase).." "..tostring(w.entry:status().detail))
        check(#w.creates==before.creates and w.capture==nil and w.passive==nil and w.reserves==before.reserves,"nothing held")
        recovered(w,check,"unplugged")
        next_rides(w,check,"unplugged")
    end)

    case(function() -- Two stopped Mounts in a row, then a Mount on the board and one on foot.
        local w=session("y")
        two_rides(w,check)
        for i=1,2 do
            local before=mark(w)
            w.tick(70)
            local ok=moving_mount(w,0,8)
            check(ok and starts(stop_reason(w),MOVED_STOP),"stop "..i..": "..stop_reason(w))
            owes_nothing(w,before,2,check,"stop "..i)
            recovered(w,check,"stop "..i)
        end
        next_rides(w,check,"after two stops, on the board")
        w.ride_ms(500)
        check(w.entry:return_to_skateboard(),"Return accepted")
        check(settled(w)=="skateboard","on the board")
        game_steps_off(w)
        local before=mark(w)
        check(w.entry:mount(),"a Mount on foot starts")
        local reached,why=w.until_phase("riding")
        check(reached and #w.creates==before.creates+1 and w.pulse_n==before.pulses,"and rides with no Y: "..tostring(why))
        check(times_told(w.lines,CANNOT)==0,"never stuck")
    end)

    case(function() -- The mount limit: with an SDK that gives no origin a launch has eight, and a stopped Mount spends none.
        local w=session("y",{create=older_sdk})
        w.mount_and_ride();w.ride_ms(500)
        for i=2,7 do
            check(w.entry:return_to_skateboard(),"Return "..i)
            check(settled(w)=="skateboard","on the board "..i)
            check(player_remounts(w),"ride "..i)
            w.ride_ms(500)
        end
        check(w.entry:return_to_skateboard(),"Return 7")
        check(settled(w)=="skateboard","on the board 7")
        check(w.entry:status().attempt_limit==8 and w.entry:status().attempts_used==7,"seven of eight used")
        w.tick(70)
        local ok=moving_mount(w,0,8)
        check(ok and starts(stop_reason(w),MOVED_STOP),"the eighth Mount stops before its bike: "..stop_reason(w))
        recovered(w,check,"eighth")
        check(player_remounts(w),"and a ninth Mount rides: "..tostring(w.entry:status().detail))
        check(w.entry:status().attempts_used==9 and #w.creates==8,"eight bodies in nine Mounts")
        w.ride_ms(500)
        check(w.entry:return_to_skateboard(),"Return 9")
        check(settled(w)=="skateboard","on the board 9")
        w.tick(70)
        local _,said=w.entry:mount()
        check(said=="All 8 mounts are used: restart the game to ride again.","then the eight bodies are the cap: "..tostring(said))
    end)

    -- What stays stuck, and says so: a create made that raised, a refusal that leaves no body for the launch or this
    -- world, a visual removal that raised, and a body made before the stop.
    case(function()
        local rows={
            {"create raised",function(w) w.create_raises=true end},
            {"slots exhausted",function(w) w.refuse_create="body_slots_exhausted" end,"No bike is left this launch: restart the game to ride again."},
            {"allocation prohibited",function(w) w.refuse_create="body_allocation_prohibited" end,"The bike can't be made here: restart the game to ride again."},
            {"removal raised",function(w) w.part_state={[2]="hidden"};for id=1,8 do w.removes_raise[id]=true end end},
            {"body made, then not read",function(w)
                local read=w.R.world.physics.read
                w.R.world.physics.read=function(...) w.R.world.physics.read=read;return nil,"constructed read failure" end
            end},
        }
        for _,row in ipairs(rows) do
            local name,setup,said=row[1],row[2],row[3]
            local w,lines=session("y")
            two_rides(w,check)
            local before=mark(w)
            setup(w)
            w.tick(70)
            local old=w.T
            check(w.entry:mount(),name..": Mount starts")
            check(until_new_stop(w,old),name..": the Mount stops")
            w.part_state=nil
            settled(w)
            local ok=w.manager:can_prepare_next_mount()
            check(ok~=true,name..": no clean successor")
            w.stock=100;w.tick(70)
            local mounted,why=w.entry:mount()
            for _=1,600 do w.tick() end
            check(not riding(w,before.attempts+1),name..": no ride")
            check(#w.creates<=before.creates+1,name..": and no second create")
            check(not mounted and why==(said or STUCK),name..": told: "..tostring(why))
            -- A cleanup left unknown is answered from that (waiting_text) before the gate is asked; the rest by the gate.
            local unknown=name=="create raised" or name=="removal raised"
            check(times_told(lines,CANNOT)==(unknown and 0 or 1),name..": the log says why")
            check(w.manager:status().cleanup_unknown==unknown,name..": unknown cleanup")
        end
    end)

    case(function() -- Each fact of the stopped Mount's proof, taken away on its own, leaves the bike stuck.
        local w=session("y")
        two_rides(w,check)
        w.tick(70)
        local ok=moving_mount(w,.3,0)
        check(ok and starts(stop_reason(w),MOVED_STOP),"the stop: "..stop_reason(w))
        recovered(w,check,"before the edits")
        local Tc,edit=w.T,w.ctx.edit
        local function field(name,value)
            return function() local old=Tc[name];Tc[name]=value;return function() Tc[name]=old end end
        end
        local function status(key,change)
            return function() edit[key]=change;return function() edit[key]=nil end end
        end
        local function receipt(part,changes)
            return function(row)
                if row[part]==nil then return row end
                local r=table.clone(row[part]);for k,v in pairs(changes) do r[k]=v end;row[part]=r
                return row
            end
        end
        local function spawn(changes)
            return function(row) for k,v in pairs(changes) do row[k]=v end;return row end
        end
        local facts={
            {"capture admitted",field("capture_admitted",nil)},
            {"input permitted",field("input_seen",nil)},
            {"bike asked for",field("spawn_requested",nil)},
            {"nothing reserved",field("reserve_attempted",true)},
            {"nothing handed off",field("handoff_attempted",true)},
            {"nothing published",field("publish_attempted",true)},
            {"nothing transferred",field("transferred",true)},
            {"pose never mounted",field("pose_mount_ms",w.now)},
            {"board never dropped",field("board_drop_tried",true)},
            {"no create refused",field("creation_refused",true)},
            {"no removal deferred",field("visual_cleanup_deferred",true)},
            {"no removal unknown",field("removal_unknown",true)},
            {"a Spawn status",status("spawn",function() return nil end)},
            {"Spawn closed",status("spawn",spawn({phase="stopping"}))},
            {"Spawn asked for",status("spawn",spawn({used=false}))},
            {"no create made",status("spawn",spawn({creation_attempts=1}))},
            {"no body",status("spawn",spawn({body=true}))},
            {"nothing handed to Follow",status("spawn",spawn({follow_handed_off=true}))},
            {"no body release",status("spawn",spawn({body_release_attempted=true}))},
            {"visuals known",status("spawn",function(row) row.visual_requested=nil;return row end)},
            {"visuals drawn all removed",status("spawn",spawn({visual_requested=true,visual_remove_requested=true}))},
            {"visuals drawn removal asked",status("spawn",spawn({visual_requested=true,visual_remove_requested=false}))},
            {"a capture receipt",status("source",function(row) row.capture_state=nil;return row end)},
            {"capture complete",status("source",receipt("capture_state",{phase="releasing"}))},
            {"capture out of debt",status("source",receipt("capture_state",{debt=true}))},
            {"capture not orphaned",status("source",receipt("capture_state",{orphaned=true}))},
            {"capture callbacks known",status("source",receipt("capture_state",{callbacks_unknown=true}))},
            {"no capture poll in flight",status("source",receipt("capture_state",{polls_in_flight=1}))},
            {"capture handed back",status("source",receipt("capture_state",{neutral_releases="0"}))},
            {"capture quarantined only by its stream",status("source",receipt("capture_state",{quarantined=true,reason="authority_lost"}))},
            {"a lease receipt",status("source",function(row) row.lease_state=nil;return row end)},
            {"lease ended",status("source",receipt("lease_state",{status="active"}))},
            {"lease source released",status("source",receipt("lease_state",{source_released=false}))},
            {"lease reserves no capture",status("source",receipt("lease_state",{capture_reserved=true}))},
            {"lease not orphaned",status("source",receipt("lease_state",{orphaned=true}))},
            {"no lease poll in flight",status("source",receipt("lease_state",{polls_in_flight=1}))},
        }
        for _,fact in ipairs(facts) do
            local restore=fact[2]()
            local ok2,why=w.manager:can_prepare_next_mount()
            restore()
            check(ok2~=true and why=="Prior lifecycle is not fully clean","without '"..fact[1].."' the bike is stuck: "..tostring(why))
            check(w.manager:can_prepare_next_mount()==true,"with '"..fact[1].."' back the successor is available again")
        end
        -- The other way to an ended capture is accepted: closed with its stream, quarantined source_changed.
        edit.source=receipt("capture_state",{quarantined=true,reason="source_changed",neutral_releases="0"})
        check(w.manager:can_prepare_next_mount()==true,"a capture closed with its stream is handed back")
        edit.source=receipt("capture_state",{publications="0",neutral_releases="0"})
        check(w.manager:can_prepare_next_mount()==true,"a capture that published nothing is handed back")
        edit.source=nil
        next_rides(w,check,"after the edits")
    end)

    case(function() -- A stop after its visuals were drawn: each of their removals is part of the proof.
        local w=session("y")
        two_rides(w,check)
        w.part_state={[4]="hidden"}
        w.tick(70)
        local old=w.T
        check(w.entry:mount(),"Mount starts")
        check(until_new_stop(w,old),"the Mount stops")
        w.part_state=nil
        check(settled(w)=="skateboard" and starts(stop_reason(w),STOPPED.."bike part is unavailable: 4"),"stopped: "..stop_reason(w))
        recovered(w,check,"part hidden")
        local Tc,edit=w.T,w.ctx.edit
        local function undo(f) return f end
        local facts={
            {"Spawn asked for their removal",function() edit.spawn=function(row) row.visual_remove_requested=false;return row end
                return function() edit.spawn=nil end end},
            {"removal 4 asked for",function() Tc.remove_attempted[4]=nil;return function() Tc.remove_attempted[4]=true end end},
            {"removal 7 accepted",function() Tc.remove_accepted[7]=false;return function() Tc.remove_accepted[7]=true end end},
        }
        for _,fact in ipairs(facts) do
            local restore=undo(fact[2]())
            local ok,why=w.manager:can_prepare_next_mount()
            restore()
            check(ok~=true and why=="Prior lifecycle is not fully clean","without '"..fact[1].."' the bike is stuck: "..tostring(why))
            check(w.manager:can_prepare_next_mount()==true,"with '"..fact[1].."' back the successor is available again")
        end
        next_rides(w,check,"after the visual edits")
    end)

    case(function() -- A Mount stopped before its bike was asked for, whose record is edited to say it was: still stuck.
        -- Spawn's own used is the proof the bike was asked for; Core's two fields alone are not.
        local w=session("lb_a")
        two_rides(w,check)
        w.tick(70)
        local old=w.T
        w.entry:mount()
        for _=1,2000 do w.tick();if w.entry:status().phase=="mounting" then break end end
        w.pad.buttons.a=true
        for _=1,1000 do if w.T~=old and w.T.stop_latched then break end;w.tick() end
        for _=1,4000 do
            local p=w.entry:status().phase
            if p=="skateboard" or p=="spent" or p=="blocked" then break end
            if p=="returning" then w.pad.buttons.a=false end
            w.tick()
        end
        w.pad.buttons.a=false
        local b=w.manager:status().spawn
        check(b.used==false and w.manager:can_prepare_next_mount()==true,"the capture-only stop is clean, Spawn unasked")
        local Tc=w.T
        Tc.input_seen,Tc.spawn_requested=true,true
        local ok,why=w.manager:can_prepare_next_mount()
        check(ok~=true and why=="Prior lifecycle is not fully clean","Core's fields alone do not make it uncreated: "..tostring(why))
        Tc.input_seen,Tc.spawn_requested=nil,nil
        check(w.manager:can_prepare_next_mount()==true,"restored")
    end)

    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
