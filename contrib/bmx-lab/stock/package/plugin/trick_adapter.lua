-- The late refusal (Runtime.preview): a trick that cannot finish before the wheels touch is not started, so a
-- turn is never snapped round on the landing step. false starts every trick as before. A trial copy may change it.
local LATE_REFUSAL = true
-- The late refusal acts only on a flight that left the ground going up at least this fast (m/s): a hop. A full
-- hop leaves at about 3.55 m/s (forces.lua hop_delta_speed). Rolling off a ledge leaves at about 0, with more air
-- than its take-off speed says, and the constructed fixtures hold the body still at 0.
local LATE_GATE_TAKEOFF_SPEED = 1.0
-- Pure authored bar/tail channels. Turn and blend equations and the .06 re-grip
-- blend are the existing tricks.lua _channel policy, with no landing, tally,
-- movement, score or native effect machinery. A ray-qualified airborne interval
-- is not a native collision or a qualified landing. A turn is caught by itself
-- as it comes round: the .12 s window that waited for the stick to come back to
-- the middle, and failed the trick if it did not, is gone (slice 1, 2026-11-28).
-- The turns are shorter than that policy's .45 bar and .55 tail, which fit a 1 m
-- hop. A full hop (forces.lua hop_delta_speed) leaves the ground 2 steps after R3
-- and first touches it again 47 steps after. A trick picked 320 ms (19 steps) after
-- R3, as the chop-tricks pad does, landed a .55 tail mid-turn. The tail now turns
-- in 21 steps and its re-grip ends 3 steps before the touch, the bar in 19 and 5
-- before, so a pick a step later still finishes in the air. On the smoothstep the
-- peak rate is 1.5 times the mean: the frame whips at up to 1590 degrees/s (26 a
-- frame) and the bars spin at up to 1740 (29 a frame), against 980 and 1200 at the
-- old times, each still one turn over 20 or so drawn frames. The tail is kept the
-- slower by 2 steps: a whole frame is a bigger throw than the bars.
local Model = {}
local TAU, BAR_SECONDS, TAIL_SECONDS, CATCH_BLEND = 2 * math.pi, .31, .34, .06
-- The Crankflip (catalog 54, slice 3): the third turn channel, the drawn cranks once round backward in 18 steps.
-- .30 s is the only time whose look was measured (designer B's pose prototype, round seventeen: ankle 8.0 cm a
-- tick, joint turn at most 11.9 degrees a tick, the feet 6.5 cm clear of the pedals and crank arms); .27 and .24
-- were timed only. The feet let go on a smoothstep over the first CRANK_FOOT_RAMP of the turn (5.4 steps): with
-- the bar's and tail's linear .10 the ankle moved 16.6 cm a tick in the same prototype, twice as far.
local CRANK_SECONDS, CRANK_FOOT_RAMP = .30, .30
local CRANK = table.freeze({id=54})
-- A turn ends on the first step at or past its time, counted as steps() below counts it. The time gone is a sum of
-- the game's own step, the float32 0x3C888888 = .01666666567 (16666666 ns, a hair under 1/60 and not the float32
-- nearest it), and 18 of those come to .29999998 s, under the Crankflip's .30: its turn came round on the 19th step
-- where NEED.crank counts 18, so the last pick the late refusal lets start ended its re-grip on the touch step of a
-- 44-step hop (the game, t1044 and t1063: 'caught late'). The slack covers every step Ride admits (within 1e-7 of
-- 1/60: 18 of the shortest are 1.8e-6 s short). The bar's 18.6 and the tail's 20.4 steps are a third of a step and
-- more from a whole one, and every step before the last keeps its value.
local TURN_SLACK = 1e-5
local function smooth(t) return t * t * (3 - 2 * t) end
-- regrip is the length of the re-grip blend the turn was caught with: CATCH_BLEND, or shorter near the touch.
function Model.new(primed)
    return {primed=primed==true,airborne=false,air_seconds=0,armed=false,rotating=false,
        caught=false,direction=0,elapsed=0,blend_remaining=0,regrip=CATCH_BLEND,origin=0,angle=0,release=0}
