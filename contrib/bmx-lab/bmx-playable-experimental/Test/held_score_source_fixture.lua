return [==[
-- Held tricks for the bike's score line: manuals, nose manuals and double-peg grinds and stalls. This is a pure
-- ledger of mod points beside the air-trick ledger (score_runtime.lua), which it never touches. Ride feeds it one
-- measured frame at a time with scalars Ride already has (ride_runtime.lua score_frame), and the score line reads its
-- view through Entry's score_view (score_line.lua). It loads no other module, is given no handle of the plugin
-- interface and keeps no clock of its own, and nothing that rides the bike reads it. Test/held_score_tests.lua drives
-- it with constructed scalars and checks its source text for that.
--
-- A held trick is a segment. It starts on the frame its condition holds and counts time and distance while it holds.
-- A loss of the condition for up to GAP keeps the same segment, with no credit for those frames. A segment shows (its
-- name joins the line's rows) once it has held long enough; one that ends before that leaves no trace. A shown
-- segment that ends joins the chunk, and the chunk banks or is lost:
-- - Ended on the wheels, it banks after SETTLE_FRAMES grounded frames with no segment running.
-- - Ended in the air (a pop out of a manual, and any grind or stall), it waits for the measured landing's verdict,
--   which Ride passes in, and banks on a qualified one or is lost on any other.
-- A crash loses the segment and the chunk at once. A stop or a disable loses them and ends the ledger.
-- The points, thresholds and caps are the mod's own guesses from the design round. In pad trials with trial copies
-- of the mod (t38 to t40 and t46, 2026-11-15) manuals and nose manuals showed, grew and banked at x1.5, a grind
-- showed 0.4 s after the pegs were on and banked at the wheel landing, a grind of about 0.23 s made no row, and a
-- manual still to bank was lost when a car knocked the rider down. Stalls, a chunk of more than one kind and the caps
-- have not been tried in the game.
local Held={}
-- A condition lost for longer than this ends the segment: a front wheel tapping down in a manual, or a peg bouncing
-- on the rail, does not.
local GAP=0.10
-- How long each kind has to hold before it shows: manual, nose manual, grind or stall.
local SHOW_MANUAL,SHOW_NOSE,SHOW_GRIND=0.50,0.40,0.25
-- A grind whose mean speed along the rail is under this at the moment it shows is a stall.
local STALL_SPEED=0.30
-- A chunk ended on the wheels banks once the wheels have held this many frames with nothing held.
local SETTLE_FRAMES=12
-- A shown segment holds the line's timer for this long after its points last grew.
local GROW_WINDOW=0.50
-- A frame longer than this many native steps is counted as this long, so a hitch adds no burst of credit.
local DT_STEPS=4
-- The chunk multiplier: one step per kind in the chunk, as Score.rules category_step and multiplier_cap are for the
-- air channels of a hop (score_runtime.lua). Applying them to held kinds is a rule of this ledger's own.
local MULT_STEP,MULT_CAP=0.5,4
local MOST=999999999
-- Time and distance are sums of float steps, so 30 steps of 1/60 can fall a hair short of 0.5 s: the points' floor
-- gets the same small lift the score line gives its scaled points.
local LIFT=1e-6
local MANUAL,NOSE,GRIND,STALL=1,2,3,4
local NAMES=table.freeze({"Manual","Nose Manual","Double Peg Grind","Double Peg Stall"})
local SHOW=table.freeze({SHOW_MANUAL,SHOW_NOSE,SHOW_GRIND})
local RING=4
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
-- Mod points for a segment of this kind that has counted t seconds and m metres (stall_t of them under STALL_SPEED).
local function points(kind,t,m,stall_t)
    if kind==MANUAL then return math.min(600,math.floor(30*math.min(t,8)+10*m+LIFT)) end
    if kind==NOSE then return math.min(750,math.floor(40*math.min(t,8)+12*m+LIFT)) end
    if kind==STALL then return math.min(140,math.floor(50+60*math.min(stall_t,1.5)+LIFT)) end
    return math.min(1000,math.floor(50+40*math.min(t,8)+20*m+LIFT))
end
function Held.new()
    -- The segment under way. seg_kind: 0 none, MANUAL, NOSE or GRIND (a grind is named a stall when it shows).
    local seg_kind,seg_show_kind,seg_t,seg_m,seg_stall_t,seg_gap=0,0,0,0,0,0
    local seg_shown,seg_points,seg_last_growth=false,0,0
    -- The chunk: shown segments waiting to bank. chunk_state: 0 empty, 1 ended on the wheels, 2 waiting for a landing.
    local chunk_points,chunk_kinds,chunk_state,settle=0,0,0,0
    local started,banked_count,banked_total,banked_points,lost_count=0,0,0,0,0
    local last_lost_shown,last_time,stopped=false,nil,false
    -- Which of a bank or a shown loss came last, so a reader that sees both in one look can order them.
    local last_outcome="none"
    -- The newest RING shown names; ring_head is the next slot written.
    local ring,ring_head,ring_count={"","","",""},1,0
    local object={}
    local function clear_segment()
        seg_kind,seg_show_kind,seg_t,seg_m,seg_stall_t,seg_gap=0,0,0,0,0,0
        seg_shown,seg_points,seg_last_growth=false,0,0
    end
    local function clear_chunk() chunk_points,chunk_kinds,chunk_state,settle=0,0,0,0 end
    local function bank()
        local kinds=0
        for kind=1,4 do if bit32.btest(chunk_kinds,bit32.lshift(1,kind-1)) then kinds+=1 end end
        local score=math.floor(chunk_points*math.min(MULT_CAP,1+MULT_STEP*kinds))
        banked_count=math.min(MOST,banked_count+1)
        banked_total=math.min(MOST,banked_total+score)
        banked_points=math.min(MOST,banked_points+chunk_points)
        last_outcome="banked"
        clear_chunk()
    end
    local function lose(reason)
        if (seg_kind~=0 and seg_shown) or chunk_points>0 then
            lost_count=math.min(MOST,lost_count+1);last_lost_shown=true;last_outcome="lost"
        end
        clear_segment();clear_chunk()
        -- A bad landing or a crash loses what was held and the ride goes on (a crash stops it within 60 steps,
        -- ride_runtime.lua). A stop or a disable ends this ledger for the ride.
        if reason~="landing" and reason~="crash" then stopped=true end
    end
    -- A segment ends: unshown, it leaves no trace; shown, it joins the chunk. A grind or stall, or anything that
    -- ended in the air, makes the chunk wait for a landing.
    local function finish(flight)
        if seg_shown then
            chunk_points=math.min(MOST,chunk_points+points(seg_show_kind,seg_t,seg_m,seg_stall_t))
            chunk_kinds=bit32.bor(chunk_kinds,bit32.lshift(1,seg_show_kind-1))
            if seg_kind==GRIND or flight then chunk_state=2
            elseif chunk_state==0 then chunk_state=1;settle=0 end
        end
        clear_segment()
    end
    local function credit(dt,gspeed,rspeed)
        seg_gap=0;seg_t+=dt
        if seg_kind==GRIND then
            seg_m+=rspeed*dt
            if rspeed<STALL_SPEED then seg_stall_t+=dt end
        else seg_m+=gspeed*dt end
    end
    -- One measured frame. front and rear: each wheel's measured support; gspeed: ground speed in m/s; manual and nose:
    -- the accepted step's manual flags; touch: measured double-peg support; rspeed: speed along the rail; peg_hop: a
    -- hop off the pegs was applied; crash: Ride's crash latch; verdict: 0 none, 1 a qualified landing, 2 any other.
    function object.step(_,time,seconds,grounded,front,rear,gspeed,manual,nose,touch,rspeed,peg_hop,crash,verdict)
        if stopped or not finite(time) or not finite(seconds) or seconds<=0 or not finite(gspeed) or not finite(rspeed)
            or not finite(verdict) or (last_time~=nil and time<last_time) then return false end
        local dt=last_time~=nil and math.clamp(time-last_time,0,DT_STEPS*seconds) or 0
        last_time=time
        if crash==true then lose("crash");return true end
        grounded,front,rear=grounded==true,front==true,rear==true
        gspeed,rspeed=math.max(0,gspeed),math.max(0,rspeed)
        -- A manual is the rear wheel alone and a nose manual the front alone. The lift, with both wheels still down,
        -- is neither. A grind is the pegs with no wheel on the ground.
        local m=manual==true and rear and not front
        local n=nose==true and front and not rear
        local g=touch==true and not grounded
        if seg_kind~=0 then
            if (seg_kind==MANUAL and m) or (seg_kind==NOSE and n) or (seg_kind==GRIND and g) then
                credit(dt,gspeed,rspeed)
            elseif g or m or n then finish(not grounded)
            else
                seg_gap+=dt
                if seg_kind==GRIND then
                    -- Once touch is gone, a hop off the pegs ends it into flight on that frame, with no wait for the
                    -- gap (while touch still holds, the grind goes on counting; in Ride touch drops on the frame after
                    -- the hop's step). A wheel on the ground ends it there, but a grind's chunk still waits for the
                    -- landing's verdict.
                    if peg_hop==true or grounded or seg_gap>GAP then finish(true) end
                elseif seg_gap>GAP then finish(not grounded) end
            end
        end
        if seg_kind==0 then
            local kind=g and GRIND or m and MANUAL or n and NOSE or 0
            if kind~=0 then seg_kind=kind;credit(dt,gspeed,rspeed) end
        end
        -- A manual waits to show while a chunk waits for a landing: that landing's verdict comes first, so a manual
        -- ridden out of a landing never joins the chunk of the flight before it. A grind joins that flight's chunk.
        if seg_kind~=0 and not seg_shown and seg_t+LIFT>=SHOW[seg_kind] and (seg_kind==GRIND or chunk_state~=2) then
            seg_shown=true
            seg_show_kind=seg_kind==GRIND and (seg_m<STALL_SPEED*seg_t and STALL or GRIND) or seg_kind
            seg_last_growth=time
            started=math.min(MOST,started+1)
            ring[ring_head]=NAMES[seg_show_kind];ring_head=ring_head%RING+1;ring_count=math.min(RING,ring_count+1)
        end
        if chunk_state==1 then
            if not grounded and not (seg_kind~=0 and seg_shown and seg_kind~=GRIND) then chunk_state=2
            elseif seg_kind==0 then
                settle+=1
                if settle>=SETTLE_FRAMES then bank() end
            else settle=0 end
        elseif chunk_state==2 and grounded then
            -- Ride passes a verdict only on a grounded frame; one on an airborne frame is ignored here too, as the
            -- landing producer answers landed on every frame while its air observations have failed.
            if verdict==1 then bank() elseif verdict==2 then lose("landing") end
        end
        if seg_kind~=0 then
            local p=points(seg_shown and seg_show_kind or seg_kind,seg_t,seg_m,seg_stall_t)
            if p>seg_points then seg_last_growth=time end
            seg_points=p
        end
        return true
    end
    function object.lose(_,reason)
        if stopped then return end
        lose(reason)
    end
    -- A frozen copy, built only when called (Ride's status).
    function object.view(_)
        local rows={}
        for i=1,ring_count do rows[i]=table.freeze({name=ring[(ring_head-1-ring_count+i-1)%RING+1]}) end
        local growing=seg_shown and last_time~=nil and last_time-seg_last_growth<GROW_WINDOW
        return table.freeze({scope="authored_mod_held_score_only",native_score=false,
            active=seg_shown,kind_name=seg_shown and NAMES[seg_show_kind] or nil,
            pending_points=math.min(MOST,chunk_points+(seg_shown and seg_points or 0)),
            holding=seg_shown and growing or (not seg_shown and chunk_state~=0),
            started=started,rows=table.freeze(rows),
            banked_count=banked_count,banked_total=banked_total,banked_points=banked_points,
            lost_count=lost_count,last_outcome=last_outcome,stopped=stopped})
    end
    return table.freeze(object)
end
Held.rules=table.freeze({gap=GAP,show_manual=SHOW_MANUAL,show_nose=SHOW_NOSE,show_grind=SHOW_GRIND,
    stall_speed=STALL_SPEED,settle_frames=SETTLE_FRAMES,grow_window=GROW_WINDOW,dt_steps=DT_STEPS,
    multiplier_step=MULT_STEP,multiplier_cap=MULT_CAP})
return table.freeze(Held)
]==]