end
-- neutral is read on the ground only, for the prime. In the air Input's edge is the only gate: it sends a selection
-- as a one-step pulse on a fresh push, slot or press (input.lua _air_trick), so the adapter no longer waits for the
-- stick to have been back in the middle as well. Before, a pick from a stick that had not been in the middle since
-- the last sample was thrown away here without a word.
-- regrip: the seconds of re-grip a turn coming round on this step is caught with (the adapter's choice from the
-- time left, Runtime.preview); nil is CATCH_BLEND, as before.
-- ramp: the share of the turn over which the limbs let go on a smoothstep (the crank's feet, CRANK_FOOT_RAMP); nil
-- is the bar's and tail's linear let-go over its first tenth, as before.
function Model.advance(previous,seconds,grounded,request,neutral,duration,allowed,regrip,ramp)
    -- Only the adapter supplies these checked scalars and existing duration.
    local turn_seconds=previous.turn_seconds or duration or BAR_SECONDS
    local c=table.clone(previous)
    if grounded then
        return Model.new(c.primed or neutral and request=="none")
    end
    if not c.primed then return nil,"neutral_ground_prime_required" end
    if not c.airborne then
        -- A takeoff sample never starts the bar rotation itself. Input's take-off step is its baseline and never
        -- picks, and Input and this adapter read the same frame's support, so no request is lost here.
        c.airborne=true;c.armed=request=="none"
        return c
    end
    c.air_seconds+=seconds
    if c.air_seconds>15 then return nil,"authored_air_time_exceeded" end
    if c.caught and c.blend_remaining>0 then
        c.blend_remaining=math.max(0,c.blend_remaining-seconds)
        c.release=c.blend_remaining/c.regrip
    end
    if request=="none" then c.armed=true end
    if request~="none" then
        -- Runtime withholds a follow-up until the catch is ready. Other busy picks are consumed.
        local start=allowed~=false and c.armed and not c.rotating and c.blend_remaining==0 and c.release==0
        c.armed=false
        if start then
            c.rotating,c.caught,c.elapsed=true,false,0
            -- Lock the timing at selection. New inputs and changing landing
            -- estimates cannot change the rate part way through the turn.
            c.turn_seconds=duration
            c.blend_remaining,c.origin=0,c.angle
            c.direction=request=="left" and -1 or 1
            return c -- Existing policy: the request arrived at sample end.
        end
    end
    if c.rotating then
        c.elapsed+=seconds
        local progress=c.elapsed>=turn_seconds-TURN_SLACK and 1 or c.elapsed/turn_seconds
        c.angle=c.origin+c.direction*TAU*smooth(progress)
        c.release=ramp and smooth(math.min(1,progress/ramp)) or math.min(1,progress/.10)
        if progress>=1 then
            -- Caught by itself as it comes round, whatever the stick does. With the stick in the middle this is the
            -- step the old catch fell on too. This is an authored catch phase only, never a physical completion.
            local blend=regrip or CATCH_BLEND
            c.rotating,c.caught,c.blend_remaining,c.regrip,c.release=false,true,blend,blend,1
            c.turn_seconds=nil
        end
    end
    return c
end
-- Closed authored motions.lua entries36/42: One Hander Left/Right, release masks1/2,
-- pose enter .18s/recover .12s, no bar/tail/crank/bike rotation. This is one
-- presentation channel, not the full catalog or a physical completion model.
-- A pose picked 19 steps after R3 and let go as the hand comes off (180 ms) is
-- back well before the touch. Held, this comment said the stick could stay over
-- for .3 s with the hand still back 2 steps before the touch; the game showed
-- no margin: full hops touched 44 steps after the take-off sample in most of
-- round fifteen's launches, and a 300 ms hold picked 18 steps up recovered on
-- the touch step and was cut (t972, t980, t987). So a pose still held lets go
-- by itself when the predicted touch nears (let_go_due, NEED.let_go).
-- ramp: the hand is all the way off .15 of the way into the entry (2 steps), on a straight line.
local ONE_HAND=table.freeze({id=36,right_id=42,enter_seconds=.18,recover_seconds=.12,ramp=.15})
-- The Suicide No Hander (catalog 24, slice 3): both hands off and behind the back. Entry .19 s (12 steps) and
-- recovery .14 s (9), off the step grid on purpose: in designer B's timing prototype (round seventeen) .20 + .15
-- entered a step late through float time and a pick 22 steps up recovered on a 44-step flight's touch step. No
-- ramp: the release is the pose's own smoothstep phase, which B drew the hands' curved path by (wrist 16.9 cm a
-- tick); the one hander's 2-step ramp would throw both hands out at once.
local NO_HAND=table.freeze({id=24,enter_seconds=.19,recover_seconds=.14})
-- The Invert (catalog 22, part I of round seventeen): the whole drawn bike and the rider rolled together about the
-- rider's hips while the physics body stays upright (the user allowed it in the air only, 2026-11-28). Nothing lets
-- go, so there is no release and no target name. The no hander's times, off the step grid for the same reason.
-- least_hold_steps: the steps the pose stays at full before any recovery may begin. Without it the adapter's tap
-- gives the phases .996, 1, .961, and a rider rolled 90 degrees turns a joint back 3.09 degrees (limit 2); with one
-- step at full it is 0.00 (the Invert study's skeptic, invert_r_tests.lua, and its rigid designer).
local INVERT=table.freeze({id=22,enter_seconds=.19,recover_seconds=.14,least_hold_steps=1})
-- 90 degrees: both wheels lie flat at full (the study's rigid roll, measured at 77 and 90; 90 is the one built).
-- Positive turns the bike's +Y toward its -X, the rider's right. Latch the side at selection.
local INVERT_ROLL=math.pi/2
-- A tap plays the whole pose: a stick let go during the entry (let_go) still enters all the way, then recovers.
-- Before, it recovered from where it was and scored nothing, so a quick tap showed a twitch of the hand.
-- released: this recovery began because the adapter let go for the rider, not the stick (the released count).
-- held: the steps spent at full after the step the entry reached it, kept only for a spec with least_hold_steps.
local STEP = 1/60
local OneHand={}
function OneHand.new()
    return {armed=false,active=false,holding=false,recovering=false,let_go=false,released=false,elapsed=0,
        recover_elapsed=0,progress=0,phase=0,release=0}
end
-- let_go_due: the adapter's prediction that the wheels touch too soon for a pose still held to recover in the air
-- (NEED.let_go). A held pose then lets go by itself, as if the stick came back, and still counts as done.
-- spec: the pose's times and ramp, ONE_HAND when nil, ONE_FOOT for the one footer, NO_HAND for the no hander,
-- INVERT for the Invert. A spec with least_hold_steps waits at full before it can recover.
function OneHand.advance(previous,seconds,grounded,takeoff,request,neutral,allowed,side,let_go_due,spec,settled)
    local p=spec or ONE_HAND
    local m=table.clone(previous)
    if grounded then return OneHand.new() end
    if takeoff then
        m=OneHand.new();m.armed=not request;return m
    end
    if not request then m.armed=true end
    if request then
        local start=m.armed and not m.active and allowed
        m.armed=false -- Busy selections are consumed, never queued.
        if start then
            -- Latch the selected hand until its accepted recovery or reset.
            -- An opposite busy selection is consumed without changing sides.
            m.side=side
            m.settled=settled
            m.active,m.holding,m.recovering,m.let_go,m.released=true,false,false,false,false
            m.elapsed,m.recover_elapsed,m.progress,m.phase,m.release=0,0,0,0,0
            return m -- Selection arrived at the end of this accepted sample.
        end
    end
    if not m.active then return m end
    if m.recovering then
        m.recover_elapsed=math.min(p.recover_seconds,m.recover_elapsed+seconds)
        local left=1-smooth(m.recover_elapsed/p.recover_seconds)
        m.phase,m.release=left,left
        if m.recover_elapsed+1e-9>=p.recover_seconds then
            m.active,m.recovering,m.phase,m.release=false,false,0,0
        end
        return m
    end
    local hold=p.least_hold_steps
    if not m.holding then
        m.elapsed+=seconds
        -- After a two-tick bumper wait, allow a released hand to come
        -- back after eight ticks. It is fully out by tick two. This keeps
        -- six ticks at full reach and allows a tick of input jitter before
        -- a following barspin, without speeding up the hand or the catch.
        local tap=m.settled and (neutral or m.let_go) and m.elapsed>=8*STEP-1e-6
        m.progress=tap and 1 or math.min(1,m.elapsed/p.enter_seconds)
        m.phase=smooth(m.progress);m.release=p.ramp and math.min(1,m.progress/p.ramp) or m.phase
        if m.progress>=1 then m.holding=true;if hold then m.held=-1 end end
        if neutral then m.let_go=true end
    end
    -- held is 0 on the step the entry reaches full and 1 on the next: whatever the stick, let_go or let_go_due say,
    -- the recovery begins least_hold_steps steps after the entry's last at the earliest.
    if hold and m.holding then m.held+=1 end
    if m.holding and (neutral or m.let_go or let_go_due==true) and not (hold and m.held<hold) then
        -- Counted released only when neither the stick now nor a tap during the entry let go.
        m.holding,m.recovering,m.recover_elapsed,m.released=false,true,0,not (neutral or m.let_go)
    end
    return m
end
table.freeze(OneHand)
-- Reach full extension in ten steps and hold it for one. A tap still
-- starts recovery on step eleven, with a pause before the leg folds back
-- instead of reversing a hip joint by over three degrees in one tick.
local ONE_FOOT=table.freeze({id=66,right_id=72,enter_seconds=.166,recover_seconds=ONE_HAND.recover_seconds,least_hold_steps=1})
-- Fit the return into seven accepted steps, including the shortest
-- supported step. Keep the entry, pause and ordinary eight-step budgets.
local QUICK_FOOT=table.clone(ONE_FOOT)
QUICK_FOOT.recover_seconds=7*(STEP-1e-7)
table.freeze(QUICK_FOOT)
local function foot_spec(foot)
    return foot.recovering and foot.quick_return and QUICK_FOOT or ONE_FOOT
end
local OneFoot={new=OneHand.new}
function OneFoot.advance(previous,seconds,grounded,takeoff,request,neutral,allowed,side,let_go_due)
    return OneHand.advance(previous,seconds,grounded,takeoff,request,neutral,allowed,side,let_go_due,foot_spec(previous))
end
table.freeze(OneFoot)
-- The crank, the no hander and the Invert idle on a step that does not ask for them, as the same frozen tables every
-- time, so that a tick on which none runs copies nothing for them (Runtime.preview). Each is what its own advance gives
-- there: on the ground a fresh channel (the crank primed as its advance would prime it), in the air an armed one.
-- Left out are the remains of a trick that has ended (its angle, side, progress), which nothing reads once idle.
local CRANK_GROUND=table.freeze({[true]=table.freeze(Model.new(true)),[false]=table.freeze(Model.new(false))})
local CRANK_AIR=Model.new(true);CRANK_AIR.airborne,CRANK_AIR.armed=true,true;table.freeze(CRANK_AIR)
local NO_GROUND=table.freeze(OneHand.new())
local NO_AIR=OneHand.new();NO_AIR.armed=true;table.freeze(NO_AIR)
-- The Invert's idles are the no hander's: the same machine, with nothing of the spec in an idle state.
local INV_GROUND,INV_AIR=NO_GROUND,NO_AIR
-- crank and no are the crank channel and the no hander's pose (nil reads as idle). The limb targets are names the
-- pose authors (mounted_pose.lua), never points: 'hover' for both feet while the crank's release is above 0,
-- 'one_footer' for a single free foot,
-- 'behind' for both hands while the no hander's is, nil otherwise, so a released limb never keeps a name.
-- inv is the Invert's pose: trick_roll (radians) is INVERT_ROLL times its phase, 0 when idle and on every grounded
-- step, where the machine starts afresh (on the ground the drawing is the physics). No limb lets go for it.
function Model.target(c,tail,hand,foot,crank,no,inv)
    -- Equivalent periodic joint poses within existing articulation bounds.
    local angle=(c.angle+math.pi)%TAU-math.pi
    local tail_angle=tail and (tail.angle+math.pi)%TAU-math.pi or 0
    local tail_release=tail and tail.release or 0
    -- Lift over the first three steps. Reach for the pedals as the frame
    -- comes level, leaving the last 40% for the accepted re-grip blend.
    -- Keep the turn, follow-up gate and catch fact on their original clocks.
    if tail and tail.rotating then
        local p=math.min(1,tail.elapsed/TAIL_SECONDS)
        tail_release=math.min(1,p/.15,.4+.6*(1-p)/.15)
    elseif tail and tail.caught then
        tail_release=.4*tail_release
    end
    local crank_release,no_release=crank and crank.release or 0,no and no.release or 0
    -- Reach for the pedals over the last third of the turn. Keeping both feet
    -- at full hover until the cranks stopped pulled an ankle 22 cm in one tick
    -- on a two-step catch. Leave the last 40% to the timed re-grip.
    if crank and crank.rotating then
        local back=math.clamp(3*crank.elapsed/CRANK_SECONDS-2,0,1)
        crank_release=math.min(crank_release,1-.6*back*back)
    elseif crank and crank.caught then
        crank_release*=.4
    end
    local feet=crank_release>0 and "hover" or nil
    local single=foot and foot.release>0 and "one_footer" or nil
    local hands=no_release>0 and "behind" or nil
    return table.freeze({valid=true,scope="authored_ray_barspin_target_only",realized=false,
        pose_provenance="measured_rays_authored_wheel_geometry",native_collision_contact=false,
        landing_quality_available=false,completion_qualified=false,barspin=angle,
        tailwhip=tail_angle,movement_bike_pitch=0,movement_bike_roll=0,movement_crank_angle=0,
        crankflip=crank and crank.angle~=0 and (crank.angle+math.pi)%TAU-math.pi or 0,
        barspin_release=c.release,tailwhip_release=tail_release,
        release_left_hand=math.max(c.release,hand and hand.side~="right" and hand.release or 0,no_release),
        release_right_hand=math.max(c.release,hand and hand.side=="right" and hand.release or 0,no_release),
        release_left_foot=math.max(tail_release,foot and foot.side=="left" and foot.release or 0,crank_release),
        release_right_foot=math.max(tail_release,foot and foot.side=="right" and foot.release or 0,crank_release),
        left_hand_target=hands,right_hand_target=hands,
        left_foot_target=single and foot.side=="left" and single or feet,
        right_foot_target=single and foot.side=="right" and single or feet,
        trick_roll=inv and (inv.side=="left" and -INVERT_ROLL or INVERT_ROLL)*inv.phase or 0})
end
-- The turn alone holds the bike's rotation. With the catch automatic there is no wait for the stick after it.
function Model.reserved(c) return c.airborne and c.rotating end
table.freeze(Model)
local GRAVITY = 9.8 -- forces.lua defaults.gravity
-- A hop on the flat comes down FLIGHT_STRETCH times its ballistic time (2 vy0 / g) after its take-off sample. In
-- bike_physics_tests (the late refusal's case, 2026-11-28) the touch came 26, 31, 36 and 45 steps after the take-off
-- sample for take-off speeds of 1.97, 2.32, 2.68 and 3.39 m/s, 1.080 to 1.098 times that, at 0 to 7 m/s along:
-- the wheels' springs reach the ground before the wheels count as on it and slow the end of the fall. The ballistic
-- time from the height and speed now came out 1.0 to 1.5 steps per m/s of take-off speed short, so it is not used.
local FLIGHT_STRETCH = 1.088
-- On the flat the centre of mass is at most 4.9 cm under its take-off height when the wheels touch (the same runs).
-- Lower than this, the flight has gone on down past where it took off, so there is more air than can be said.
local BELOW_TAKEOFF = .06
-- Seconds until the wheels touch again on a flight like a hop on the flat: from the take-off sample's height y0 and
-- upward speed vy0, the height y now and the seconds since the take-off sample. nil, so nothing is refused on it,
-- when a value is missing, the take-off was not upward, or the body is already well below its take-off height.
local function time_left(y0,vy0,y,elapsed)
    if type(y0)~="number" or type(vy0)~="number" or type(y)~="number" or type(elapsed)~="number" then return nil end
    if not (vy0>0 and vy0<math.huge and y0>-math.huge and y0<math.huge and y>=y0-BELOW_TAKEOFF and y<math.huge
        and elapsed>=0 and elapsed<math.huge) then return nil end
    return FLIGHT_STRETCH*2*vy0/GRAVITY-elapsed
end
-- How long each kind needs from its pick to the touch, at the native step of 1/60 s: the turn and its shortest
-- re-grip, or the pose's entry and recovery, each ends on the first step at or past its time, and the step it ends
-- on must be in the air. Bar 19 + 2 steps, tail 21 + 2, pose 11 + 8, then TOUCH_MARGIN_STEPS. That margin was half
-- a step, from bike_physics_tests' flights; in round fifteen the game's full hops (take-off sample 3.39 m/s up,
-- predicted touch 45.16 steps after it) touched after 44 steps in most launches and 45 in some, so the last pick
-- of each kind it let start re-gripped or recovered on the touch step and scored nothing. Two steps cover a touch
-- one whole step before the predicted one's step, whatever the prediction's fraction: 1.5 covered that hop (its
-- fraction is .16) but not a take-off speed whose prediction ends in .5 or more, where the last picks finished on
-- the touch step again and a held pose let go a step late at every pick (round sixteen's review, flat flights from
-- 1.6 to 4.5 m/s). On the 3.39 m/s hop 1.5 and 2 accept the same picks.
local TOUCH_MARGIN_STEPS = 2
-- A turn caught near the touch re-grips in fewer steps so that its re-grip still ends in the air (Runtime.preview):
-- the steps left by the flat rule less TOUCH_MARGIN_STEPS, from REGRIP_LEAST to REGRIP_STEPS (CATCH_BLEND's 4). A
-- re-grip of n steps lasts n quarters of CATCH_BLEND, so it ends on its n-th step as CATCH_BLEND ends on its 4th.
local REGRIP_LEAST, REGRIP_STEPS = 2, 4
local function steps(seconds) return math.ceil(seconds/STEP-1e-6) end
-- let_go: a pose still held lets go by itself on the first step the predicted touch is nearer than its recovery
-- (8 steps), one step more (the step it is read on is the first under it) and TOUCH_MARGIN_STEPS. On round
-- fifteen's full hop it lets go 35 steps up and is back on step 43.
-- The crank by the turns' rule: 18 + 2 + 2 = 22 steps, last pick 23 on round fifteen's full hop. The no hander by
-- the poses': a tap 12 + 9 + 2 = 23 (last pick 22), and its own let-go 9 + 1 + 2 = 12 (held, it lets go 34 steps up).
-- The Invert as the no hander with its step at full: a tap 12 + 1 + 9 + 2 = 24 (last pick 21, upright on 43), and
-- the no hander's let-go, 12 (held, it lets go 34 steps up and is upright on 43). A let-go that falls due on the
-- step the entry reaches full waits that one step. On a flight the refusal predicts, the 24 steps put the due step
-- after that one, so the hold delays only a tap, or a pose picked where nothing could be predicted.
local NEED = table.freeze({bar=(steps(BAR_SECONDS)+REGRIP_LEAST+TOUCH_MARGIN_STEPS)*STEP,
    tail=(steps(TAIL_SECONDS)+REGRIP_LEAST+TOUCH_MARGIN_STEPS)*STEP,
    crank=(steps(CRANK_SECONDS)+REGRIP_LEAST+TOUCH_MARGIN_STEPS)*STEP,
    pose=(steps(ONE_HAND.enter_seconds)+steps(ONE_HAND.recover_seconds)+TOUCH_MARGIN_STEPS)*STEP,
    let_go=(steps(ONE_HAND.recover_seconds)+1+TOUCH_MARGIN_STEPS)*STEP,
    no_hander=(steps(NO_HAND.enter_seconds)+steps(NO_HAND.recover_seconds)+TOUCH_MARGIN_STEPS)*STEP,
    no_hander_let_go=(steps(NO_HAND.recover_seconds)+1+TOUCH_MARGIN_STEPS)*STEP,
    invert=(steps(INVERT.enter_seconds)+INVERT.least_hold_steps+steps(INVERT.recover_seconds)+TOUCH_MARGIN_STEPS)*STEP,
    invert_let_go=(steps(INVERT.recover_seconds)+1+TOUCH_MARGIN_STEPS)*STEP})
-- Whether a start needing need seconds is too late, on a flight that took off at height y0 rising at vy0, now at y
-- and elapsed seconds after its take-off sample. Only a measured hop is gated: anything unknown, or a take-off
-- slower than LATE_GATE_TAKEOFF_SPEED, allows it.
local function too_late(need,y0,vy0,y,elapsed)
    if not LATE_REFUSAL or type(vy0)~="number" or not (vy0>=LATE_GATE_TAKEOFF_SPEED) then return false end
    local left=time_left(y0,vy0,y,elapsed)
    return left~=nil and left<need
end
-- The seconds of re-grip for a turn coming round now, on the same flight data: CATCH_BLEND on a flight the late
-- refusal does not gate or cannot predict, else the steps left by the flat rule less TOUCH_MARGIN_STEPS, kept from
-- REGRIP_LEAST to REGRIP_STEPS.
local function regrip(y0,vy0,y,elapsed)
    if not LATE_REFUSAL or type(vy0)~="number" or not (vy0>=LATE_GATE_TAKEOFF_SPEED) then return CATCH_BLEND end
    local left=time_left(y0,vy0,y,elapsed)
    if left==nil then return CATCH_BLEND end
    local n=math.clamp(math.floor(left/STEP-TOUCH_MARGIN_STEPS),REGRIP_LEAST,REGRIP_STEPS)
    return n*CATCH_BLEND/REGRIP_STEPS
end
-- Round eighteen: the time to touch from the bike's own path. On a drop, a roll-off or a kerb the flat rule above is
-- wrong (a held Invert snapped upright on the touch tick, up to 1.35 m at a tyre, and late turns were cut mid-turn), so
-- on air steps Ride casts 16 rays along the path the tyre bottoms will fly (contact.landing, 8 chords a hub out to
-- 5 m of fall, short ones first: amendment 2) and the first hit gives the steps to the touch. Every value here is a
-- whole number of steps and seconds are only ever k*STEP: the game's step is a hair under 1/60 (TURN_SLACK).
-- The landing law's numbers, copied from forces.lua's landing table (F.LANDING_LAW, compared by
-- time_to_touch_tests): inside approach_gap a wheel's descent toward a floor is held to what stops it at
-- approach_acceleration, and it counts as on the floor at contact_gap.
local LANDING_LAW=table.freeze({approach_gap=.65,approach_acceleration=25,contact_gap=.005})
local APPROACH_GAP,APPROACH_ACCELERATION,CONTACT_GAP=LANDING_LAW.approach_gap,LANDING_LAW.approach_acceleration,
    LANDING_LAW.contact_gap
-- A path estimate within this many steps of the flat rule leaves the flat rule standing: flat and astride hops then
-- decide exactly as before, byte for byte. The longest count touch_steps makes before it gives up (nil).
local RAY_TRUST_STEPS,RAY_STEPS_MAX=2,300
-- Steps until a wheel gap meets the floor at the landing law, from its gap (m), its speed toward the floor (m/s) and
-- the gravity along the floor's normal. It always counts the step it is on: a wheel within the contact gap but still
-- in the air, rising, is a whole flight away, not 0 (design D's review).
-- lead (amendment 1): 0 or nil is the count above, unchanged, for a plane the hub's own wheel ray has under it (a
-- flat hop, a drop, a roll-off). Anything else is a plane the wheel ray does not see under the hub, as the top of a
-- kerb the bike flies onto: forces.lua's approach acts only against the floor each hub's wheel ray sees, so over the
-- low ground before a kerb the cushion holds the descent toward that ground, not toward the top. A number is how much
-- further off (m, along the same normal) that lower floor is, and the cushion is counted against it; false is no
-- cushion at all (the wheel ray is clear, or sees something the law would not cushion against). The gap is then taken
-- as it is, negative for a tyre still under the plane, and the tyre is down only once it is at the plane and moving
-- toward it: a tyre under the top and rising is not down. This is the earliest the tyre can be down, so it may be
-- early (the cushion against the top really acts for the last steps once the hub is over it) and is never late; the
-- first workflow's walker had the old count 2 to 4 steps late on a 0.2 m kerb (round18-20261129 contract-amend-1).
local function touch_steps(gap,approach,accel,lead)
    local n,s,u,ah=0,gap,approach,APPROACH_ACCELERATION*STEP
    if lead==nil or lead==0 then
        repeat
            u=u+accel*STEP
            if s<=APPROACH_GAP then u=math.min(u,math.sqrt(ah*ah+2*APPROACH_ACCELERATION*s)-ah) end
            s=s-u*STEP;n=n+1
            if n>RAY_STEPS_MAX then return nil end
        until s<=CONTACT_GAP
        return n
    end
    repeat
        u=u+accel*STEP
        if lead then
            local b=s+lead
            if b>0 and b<=APPROACH_GAP then u=math.min(u,math.sqrt(ah*ah+2*APPROACH_ACCELERATION*b)-ah) end
        end
        s=s-u*STEP;n=n+1
        if n>RAY_STEPS_MAX then return nil end
    until s<=CONTACT_GAP and u>0
    return n
end
local function finite(x) return type(x)=="number" and x==x and x>-math.huge and x<math.huge end
local function vec3(v) return type(v)=="table" and finite(v[1]) and finite(v[2]) and finite(v[3]) end
local function dot3(a,b) return a[1]*b[1]+a[2]*b[2]+a[3]*b[3] end
-- Floor-like still ground: within 60 degrees of up and not moving (a bus roof or a lift is not a floor to count on).
local function still(velocity) return math.sqrt(dot3(velocity,velocity))<=1e-4 end
local function floor_like(normal,velocity) return normal[2]>=.5 and still(velocity) end
-- The path rays (ride_runtime.lua landing_plan, contract R4, 16 rows eight a hub since amendment 2). Returns false
-- when the table is not path data (any row count but 16); otherwise true, the steps to the touch (path), the
-- all-clear bound (bound), each nil when there is none, and whether path came from a hit that is not a floor
-- (faced), or from a top reached beyond a rising face. Each hub stops at its first obstacle except for that face.
-- An unknown row gives that hub nothing. A floor hit normally gives the later of the arc's time and the
-- landing law from the gap (right on a plane below, where the arc's time is up to 3.7 steps short); any other hit (a
-- face, a steep bank, moving ground) gives the arc's own time to it. That is a landing for this bike (amendment 2,
-- A2''): a wheel is a gravity ray from its hub and a hit up to 0.10 m over the tyre's bottom still counts, so when
-- the tyre bottom's path meets a kerb's face the hub is at the kerb's edge, its ray jumps to the top and the wheel is
-- down there and then; deeper, the frame meets the kerb. Before, a face only let go (contract.md), and the refusal fell
-- to the other hub or the flat rule: up to 23 steps late on a 0.6 m kerb and 31 onto a ledge across a pit
-- (round18-20261129 result-amend1.txt, the terrain review). path is the least count over the hubs, whatever gave it;
-- on a tie a floor's count is taken as the one it came from. A carried table is a step old: its times move one step
-- on and its centres are already this step's.
-- A face is a landing only for a tyre coming down onto it or near the top of its arc (amendment 3, A2'''): where
-- the arc still rises at RISING_FACE (m/s) or more at the hit (its vertical speed v[2] - g t_hit, after a carried
-- table's shift), the face itself gives no count and no all-clear bound. If it is still, a later chord of this
-- wheel can see the top on the way down. The terrain review of amendment 2 (round18-20261129
-- amend2-review-terrain, rv2_ba_after.log, facewrong.txt) found that a take-off just before a kerb, a stair, a block
-- or a wall sends the rising front tyre's path through the face a few centimetres under its top: the estimate fell
-- to 0 to 7 steps while the bike flew on for 20 to 42 more, because a wheel rising faster than 0.05 m/s is never
-- grounded (forces.lua), so barspins with 27 to 43 steps left and a held Invert were refused. 1 m/s keeps a tyre
-- that grazes a lip at the top of its arc (the 0.6 m kerb at 2.00 m and 2 m/s) a landing; at -0.05 m/s, Forces' own
-- rising limit, that kerb went back to 23 steps late. The reviewer's trial of 1 m/s brought every wrongly refused
-- pick back.
local RISING_FACE=1
-- The 0.6 m kerb at 2 m/s loses ten successive batches when the front tyre crests it.
local TOP_HOLD_STEPS=12
-- The lead touch_steps takes for hub's first still floor hit, a plane through it with normal n whose gap from the
-- hub is gap (amendment 1, A2'), from that hub's wheel sample of this step (contact.samples, as Forces reads it) and
-- what Ride says of the wheel batch (landing.wheel_extra, landing.wheel_clear). dist_p is how far the plane lies
-- down the wheel ray, a gravity ray from the hub. A wheel ray that went further than that before it met anything,
-- or came back natively clear with the plane inside its reach, says the plane is not under the hub: the cushion is
-- then counted against the floor the ray did see (when it is a still floor parallel to the plane and lower), or not
-- at all. Anything else (the same plane, a floor above it as over a ledge before a drop, no samples, a sample Ride
-- could not read, a plane beyond the ray's reach) is 0, the count before the amendment.
local function lead_of(landing,samples,hub,gap,radius,n)
    local w=type(samples)=="table" and samples[hub] or nil
    local c=type(w)=="table" and w.contact or nil
    if type(c)~="table" then return 0 end
    local dist_p=(gap+radius)/n[2]
    if c.status=="hit" then
        if not vec3(c.point) or not vec3(w.wheel_center) then return 0 end
        local dist_s=w.wheel_center[2]-c.point[2]
        if not (dist_s>dist_p+1e-3) then return 0 end
        if vec3(c.normal) and vec3(c.surface_velocity) and floor_like(c.normal,c.surface_velocity) and dot3(c.normal,n)>=.99
            and finite(w.separation) and w.separation-gap>0 then
            return w.separation-gap
        end
        return false
    end
    if c.status=="clear" then
        local clear,extra=landing.wheel_clear,landing.wheel_extra
        if type(clear)=="table" and clear[hub]==true and finite(extra) and dist_p<radius+extra-1e-3 then return false end
    end
    return 0
end
local function path_estimate(landing,v,samples)
    if type(landing)~="table" or getmetatable(landing)~=nil or landing.status~="available" then return false end
    local rows,radius=landing.rows,landing.radius
    if type(rows)~="table" or getmetatable(rows)~=nil or #rows~=16 or not finite(radius) then return false end
    local shift=0
    if landing.carried==true then
        shift=landing.carried_seconds
        if not finite(shift) then return false end
    end
    local path,faced,clear,stopped=nil,false,true,{}
    local lips,over_lip={},false
    for i=1,16 do
        local row=rows[i]
        local hub=type(row)=="table" and row.hub or nil
        if hub~=1 and hub~=2 then clear=false
        elseif row.hit==false then
            if row.unknown or hub~=(i<=8 and 1 or 2) then clear=false end
        elseif not stopped[hub] then
            stopped[hub]=true;clear=false
            if row.hit==true and not row.unknown and vec3(row.position) and vec3(row.normal)
                and vec3(row.surface_velocity) and vec3(row.center) and finite(row.fraction) and finite(row.t0)
                and finite(row.t1) then
                local n,p,c=row.normal,row.position,row.center
                local t_hit=row.t0+row.fraction*(row.t1-row.t0)-shift
                local ka=math.ceil(t_hit/STEP-1e-6)
                local vy=v[2]-GRAVITY*t_hit
                local lip=lips[hub]
                local k,face
                if floor_like(n,row.surface_velocity) then
                    -- A chord that starts inside the lip cannot measure its top. Nor can the street beyond
                    -- a narrow wall, or a surface met while the wheel is still going up.
                    if lip and (vy>=0 or row.fraction<=0 or p[2]<lip) then continue end
                    local gap=(c[1]-p[1])*n[1]+(c[2]-p[2])*n[2]+(c[3]-p[3])*n[3]-radius
                    local lead=lead_of(landing,samples,hub,gap,radius,n)
                    local kl
                    if lead==0 then kl=touch_steps(math.max(gap,0),-dot3(v,n),GRAVITY*n[2])
                    else kl=touch_steps(gap,-dot3(v,n),GRAVITY*n[2],lead) end
                    -- Over the lip the arc can graze the top several steps after the wheel is within
                    -- contact distance. Allow one step past the first descending contact for the
                    -- cushion when the wheel moves from low ground onto the top.
                    k,face=math.max(0,kl and math.max(ka,kl) or ka),false
                    if lip and lead~=0 and kl then k=math.min(k,kl+1) end
                elseif not lip and vy<RISING_FACE then
                    k,face=math.max(0,ka),true
                elseif vy>=RISING_FACE and n[2]>=0 and still(row.surface_velocity) then
                    lips[hub]=p[2]
                    stopped[hub]=nil
                end
                if k==nil then continue end
                if path==nil or k<path then path,faced,over_lip=k,face,lip~=nil
                elseif k==path and not face then faced=false end
            end
        end
    end
    local bound=nil
    if clear and finite(landing.T) then bound=math.floor((landing.T-shift)/STEP+1e-6) end
    return true,path,bound,faced,over_lip
end
-- Without path data the wheel probe's two rays (contact.samples) still see the ground coming in its last 0.75 m: the
-- fewest steps to touch over the floor-like still hits, nil when there is none. Never a bound from a clear wheel ray:
-- that reach is 15 or 16 steps, under every NEED.
local function wheel_estimate(samples,v,compare)
    if type(samples)~="table" then return nil end
    local best,last,low,high,closing
    for _,row in ipairs(samples) do
        local c=type(row)=="table" and row.contact or nil
        if type(c)=="table" and c.status=="hit" and finite(row.separation) and vec3(c.normal)
            and vec3(c.surface_velocity) and floor_like(c.normal,c.surface_velocity) then
            local gap,speed=math.max(row.separation,0),-dot3(v,c.normal)
            local k=touch_steps(gap,speed,GRAVITY*c.normal[2])
            if k and (best==nil or k<best) then best=k end
            if compare and k then
                last=math.max(last or k,k)
                low,high=math.min(low or gap,gap),math.max(high or gap,gap)
                closing=math.max(closing or 0,speed)
            end
        end
    end
    if not last then return best end
    -- On both road turns the tyres read ten ticks, but one was 24-25 mm
    -- closer and touched early. Count half a tick of approach as a split
    -- even when the whole ticks agree. Ignore noise inside the contact gap.
    local split=best<last or high-low>=math.max(CONTACT_GAP,.5*STEP*closing)
    return best,split
end
-- A sideways landing can bring one tyre down a step before the flat
-- forecast. Leave an extra step when the wheels disagree at the margin.
local function quick_foot_return(contact,v)
    if type(contact)~="table" or not vec3(v) then return false end
    local first,split=wheel_estimate(contact.samples,v,true)
    local full=steps(ONE_FOOT.recover_seconds)+TOUCH_MARGIN_STEPS
    return first~=nil and (first<full or first==full and split)
end
-- The front tyre clears a launch deck first. On the nine metre drop
-- the rear probe could still see the deck 35 cm below it even though
-- both projected tyre paths cleared the edge. Only trust that split
-- while riding off a still surface with room under the trailing wheel.
local function leaving_deck(contact,v)
    local clear=contact.landing.wheel_clear
    if type(clear)~="table" or rawget(clear,1)~=true then return false end
    if rawget(clear,2)==true then return true end
    if rawget(clear,2)~=false or type(contact.samples)~="table" then return false end
    local rear=contact.samples[2]
    local c=type(rear)=="table" and rear.contact
    return type(c)=="table" and c.status=="hit" and finite(rear.separation) and rear.separation>.10
        and vec3(c.normal) and vec3(c.surface_velocity) and floor_like(c.normal,c.surface_velocity)
        and vec3(c.forward) and dot3(v,c.forward)>1
end
-- The time left for the three readers on an air step: refusal (the six late checks), safe (the let-gos and a turn's
-- re-grip), each nil where today's nil would be, and the source that decided ('flat', 'path', 'bound' or 'wheel')
-- and the path estimate in steps, for the flight's landing record. On a gated flight the refusal is the path's value
-- or the flat rule's, with a longer all-clear bound over a drop. A roll-off or slow take-off is refused only by a real hit on its
-- path. A face on the path is a landing as a floor is (amendment 2, A2''), for the refusal and the safe value alike,
-- unless the arc still rises at RISING_FACE there. The sixth value marks a landing on top beyond such a face.
-- Without path data the refusal is exactly today's. The fifth value is true on a step whose path estimate came from
-- a hit that is not a floor, for the landing record's own face count; the source is still what decided ('path' when
-- the dead band lets the path decide, 'flat' when the flat rule stands).
local function touch_left(contact,v,y0,vy0,y,elapsed)
    local gated=type(vy0)=="number" and vy0>=LATE_GATE_TAKEOFF_SPEED
    local flat=gated and time_left(y0,vy0,y,elapsed) or nil
    local usable,path,bound,faced,over_lip=false,nil,nil,false,false
    if type(contact)=="table" and vec3(v) then
        usable,path,bound,faced,over_lip=path_estimate(contact.landing,v,contact.samples)
    end
    if usable then
        local left,source=flat,"flat"
        if path~=nil and (flat==nil or math.abs(path*STEP-flat)>RAY_TRUST_STEPS*STEP) then left,source=path*STEP,"path" end
        -- On a high drop the bike can still be above takeoff height when
        -- the flat estimate runs out. Require all 16 trajectory rays
        -- to be clear before relying on the longer flight time.
        if flat and bound and bound*STEP>flat+RAY_TRUST_STEPS*STEP and leaving_deck(contact,v) then
            left,source=bound*STEP,"bound"
        end
        local refusal
        if gated then refusal=left else refusal=source=="path" and left or nil end
        local safe=left
        if left==nil and bound~=nil then
            safe=bound*STEP;source="bound"
            if gated then refusal=safe end
        end
        return refusal,safe,source,path,faced==true,over_lip
    end
    local wheel=type(contact)=="table" and vec3(v) and wheel_estimate(contact.samples,v) or nil
    if wheel~=nil and (flat==nil or math.abs(wheel*STEP-flat)>RAY_TRUST_STEPS*STEP) then
        return flat,wheel*STEP,"wheel",nil,false
    end
    return flat,flat,"flat",nil,false
end
-- Whether a start needing need seconds is too late for the time left (nil: unknown, allowed).
local function late(need,left) return LATE_REFUSAL and left~=nil and left<need end
-- Keep one fresh pick through the last four steps of a known recovery. A
-- turn still in progress or a pose still held has no opening yet. A bar and a
-- tail can already run together, so neither waits on the other here.
local FOLLOW_STEPS=4
local TURN_FOLLOW_STEPS=FOLLOW_STEPS+1
-- When the input mapper actually waited two ticks for the other bumper,
-- the bars may turn in 17 or 18 ticks instead of 19. Only take the time
-- needed. The hand catch and the margin before contact keep their budgets.
local BAR_TICKS=steps(BAR_SECONDS)
local BAR_MINIMUM=(BAR_TICKS-2+REGRIP_LEAST+TOUCH_MARGIN_STEPS)*STEP
local function bar_timing(pick,refusal,safe,first)
    if not pick or not pick.bar_settled or not refusal or not safe then return BAR_SECONDS,NEED.bar end
    local left=math.min(refusal,safe)
    local ticks
    if refusal<NEED.bar then
        ticks=BAR_TICKS-(left>=NEED.bar-STEP and 1 or 2)
    else
        -- A settled first bar can recover the same two ticks as a late
        -- one. Reserve a full hand pose and aim one tick above the shortest
        -- grip to allow for input timing. Never retime a turn in progress.
        local budget=math.floor((left-NEED.pose)/STEP+1e-6)-REGRIP_LEAST
        if not first or budget<BAR_TICKS-2 or budget>BAR_TICKS then return BAR_SECONDS,NEED.bar end
        ticks=math.max(BAR_TICKS-2,budget-1)
    end
    return ticks*STEP,(ticks+REGRIP_LEAST+TOUCH_MARGIN_STEPS)*STEP
end
local function pick_need(a)
    if a.request~="none" then return a.bar_settled and BAR_MINIMUM or NEED.bar end
    if a.tail_request~="none" then return NEED.tail end
    if a.one_hand_request or a.one_foot_request then return NEED.pose end
    if a.crank_request then return NEED.crank end
    if a.no_hand_request then return NEED.no_hander end
    if a.invert_request then return NEED.invert end
end
local function follow_delay(a,bar,tail,crank,hand,foot,no,inv)
    local pose=hand.active and hand or foot.active and foot or no.active and no or inv.active and inv
    if pose then
        if not pose.recovering then return nil end
        local spec=no.active and NO_HAND or inv.active and INVERT or foot.active and foot_spec(foot) or ONE_HAND
        return steps(spec.recover_seconds-pose.recover_elapsed)
    end
    local needs_bar,needs_tail=a.tail_request=="none",a.request=="none"
    if crank.rotating or (needs_bar and bar.rotating) or (needs_tail and tail.rotating) then return nil end
    -- Turns can start on the step the previous blend finishes, except that
    -- the bars and frame must see the cranks at rest before that step.
    local blend=math.max(needs_bar and bar.blend_remaining or 0,needs_tail and tail.blend_remaining or 0)
    local crank_wait=steps(crank.blend_remaining)-(needs_bar and needs_tail and 1 or 0)
    return math.max(steps(blend)-1,crank_wait)
end
-- The last part of a turn and the grip share the wait. Allow one
-- extra step only when even the quickest grip needs it. A pick that
-- already fit in four steps should still start just as soon.
-- Use the longest grip that leaves room for the full turn, pose and
-- landing margin. Count the current step as part of the turn.
local function pose_catch(turn,tail,seconds,left)
    if tail.rotating or tail.blend_remaining>0 then return end
    local remaining=0
    if turn.rotating then
        if not turn.turn_seconds then return end
        remaining=math.max(0,math.ceil((turn.turn_seconds-TURN_SLACK-turn.elapsed)/seconds)-1)
        if remaining+REGRIP_LEAST>TURN_FOLLOW_STEPS then return end
    elseif not turn.caught or turn.blend_remaining<=seconds then return end
    local limit=math.max(FOLLOW_STEPS,remaining+REGRIP_LEAST)
    for n=REGRIP_STEPS,REGRIP_LEAST,-1 do
        local duration=n*CATCH_BLEND/REGRIP_STEPS
        local wait=turn.rotating and remaining+n or steps(duration*turn.release)-1
        -- A grip already closing can finish during this step. The pose is
        -- selected at its end and first moves on the following step.
        if wait>=0 and wait<=limit and left>=NEED.pose+wait*STEP
            and (wait>0 or duration*turn.release<=seconds) then return wait,duration end
    end
end
local function with_grip(turn,duration)
    if not duration or not turn.caught then return turn end
    -- Change the remaining time in preview without moving the hands or feet.
    local adjusted=table.clone(turn)
    adjusted.regrip,adjusted.blend_remaining=duration,duration*turn.release
    return adjusted
end
-- A turn's re-grip from the safe value, as regrip() above: a value from the flat rule is floored as before, a value
-- in whole steps with a 1e-6 slack so k*STEP is never read as k-1 steps.
local function regrip_of(left,stepped)
    if not LATE_REFUSAL or left==nil then return CATCH_BLEND end
    local n=math.clamp(math.floor(left/STEP-TOUCH_MARGIN_STEPS+(stepped and 1e-6 or 0)),REGRIP_LEAST,REGRIP_STEPS)
    return n*CATCH_BLEND/REGRIP_STEPS
end
-- Optional accepted-step successor; the legacy observed-step trick adapter is
-- untouched. Only Ride's qualified ray-support record is admitted. This owns
-- no body, query, lease, effect, score or progression authority.
local Frame=require("./frame_identity")
local Identity=require("./lease_identity")
local Catalog=require("./catalog") -- Already staged before the input/adapter graph.
-- Model is the closed pure bar channel above; no extra dependency leaf.
-- Historical barspin scope/diagnostic names remain stable; this private
-- transaction now carries both authored channels, never native completion.
local Runtime={}
local SOURCE={"generation","user","sequence","source_epoch","context_generation",
    "observation_serial","observed_ms","packet"}
local SUPPORT={"known","grounded_known","grounded","epoch","provenance",
    "native_collision_contact","actor_lane","actor_tripwire","landing_quality_available","reason"}
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function source_matches(a,b,handle)
    if not plain(a) then return false end
    if handle and not rawequal(rawget(a,"lease_handle"),b.lease_handle) then return false end
    for _,name in ipairs(SOURCE) do if rawget(a,name)~=b[name] then return false end end
    return true
end
local function support_copy(raw,frame)
    local support=rawget(raw,"support")
    local contact=rawget(raw,"contact")
    if not plain(support) or not plain(contact) or not plain(rawget(contact,"support"))
        or rawget(contact,"grounded")~=rawget(support,"grounded") then return nil,"ray_support_missing" end
    for _,name in ipairs(SUPPORT) do
        if rawget(contact.support,name)~=rawget(support,name) then return nil,"ray_support_alias_mismatch" end
    end
    if rawget(support,"known")~=true or rawget(support,"grounded_known")~=true
        or type(rawget(support,"grounded"))~="boolean"
        or not rawequal(rawget(support,"epoch"),frame.physics_epoch)
        or rawget(support,"provenance")~="measured_rays_authored_wheel_geometry"
        or rawget(support,"native_collision_contact")~=false
        or rawget(support,"landing_quality_available")~=false
        or rawget(support,"reason")~="landing_quality_not_qualified" then return nil,"ray_support_unqualified" end
    local decoded=rawget(contact,"decoded")
    if not plain(decoded) or rawget(decoded,"valid")~=true or rawget(decoded,"status")~="available"
        or not plain(rawget(decoded,"binding")) or not plain(rawget(decoded,"frame"))
        or not plain(rawget(decoded,"query")) then return nil,"ray_contact_missing" end
    local binding,measured,query=decoded.binding,decoded.frame,decoded.query
    if not rawequal(rawget(binding,"body_handle"),frame.body_handle)
        or not rawequal(rawget(binding,"physics_epoch"),frame.physics_epoch)
        or not rawequal(rawget(binding,"lease_handle"),frame.source.lease_handle)
        or rawget(measured,"serial")~=frame.serial or rawget(measured,"time")~=frame.time
        or rawget(measured,"seconds")~=frame.seconds
        or not source_matches(rawget(measured,"source"),frame.source,false)
        or rawget(query,"epoch_matches")~=true or rawget(query,"accounting_known")~=true
        or rawget(query,"budget_exhausted")~=false or rawget(query,"owned_bodies_excluded")~=true
        or rawget(query,"measurements_complete")~=true then return nil,"ray_contact_binding_mismatch" end
    local lane=rawget(support,"actor_lane")
    if rawget(query,"actor_lane")~=lane then return nil,"ray_actor_lane_mismatch" end
    if lane=="identity" then
        if rawget(query,"local_actor_excluded")~=true
            or rawget(support,"actor_tripwire")~="not_required_identity_lane" then return nil,"ray_actor_unqualified" end
    elseif lane=="named_categories_absent" then
        local tripwire=rawget(support,"actor_tripwire")
        if rawget(query,"named_actor_categories_absent")~=true
            or (tripwire~="authored_rider_crossings_clear_v1"
                and tripwire~="authored_rider_crossings_clear_previous_epoch_v1") then return nil,"ray_actor_unqualified" end
    else return nil,"ray_actor_unqualified" end
    return {grounded=support.grounded,actor_lane=lane,actor_tripwire=support.actor_tripwire}
end
local function actions_copy(raw,frame)
    if not plain(raw) or rawget(raw,"active")~=true
        or not rawequal(rawget(raw,"physics_epoch"),frame.physics_epoch)
        or rawget(raw,"h")~=frame.seconds or not source_matches(rawget(raw,"source"),frame.source,true)
        or type(rawget(raw,"bar_neutral"))~="boolean"
        or type(rawget(raw,"rear_neutral"))~="boolean" then return nil end
    local request=rawget(raw,"handlebar")
    if request~="none" and request~="left" and request~="right" then return nil end
    if request=="left" and rawget(raw,"movement")~=34
        or request=="right" and rawget(raw,"movement")~=44 then return nil end
    local tail_request=rawget(raw,"tailwhip")
    if tail_request~="none" and tail_request~="left" and tail_request~="right" then return nil end
    if tail_request=="left" and rawget(raw,"movement")~=56
        or tail_request=="right" and rawget(raw,"movement")~=52 then return nil end
    local movement=rawget(raw,"movement")
    if not Catalog.valid(movement) then return nil end
    local settled=rawget(raw,"hand_settled")
    if settled~=nil and (settled~=true or movement~=ONE_HAND.id and movement~=ONE_HAND.right_id) then return nil end
    local bar_settled=rawget(raw,"bar_settled")
    if bar_settled~=nil and (bar_settled~=true or request=="none") then return nil end
    local invert_side=rawget(raw,"invert_side")
    if invert_side~=nil and (movement~=INVERT.id or invert_side~="left" and invert_side~="right") then return nil end
    return {request=request,neutral=raw.bar_neutral,tail_request=tail_request,tail_neutral=raw.rear_neutral,
        one_hand_request=movement==ONE_HAND.id or movement==ONE_HAND.right_id,
        hand_settled=settled,
        bar_settled=bar_settled,
        one_hand_side=movement==ONE_HAND.id and "left" or movement==ONE_HAND.right_id and "right" or nil,
        one_foot_request=movement==ONE_FOOT.id or movement==ONE_FOOT.right_id,
        one_foot_side=movement==ONE_FOOT.id and "left" or movement==ONE_FOOT.right_id and "right" or nil,
        -- The crank, the no hander and the Invert come only as their catalog ids (input.lua's snap), with no bar or
        -- tail side.
        crank_request=movement==CRANK.id,no_hand_request=movement==NO_HAND.id,invert_request=movement==INVERT.id,
        invert_side=movement==INVERT.id and (invert_side or "right") or nil,
        observation_serial=frame.source.observation_serial}
end
local function reject(why)
    return table.freeze({valid=false,issue=why,scope="accepted_step_ray_barspin_only",
        realized=false,completion_qualified=false})
end
-- Catch facts name an adopted, completed re-grip prediction only. A queue is not proof
-- of native application, physical catch, landing, or progression.
-- A released hand is not a completed pose. Require the full authored entry, then its accepted neutral recovery,
-- all before measured recontact. a and b: the sides the pose may be latched to; spec: its times.
local function pose_complete(before_bar,chosen,before,after,spec,a,b)
    return before_bar.airborne and chosen.state.airborne
        and (before.side==a or before.side==b) and after.side==before.side
        and before.active and before.recovering and before.progress==1
        and before.recover_elapsed<spec.recover_seconds
        and not after.active and not after.recovering and after.progress==1
        and after.recover_elapsed+1e-9>=spec.recover_seconds
        and after.phase==0 and after.release==0
end
local function authored_events(before_bar,before_tail,before_hand,before_foot,before_crank,before_no,before_invert,
    chosen,accepted_sequence)
    local hand_complete=pose_complete(before_bar,chosen,before_hand,chosen.hand_state,ONE_HAND,"left","right")
    local foot_complete=pose_complete(before_bar,chosen,before_foot,chosen.foot_state,foot_spec(before_foot),"left","right")
    local no_complete=pose_complete(before_bar,chosen,before_no,chosen.no_state,NO_HAND,"both")
    local invert_complete=pose_complete(before_bar,chosen,before_invert,chosen.invert_state,INVERT,"left","right")
    if not (before_bar.caught and before_bar.blend_remaining>0
        or before_tail.caught and before_tail.blend_remaining>0 or before_crank.caught and before_crank.blend_remaining>0
        or hand_complete or foot_complete or no_complete or invert_complete) then return nil end
    local rows={}
    local function caught(channel,before,after,movement_id)
        if before.airborne and after.airborne and before.caught and before.blend_remaining>0
            and before.blend_remaining-chosen.frame.seconds<=0 and after.blend_remaining==0 and after.release==0 then
            rows[#rows+1]=table.freeze({kind="authored_channel_catch",scope="mod_authored_accepted_step",
                channel=channel,direction=before.direction,movement_id=movement_id,body_serial=chosen.frame.serial,
                accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
                catch_phase="regrip_complete",authored_completion=true,
                prediction_only=true,native_application="unobserved",native_application_observed=false,
                native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
        end
    end
    caught("barspin",before_bar,chosen.state)
    caught("tailwhip",before_tail,chosen.tail_state)
    -- The crank's event names its catalog id (the bar's and tail's never did, and score_runtime keys them by side).
    caught("crankflip",before_crank,chosen.crank_state,CRANK.id)
    if hand_complete then
        rows[#rows+1]=table.freeze({kind="authored_pose_recovery",scope="mod_authored_accepted_step",
            channel="one_hander",movement_id=before_hand.side=="right" and ONE_HAND.right_id or ONE_HAND.id,side=before_hand.side,body_serial=chosen.frame.serial,
            accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
            catch_phase="regrip_complete",authored_completion=true,
            prediction_only=true,native_application="unobserved",native_application_observed=false,
            native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
    end
    if foot_complete then
        rows[#rows+1]=table.freeze({kind="authored_pose_recovery",scope="mod_authored_accepted_step",
            channel="one_footer",movement_id=before_foot.side=="right" and ONE_FOOT.right_id or ONE_FOOT.id,side=before_foot.side,body_serial=chosen.frame.serial,
            accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
            catch_phase="regrip_complete",authored_completion=true,
            prediction_only=true,native_application="unobserved",native_application_observed=false,
            native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
    end
    if no_complete then
        rows[#rows+1]=table.freeze({kind="authored_pose_recovery",scope="mod_authored_accepted_step",
            channel="no_hander",movement_id=NO_HAND.id,side="both",body_serial=chosen.frame.serial,
            accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
            catch_phase="regrip_complete",authored_completion=true,
            prediction_only=true,native_application="unobserved",native_application_observed=false,
            native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
    end
    if invert_complete then
        rows[#rows+1]=table.freeze({kind="authored_pose_recovery",scope="mod_authored_accepted_step",
            channel="invert",movement_id=INVERT.id,side="both",body_serial=chosen.frame.serial,
            accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
            catch_phase="regrip_complete",authored_completion=true,
            prediction_only=true,native_application="unobserved",native_application_observed=false,
            native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
    end
    return #rows>0 and table.freeze(rows) or nil
end
-- What the adapter did with the requests it was sent, for the ride's log. They count over the adapter's life:
-- started, caught (the turn came round) and scored (its authored catch or pose recovery event) per channel, and
-- the requests refused: too_late (the late refusal), busy (another trick still going), unprimed (no neutral ground
-- prime yet) and invalidated (a trick still going when actor or peg support proof was lost and reset it). released
-- counts the held poses the adapter let go by itself for the touch (NEED.let_go).
-- A name missing from COUNTS is an error in adopt (count[nil]), not a miscount.
local COUNTS=table.freeze({"started_barspin","started_tailwhip","started_one_hander","started_one_footer",
    "caught_barspin","caught_tailwhip","scored_barspin","scored_tailwhip","scored_one_hander","scored_one_footer",
    "too_late","busy","unprimed","invalidated","released",
    "started_crankflip","caught_crankflip","scored_crankflip","started_no_hander","scored_no_hander",
    "started_invert","scored_invert"})
local STARTED=table.freeze({[34]="started_barspin",[44]="started_barspin",[52]="started_tailwhip",
    [56]="started_tailwhip",[36]="started_one_hander",[42]="started_one_hander",[66]="started_one_footer",
    [72]="started_one_footer",[CRANK.id]="started_crankflip",[NO_HAND.id]="started_no_hander",
    [INVERT.id]="started_invert"})
local SCORED=table.freeze({barspin="scored_barspin",tailwhip="scored_tailwhip",one_hander="scored_one_hander",
    one_footer="scored_one_footer",crankflip="scored_crankflip",no_hander="scored_no_hander",invert="scored_invert"})
local NO_FLIGHT=table.freeze({})
local FLIGHT_ENTRIES=8
function Runtime.new()
    local state,tail_state,hand_state,foot_state=Model.new(),Model.new(),OneHand.new(),OneFoot.new()
    local crank_state,no_state,invert_state=Model.new(),OneHand.new(),OneHand.new()
    local observed,accepted,action_seen,consumed,sequence,draft,air_started
    -- The take-off sample's centre-of-mass height and upward speed, for the late refusal.
    local air_y0,air_vy0
    local last_top,follow
    local revision,stopped,stop_reason=0,false,nil
    local support_unknown,support_issue=false,nil
    -- The tricks started since the channels last took off, oldest first, each frozen {id, name (the catalog's),
    -- at (seconds after the take-off sample), outcome}: "cut" until the turn is caught ("caught") or the pose
    -- recovers in the air ("done"); a turn caught whose re-grip had not ended when the wheels touched is "late".
    -- A new frozen list is made only when one starts or ends, and the same one is kept on the ground after it.
    local flight=NO_FLIGHT
    -- This flight's landing record (round eighteen, for Ride's 'Landing rays' line): the adopted air steps each
    -- source decided, the adopted air steps on which the path estimate came from a hit that is not a floor (face,
    -- amendment 1; amendment 2 made such a hit a landing, so it no longer shortens the safe value alone), and the step
    -- after the take-off sample of the first path estimate. Kept apart from the counts,
    -- whose frozen table is the same until a trick count changes (Ride reads a new one as a flight with tricks):
    -- bumped every air step there, every quiet flight would get a record and a line. Emptied at the take-off's adopt,
    -- as the flight list is; the frozen view is made only when read.
    local landing_tally,landing_first,landing_view={flat=0,path=0,bound=0,wheel=0,face=0},nil,nil
    local count,counts,unprimed_serial={},nil,nil
    for _,name in ipairs(COUNTS) do count[name]=0 end
    local function bump(name) count[name]+=1;counts=nil end
    -- The same frozen table comes back until a count changes.
    local function counts_view()
        if counts==nil then counts=table.freeze(table.clone(count)) end
        return counts
    end
    local function flight_mark(a,b,outcome,from)
        for i=#flight,1,-1 do
            local e=flight[i]
            if (e.id==a or e.id==b) and e.outcome==(from or "cut") then
                local list=table.clone(flight)
                list[i]=table.freeze({id=e.id,name=e.name,at=e.at,outcome=outcome})
                flight=table.freeze(list);return
            end
        end
    end
    local object={}
    local function result(frame,support,next_state,next_tail,next_hand,next_foot,next_crank,next_no,next_invert)
        local source={lease_handle=frame.source.lease_handle}
        for _,name in ipairs(SOURCE) do source[name]=frame.source[name] end
        return table.freeze({valid=true,issue="candidate",scope="accepted_step_ray_barspin_only",
            realized=false,completion_qualified=false,native_collision_contact=false,
            landing_quality_available=false,actor_lane=support.actor_lane,actor_tripwire=support.actor_tripwire,
            binding=table.freeze({body_handle=frame.body_handle,physics_epoch=frame.physics_epoch,
                lease_handle=frame.source.lease_handle,serial=frame.serial,time=frame.time,seconds=frame.seconds,
                source=table.freeze(source)}),visual_targets=Model.target(next_state,next_tail,next_hand,next_foot,
                next_crank,next_no,next_invert),
            requests=table.freeze({rotation_reserved=Model.reserved(next_state) or Model.reserved(next_tail),scope="model_request_only"})})
    end
    function object:preview(raw,actions)
        -- One outstanding candidate at most. Replacement/refusal never adopts.
        draft=nil
        if stopped then return reject(stop_reason or "stopped") end
        local frame,why=Frame.copy(raw)
        if not frame then return reject(why) end
        if not frame.fresh or not frame.gates.focused or frame.gates.menu_open then return reject("owner_or_focus_gate") end
        local continuity=Frame.classify(observed,frame)
        if continuity.kind~="prime" and continuity.kind~="successor" and continuity.kind~="duplicate" then
            return reject(continuity.reason)
        end
        if accepted and Identity.compare(frame.serial,accepted.serial)~=1 then return reject("body_step_already_adopted") end
        -- The frame is observed before its support and actions are checked: when a refusal here left observed on the
        -- frame before, every later frame read as a gap and was refused (body_serial_gap) until a stop, and the
        -- drawing kept the trick half done (round 17's tricks review: one bad packet froze a crankflip's cranks).
        observed=frame
        local support,support_issue=support_copy(raw,frame)
        if not support then return reject(support_issue) end
        local action=actions_copy(actions,frame)
        if not action then return reject("invalid_mapped_barspin_actions") end
        if action_seen and action_seen.observation_serial==action.observation_serial
            and (action_seen.request~=action.request or action_seen.neutral~=action.neutral
                or action_seen.tail_request~=action.tail_request or action_seen.tail_neutral~=action.tail_neutral
                or action_seen.one_hand_request~=action.one_hand_request
                or action_seen.one_hand_side~=action.one_hand_side
                or action_seen.hand_settled~=action.hand_settled
                or action_seen.bar_settled~=action.bar_settled
                or action_seen.one_foot_request~=action.one_foot_request
                or action_seen.one_foot_side~=action.one_foot_side
                or action_seen.crank_request~=action.crank_request
                or action_seen.no_hand_request~=action.no_hand_request
                or action_seen.invert_request~=action.invert_request or action_seen.invert_side~=action.invert_side) then
            return reject("actions_duplicate_changed")
        end
        -- Observe every eligible physical frame, including an eventual refused
        -- command, but do not change accepted model time, action consumption or
        -- articulation. This preserves chronology across command backpressure.
        action_seen=action
        -- Keep the existing authored-air bound on measured time as well, so
        -- repeated discarded candidates cannot extend it by freezing model h.
        if state.airborne and not support.grounded and air_started and frame.time-air_started>15 then
            return reject("authored_air_time_exceeded")
        end
        -- The late refusal reads the flight from the take-off sample's centre of mass and upward speed, kept while
        -- this adapter's channels stay in the air. A step that carries a request reads it, a step a turn may come
        -- round on reads it for the re-grip, and a step a pose is going reads it for the let-go.
        local y=frame.body.center_of_mass[2]
        local y0,vy0=air_y0,air_vy0
        if not state.airborne then y0,vy0=y,frame.body.linear_velocity[2] end
        local air=state.airborne and not support.grounded and air_started~=nil
        local elapsed=air and frame.time-air_started or nil
        -- The time left, read once an air step for all three readers (touch_left): refusal for the late checks, safe
        -- for the let-gos and the re-grip, and which source decided, for the flight's landing record.
        -- faced: the path estimate came from a hit that is not a floor (its own count in the record; the source stays).
        local refusal,safe,decided,path_k,faced,over_lip,next_top
        if air then
            local contact=rawget(raw,"contact")
            refusal,safe,decided,path_k,faced,over_lip=touch_left(contact,frame.body.linear_velocity,y0,vy0,y,elapsed)
            -- Crossing a kerb can put the next chord's origin inside the face and leave its batch unread.
            -- Keep the last accepted top for at most a fifth of a second. It can only shorten a window,
            -- and a fresh reading, a refusal or a change of support always replaces it.
            if over_lip and decided=="path" then
                next_top={time=frame.time,steps=path_k}
            elseif last_top then
                local landing=type(contact)=="table" and contact.landing
                local age=math.floor((frame.time-last_top.time)/STEP+.5)
                if type(landing)=="table" and (landing.status=="unread" or landing.status=="skipped")
                    and age>=1 and age<=TOP_HOLD_STEPS and age<last_top.steps then
                    local left=(last_top.steps-age)*STEP
                    -- A wheel ray can already call for a faster re-grip, even while the flat rule
                    -- would still let a trick start. Keep that earlier re-grip.
                    if safe==nil or left<safe then safe,decided=left,"path" end
                    if refusal==nil or left<refusal then refusal=left end
                    next_top=last_top
                end
            end
        end
        -- Preserve the gesture and its planned grip. The accepted frame
        -- supplies the live neutral state, landing estimate and source.
        local need=consumed~=action.observation_serial and pick_need(action)
        local pick=need and action or nil
        local next_follow,missed,refused,hand_grip,foot_grip
        if air and follow then
            if need or math.abs(frame.time-accepted.time-frame.seconds)>1e-6 then
                missed=true
            elseif not refusal or not safe or math.min(refusal,safe)<follow.need then
                refused="too_late"
            elseif frame.time+TURN_SLACK>=follow.at then
                pick=follow.pick
            else
                next_follow=follow
                -- The turn reads its grip on the step it comes round.
                -- Never reapply it to a catch already in progress.
                if state.rotating then hand_grip=follow.hand_grip end
                if crank_state.rotating then foot_grip=follow.foot_grip end
            end
        end
        if air and need and refusal and safe then
            local wait=follow_delay(pick,state,tail_state,crank_state,hand_state,foot_state,no_state,invert_state)
            local left=math.min(refusal,safe)
            if not wait or left<need+wait*STEP then
                -- Finish the turn that is actually in progress. Either
                -- single-limb pose has to wait for both hands and feet
                -- to be back, even if it frees a different limb next.
                if pick.one_hand_request or pick.one_foot_request then
                    if crank_state.rotating or crank_state.blend_remaining>0 then
                        wait,foot_grip=pose_catch(crank_state,tail_state,frame.seconds,left)
                    else
                        wait,hand_grip=pose_catch(state,tail_state,frame.seconds,left)
                    end
                    -- A busy repeat cannot shorten a grip for a pose that
                    -- would be refused on this very step.
                    if wait==0 and (pick.one_hand_request and not hand_state.armed
                        or pick.one_foot_request and not foot_state.armed) then
                        hand_grip,foot_grip=nil,nil
                    end
                end
            end
            local limit=(hand_grip or foot_grip) and TURN_FOLLOW_STEPS or FOLLOW_STEPS
            -- A settled barspin already waited two ticks for the other
            -- bumper. Buffer it through two more ticks of a returning hand.
            -- The bar still starts after recovery with its full catch budget.
            if hand_state.recovering and pick.bar_settled then limit=FOLLOW_STEPS+2 end
            if wait and wait>0 and wait<=limit and left>=need+wait*STEP then
                next_follow={pick=pick,need=need,at=frame.time+wait*frame.seconds,
                    hand_grip=hand_grip,foot_grip=foot_grip}
                pick=nil
            end
        end
        local request=pick and pick.request or "none"
        local tail_request=pick and pick.tail_request or "none"
        local hand_request=pick and pick.one_hand_request
        local foot_request=pick and pick.one_foot_request
        local crank_request=pick and pick.crank_request
        local no_request=pick and pick.no_hand_request
        local invert_request=pick and pick.invert_request
        local gate=pick and air
        local bar_seconds,bar_need=bar_timing(pick,refusal,safe,#flight==0)
        local bar_left=bar_seconds<BAR_SECONDS and math.min(refusal,safe) or refusal
        local bar_late=gate and request~="none" and late(bar_need,bar_left)
        local tail_late=gate and tail_request~="none" and late(NEED.tail,refusal)
        local pose_late=gate and (hand_request or foot_request) and late(NEED.pose,refusal)
        local crank_late=gate and crank_request and late(NEED.crank,refusal)
        local no_late=gate and no_request and late(NEED.no_hander,refusal)
        local invert_late=gate and invert_request and late(NEED.invert,refusal)
        -- Without the crank here it would always re-grip in 4 steps: picked 23 steps up, its re-grip would end after
        -- a 44-step touch (the skeptic, round seventeen).
        local turn_regrip=air and (state.rotating or tail_state.rotating or crank_state.rotating)
            and regrip_of(safe,decided~="flat") or nil
        -- The crank, the no hander and the Invert are exclusive both ways with every channel and pose: the bar and
        -- the tail wait for all three, as for the one hander and one footer. A channel is idle once its re-grip has
        -- ended.
        local crank_idle=not crank_state.rotating and crank_state.blend_remaining==0 and crank_state.release==0
        local free=not hand_state.active and not foot_state.active and not no_state.active and not invert_state.active
            and crank_idle
        local bar=with_grip(state,hand_grip)
        local next_state,model_issue=Model.advance(bar,frame.seconds,support.grounded,request,action.neutral,bar_seconds,
            free and not bar_late,hand_grip or turn_regrip)
        if not next_state then
            -- Each refused selection is counted once, though backpressure can show its observation again.
            if pick and model_issue=="neutral_ground_prime_required" and unprimed_serial~=action.observation_serial then
                unprimed_serial=action.observation_serial;bump("unprimed")
            end
            return reject(model_issue)
        end
        local next_tail,tail_issue=Model.advance(tail_state,frame.seconds,support.grounded,tail_request,action.tail_neutral,
            TAIL_SECONDS,free and not tail_late,turn_regrip)
        if not next_tail then return reject(tail_issue) end
        -- The crank reads the bar and tail after this step, as the poses do.
        local poses_idle=not hand_state.active and not foot_state.active and not no_state.active
            and not invert_state.active
        local crank_allowed=poses_idle and not next_state.rotating and next_state.release==0
            and not next_tail.rotating and next_tail.release==0
        local next_crank,crank_issue
        local crank=with_grip(crank_state,foot_grip)
        if not crank_request and (support.grounded or crank_idle and crank_state.primed) then
            next_crank=support.grounded and CRANK_GROUND[crank_state.primed or action.tail_neutral] or CRANK_AIR
        else
            next_crank,crank_issue=Model.advance(crank,frame.seconds,support.grounded,
                crank_request and "left" or "none",action.tail_neutral,CRANK_SECONDS,crank_allowed and not crank_late,
                foot_grip or turn_regrip,CRANK_FOOT_RAMP)
            if not next_crank then return reject(crank_issue) end
        end
        local can_pose=not next_state.rotating and next_state.release==0
            and not next_tail.rotating and next_tail.release==0
            and not next_crank.rotating and next_crank.release==0
        local takeoff=not state.airborne and next_state.airborne
        -- Read on every air step a pose is going, request or not, from the same flight as the late refusal.
        local let_go_due=air and (hand_state.active or foot_state.active) and late(NEED.let_go,safe)
        local no_let_go_due=air and no_state.active and late(NEED.no_hander_let_go,safe)
        local invert_let_go_due=air and invert_state.active and late(NEED.invert_let_go,safe)
        local hand_allowed=can_pose and not foot_state.active and not no_state.active and not invert_state.active
        local next_hand=OneHand.advance(hand_state,frame.seconds,support.grounded,
            takeoff,hand_request,action.tail_neutral,hand_allowed and not pose_late,pick and pick.one_hand_side,
            let_go_due,nil,pick and pick.hand_settled)
        local foot_allowed=can_pose and not hand_state.active and not no_state.active and not invert_state.active
        local next_foot=OneFoot.advance(foot_state,frame.seconds,support.grounded,
            takeoff,foot_request,action.tail_neutral,foot_allowed and not pose_late,pick and pick.one_foot_side,let_go_due)
        if next_foot.recovering and not foot_state.recovering then
            next_foot.quick_return=quick_foot_return(rawget(raw,"contact"),frame.body.linear_velocity)
        end
        local no_allowed=can_pose and not hand_state.active and not foot_state.active and not invert_state.active
        local next_no=not no_request and not no_state.active and (support.grounded and NO_GROUND or NO_AIR)
            or OneHand.advance(no_state,frame.seconds,support.grounded,
                takeoff,no_request,action.tail_neutral,no_allowed and not no_late,"both",no_let_go_due,NO_HAND)
        local invert_allowed=can_pose and not hand_state.active and not foot_state.active and not no_state.active
        local next_invert=not invert_request and not invert_state.active
            and (support.grounded and INV_GROUND or INV_AIR)
            or OneHand.advance(invert_state,frame.seconds,support.grounded,takeoff,invert_request,action.tail_neutral,
                invert_allowed and not invert_late,pick and pick.invert_side,invert_let_go_due,INVERT)
        -- What this step did with its request, for the counts adopt keeps: the catalog id started, or why not.
        local started
        if gate then
            if request~="none" and next_state.rotating and next_state.elapsed==0 then started=request=="left" and 34 or 44
            elseif tail_request~="none" and next_tail.rotating and next_tail.elapsed==0 then started=tail_request=="left" and 56 or 52
            elseif hand_request and next_hand.active and not hand_state.active then started=next_hand.side=="right" and 42 or 36
            elseif foot_request and next_foot.active and not foot_state.active then started=next_foot.side=="right" and 72 or 66
            elseif crank_request and next_crank.rotating and next_crank.elapsed==0 then started=CRANK.id
            elseif no_request and next_no.active and not no_state.active then started=NO_HAND.id
            elseif invert_request and next_invert.active and not invert_state.active then started=INVERT.id
            else
                -- Refused as late only if it would have started otherwise; anything else still going made it busy.
                local would=false
                if bar_late then
                    local c=Model.advance(state,frame.seconds,false,request,action.neutral,BAR_SECONDS,free)
                    would=c~=nil and c.rotating and c.elapsed==0
                elseif tail_late then
                    local c=Model.advance(tail_state,frame.seconds,false,tail_request,action.tail_neutral,TAIL_SECONDS,free)
                    would=c~=nil and c.rotating and c.elapsed==0
                elseif pose_late and hand_request then
                    would=OneHand.advance(hand_state,frame.seconds,false,false,true,action.tail_neutral,hand_allowed,
                        pick.one_hand_side).active and not hand_state.active
                elseif pose_late then
                    would=OneFoot.advance(foot_state,frame.seconds,false,false,true,action.tail_neutral,foot_allowed,
                        pick.one_foot_side).active and not foot_state.active
                elseif crank_late then
                    local c=Model.advance(crank_state,frame.seconds,false,"left",action.tail_neutral,CRANK_SECONDS,
                        crank_allowed)
                    would=c~=nil and c.rotating and c.elapsed==0
                elseif no_late then
                    would=OneHand.advance(no_state,frame.seconds,false,false,true,action.tail_neutral,no_allowed,
                        "both",nil,NO_HAND).active and not no_state.active
                elseif invert_late then
                    would=OneHand.advance(invert_state,frame.seconds,false,false,true,action.tail_neutral,
                        invert_allowed,pick.invert_side,nil,INVERT).active and not invert_state.active
                end
                refused=would and "too_late" or "busy"
            end
        end
        local out=result(frame,support,next_state,next_tail,next_hand,next_foot,next_crank,next_no,next_invert)
        local candidate=table.freeze({scope="private_ray_barspin_candidate_v1"})
        local next_air=next_state.airborne and (state.airborne and air_started or frame.time) or nil
        draft={token=candidate,revision=revision,frame=frame,action=action,state=next_state,tail_state=next_tail,
            hand_state=next_hand,foot_state=next_foot,crank_state=next_crank,no_state=next_no,invert_state=next_invert,
            -- Prove the catch against exactly the grip Model.advance saw.
            -- A discarded preview must leave both channels unchanged.
            before_bar=bar,before_crank=crank,result=out,follow=next_follow,missed=missed,
            air_started=next_air,y0=next_air and y0 or nil,vy0=next_air and vy0 or nil,started=started,refused=refused,
            -- The source that decided this air step's time left, and the step after the take-off sample (rounded
            -- from the flight's own clock) when the path rays gave an estimate, for the landing record.
            decided=decided,path_step=path_k~=nil and math.floor(elapsed/STEP+.5) or nil,faced=faced==true,
            -- The safe time left read above, exported as it is for the rider's body (round nineteen, Ride's body
            -- cue): nothing here reads it again.
            safe=safe,top=next_top,
            caught_bar=next_state.caught and not state.caught,caught_tail=next_tail.caught and not tail_state.caught,
            caught_crank=next_crank.caught and not crank_state.caught,
            released=next_hand.recovering and not hand_state.recovering and next_hand.released
                or next_foot.recovering and not foot_state.recovering and next_foot.released
                or next_no.recovering and not no_state.recovering and next_no.released
                or next_invert.recovering and not invert_state.recovering and next_invert.released}
        return out,candidate
    end
    function object:invalidate_support(raw,reason)
        if stopped then return false,"stopped" end
        local frame,why=Frame.copy(raw)
        if not frame then return false,why end
        if not frame.fresh or not frame.gates.focused or frame.gates.menu_open then return false,"owner_or_focus_gate" end
        local continuity=Frame.classify(observed,frame)
        if continuity.kind~="prime" and continuity.kind~="successor" and continuity.kind~="duplicate"
            and continuity.kind~="gap" then
            return false,continuity.reason
        end
        if accepted and Identity.compare(frame.serial,accepted.serial)<0 then return false,"body_step_regressed" end
        -- Basic measured chronology still advances while actor proof is lost.
        -- Retain accepted sequence and consumed-source high-water marks, but
        -- revoke every unadopted token and require neutral known ground again.
        observed=frame;draft=nil;last_top=nil;follow=nil
        -- The landing record starts again too: until neutral ground primes the adapter again no preview is adopted,
        -- so a flight from here to the next take-off would otherwise hand Ride the last flight's sources.
        landing_tally,landing_first,landing_view={flat=0,path=0,bound=0,wheel=0,face=0},nil,nil
        if not support_unknown then
            if state.rotating or state.blend_remaining>0 or tail_state.rotating or tail_state.blend_remaining>0
                or crank_state.rotating or crank_state.blend_remaining>0
                or hand_state.active or foot_state.active or no_state.active
                or invert_state.active then bump("invalidated") end
            state,tail_state,hand_state,foot_state=Model.new(),Model.new(),OneHand.new(),OneFoot.new()
            crank_state,no_state,invert_state=Model.new(),OneHand.new(),OneHand.new()
            air_started,air_y0,air_vy0=nil,nil,nil;revision+=1
        end
        support_unknown=true
        support_issue=type(reason)=="string" and #reason>0 and #reason<=100 and reason or "actor_support_continuity_lost"
        return true,"support_invalidated"
    end
    function object:discard(candidate)
        if not draft or not rawequal(candidate,draft.token) then return false,"stale_candidate" end
        draft=nil;return true
    end
    function object:adopt(candidate,accepted_sequence)
        if stopped then return false,"stopped" end
        if not draft or not rawequal(candidate,draft.token) or draft.revision~=revision then return false,"stale_candidate" end
        if not Identity.is_nonzero_u64(accepted_sequence)
            or sequence and Identity.compare(accepted_sequence,sequence)~=1 then return false,"invalid_accepted_sequence" end
        -- Root alone calls this after exact native admission and force-history
        -- adoption. This local sequence check is not a native receipt itself.
        local chosen=draft
        last_top,follow=chosen.top,chosen.follow
        local events=authored_events(chosen.before_bar,tail_state,hand_state,foot_state,chosen.before_crank,
            no_state,invert_state,chosen,accepted_sequence)
        if chosen.state.airborne and not state.airborne then
            flight=NO_FLIGHT
            landing_tally,landing_first,landing_view={flat=0,path=0,bound=0,wheel=0,face=0},nil,nil
        end
        if chosen.decided then
            landing_tally[chosen.decided]+=1;landing_view=nil
            if chosen.faced then landing_tally.face+=1 end
            if landing_first==nil and chosen.path_step then landing_first=chosen.path_step end
        end
        if state.airborne and not chosen.state.airborne then
            -- The wheels touched while a caught turn still re-gripped: it was caught, but too late to score.
            if state.caught and state.blend_remaining>0 then flight_mark(34,44,"late","caught") end
            if tail_state.caught and tail_state.blend_remaining>0 then flight_mark(52,56,"late","caught") end
            if crank_state.caught and crank_state.blend_remaining>0 then flight_mark(CRANK.id,CRANK.id,"late","caught") end
        end
        state,tail_state,hand_state,foot_state,accepted,consumed,sequence=chosen.state,chosen.tail_state,chosen.hand_state,chosen.foot_state,chosen.frame,chosen.action.observation_serial,accepted_sequence
        crank_state,no_state,invert_state=chosen.crank_state,chosen.no_state,chosen.invert_state
        air_started,air_y0,air_vy0=chosen.air_started,chosen.y0,chosen.vy0;revision+=1;draft=nil
        local started=chosen.started
        if started then
            bump(STARTED[started])
            if #flight<FLIGHT_ENTRIES then
                local list=table.clone(flight)
                local name=started==INVERT.id and invert_state.side=="left" and "Invert Left" or Catalog.name(started)
                list[#list+1]=table.freeze({id=started,name=name,
                    at=chosen.frame.time-(air_started or chosen.frame.time),outcome="cut"})
                flight=table.freeze(list)
            end
        end
        if chosen.missed then bump("busy") end
        if chosen.refused then bump(chosen.refused) end
        if chosen.released then bump("released") end
        if chosen.caught_bar then bump("caught_barspin");flight_mark(34,44,"caught") end
        if chosen.caught_tail then bump("caught_tailwhip");flight_mark(52,56,"caught") end
        if chosen.caught_crank then bump("caught_crankflip");flight_mark(CRANK.id,CRANK.id,"caught") end
        if events then
            for _,e in ipairs(events) do
                bump(SCORED[e.channel])
                -- Only a pose is "done"; the crank's catch event carries its id too, but it was marked when caught.
                if e.kind=="authored_pose_recovery" then flight_mark(e.movement_id,e.movement_id,"done") end
            end
        end
        if support_unknown then
            if chosen.state.primed then support_unknown,support_issue=false,nil
            else support_issue="neutral_ground_prime_required" end
        end
        local receipt={valid=true,scope="predictive_accepted_ray_barspin_only",realized=false,
            completion_qualified=false,serial=accepted.serial,accepted_sequence=sequence,
            visual_targets=chosen.result.visual_targets,requests=chosen.result.requests}
        if events then receipt.authored_events=events end
        -- Round nineteen: the adopted air step's safe time left (touch_left), seconds, nil on the ground or where it
        -- was unknown; Ride's body cue reads it for the rider's reach before the touch. Exported only: no decision
        -- of this adapter or of Ride reads it.
        if chosen.safe~=nil then receipt.safe_left=chosen.safe end
        return true,table.freeze(receipt)
    end
    function object:cancel(reason)
        if stopped then return end
        draft=nil;stopped=true;state,tail_state,hand_state,foot_state=Model.new(),Model.new(),OneHand.new(),OneFoot.new();revision+=1
        crank_state,no_state,invert_state=Model.new(),OneHand.new(),OneHand.new()
        air_y0,air_vy0,follow=nil,nil,nil
        stop_reason=type(reason)=="string" and #reason>0 and #reason<=100 and reason or "cancelled"
    end
    object.stop=object.cancel
    -- The counts and this flight's tricks without a status: the same frozen tables until they change, so a reader
    -- at take-off and landing makes nothing.
    function object:counts() return counts_view() end
    function object:flight() return flight end
    -- This flight's landing record: {flat, path, bound, wheel (adopted air steps each source decided), face (adopted
    -- air steps whose path estimate came from a hit that is not a floor), first_path_step (nil when the path rays
    -- gave no estimate)}, the same frozen table until it changes. Read at the touch, before the touch step's adopt, it
    -- covers every air step of the flight.
    function object:landing()
        if landing_view==nil then
            landing_view=table.freeze({flat=landing_tally.flat,path=landing_tally.path,bound=landing_tally.bound,
                wheel=landing_tally.wheel,face=landing_tally.face,first_path_step=landing_first})
        end
        return landing_view
    end
    function object:status()
        return table.freeze({scope="accepted_step_ray_barspin_only",realized=false,completion_qualified=false,
            stopped=stopped,issue=stop_reason or support_issue or "none",revision=revision,
            accepted_sequence=sequence,serial=accepted and accepted.serial or nil,
            visual_targets=Model.target(state,tail_state,hand_state,foot_state,crank_state,no_state,invert_state),
            rotation_reserved=Model.reserved(state) or Model.reserved(tail_state),
            counts=counts_view(),flight=flight})
    end
    return table.freeze(object)
end
-- The pure channels and their turn times, for bike_physics_tests to time each
-- trick against a full hop's flight, and the late refusal's own prediction and
-- test, and the re-grip it chooses. They hold no ride's state and grant nothing.
Runtime.channels=table.freeze({Model=Model,OneHand=OneHand,OneFoot=OneFoot,
    bar_seconds=BAR_SECONDS,tail_seconds=TAIL_SECONDS,crank_seconds=CRANK_SECONDS,crank_foot_ramp=CRANK_FOOT_RAMP,
    no_hander=NO_HAND,invert=INVERT,time_left=time_left,too_late=too_late,need=NEED,
    regrip=regrip,catch_blend=CATCH_BLEND,late_refusal=LATE_REFUSAL,takeoff_speed=LATE_GATE_TAKEOFF_SPEED,
    -- Round eighteen, for time_to_touch_tests: the steps to touch at the landing law, its numbers, and the time left
    -- the three readers get from a contact table.
    _touch_steps=touch_steps,LANDING_LAW=LANDING_LAW,_touch_left=touch_left,ray_trust_steps=RAY_TRUST_STEPS,
    ray_steps_max=RAY_STEPS_MAX,_regrip_of=regrip_of,touch_margin_steps=TOUCH_MARGIN_STEPS})
return table.freeze(Runtime)
