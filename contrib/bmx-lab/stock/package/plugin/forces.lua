-- Ordinary bmx_chassis_control.h kernel. Outputs impulses/forces only; never integrates pose.
local M=require("./force_math")
local Tire=require("./tire")
local Pump=require("./pump")
local Solver=require("./force_solver")
local F={native_seconds=.01666666567325592}
local Controller={} Controller.__index=Controller
local scale=.7737670588235294
F.wheel_radius=.34*scale
-- B is all or nothing, so the lever is squeezed here: this long to full brake, and this long to let go.
local BRAKE_SQUEEZE_SECONDS,BRAKE_RELEASE_SECONDS=.15,.05
-- Fading out at 5 m/s let the rear tyre lock again halfway through a stop.
local BRAKE_RELIEF_LOW,BRAKE_RELIEF_SPAN=2,2
local MAXIMUM_CAMBER=.8
local CROSS_BRAKE_SECONDS=3
-- The balance couple's work is paid from the speed only above a walk: below BALANCE_WORK_FADE_LOW m/s there is too
-- little speed to pay a lean from, and it is all paid from BALANCE_WORK_FADE_LOW+BALANCE_WORK_FADE_SPAN m/s up.
local BALANCE_WORK_FADE_LOW,BALANCE_WORK_FADE_SPAN,BALANCE_WORK_SHARE=.5,1,.25
-- What the couple's work gave the lean is given back as speed only as far as it was taken from the speed, and only
-- while the lean it went into is still moving: what is owed is held under BALANCE_CREDIT_ROLL times the roll's
-- inertia about the tyres times its rate squared, which is twice its kinetic energy (8 times it at 4).
local BALANCE_CREDIT_ROLL=4
local steering_axis={0,.9601196050643921,-.2795896530151367} -- the source float coefficients
-- The air turn's flight (tuning air_turn_rate). A hop pops on the ground and the wheels leave a step or two later:
-- a flight that begins within AIR_TURN_POP seconds of a pop is the rider's hop. Back on the ground for no more than
-- AIR_TURN_TOUCH steps, a wheel touching the top of a kerb or the lip of a ramp, the bike is still in the same
-- flight. If contact lasts longer, carry a turn that is still moving into a bounce
-- within AIR_TURN_POP so releasing the stick can brake it. Allow a little less than
-- the full brake when planning for touchdown, and less time off a vertical wall.
local AIR_TURN_POP,AIR_TURN_TOUCH,AIR_TURN_MARGIN,AIR_TURN_FACE=.25,2,.9,.8
-- AIR_TURN_HOLD scales the roll correction time. A turn below SETTLED_RATE
-- rad/s does not need to carry its brake through another bounce.
local AIR_TURN_HOLD,AIR_TURN_EDGE,SETTLED_RATE=4,.25,.5
-- On its back wheel alone with the nose up more than LEAN_NOSE_UP to the ground, the lean follows the yaw the bike
-- has (the ground law below), except while the front wheel would reach its ground within LEAN_FRONT_SECONDS at the
-- rate it closes on it. A wheel falling onto the ground faster than PAST_CLOSING (m/s) with the centre of mass
-- already past it gets no approach brake (the approach below).
local LEAN_NOSE_UP,LEAN_FRONT_SECONDS,PAST_CLOSING=math.sin(math.rad(10)),.1,2
-- A wheel going up a bank faster than this (m/s, the rise of its velocity along the bank) is riding up a face, not
-- landing on one, and does not keep a landing's cushion (see retaining_impact).
local BANK_CLIMB=.4
-- While it turns the bike in the air, the rider levels the bike's sides to the ground once they are more than
-- AIR_TURN_LEVEL (the sine of the angle) off it (the turn below).
local AIR_TURN_LEVEL=math.sin(math.rad(5))
-- A stick held through a substantial turn still belongs to it briefly on landing,
-- but only with the wheels facing close to the direction of travel or its reverse.
-- An angled touchdown needs steering immediately. This test never applies yaw.
local TURN_LANDED_ROUND=math.pi/2
local TURN_LANDED_SECONDS=.5
-- Seconds after an air turn in which a sideways landing can skid, and
-- cross-track speeds (m/s) where the tyres begin and finish losing grip.
local SKID_SECONDS,SKID_MAX,SKID_START,SKID_FULL,SKID_GRIP=1.4,2.4,2.4,3.4,0.4
-- The bars and the rider's weight shift share the tyre's remaining camber.
local function bank_lean_room(uphill)
    return math.max(.26,.61-uphill)
end
local function no_flight()
    return {seconds=0,active=false,flying=false,armed=false,slow=false,pop=-1,speed=0,touch=0,height=0,below=nil,face=nil,plane=nil,wall=false,
        heading=nil,turned=0,settled=false,aligned=false,spun=-1,dropped=false}
end
-- The ground the wheels are on, as an air turn's landing times it: its normal when it falls away the way the bike is
-- going, as a hill does, and nil on level ground or ground that rises ahead (a kicker, a quarter pipe's wall).
local function falling_ground(normals,going,up)
    local sum={0,0,0}
    for i=1,2 do if normals[i].valid and M.vec(normals[i].normal,2) then sum=M.add(sum,normals[i].normal) end end
    local ground=M.unit(sum)
    if ground and M.dot(ground,up)>=.5 and M.dot(ground,M.sub(going,M.mul(up,M.dot(going,up))))>1e-6 then return ground end
    return nil
end
-- The ground the wheels are on when it is a face, a quarter pipe's wall or a bank: its normal when it is steeper
-- than angle and rises the way the bike is going, and nil on anything less.
local function steep_face(normals,going,up,angle)
    local sum={0,0,0}
    for i=1,2 do if normals[i].valid and M.vec(normals[i].normal,2) then sum=M.add(sum,normals[i].normal) end end
    local ground=M.unit(sum)
    if ground and M.dot(ground,up)<=math.cos(angle) and M.dot(ground,M.sub(going,M.mul(up,M.dot(going,up))))<-1e-6 then return ground end
    return nil
end
-- A tyre that briefly supported the rider can leave the lip at less than 1 m/s.
local EDGE_DESCENT=.5
-- A descending rear tyre can start its approach brake just before the deck
-- ends. Once both rays clear, catch the resulting dive before the bike tips
-- past the upright range. A hop that actually touched the deck can lose its
-- air turn, so track that edge departure separately from the turn.
local function recover_pitch(flight,body,up,forward,left,samples)
    if not flight or flight.active or flight.face or not flight.plane or not flight.heading then return false end
    if not flight.rear_edge and (not flight.armed or math.abs(M.dot(flight.heading,up))>=.15) then return false end
    local descent=-M.dot(body.linear_velocity,up)
    local drop=flight.height-M.dot(body.center_of_mass,flight.plane)
    if descent>4 and drop>2.1 then return true end
    if not (samples[1].contact.status=="clear" and samples[2].contact.status=="clear") then return false end
    local nose=-M.dot(forward,up)
    local rate=M.dot(body.angular_velocity,left)
    if descent<=EDGE_DESCENT or nose<=.2 or rate<=0 then return false end
    -- Ordinary air damping carries another .31 seconds of pitch. Keep
    -- shallow drops on their normal path unless that predicts a dive.
    if descent>2.5 and drop>.27 and math.asin(math.clamp(nose,0,1))+.31*rate>math.rad(55) then
        flight.rear_edge=true
    end
    return flight.rear_edge==true
end
local function valid_flight(f)
    return type(f)=="table" and M.finite(f.seconds) and f.seconds>=0 and type(f.active)=="boolean" and type(f.flying)=="boolean" and
        (f.rear_edge==nil or f.rear_edge==true) and (f.lift_up==nil or M.vec(f.lift_up,2)) and (f.ramp_lift==nil or f.ramp_lift==true) and
        type(f.armed)=="boolean" and type(f.slow)=="boolean" and M.finite(f.pop) and M.finite(f.speed) and M.finite(f.touch) and
        (f.face==nil or M.vec(f.face,2)) and (f.plane==nil or M.vec(f.plane,2)) and type(f.wall)=="boolean" and M.finite(f.spun) and
        M.finite(f.height) and (f.below==nil or M.vec(f.below,2)) and (f.heading==nil or M.vec(f.heading,2)) and
        M.finite(f.turned) and type(f.settled)=="boolean" and type(f.aligned)=="boolean" and type(f.dropped)=="boolean"
end
-- Hop-only authored landing policy. The compliance arithmetic comes from our
-- native contact_compliance.h; earlier braking from a fresh measured ray is a
-- separate policy, not a native collision or a claim that a clear wheel rests.
local landing={stiffness=100000,impact_stiffness=10000,maximum_deflection=.015,deflection_tolerance=1e-8,contact_gap=.005,
    approach_gap=.65,approach_acceleration=25,floor_cosine=.95,stationary_speed=.0001,settle_speed=.4,soften_speed=3}
-- The three numbers of the landing law that the trick adapter's time to touch copies (trick_adapter.lua
-- touch_steps). The adapter does not require this file; time_to_touch_tests compares the copies with these.
F.LANDING_LAW=table.freeze({approach_gap=landing.approach_gap,approach_acceleration=landing.approach_acceleration,
    contact_gap=landing.contact_gap})
-- The most of a landing's speed into the ground a hop gets back (the hop block's give-back), m/s. Round 17's study
-- (physics\pkg2, the delayed pipeline) measured 0.24 and 0.50 m/s owed on the first grounded updates after a 0.61 m
-- hop, 0.27 and 0.52 seen in the game (t997, t1014, t1018). The round's contract set 1.0, about twice the most seen,
-- so a forecast that misreads a landing can add no more than that to a 0.61 m hop.
local HOP_GIVE_BACK_LIMIT=1.0
-- Keep the firm static spring (about 5.2 mm sag for 106 kg on two wheels),
-- and soften only closing impacts continuously across 0.4..3 m/s. Ordinary
-- rolling, lateral motion and opening retain the firm spring; loaded history
-- never removes this impedance.
local function floor_softness(h,body,contact,basis,fraction)
    local v=M.sub(M.point_velocity(body,contact.point),contact.surface_velocity)
    local closing=-M.dot(v,basis.normal)
    local u=math.clamp((closing-landing.settle_speed)/(landing.soften_speed-landing.settle_speed),0,1)
    u=u*u*(3-2*u)
    local stiffness=landing.stiffness+(landing.impact_stiffness-landing.stiffness)*u
    return fraction/(stiffness*h*h)
end
local defaults={gravity={0,-9.8,0},wheelbase=1.203956057050485*scale,steer_limit=.4,steer_speed_scale=8,
    -- The bars turn at most steer_limit/(1+speed/steer_speed_scale). At a walk they turn up to walk_lock (32 degrees)
    -- instead, up to walk_lock_full_speed, and from there go back to that lock along a smooth step, all of the way by
    -- walk_lock_end_speed. That lock alone stopped the bars at 20 degrees at 1 m/s, so a full-lock circle was 5.3 m
    -- across: in game d9 turned no tighter than 2.7 m at 1.1 m/s, and the fixture 2.64 m at 1 m/s. A rider on a 20 inch
    -- bike turns round in a street at a walk. With walk_lock the fixture turns at 1.6 m from .6 to 1.2 m/s and 1.7 m
    -- at 1.5 m/s, and from 3 m/s nothing changes. The bars still slew at the rate that lock gives, so they take about
    -- .4 s from the middle to the walk's full lock. The drawn rider sets how far: from about 25 degrees the near wrist
    -- is at its bend limit (mounted_pose max_wrist_bend) and the hand turns short of its grip, by 11 degrees at
    -- walk_lock, 17 at 36 and 33 at 46, the palm still on the grip. The knee joints stay 12 cm from the bars' own mesh
    -- here, against 14 at the old full lock (23 degrees).
    walk_lock=.56,walk_lock_full_speed=1,walk_lock_end_speed=3,
    pedal_torque=75,front_brake_torque=60,rear_brake_torque=45,friction={longitudinal_friction=1,lateral_friction=1},
    balance_stiffness=1600,balance_damping=360,balance_torque_limit=1200,lean_limit=.52,
    air_pitch_torque=160,neutral_air_damping_rate=2.75,
    -- The upward speed a full hop adds (R3, or a flick charged all the way back), a shorter charge its share of it.
    -- At 4.5 every full hop rose .99 m with .97 s in the air, in the game (all 12 hops of trial f9) and in
    -- bike_physics_tests alike: a contest bunny hop on every tap. At 3.55 it rises .61 m on the flat from a stop to
    -- 7 m/s, a good street bunny hop, with 45 steps (.75 s) from the wheels leaving the ground to the first touching
    -- it again. v^2/2g says .64 m: stepping the motion 60 times a second, as the game does, takes about v*h/2 off.
    -- The air tricks in trick_adapter.lua are timed to finish inside this hop.
    hop_delta_speed=3.55,
    -- The step a hop pops from a manual or a nose manual, the rider pushes the bars forward harder than the spring
    -- alone holds the bike: the spring's pitch part is taken this many times. The spring alone was enough in the 1 m
    -- hop's .97 s of air. In the .61 m hop it landed a hop from the highest manual (35 degrees, 4 m/s) at 18.5 degrees
    -- on the back wheel and one from the highest nose manual at 12.9 on the front, against 12.5 and 7.4 before. At
    -- 1.5 they land at 7.3 and 6.4, and manuals from 20 to 35 degrees land 2.7 to 7.3 nose up from 2.5 to 4 m/s;
    -- at 5.5 and 7 m/s the highest lands at 9.7, against 12.4 before. From 1.25 to 1.35 a step's difference in where
    -- the landing brake first caught the back wheel moved the landing by up to 4 degrees between neighbouring manuals.
    hop_pitch_push=1.5,
    -- The air turn: the left stick in the air turns the bike about its own up, at no more than air_turn_rate (rad/s)
    -- at full stick, closed in air_turn_time (s) on at most air_turn_torque (N*m), built up over the first
    -- air_turn_ramp (s) of a flight. About world up, a bike near vertical on a quarter pipe turned about its own long
    -- axis. Only a flight the rider began turns: one a hop popped (AIR_TURN_POP) or one that left a face at least
    -- air_turn_face (rad) steep, going up off it at that angle or more: the lip of a quarter pipe or a bank. Off a
    -- bump, a kerb or a ledge it does not: full stick over a 12 cm bump at 7 m/s turned the bike 68 degrees in the
    -- air, against 13 for the carve alone.
    -- Below air_turn_walk (m/s) as the hop pops the stick turns it however long it was held: a bike stopped against
    -- a wall has no corner for it to be steering through. Stick travel past the deadband
    -- sets a continuous yaw rate. Letting go brakes the rotation in place. The
    -- touchdown forecast limits the rate, never the angle the rider can land at.
    air_turn_rate=6.06,air_turn_time=.06,air_turn_torque=1100,air_turn_ramp=.034,air_turn_face=.52,air_turn_walk=1,
    air_turn_deadband=.18,
    contact_gap=.02,maximum_penetration=.10,recovery_fraction=.15,recovery_speed_limit=.4,
    force_limit=40000,torque_limit=4000,wheel_speed_limit=500,contact_iterations=12,pedal_fade_start=7,pedal_cutoff=8,
    pedal_top_speed=7.7,pedal_resume_speed=7.2,
    -- A rider, not a motor: the pedal starts with its full torque, but never puts more than this many watts into
    -- the rear wheel, so a steep climb slows the bike the way it slows a rider. The constant torque alone held
    -- 6.4 m/s up a 20% grade, about 1450 W. 1200 W is an elite rider's sprint (about 1100 W in the lab at 100 rpm,
    -- 1540 W at the peak in the field), held for as long as A is, with no fatigue: a feel choice, not a
    -- measurement. It takes over from the torque at about 4.2 m/s. The fade starts at 7 m/s because with the old
    -- fade from 6 as well, a bike on the flat only reached 7.64 m/s and never coasted.
    rider_power=1200,
    curvature_rate_limit=6,curvature_step_limit=.2,curvature_min_speed=.5,brake_iterations=96,
    -- Estimates, not measurements: a street tyre's rolling coefficient, and drag in N per (m/s)^2 for a
    -- rider sitting up on a BMX (air density 1.2, CdA .5).
    rolling_resistance=.01,air_drag=.3,
    -- Half the width of a 2.4 inch tyre: a leaned wheel rolls on its shoulder, this far inside its hub's plane.
    tyre_section_radius=.03,
    -- Braking uses grip the corner wanted. Under a full brake the cornering limit gives up this share, and the
    -- rider eases the rear brake to this share of what the rear tyre can hold, as they would by feel. The rear tyre
    -- is where the two meet: under a full brake it gives .6 of its grip to the brake, which leaves .8 for the corner,
    -- so the cut is .2. With no cut, a full-lock corner took all of that (the fixture's rear tyre at 1.00 of its grip),
    -- and at 9 to 11 m/s down a 10% grade the rear swung round, 72 to 91 degrees. At .2 the rear tyre peaks at .80 to
    -- .93 of its grip, the most at 9 m/s down 10%. At .6 the bike stood up and ran wide: at full lock from 7.4 m/s the
    -- corner opened from 9 m to 21 m a quarter of a second into B and was still 14 m half a second in (in game g11,
    -- 9.9 m to 16 m). The bike still stands up a little as B comes on: the path's radius opens to at most 1.22 times
    -- what it was on the flat and 1.30 down a 10% grade, for a moment, and is under it half a second in as the speed
    -- falls. At .25 that was 1.36 and 1.44 (the rear tyre at .90 at most); at .18, 1.17 and 1.25 at .94; at .15 the
    -- rear tyre reached .96.
    brake_lateral_cut=.2,rear_brake_load_share=.6,
    -- A manual: the bike on its back wheel, held there by the rider's weight. A pitch couple on the one rigid body
    -- stands for the rider moving the whole centre of mass by couple/weight, so it is held to what a rider can
    -- shift: this far back (arms straight, hips behind the saddle) and this far forward (chest to the bars). The
    -- centre of mass sits .637 m over the rear axle and .4158 m ahead of it, so the bike balances at 33.1 degrees
    -- to the surface and the rider can hold it from 17.9 to 44.5. The target is how far the centre of mass sits
    -- ahead of the rear contact: low at the start of the stick's band (20 degrees), and at its end 3 degrees past
    -- the balance (36.4), where the rider leans toward the bars to hold it.
    manual_hold_back=.20,manual_hold_forward=.15,manual_low=.17,manual_high=-.05,
    -- Lifting the front from level needs 432 N*m, more than any weight shift gives (208 at manual_hold_back). A
    -- rider throws the bike up: on the way up this much is allowed up to 17.9 degrees, where the weight shift alone
    -- just holds the bike, fading out from there over manual_pull_ramp of offset, to none from 24.1 degrees. Faded
    -- out by 17.9 instead, the shift had almost nothing left to lift with just above it (208 N*m against gravity's
    -- 189 at 19.3 degrees), so a manual whose rise a kerb ramp's knocks took away there (trial mn4) crawled at 19 to
    -- 21 degrees for 1.4 s rather than going on to 35. Once the front has come up to the stick's offset, within
    -- manual_risen_slack of it along the surface or against the ground the lift started from, the throw fades out
    -- by 17.9 instead, until the front is down again. That ground is the surface under the rear wheel when the front
    -- last stood on the road, so up a hill it is the hill. Judged against level, up a 10% grade a lift read 8 to 9
    -- degrees short of its angle, and a 5 cm lip met then stalled the bike at 17 to 20 degrees for a second, as
    -- mn4's ramp did. The offset is measured along the surface under the rear wheel, so the rising face of a bump
    -- or a kicker reads a held manual at 34 degrees to level as about 17 to its ground; with the wider throw there
    -- too, it threw the bike up the face at 450 to 630 N*m and over backwards at the crest (an 8 cm bump at 2.5 m/s,
    -- a 16 degree kicker at 4). Ended once the bike first passed 24 degrees instead, the lift lost it just before
    -- mn4's knocks; judged along the surface alone, a bump met while the law crept up the last degree still threw
    -- the bike over. The law settles about 5 mm short of its target. A throw is one movement, not a hold: the rider
    -- has it for at most manual_pull_seconds at a time below 17.9 degrees, has it again once back above that or with
    -- the front down, and has none while braking. Allowed whenever the bike was below 17.9, it held a braked manual
    -- at 12 to 15 degrees on 430 to 800 N*m for over a second, two to four times what the drawn rider can shift.
    -- Spent until the front was down again, a 5 cm bump put the front of a 32 degree manual on the ground, where a
    -- rider pulls it back up. Followed over .3 s instead of held from the lift's start, that ground took on a kicker
    -- met during the lift, so the front never read as up and the throw carried the bike up the face and over.
    manual_pull=800,manual_pull_ramp=.08,manual_pull_seconds=1,manual_risen_slack=.02,
    -- Until then the throw is judged along the surface, but on an offset no further back than this past the one
    -- against the ground the lift started from, so a face met during the lift cannot hold the throw on: against
    -- that ground it fades from 24 degrees and is gone by 30. The front reads as up only within manual_risen_slack
    -- of the stick's offset, which the law creeps up to over its last degree; an 8 cm bump or a 16 degree kicker met
    -- in that last half second read the bike, 33 degrees to the road, as about 17 to the face, kept the throw on at
    -- up to 800 N*m, and the bike went over backwards at the crest. A wider slack only moved the window. At .04 the
    -- throw went too soon on mn4's kerb ramp, which then took 1.6 s to reach 30 degrees against 1.23.
    manual_face_offset=.08,
    -- The front moves at most this fast (rad/s), toward the target at this gain (1/s), on this damping (N*m*s).
    -- A plain spring overshot past the loop-out on high targets: 156 N*m forward cannot stop a fast lift.
    manual_rate=1.5,manual_gain=4,manual_damping=560,
    -- Slower than this the rider cannot keep their side balance on one wheel and the front comes down. From both
    -- wheels a manual starts only from manual_start_speed: with one speed for both, A and the stick held from a
    -- stop never got past 1.05 m/s, the pedal cut and the front lifted about every quarter second.
    manual_min_speed=1.0,manual_start_speed=1.5,
    -- With the front up nothing corners the bike: the bars turn the rider's hips, carving at most this yaw rate
    -- (rad/s, reached from 2 m/s), on this damping and no more than this torque.
    manual_carve_rate=.6,manual_carve_damping=100,manual_carve_torque=150,
    -- A nose manual: the bike on its front wheel with the rear up, held there by the rider's weight over the bars,
    -- the rear manual mirrored about the front contact. The centre of mass sits .637 m over the front axle and
    -- .5158 m behind it, so the bike balances on its front wheel at 39.0 degrees to the surface; at level gravity's
    -- torque about the front contact is 536 N*m. The rider shifts the weight at most nose_hold_forward forward (hips
    -- up over the bars, chest down) and nose_hold_back back; past the balance by more than that, at 53 degrees,
    -- nothing holds it and the bike goes over the bars. The target is how far the centre of mass sits behind the
    -- front contact: nose_low at the start of the band (23 degrees), nose_high at its end (30.1), 9 degrees short of
    -- the balance. The lift reuses the manual's throw, law, speeds and risen and face rules.
    nose_hold_forward=.26,nose_hold_back=.20,nose_low=.23,nose_high=.13,
    -- Tipping on over the bars faster than nose_catch_rate (rad/s), the rider snaps the weight back, up to
    -- nose_catch_torque, all of it nose_catch_span faster, for at most nose_catch_seconds of pulling past
    -- nose_hold_back a lift. Without it the bike went over the bars on each of a 12 cm bump and a 10 cm kerb ramp met
    -- at 1.6 to 2.5 m/s in the kernel's own rides. Through Ride, with the stick past half way and the front meeting a
    -- 12 cm bump .6 m long 1 to 1.8 s into the nose manual, it still goes over on 6 of 36 rides at 2.25 and 2.5 m/s, and
    -- on most at 2 m/s, where the front stops dead at the bump's face. With all of the catch only .5 rad/s past
    -- nose_catch_rate, 19 of those 36 went over: at .8 to .93 rad/s it gave 283 to 554 N m and ran out past 50 degrees.
    nose_catch_torque=800,nose_catch_rate=.6,nose_catch_span=.25,nose_catch_seconds=.4,
    -- Thrown off the front by a bump or a kerb's top with the stick still held, the rider holds the bike's angle with
    -- the air pitch's authority for at most nose_air_seconds. Without it an 8 cm bump at 4 m/s, a 12 cm one at 2.5
    -- to 7 m/s, a 25 degree kicker and a 15 cm kerb ramp at 7 m/s threw the bike over the bars.
    nose_air_seconds=.5,
    -- On its front wheel past the balance the rider holds the front brake off, faded over this much offset (m) to
    -- none past the balance. With B and the stick held, a bike placed at 44 to 48 degrees went over the bars.
    nose_brake_fade=.05,
    -- On its front wheel the bike carves round it: at most nose_carve_rate (reached from 2 m/s), and no more
    -- sideways than nose_carve_lateral, on the rider's twist (nose_yaw_damping, at most nose_yaw_torque), with the
    -- spring's roll part taken nose_roll_gain times.
    nose_carve_rate=.6,nose_carve_lateral=2.5,nose_yaw_damping=300,nose_yaw_torque=300,nose_roll_gain=1.6}
function F.tuning(overrides)
    local out=M.copy(defaults) for key,value in overrides or {} do assert(out[key]~=nil,"unknown force tuning") out[key]=M.copy(value) end return out
end
function F.proposed_body() return {mass=106,inertia_body={26,32,10},orientation={0,0,0,1},center_of_mass={0,0,0},linear_velocity={0,0,0},angular_velocity={0,0,0}} end
function F.proposed_wheels() return {{radius=F.wheel_radius,inertia=.23,angular_speed=0},{radius=F.wheel_radius,inertia=.23,angular_speed=0}} end
-- Contact ownership crosses adapters as metadata; the raw kernel does not interpret it.
function F.controls(overrides)
    local c={enabled=true,pedal=0,brake=0,steer=0,manual=0,nose_manual=0,manual_held=false,manual_held_amount=0,nose_manual_held=false,nose_manual_held_amount=0,air_yaw=0,hop_strength=0,hop_event_id=0,hop_kind="legacy",hop_give_back=false,
        hop_side=0,command_steps=1,recovery_step_verified=false,rotation_reserved=false,contact_rotation_reserved=false,trick_rotation=false,crash=false,air_turn_released=false,pump_operator_available=false,pump_inhibited=false,ground_pump=0,
        contact_compliance_available=false,landing_contact_compliance_selected=false,manual_unassisted=false}
    for key,value in overrides or {} do assert(c[key]~=nil,"unknown force control") c[key]=value end return c
end
local function result(issue)
    return {valid=false,grounded=false,hop_applied=false,issue=issue or "invalid_sample",force={0,0,0},torque={0,0,0},
        linear_impulse={0,0,0},angular_impulse={0,0,0},hop_impulse={0,0,0},hop_event_id=0,hop_kind="none",hop_give_back=0,wheels={},
        normal_load={0,0},normal_impulse={0,0},longitudinal_impulse={0,0},lateral_impulse={0,0},recovery_velocity={0,0},
        front_steer_angle=0,requested_front_steer_angle=0,turning_lean_angle=0,steering_limited=false,contact_scale=1,
        desired_support_angular_velocity={0,0,0},balance_support_mask=0,balance_continuation_mask=0,brake_impulse={0,0},
        balance_reference_up={0,0,0},desired_balance_up={0,0,0},balance_torque={0,0,0},balance_work=0,air_control_torque={0,0,0},
        motor_torque={0,0,0},contact_torque={0,0,0},pre_contact_prediction_available=false,pump_force={0,0,0},
        air_damping_torque={0,0,0},air_rotation_reserved=false,neutral_air_damping_active=false,pedaling=false,
        air_turn_active=false,air_turn_couple=0,
        landing_approach_mask=0,compliant_normal_mask=0,landing_recovery_mask=0,approach_normal_impulse={0,0},approach_normal_force={0,0},
        manual_active=false,manual_couple=0,manual_offset=0,manual_target_offset=0,manual_carve_rate=0,manual_shift=0,
        nose_manual_active=false,nose_manual_offset=0,nose_yaw_couple=0,nose_air_couple=0}
end
local TUNING_ITERATIONS=table.freeze({"contact_iterations","brake_iterations"})
local TUNING_POSITIVE=table.freeze({"wheelbase","steer_limit","steer_speed_scale","force_limit","torque_limit","wheel_speed_limit"})
local TUNING_BOUNDED=table.freeze({"pedal_torque","front_brake_torque","rear_brake_torque","balance_stiffness","balance_damping","balance_torque_limit",
        "lean_limit","air_pitch_torque","air_turn_rate","air_turn_time","air_turn_torque","air_turn_ramp","air_turn_face","air_turn_walk",
        "air_turn_deadband","hop_delta_speed","hop_pitch_push","contact_gap","maximum_penetration",
        "recovery_fraction","recovery_speed_limit","pedal_fade_start","pedal_cutoff","pedal_top_speed","pedal_resume_speed","rider_power",
        "curvature_rate_limit","curvature_step_limit","curvature_min_speed","neutral_air_damping_rate",
        "rolling_resistance","air_drag","tyre_section_radius","brake_lateral_cut","rear_brake_load_share",
        "walk_lock","walk_lock_full_speed","walk_lock_end_speed",
        "manual_hold_back","manual_hold_forward","manual_pull","manual_pull_ramp","manual_pull_seconds","manual_risen_slack","manual_face_offset","manual_rate","manual_gain",
        "manual_damping","manual_min_speed","manual_start_speed","manual_carve_rate","manual_carve_damping","manual_carve_torque",
        "nose_hold_forward","nose_hold_back","nose_low","nose_high","nose_carve_rate","nose_carve_lateral","nose_yaw_damping",
        "nose_yaw_torque","nose_roll_gain","nose_catch_torque","nose_catch_rate","nose_catch_span","nose_catch_seconds",
        "nose_air_seconds","nose_brake_fade"})
local TUNING_FRICTION=table.freeze({"longitudinal_friction","lateral_friction"})
local function tuning_valid(t)
    if not M.vec(t.gravity,100) or M.length(t.gravity)<.1 then return false end
    for _,name in TUNING_ITERATIONS do
        local x=t[name] local maximum=name=="contact_iterations" and 32 or 128
        if not M.finite(x) or x<1 or x>maximum or x%1~=0 then return false end
    end
    for _,name in TUNING_POSITIVE do
        if not M.finite(t[name]) or t[name]<=0 or t[name]>1e6 then return false end
    end
    for _,name in TUNING_BOUNDED do if not M.finite(t[name]) or t[name]<0 or t[name]>1e6 then return false end end
    if not M.finite(t.manual_low) or not M.finite(t.manual_high) then return false end
    if type(t.friction)~="table" then return false end
    for _,key in TUNING_FRICTION do local x=t.friction[key] if not M.finite(x) or x<0 or x>10 then return false end end
    if t.manual_hold_back>.3 or t.manual_hold_forward>.3 or t.manual_high< -.3 or t.manual_high>=t.manual_low or t.manual_low>.3 or
        t.manual_pull>t.balance_torque_limit or t.manual_pull_ramp<=0 or t.manual_rate>4 or t.manual_gain>10 or
        t.manual_start_speed<t.manual_min_speed or t.manual_start_speed>5 or t.manual_pull_seconds>5 or t.manual_risen_slack>.1 or t.manual_face_offset>.3 then return false end
    if t.nose_hold_forward>.3 or t.nose_hold_back>.3 or t.nose_high>=t.nose_low or t.nose_low>t.nose_hold_forward or
        t.nose_carve_rate>4 or t.nose_carve_lateral>10 or t.nose_yaw_torque>t.balance_torque_limit or
        t.nose_roll_gain<1 or t.nose_roll_gain>3 or t.nose_catch_torque>t.balance_torque_limit or t.nose_catch_span<=0 or
        t.nose_catch_seconds>1 or t.nose_air_seconds>1 or t.nose_brake_fade<=0 or t.nose_brake_fade>.3 then return false end
    -- The drawn rider takes bars to .9 rad (mounted_pose's articulation limit), so the walk's lock stays inside it.
    if t.walk_lock>.8 or t.walk_lock_end_speed<=t.walk_lock_full_speed or t.walk_lock_end_speed>5 then return false end
    if t.air_turn_rate>10 or t.air_turn_time<=0 or t.air_turn_time>1 or t.air_turn_torque<=0 or t.air_turn_torque>t.balance_torque_limit or
        t.air_turn_ramp<=0 or t.air_turn_ramp>1 or t.air_turn_face<=0 or t.air_turn_face>1.5 or t.air_turn_walk>5 or
        t.air_turn_deadband>=1 then return false end
    return t.brake_lateral_cut<=1 and t.rear_brake_load_share<=1 and t.steer_limit<=1 and t.lean_limit<=.8 and t.hop_delta_speed<=4.5 and t.hop_pitch_push>=1 and t.hop_pitch_push<=3 and t.contact_gap<=.05 and
        t.maximum_penetration<=.15 and t.recovery_fraction<=1 and t.recovery_speed_limit<=1 and t.pedal_fade_start<t.pedal_cutoff and
        t.pedal_cutoff<=50 and t.pedal_resume_speed<t.pedal_top_speed and t.pedal_top_speed<=t.pedal_cutoff and t.curvature_rate_limit<=10 and t.curvature_step_limit<=.35 and t.curvature_min_speed<=5 and t.neutral_air_damping_rate<=10
end
function F.eligible_support(body,sample,tolerance,maximum_penetration)
    tolerance=tolerance or .005 maximum_penetration=maximum_penetration or .10
    if not M.valid_body(body) or not M.vec(body.linear_velocity,50) or not M.vec(body.angular_velocity,40) then return false end
    local c=sample.contact
    if c.status~="hit" or not M.finite(tolerance) or tolerance<0 or tolerance>.05 or not M.finite(maximum_penetration) or
        maximum_penetration<0 or maximum_penetration>.15 or not M.finite(sample.separation) or sample.separation < -maximum_penetration or
        sample.separation>tolerance or not M.vec(c.point) or not M.vec(c.surface_velocity,50) then return false end
    local basis=M.basis(c.normal,c.forward) if not basis then return false end
    local relative=M.sub(M.point_velocity(body,c.point),c.surface_velocity)
    -- The contact below pushes a deep wheel back out. A wheel rising no faster than that is still on the ground:
    -- reading it as lifted took balance away for half a second over any small step, with the tyres still cornering.
    local recovering=math.min(defaults.recovery_speed_limit,defaults.recovery_fraction*math.max(0,-sample.separation)/F.native_seconds)
    return M.vec(relative) and M.dot(relative,basis.normal)<=.05+recovering
end
local function fraction(base,contact,cap)
    if not M.finite(M.length(base)) or not M.finite(M.length(contact)) or M.length(base)>cap then return -1 end
    if M.length(M.add(base,contact))<=cap then return 1 end
    local low,high=0,1 for _=1,56 do local middle=(low+high)*.5 if M.length(M.add(base,M.mul(contact,middle)))<=cap then low=middle else high=middle end end return low
end
local function reservation(a,successor,enabled,support,intent,launch)
    if not successor or not enabled then table.clear(a) return false end
    if support then a.ground_seen=true a.airborne=false a.reserved=false a.launch_reserved=launch return false end
    if not a.ground_seen then a.reserved=true return false end
    if not a.airborne then a.airborne=true a.reserved=a.launch_reserved or intent else a.reserved=a.reserved or intent end
    return not a.reserved
end
-- Whether the rider turns the cranks. The drawn cadence follows the rear wheel,
-- so a held pedal past the speed pedaling can reach spun the legs ever faster
-- while the fade gave almost no push. At or above top_speed the rider coasts
-- instead, pedal held or not, and pedals again only at or below resume_speed.
-- top_speed sits just under where the fading pedal meets drag (7.8 m/s), so
-- a rider holding the pedal on a flat road really does reach it and coast. The
-- band keeps a bike holding its top speed from switching every step on small
-- speed changes: about 1.4 s of pedalling, then 2 s of coasting. Only a rider
-- who would pedal at the top speed arms the latch. Once armed it follows speed
-- alone, so letting go and pressing again inside the band does not start a
-- spin back up, while a bike that coasted down from above can be pedaled at
-- once. The rear drive, the pump's pedal factor and the composer's drawn crank
-- all read this one decision.
-- Once spun out the rider coasts at least PEDAL_LEAST_COAST seconds, unless the
-- bike slows PEDAL_EARLY_RESUME under resume_speed first. Weaving at the top
-- speed swings the rear wheel's speed through the whole band: with stick .5
-- flipped every 1.5 s it ran 7.09 to 7.74 m/s, and the rider started and
-- stopped 29 times in 22 s (1.32 a second), pedalling .6 s and coasting .9 s.
-- A straight cruise coasts 2.1 s each time, so 2 s leaves it as it was.
-- The least coast is only for a coast left to the road. A step that slowed is
-- one the rider brakes, rides a manual or a nose manual, or climbs a grade
-- steeper than PEDAL_CLIMB (as a sine), and it ends the least coast: from then
-- the rider pedals as soon as the bike is under resume_speed. Without that,
-- B for .2 s at the top speed with A held, let go under 7.2 m/s, left the
-- cranks still for up to 1.73 s, a .5 s manual up to 1.55 s after the stick
-- was let go, and climbs of 3 to 10% from the top speed restarted the pedal at
-- 6.66 to 6.85 m/s, not 7.05 to 7.17 (bike_physics_tests). On a
-- climb of PEDAL_CLIMB the pedal can no longer reach the top speed, so a bike
-- spun out there was carried up by speed it had before: A held from 6 m/s for
-- 60 s spun out on the flat and up to 1.75% (7.70 m/s), and not up 1.8%
-- (7.699). s.slowed is that step.
-- s={enabled,pedal,motor_speed,top_speed,resume_speed,seconds,slowed}, seconds
-- the step's length; previous is nil or a pedal_state().
local PEDAL_LEAST_COAST,PEDAL_EARLY_RESUME,PEDAL_CLIMB=2,.5,.018
function F.pedal_state() return {spun_out=false,coasted=0} end
function F.pedal_cadence(previous,s)
    local refused=table.freeze({valid=false,pedaling=false,spun_out=false})
    if previous~=nil and (type(previous)~="table" or type(previous.spun_out)~="boolean" or
        (previous.coasted~=nil and (not M.finite(previous.coasted) or previous.coasted<0))) then return refused,F.pedal_state() end
    if type(s)~="table" or type(s.enabled)~="boolean" or not M.finite(s.pedal) or s.pedal<0 or s.pedal>1 or
        not M.finite(s.motor_speed) or s.motor_speed<0 or s.motor_speed>1e6 or not M.finite(s.top_speed) or
        not M.finite(s.resume_speed) or s.resume_speed<0 or s.resume_speed>=s.top_speed or s.top_speed>50 or
        not M.finite(s.seconds) or s.seconds<0 or s.seconds>1 or (s.slowed~=nil and type(s.slowed)~="boolean") then
        return refused,F.pedal_state() end
    local was=previous~=nil and previous.spun_out
    -- A latch kept without its time, as one from before it was kept, counts as having coasted.
    local coasted=was and (previous.coasted or PEDAL_LEAST_COAST)+s.seconds or 0
    if was and s.slowed then coasted=math.max(coasted,PEDAL_LEAST_COAST) end
    local resume=coasted>=PEDAL_LEAST_COAST and s.resume_speed or s.resume_speed-PEDAL_EARLY_RESUME
    local armed=s.enabled and s.pedal>0 and s.motor_speed>=s.top_speed
    local spun=armed or (was and s.motor_speed>resume)
    if not was then coasted=0 end
    return table.freeze({valid=true,pedaling=s.enabled and s.pedal>0 and not spun,spun_out=spun}),{spun_out=spun,coasted=spun and coasted or 0}
end
function F.new(tuning)
    local out=setmetatable({tuning=F.tuning(tuning)},Controller) out:reset() return out
end
-- reset clears the pedal latch with the rest. invalidate_continuity and a
-- refused step keep it: it holds no derivative, and outside the band this
-- step's speed decides it alone. Whether the bike is in a manual is kept the
-- same way, so a hitch does not drop the front of a held manual, and so is
-- how long the rider's throw has been in use, whether the front has come up
-- since it left the ground, the ground the lift started from, and whether a
-- manual slowed to a walk with the stick still held. The nose manual's state
-- is kept the same way, and so is what the lean owes the speed.
function Controller:reset() self.last_hop_event=0 self.normals={{},{}} self.landing_impact={false,false} self.landing_bank={false,false} self.travel_direction=0 self.air={} self.steering={} self.pump=Pump.new() self.pump:reset() self.pedal_latch=F.pedal_state() self.brake_share=0 self.brake_squeeze=0 self.lean_credit=0 self.manual_engaged=false self.manual_throw_seconds=0 self.manual_risen=false self.manual_slowed=false self.manual_ground=nil self.manual_held_amount=0
    self.free_lift=false self.nose_throw_cap=nil
    self.nose_engaged=false self.nose_throw_seconds=0 self.nose_risen=false self.nose_slowed=false self.nose_ground=nil
    self.nose_catch_spent=0 self.nose_air_clock=-1 self.nose_air_target=0 self.nose_bars_on_path=false self.nose_held_amount=0
    self.skid_seconds=0 self.air_turn=no_flight() self.turn_landed=false self.turn_landed_steer=0 self.turn_landed_seconds=0 end
function Controller:invalidate_continuity()
    self.skid_seconds=0
    -- A missed command breaks one-step derivative and state-machine history.
    -- Accepted hop consumption and authored tuning remain authoritative. The
    -- last load stays: it holds no support, and the rear brake and rolling
    -- resistance read it, so a hitch must not free the rear wheel for a step.
    -- The air turn's authority builds up again, but what began its flight and
    -- whether the stick has turned it are not derivatives and stay: dropped, a
    -- hitch mid-turn would leave the bike turning with no rider to stop it.
    self.normals={{normal_load=self.normals[1].normal_load},{normal_load=self.normals[2].normal_load}}
    self.landing_impact={false,false} self.landing_bank={false,false} self.travel_direction=0 self.air={} self.steering={} self.manual_held_amount=0 self.nose_held_amount=0
    self.pump=Pump.new() self.pump:reset()
    local flight=valid_flight(self.air_turn) and M.copy(self.air_turn) or no_flight() flight.seconds=0 flight.lift_up=nil self.air_turn=flight
end
function Controller:clone()
    -- Tuning is fixed when the controller is made and nothing writes to it, so
    -- a clone shares it; every other field is copied as before. Two clones a
    -- step each copied the whole tuning table (S1 profile).
    local out={} for k,x in self do out[k]=k=="tuning" and x or M.copy(x) end
    setmetatable(out,Controller) setmetatable(out.pump,getmetatable(self.pump)) return out
end
function Controller:consumed_hop_event_id() return self.last_hop_event end
local CONTROL_NUMBERS=table.freeze({"pedal","brake","steer","manual","manual_held_amount","nose_manual","nose_manual_held_amount","air_yaw","hop_strength","ground_pump"})
local CONTROL_FLAGS=table.freeze({"enabled","hop_give_back","recovery_step_verified","rotation_reserved","contact_rotation_reserved","trick_rotation","crash","air_turn_released","pump_operator_available","pump_inhibited",
        "contact_compliance_available","landing_contact_compliance_selected","manual_held","nose_manual_held","manual_unassisted"})
-- Tilt the same pop by at most 10.5 degrees, about 0.65 m/s across at full pressure.
-- The bike's local +X is left (bike_geometry.lua), so forward cross up points right.
-- Count any speed already going that way against the requested lateral speed.
local SIDE_FLOOR,SIDE_SINE=math.cos(math.rad(8)),math.sin(math.rad(10.5))
local function side_pop(body,forward,up,front,rear,samples,side,speed)
    if not front or not rear or M.dot(front,up)<SIDE_FLOOR or M.dot(rear,up)<SIDE_FLOOR
        or M.dot(front,rear)<SIDE_FLOOR or M.length(samples[1].contact.surface_velocity)>1e-4
        or M.length(samples[2].contact.surface_velocity)>1e-4
        or math.abs(M.dot(body.linear_velocity,front))>.4 or math.abs(M.dot(body.linear_velocity,rear))>.4 then return nil end
    local right=M.unit(M.cross(forward,up))
    if not right or speed<=0 then return nil end
    local sign=math.sign(side)
    local fraction=SIDE_SINE*math.abs(side)-math.max(0,sign*M.dot(body.linear_velocity,right))/speed
    if fraction<=0 then return nil end
    return M.add(M.mul(up,math.sqrt(1-fraction^2)),M.mul(right,sign*fraction))
end
-- A bump can briefly tilt a single contact. Only use the cross slope
-- shared with the lift surface in the same direction, blending from
-- about 8 to 14 degrees.
local function manual_bank(up,forward,ground,gravity_up)
    local bank=M.dot(M.cross(up,forward),gravity_up)
    local start=M.dot(M.cross(ground,forward),gravity_up)
    local shared=math.min(math.abs(bank),start*math.sign(bank))
    return math.clamp((shared-.14)/.10,0,1)
end
-- Both wheels need a throw to lift. With the assist off, give that throw once,
-- fading over the last .2 s. The longer lever to the front axle needs a
-- longer push. Afterward the stick places the rider's weight directly between
-- its two limits. Rate damping resists motion without correcting the angle.
-- At 4 m/s on the flat, about .565 of the band balances either wheel.
local FREE_LIFT,REAR_PULL_SECONDS=.5,.424
local function manual_drive(t,weight,d,v,rate,amount,age,nose,free,throw_trim,yaw,lean,cap)
    if free then
        local from=nose and -t.nose_hold_back or -t.manual_hold_forward
        local to=nose and t.nose_hold_forward or t.manual_hold_back
        -- Give the thumb room for small corrections around the flat-ground
        -- balance point. Keep the start of the lift and hard pushes unchanged.
        -- The curve depends only on pressure, so the rider can still tip over.
        local offset=amount-.565
        local width=offset<0 and .065 or .18
        local fine=math.max(0,1-(offset/width)^2)
        amount-=.8*offset*fine*fine
        local shift=weight*(from+(to-from)*amount)
        local duration=math.min(t.manual_pull_seconds,nose and .536 or REAR_PULL_SECONDS)
        if nose and age<duration then
            -- A drop can pitch the front down before the rider pushes. On the flat the
            -- centre of mass starts .516 m behind the contact and closes the gap
            -- roughly with time squared. Fade sooner only when already ahead of that
            -- lift. With a 5 cm step, the full push threw the rider over the bars.
            local ahead=math.max(0,.505-d-1.82*age*age)
            duration-=math.min(.145,ahead*1.8)
        end
        -- A change of surface must not wind the throw back up. Limit the remaining
        -- effort before stick scaling, leaving weight corrections to the rider.
        local remaining=math.clamp((duration-age)/.2,0,cap or 1)
        local push=remaining*math.min(1,amount/FREE_LIFT)
        local couple=shift+(t.manual_pull-shift)*push-500*(1-.68*push)*rate
        couple-=t.manual_pull*push*throw_trim
        -- A carve as the rear lifts adds pitch in either direction. Ease just the initial
        -- throw by up to 6% at the standard carve rate. Fade it out by nine degrees of lean
        -- so an established corner keeps its lift. No pitch target during the hold.
        if nose and push>0 then
            local turn=math.min(math.abs(yaw)/defaults.nose_carve_rate,1)
            couple-=t.manual_pull*push*.06*turn*turn*math.max(0,1-math.abs(lean)/.16)
        end
        return math.min(couple,weight*to+(t.manual_pull-weight*to)*push),0,0,remaining
    end
    local low,high=nose and t.nose_low or t.manual_low,nose and t.nose_high or t.manual_high
    local target=low+(high-low)*amount
    local reach=math.sqrt(d*d+v*v)
    local delta=math.acos(math.clamp(target/reach,-1,1))-math.atan2(v,d)
    local want=math.clamp(t.manual_gain*delta,-t.manual_rate,t.manual_rate)
    return weight*d+t.manual_damping*(want-rate),target,delta
end
function Controller:_impl(h,measured,wheels,samples,c,recovery_mask)
    local out=result() local t=self.tuning
    local prior_normals,prior_direction,air,prior_steering,pump=M.copy(self.normals),self.travel_direction,M.copy(self.air),M.copy(self.steering),M.copy(self.pump)
    setmetatable(pump,getmetatable(self.pump)) local prior_latch=M.copy(self.pedal_latch)
    local prior_impact=M.copy(self.landing_impact)
    local prior_bank=type(self.landing_bank)=="table" and M.copy(self.landing_bank) or {false,false}
    local prior_load={prior_normals[1].normal_load or 0,prior_normals[2].normal_load or 0}
    local prior_brake_share,prior_squeeze=self.brake_share,self.brake_squeeze
    local prior_manual=self.manual_engaged==true
    local prior_throw=M.finite(self.manual_throw_seconds) and math.max(0,self.manual_throw_seconds) or 0
    local prior_risen=self.manual_risen==true
    local prior_credit=M.finite(self.lean_credit) and math.max(0,self.lean_credit) or 0
    local credit=0
    local prior_slowed=self.manual_slowed==true
    local prior_ground=M.unit(self.manual_ground)
    local prior_manual_held_amount=M.finite(self.manual_held_amount) and self.manual_held_amount>0 and self.manual_held_amount<=1 and self.manual_held_amount or 0
    local prior_nose=self.nose_engaged==true
    local prior_nose_throw=M.finite(self.nose_throw_seconds) and math.max(0,self.nose_throw_seconds) or 0
    local prior_nose_risen=self.nose_risen==true
    local prior_bars_on_path=self.nose_bars_on_path==true
    local prior_nose_slowed=self.nose_slowed==true
    local prior_nose_ground=M.unit(self.nose_ground)
    local prior_nose_catch=M.finite(self.nose_catch_spent) and math.max(0,self.nose_catch_spent) or 0
    local prior_nose_air=M.finite(self.nose_air_clock) and self.nose_air_clock or -1
    local prior_nose_air_target=M.finite(self.nose_air_target) and self.nose_air_target or 0
    local prior_nose_held_amount=M.finite(self.nose_held_amount) and self.nose_held_amount>0 and self.nose_held_amount<=1 and self.nose_held_amount or 0
    self.manual_held_amount=0 self.nose_held_amount=0
    local skid=M.finite(self.skid_seconds) and math.clamp(self.skid_seconds,0,SKID_MAX) or 0
    local skid_launch=false
    self.skid_seconds=0
    local prior_turn=valid_flight(self.air_turn) and M.copy(self.air_turn) or no_flight()
    -- The ground the wheels were on last step, for a flight that begins this step (falling_ground).
    local left_ground=prior_normals
    self.normals={{},{}} self.landing_impact={false,false} self.landing_bank={false,false} self.travel_direction=0 self.air={} self.steering={} self.pump:reset()
    if not M.finite(h) or math.abs(h-F.native_seconds)>1e-8 then out.issue="unsupported_step" return out end
    if not tuning_valid(t) or not M.valid_body(measured) or not M.vec(measured.linear_velocity,50) or not M.vec(measured.angular_velocity,40) or
        not M.valid_wheel(wheels[1]) or not M.valid_wheel(wheels[2]) then return out end
    for _,name in CONTROL_NUMBERS do if not M.finite(c[name]) then return out end end
    for _,name in CONTROL_FLAGS do if type(c[name])~="boolean" then return out end end
    if c.nose_manual_held_amount<0 or c.nose_manual_held_amount>1 then out.issue="invalid_held_nose_amount" return out end
    if c.manual_held_amount<0 or c.manual_held_amount>1 then out.issue="invalid_held_manual_amount" return out end
    if not M.finite(c.hop_event_id) or c.hop_event_id<0 or c.hop_event_id%1~=0 or c.hop_event_id>9007199254740991 then return out end
    if c.hop_kind~="legacy" and c.hop_kind~="none" and c.hop_kind~="quick" and c.hop_kind~="flick" then
        out.issue="invalid_hop_kind" return out
    end
    if c.hop_kind=="none" and c.hop_event_id>0 then out.issue="invalid_hop_kind" return out end
    if not M.finite(c.hop_side) or math.abs(c.hop_side)>1 or c.hop_side~=0 and
        (c.hop_kind~="quick" or c.hop_event_id==0 or c.hop_give_back) then out.issue="invalid_hop_side" return out end
    if c.contact_compliance_available~=c.landing_contact_compliance_selected then out.issue="unsupported_policy" return out end
    local reverse_exit,steep_exit=0,0
    local landing_selected=c.contact_compliance_available and c.landing_contact_compliance_selected
    if landing_selected and not (t.recovery_fraction>0 and t.recovery_fraction<1) then out.issue="unsupported_policy" return out end
    local q=M.normalized(measured.orientation)
    local gravity_up=M.unit(M.mul(t.gravity,-1)) if not gravity_up then return out end
    local body_up,body_forward,body_left=M.turn(q,{0,1,0}),M.turn(q,{0,0,1}),M.turn(q,{1,0,0})
    local steer=c.enabled and math.clamp(c.steer,-1,1) or 0
    -- While the air turn has the bike, a wheel it has swung round behind it over the ground the bike is leaving gets
    -- no approach brake (below): on a level bike, the wheel behind its middle the way it is going, over ground a step
    -- (AIR_TURN_EDGE) above the other wheel's or with the other wheel's ray clear. The rays look straight down and do
    -- not see the edge between the wheels, and the brake, there for a landing, held the trailing front wheel of a 180
    -- off a 1.5 m ledge at 2 m/s up over its top for six steps as it came round: the bike pitched over to 66 degrees
    -- and fell, where with no stick the back wheel crosses the edge in a step.
    local function leaving_edge(i,s)
        if not (prior_turn.flying and prior_turn.active) or math.abs(M.dot(body_forward,gravity_up))>=.2 or not M.vec(s.wheel_center)
            or not M.vec(s.contact.point) then return false end
        local going=M.sub(measured.linear_velocity,M.mul(gravity_up,M.dot(measured.linear_velocity,gravity_up)))
        if M.dot(M.sub(s.wheel_center,measured.center_of_mass),going)>=0 then return false end
        local o=samples[3-i]
        return type(o)~="table" or type(o.contact)~="table" or o.contact.status~="hit" or not M.vec(o.contact.point)
            or M.dot(M.sub(s.contact.point,o.contact.point),gravity_up)>AIR_TURN_EDGE
    end
    -- Nor does the wheel that leads the way the bike is going once the centre of mass is past it and it falls onto
    -- its ground faster than PAST_CLOSING: the bike is already tipping over that wheel, and braked before it touches
    -- it tips further. Popped 0.05 s before the edge of a 1.5 m ledge at 1.8 m/s, 0.15 at 2 or 0.17 at 2.2, full lock
    -- went over at 120 degrees; unbraked it lands leaning 67.6, 62.8 and 72.6. Popped every hundredth of a second
    -- from 0.04 to 0.22 s early there at 1.7 to 2.4 m/s, a 180 fell on 47 of the 285 that ride with no stick, and on
    -- 19 unbraked; with no stick 124 fell, and 64. A ledge drop closes at 2 to 5 m/s; a wheel coming down on a
    -- kicker's face closes slower (0.93 in the ride traced), and unbraked there too, full lock without a hop off a 35
    -- degree, 0.3 m kicker at 7.5 m/s fell on 2 rides more. While the air turn has the bike, the same goes for the
    -- wheel that trails once it is ahead of the centre of mass: the bike is pitched up past it and tipping back over
    -- it. The turn levels the bike's sides (below), and off a 25 degree, 0.5 m kicker at 6 m/s, 0.8 of the stick from
    -- 0.2 s before a pop 0.05 s before the lip and let go 8 steps after it came down 42 degrees nose up, the back
    -- wheel about 0.12 m ahead of the centre of mass. Braked from the approach's 0.65 m, the nose rose to 57 degrees
    -- by the touch and the bike went over backwards, where with no stick it rides on; unbraked it touches at 43 and
    -- comes down onto both wheels. In every flight, the 0.9 and full stick carved into a 25 degree, 0.5 m kicker at
    -- 7.5 m/s from 0.4 s before the pop, which the turn does not arm for, landed unbraked and went over; braked they
    -- ride on.
    local function past_wheel(i,s)
        if not M.vec(s.contact.point) or not M.vec(s.contact.surface_velocity,50) then return false end
        local going=M.sub(measured.linear_velocity,M.mul(gravity_up,M.dot(measured.linear_velocity,gravity_up)))
        if M.length(going)<.3 then return false end
        local closing=-M.dot(M.sub(M.point_velocity(measured,s.contact.point),s.contact.surface_velocity),gravity_up)
        local past=M.dot(M.sub(measured.center_of_mass,s.contact.point),going)
        if (i==1)~=(M.dot(body_forward,going)>0) then
            if not (prior_turn.flying and prior_turn.active) then return false end
            past=-past
        end
        return closing>PAST_CLOSING and past>0
    end
    local contacts,next_normals={},{{},{}} local support_sum,surface_sum={0,0,0},{0,0,0} local surface_count=0
    local hop_normals={}
    for i=1,2 do
        local s=samples[i] if type(s)~="table" or type(s.contact)~="table" then return out end
        contacts[i]=M.copy(s.contact) local contact=contacts[i]
        -- Only this step's selected law may create solver policy fields.
        contact.normal_only,contact.normal_softness,contact.normal_floor_delta,contact.normal_deflection_limit,contact.normal_roll_free=nil,nil,nil,nil,nil
        contact.crouch=nil
        if contact.status=="unavailable" then out.issue="unavailable_contact" return out end
        if contact.status~="hit" and contact.status~="clear" then return out end
        if contact.status=="hit" then
            local basis=M.basis(contact.normal,contact.forward)
            if not M.finite(s.separation) or not basis or not M.vec(contact.point) or not M.vec(contact.surface_velocity,50) then return out end
            contact.normal=basis.normal contact.forward=basis.forward
            if s.separation < -t.maximum_penetration then out.issue="penetration_limit" return out end
            -- Recovery policy is separate from loaded-support history. An
            -- opening wheel can lose eligibility before its penetration recovers.
            -- Keep the admitted envelope until back inside 15 mm or clear;
            -- this state never claims ground or a positive normal load.
            local closing=-M.dot(M.sub(M.point_velocity(measured,contact.point),contact.surface_velocity),basis.normal)
            local prior=prior_normals[i]
            local supported=prior.valid and prior.normal_load>0
            local recovering=prior_impact[i] and s.separation < -landing.maximum_deflection
            -- A wheel in the air may land on anything up to a 60 degree bank. Acquiring load cannot narrow
            -- that envelope while its impact is still recovering: on a steep bank that removed the cushion
            -- on the next step. Wheel-balance manoeuvres keep their own contact law; retaining the cushion
            -- under a manual's rear wheel changed its bump response. Ordinary rolling keeps the rigid law
            -- above 18 degrees for a ramp's foot, and so does an impact that began inside that rolling envelope:
            -- only one a wheel took from the air on the steeper bank itself is retained (landing_bank). Retained
            -- whatever began it, a bike rolling into a 2 m quarter pipe kept the cushion a bump at the foot of the
            -- transition gave it all the way up the curve: at 6.5 and 7.5 m/s it left the wall as it entered the
            -- transition and went over, and at 4 m/s it came off the wall where a hop was to pop. Nor is it retained
            -- for a wheel going up the bank faster than BANK_CLIMB: that is a bike riding up a face to its lip, not
            -- one coming down onto a bank. Hopped a tenth of a second before the lip of a 40 degree, 0.5 m kicker at
            -- 7 m/s with no stick, the front wheel met the face from the hop rising at 3 m/s and kept the cushion
            -- for five steps more, sinking 5 cm into the face: the bike left the lip pitched up, reached 66 degrees
            -- in the air and went over on landing, where with the cushion for the first step only it reaches 20
            -- and rides on. So did every such hop off 35 and 40 degree, 0.5 m kickers at 5 to 7.5 m/s.
            local banked=M.dot(basis.normal,gravity_up)<landing.floor_cosine
            local along_bank=M.sub(M.point_velocity(measured,contact.point),contact.surface_velocity)
            along_bank=M.sub(along_bank,M.mul(basis.normal,M.dot(along_bank,basis.normal)))
            local climbing=banked and M.dot(along_bank,gravity_up)>BANK_CLIMB
            local retaining_impact=prior_impact[i] and prior_bank[i]==true and not climbing and not prior_manual and not prior_nose and c.manual==0 and c.nose_manual==0
            local floor_plane=landing_selected and c.enabled
                and M.dot(basis.normal,gravity_up)>=(supported and not retaining_impact and landing.floor_cosine or .5)
                and M.length(contact.surface_velocity)<=landing.stationary_speed
            local landing_plane=floor_plane
                and (not supported or recovering or prior_impact[i] and closing>t.recovery_speed_limit)
            -- A distant approach ray does not arm impact recovery. Start only
            -- inside the existing contact band, not at the rear floor far below.
            -- The rear tyre can be fully loaded on a bank and still
            -- strike the street hard on the next step. Give that change
            -- of plane the same force budget as the first landing.
            if floor_plane and supported and i==2 and closing>2 and s.separation<-.01
                and M.dot(prior.normal,gravity_up)>.75 and M.dot(prior.normal,gravity_up)<landing.floor_cosine
                and M.dot(prior.normal,body_forward)<.2 and M.dot(basis.normal,gravity_up)>.985
                and M.dot(body_forward,gravity_up)>.25 and M.dot(measured.linear_velocity,body_forward)<-3
                and prior_normals[1].valid and prior_load[1]>0 and M.dot(prior.normal,prior_normals[1].normal)>.995
                and c.hop_strength==0 and not c.crash and not prior_turn.flying and not c.trick_rotation
                and not prior_manual and not prior_nose and c.manual==0 and c.nose_manual==0
                and not c.manual_held and not c.nose_manual_held and c.brake==0 and not c.rotation_reserved then
                landing_plane=true
            end
            local impact=landing_plane and s.separation<=landing.contact_gap and closing>t.recovery_speed_limit
            local impact_envelope=landing_plane and (impact or recovering)
            -- Loaded rolling already admitted this compression envelope. Keep
            -- it through an opening zero-load step until the measured tyre is
            -- back inside the landing band or clear. This carries deflection
            -- policy only; current support still requires fresh evidence.
            local carry_envelope=floor_plane and supported and s.separation < -landing.maximum_deflection
            self.landing_impact[i]=(impact_envelope or carry_envelope)==true
            self.landing_bank[i]=self.landing_impact[i] and banked and not climbing and (not supported or prior_bank[i]==true)
            -- The rider's legs take the first hard steps of a touchdown, which one rigid body cannot show. Levered
            -- at the tyre, they would throw a leaned bike over.
            if impact_envelope then out.landing_recovery_mask=bit32.bor(out.landing_recovery_mask,2^(i-1)) contact.normal_roll_free=true end
            -- Late one-wheel impacts cannot stop within 15 mm in one packet.
            -- Use softer finite compliance inside the unchanged gross-penetration
            -- bound; the packet's force/torque limits still decide admission.
            -- A wheel already past its band (over a ledge edge, deep in a landing) works back from where it is:
            -- refusing the step would leave the bike with no support at all and tip it over.
            local deflection_limit=(impact_envelope or supported) and t.maximum_penetration or landing.maximum_deflection
            if s.separation < -deflection_limit then deflection_limit=math.min(-s.separation,t.maximum_penetration) end
            if floor_plane then contact.normal_deflection_limit=deflection_limit end
            -- A gravity ray hits downslope from the tyre's normal projection.
            -- The gap is measured at the hub, so its normal Jacobian must use
            -- this projection in both approach and contact. Switching back to
            -- the ray hit at 5 mm changes the lever on the same measured plane.
            -- Keep that lever on the loaded rear wheel in a manual across
            -- a bank. Changing to a gravity hit above 18 degrees threw
            -- the rider back on a downhill turn. Keep rigid loading.
            local rear_bank=landing_selected and c.enabled and i==2 and (prior_manual or c.manual>0)
                and supported and banked and M.dot(basis.normal,gravity_up)>=.5 and M.length(contact.surface_velocity)<=landing.stationary_speed
                and math.abs(M.dot(basis.lateral,gravity_up))>math.abs(M.dot(basis.forward,gravity_up))
            -- A hard hit at the foot of a steep ramp can put the gravity ray behind
            -- the rider's pitch axis. Use the tyre's normal projection when both
            -- the impact and the climb are fast. Keep the rigid rolling load.
            local front_ramp=landing_selected and c.enabled and i==1 and supported and banked and climbing
                and c.hop_strength==0 and prior_turn.pop<0 and not prior_turn.flying
                and closing>landing.soften_speed and M.dot(along_bank,gravity_up)>landing.soften_speed
                and M.dot(basis.normal,gravity_up)>=.5 and M.length(contact.surface_velocity)<=landing.stationary_speed
                and M.dot(basis.forward,gravity_up)>math.abs(M.dot(basis.lateral,gravity_up))
                and M.vec(s.wheel_center) and M.dot(M.cross(M.sub(contact.point,measured.center_of_mass),basis.normal),body_left)>0
                and not prior_manual and not prior_nose and c.manual==0 and c.nose_manual==0
            local exact_floor_geometry=(floor_plane or rear_bank or front_ramp) and s.separation<=landing.approach_gap
                and (s.wheel_center~=nil or s.wheel_radius~=nil)
            if exact_floor_geometry then
                if s.forecast_geometry_unavailable~=nil and s.forecast_geometry_unavailable~=false then
                    return result("landing_geometry_unavailable")
                end
                if not M.vec(s.wheel_center) or not M.finite(s.wheel_radius)
                    or math.abs(s.wheel_radius-wheels[i].radius)>1e-8
                    or math.abs(M.dot(M.sub(s.wheel_center,contact.point),basis.normal)-s.wheel_radius-s.separation)>1e-6 then
                    return result("landing_geometry_unavailable")
                end
                contact.point=M.sub(s.wheel_center,M.mul(basis.normal,s.separation+s.wheel_radius))
            end
            -- Use the same stopping-distance target on both sides of the
            -- positive contact band. Switching to gap/h below 5 mm permits
            -- more descent at a smaller gap, despite identical geometry.
            local floor_descent
            if floor_plane and s.separation>0 and s.separation<=landing.approach_gap then
                local ah=landing.approach_acceleration*h
                floor_descent=math.sqrt(ah*ah+2*landing.approach_acceleration*s.separation)-ah
            end
            local approach=floor_plane and s.separation>landing.contact_gap and s.separation<=landing.approach_gap and not leaving_edge(i,s)
                and not past_wheel(i,s)
            if approach then
                -- Retain the legacy hit-only approach path. A folded sample
                -- without its forecast hub still cannot establish this geometry.
                if s.forecast_geometry_unavailable~=nil and s.forecast_geometry_unavailable~=false then
                    return result("landing_geometry_unavailable")
                end
                if not exact_floor_geometry then
                    local down=M.mul(gravity_up,-1) local dn=M.dot(down,basis.normal)
                    contact.point=M.sub(contact.point,M.mul(M.sub(down,M.mul(basis.normal,dn)),(s.separation+wheels[i].radius)/-dn))
                end
                -- For semi-implicit steps, v^2/(2*a)+v*h bounds the stopping
                -- distance. This leaves distance for a finite normal deceleration
                -- instead of demanding a full landing stop in one 60 Hz step.
                local allowed=floor_descent
                -- Rolling off a bank onto flat ground, slowing the lead
                -- tyre for an airborne landing can lift the trailing tyre
                -- before the first one touches. Let it reach the middle
                -- of the contact band in this step. Never count the
                -- approaching tyre as support.
                local other=prior_normals[3-i]
                local direction=i==1 and 1 or -1
                local trailing=samples[3-i]
                if supported and other.valid and other.normal_load>0 and not c.crash and not prior_turn.flying
                    and closing>allowed and closing<1.8 and s.separation<=closing*h+landing.contact_gap
                    and M.dot(prior.normal,gravity_up)<landing.floor_cosine
                    and M.dot(prior.normal,other.normal)>.995 and M.dot(basis.normal,gravity_up)>.985
                    and M.dot(body_forward,gravity_up)*direction<-.25 and M.dot(measured.linear_velocity,body_forward)*direction>0
                    and not prior_manual and not prior_nose and c.manual==0 and c.nose_manual==0 and c.hop_strength==0
                    and type(trailing)=="table" and type(trailing.contact)=="table"
                    and F.eligible_support(measured,trailing,landing.contact_gap,t.maximum_penetration)
                    and M.length(trailing.contact.surface_velocity)<=landing.stationary_speed then
                    allowed=math.max(allowed,(s.separation-.5*landing.contact_gap)/h)
                end
                -- Rolling backwards off the bank, the rear ray can
                -- reach the street a few steps before the tyre does.
                -- Slowing it here would lever the supported front wheel
                -- clear before the rear can take the load. Limit descent
                -- to the actual space left, even while braking.
                if i==2 and not prior_turn.flying and not c.crash and not c.trick_rotation
                    and not prior_manual and not prior_nose and c.manual==0 and c.nose_manual==0
                    and c.hop_strength==0 and not c.rotation_reserved
                    and not c.manual_held and not c.nose_manual_held and closing>allowed and closing<2.35
                    and M.dot(basis.normal,gravity_up)>.985 and M.dot(body_forward,gravity_up)>.25
                    and M.dot(measured.linear_velocity,body_forward)<0 and other.valid
                    and M.dot(other.normal,gravity_up)>=.8 and M.dot(other.normal,gravity_up)<.866
                    and M.dot(other.normal,body_forward)<.2
                    and F.eligible_support(measured,trailing,landing.contact_gap,t.maximum_penetration)
                    and M.dot(contacts[1].normal,other.normal)>.995
                    -- Keep the landing cushion for an actual step down.
                    and M.dot(M.sub(s.contact.point,trailing.contact.point),contacts[1].normal)>=-.03
                    and M.length(trailing.contact.surface_velocity)<=landing.stationary_speed then
                    allowed=math.max(allowed,math.min(closing,s.separation/h))
                end
                -- Preserve distant unilateral anticipation. Across the last
                -- contact band its impedance joins the tyre law continuously,
                -- rather than changing from rigid to soft in one delayed step.
                local band=math.max(t.contact_gap,2*landing.contact_gap)
                local blend=math.clamp((band-s.separation)/(band-landing.contact_gap),0,1)
                blend=blend*blend*(3-2*blend)
                contact.normal_softness=blend*floor_softness(h,measured,contact,basis,t.recovery_fraction)
                if contact.normal_softness>0 then
                    out.compliant_normal_mask=bit32.bor(out.compliant_normal_mask,2^(i-1))
                end
                contact.surface_velocity=M.sub(contact.surface_velocity,M.mul(basis.normal,allowed))
                contact.normal_only=true
                out.landing_approach_mask=bit32.bor(out.landing_approach_mask,2^(i-1))
            elseif s.separation>t.contact_gap then contact.status="clear"
            else
                local balance=basis.normal if s.balance_normal_available then balance=M.unit(s.balance_normal) if not balance or M.dot(balance,basis.normal)<=0 then return out end end
                surface_sum=M.add(surface_sum,contact.surface_velocity) surface_count+=1
                local actual=F.eligible_support(measured,s,.005,t.maximum_penetration)
                if actual then out.grounded=true hop_normals[i]=basis.normal end
                local continuation=not actual and bit32.band(recovery_mask,2^(i-1))~=0
                if not actual and not continuation and c.enabled and prior_normals[i].valid and prior_normals[i].normal_load>0 and s.separation<=.005 then
                    local relative=M.sub(M.point_velocity(measured,contact.point),contact.surface_velocity)
                    local opening,gravity_normal=M.dot(relative,basis.normal),M.dot(t.gravity,basis.normal)
                    local angle=math.atan2(M.length(M.cross(prior_normals[i].normal,basis.normal)),math.clamp(M.dot(prior_normals[i].normal,basis.normal),-1,1))
                    continuation=M.vec(relative) and opening>0 and gravity_normal<0 and opening+gravity_normal*h<=0 and angle<=t.curvature_step_limit
                end
                if actual or continuation then
                    next_normals[i]={valid=true,normal=basis.normal,normal_load=0,balance_normal=balance}
                    if continuation then out.balance_continuation_mask=bit32.bor(out.balance_continuation_mask,2^(i-1)) end
                end
                local bias=math.min(t.recovery_speed_limit,t.recovery_fraction*math.max(0,-s.separation)/h)
                -- At the foot of a bank the leading tyre compresses while
                -- the other wheel is still high. Ease its rebound until
                -- the frame pitches level, leaving the quiet sag alone.
                local direction=i==1 and 1 or -1
                local trailing=samples[3-i]
                local bank_damping
                if floor_plane and supported and s.separation< -.01 and not prior_turn.flying
                    and M.dot(basis.normal,gravity_up)>.985 and direction*M.dot(measured.linear_velocity,body_forward)>0
                    and c.hop_strength==0 and c.manual==0 and c.nose_manual==0
                    and not prior_manual and not prior_nose and not c.crash and not c.trick_rotation
                    and type(trailing)=="table" and type(trailing.contact)=="table"
                    and trailing.contact.status=="hit" and M.vec(trailing.contact.normal)
                    and M.vec(trailing.contact.surface_velocity) and M.length(trailing.contact.surface_velocity)<=landing.stationary_speed
                    and M.finite(trailing.separation) then
                    local reversing=i==2 and not c.manual_held and not c.nose_manual_held and c.brake==0 and not c.rotation_reserved
                    local deep=math.clamp((-s.separation-.01)/.01,0,1)
                    if trailing.separation<.20 and M.dot(trailing.contact.normal,gravity_up)<landing.floor_cosine then
                        local slope=math.clamp((-direction*M.dot(body_forward,gravity_up)-.10)/.15,0,1)
                        bias*=1-.3*slope*deep
                        -- Firm up the leading tyre only while rolling back onto the street.
                        if reversing and M.dot(trailing.contact.normal,gravity_up)>.75 and M.dot(trailing.contact.normal,body_forward)<.2 then
                            -- On a steep bank a slow exit still needs pitch
                            -- assistance. Reach the same limit at 6 m/s.
                            local up=M.dot(contacts[1].normal,gravity_up)
                            local steep=up>=.8 and math.clamp((.866-up)/.035,0,1) or 0
                            local slow=prior_squeeze<=h/BRAKE_RELEASE_SECONDS and steep or 0
                            if steep>0 then bank_damping=.3*slope*deep*steep end
                            -- On a hard hit let the rear spring take the load
                            -- before adding pitch. Otherwise both wheels lift.
                            local travel=math.clamp((.07+s.separation)/.03,0,1)
                            local start=3-2*slow*travel
                            reverse_exit=slope*deep*math.clamp((-M.dot(measured.linear_velocity,body_forward)-start)/(6-start),0,1)
                            steep_exit=math.clamp((0.9-M.dot(trailing.contact.normal,gravity_up))/0.04,0,1)
                        end
                    elseif reversing and prior.bank_damping and actual and closing<0 and prior.separation<s.separation
                        and trailing.separation>landing.contact_gap and M.dot(basis.normal,prior.normal)>.995
                        and M.dot(contacts[1].normal,basis.normal)>.995 then
                        -- The front ray can switch to pavement before the tyre touches.
                        -- Keep easing the rear rebound across that change of surface
                        -- while the loaded tyre decompresses. Pitch assistance ends above.
                        bank_damping=math.min(prior.bank_damping,.3*deep)
                        bias*=1-bank_damping
                    end
                end
                out.recovery_velocity[i]=bias
                if next_normals[i].valid then
                    local history=next_normals[i]
                    history.bank_damping=bank_damping
                    history.point=contact.point history.surface_velocity=M.copy(s.contact.surface_velocity) history.separation=s.separation history.recovery_velocity=bias
                    history.verified_plane=s.verified_plane history.recovery_seconds=actual and 0 or (prior_normals[i].recovery_seconds or 0)+h
                    history.recovery_seeded=c.recovery_step_verified and s.verified_plane and s.separation<0 and (actual or prior_normals[i].recovery_seeded)
                end
                local target=bias-(floor_descent or math.max(0,s.separation)/h)
                if floor_plane then
                    -- Supported rolling keeps its original gross envelope,
                    -- with the same finite impedance as touchdown/recovery.
                    contact.normal_softness=floor_softness(h,measured,contact,basis,t.recovery_fraction)
                    if i==2 then contact.normal_softness*=1-0.5*reverse_exit end
                    contact.normal_floor_delta=(-deflection_limit-s.separation)/h-target
                    out.compliant_normal_mask=bit32.bor(out.compliant_normal_mask,2^(i-1))
                end
                contact.surface_velocity=M.add(contact.surface_velocity,M.mul(basis.normal,target))
            end
        end
    end
    local previous_mask,support_mask=0,0
    for i=1,2 do if prior_normals[i].valid then previous_mask=bit32.bor(previous_mask,2^(i-1)) end if next_normals[i].valid then support_mask=bit32.bor(support_mask,2^(i-1)) end end
    local surface=surface_count>0 and M.mul(surface_sum,1/surface_count) or {0,0,0}
    local speed=M.dot(M.sub(measured.linear_velocity,surface),body_forward)
    local direction=math.abs(speed)>=.25 and (speed>0 and 1 or -1) or 0
    if direction~=0 and prior_direction~=0 and direction~=prior_direction then
        prior_normals={{},{}} for i=1,2 do if bit32.band(out.balance_continuation_mask,2^(i-1))~=0 then next_normals[i]={} end end
        out.balance_continuation_mask=0 support_mask=0 for i=1,2 do if next_normals[i].valid then support_mask=bit32.bor(support_mask,2^(i-1)) end end
    end
    if previous_mask~=support_mask then prior_normals={{},{}} end
    out.balance_support_mask=support_mask for _,s in next_normals do if s.valid then support_sum=M.add(support_sum,s.balance_normal) end end
    if support_mask~=0 and math.abs(speed)>=t.curvature_min_speed then
        local transport,count={0,0,0},0
        for i=1,2 do if next_normals[i].valid and prior_normals[i].valid then
            local axis=M.cross(prior_normals[i].balance_normal,next_normals[i].balance_normal) local sine=M.length(axis)
            local angle=math.atan2(sine,math.clamp(M.dot(prior_normals[i].balance_normal,next_normals[i].balance_normal),-1,1))
            if angle<=t.curvature_step_limit then local rate=sine>1e-10 and M.mul(axis,math.min(angle/h,t.curvature_rate_limit)/sine) or {0,0,0} transport=M.add(transport,rate) count+=1 end
        end end
        if count>0 then out.desired_support_angular_velocity=M.mul(transport,1/count) end
    end
    -- The bars' lock, which a walk widens to walk_lock and never narrows (see the tuning).
    local lock=t.steer_limit/(1+math.abs(speed)/t.steer_speed_scale)
    local stroll=math.clamp((t.walk_lock_end_speed-math.abs(speed))/(t.walk_lock_end_speed-t.walk_lock_full_speed),0,1)
    lock+=math.max(0,t.walk_lock-lock)*stroll*stroll*(3-2*stroll)
    -- While the air turn has the bike (flight.active below) the stick is the turn's, and the bars come back straight
    -- for the landing. Left steered as the stick asked, a bike landing on its back wheel nose up off a kicker had the
    -- ground law lean it into the corner its lifted bars pointed at, and it went over. A wheel touching down
    -- mid-flight steers again: held straight through those steps, full lock held up a 3 m quarter pipe at 5.5 m/s
    -- without a hop came back down onto the wall in short touches with nothing to steer it by, and it went over off
    -- 70, 80 and 90 degree tops, where now it rides down. In a hop the turn does not have, the bars stay where the
    -- stick has them: straightened in every hop, 0.9 of the stick carved into a 25 degree, 0.5 m kicker at 7.5 m/s
    -- from 0.4 s before the pop, too early for the turn to arm, landed 47 degrees round with the bars coming back to
    -- the stick and went over 57 steps later, where with the carve held through the air it rides on. After a turn
    -- that lands closely aligned after a substantial rotation, a held stick stays
    -- the turn's for up to TURN_LANDED_SECONDS until it moves or returns to centre.
    local prior_landed=self.turn_landed==true
    local taking=false
    if prior_turn.flying and prior_turn.armed and not c.crash and not c.air_turn_released and not c.trick_rotation then
        local stick=math.clamp(c.air_yaw,-1,1)
        if stick==0 and prior_turn.slow then stick=steer end
        taking=math.abs(stick)>t.air_turn_deadband
    end
    out.requested_front_steer_angle=((prior_turn.flying and (prior_turn.active or taking) and prior_turn.touch==0) or prior_landed) and 0
        or -steer*lock
    out.front_steer_angle=out.requested_front_steer_angle
    local axis=M.unit(M.turn(q,steering_axis)) if not axis then return out end
    local up=support_mask~=0 and M.unit(support_sum) or nil
    local forward=up and M.unit(M.sub(body_forward,M.mul(up,M.dot(body_forward,up)))) or nil
    local balance_frame=up~=nil and forward~=nil
    -- A manual starts on the rear wheel with the stick in its band, rolling at least manual_min_speed. It lasts
    -- while the front is up, so a release still has the law below to put a bike past its balance back down, and
    -- ends in the air, on the front wheel alone, or on both wheels with the stick let go. On both wheels it starts
    -- only from manual_start_speed and goes on down to manual_min_speed, and not with B held: with no throw while
    -- braking it cut the pedal and drew the rider shifted all the way back on a bike that stayed level. Its speed is
    -- the one along the surface. Along the pitched body it read cos(pitch) of the true speed, so a 28 degree manual
    -- came down at 1.13 m/s and, on both wheels still above manual_min_speed, was thrown up again.
    local manual_amount=c.enabled and math.clamp(c.manual,0,1) or 0
    local brake_wanted=c.enabled and math.clamp(c.brake,0,1) or 0
    local manual_speed=forward and M.dot(M.sub(measured.linear_velocity,surface),forward) or speed
    local rear_support,front_support=bit32.band(support_mask,2)~=0,bit32.band(support_mask,1)~=0
    -- A manual that slowed to a walk with the stick still in its band does not start again until the stick is let
    -- go. Up a 10 degree street grade with A held, the bike pedalled to manual_start_speed, lifted, fell below
    -- manual_min_speed in .4 s, put the front down and pedalled again: four lifts in 6 s, the cranks starting and
    -- stopping each time. A manual ended by B is not one: let go of B with the stick held, it lifts again. The
    -- stick is let go when it no longer holds a manual (manual_held), not on a step the manual is zero because no
    -- wheel was on the ground: up a grade with a 2 to 5 cm bump every 3 m, each such step let the bike lift
    -- again, 8 or 9 manuals in 20 s.
    local slowed=prior_slowed and (manual_amount>0 or c.enabled and c.manual_held)
    local free=c.manual_unassisted
    -- A manual started on one tyre uses the hold alone (its clock starts at
    -- manual_pull_seconds). Let the rider take the unused lift when the other
    -- tyre settles promptly. At 8 m/s over an 11 cm drop the bike could be level
    -- along the frame but leaning 12 degrees across it, so check the whole tilt.
    local settled=free and not self.free_lift and rear_support and front_support and balance_frame
        and manual_speed>=t.manual_start_speed and brake_wanted<=0 and M.dot(body_up,up)>.99
        and math.abs(M.dot(M.sub(measured.linear_velocity,surface),body_left))<1.8
    -- A thumb easing into the band might still be below lift strength at
    -- touchdown. End the one-tyre hold and let the ordinary start gate
    -- wait for the rest of the push without spending the unused lift.
    if settled and prior_manual and prior_throw>=t.manual_pull_seconds
        and prior_throw<=t.manual_pull_seconds+.12 then prior_manual,prior_throw=false,0 end
    -- Let a slow thumb reach the lift point before starting the throw. When
    -- the wheel comes back down, wait for release before giving another. A
    -- kerb can interrupt a lift even before the first tenth of a second.
    if free and prior_manual and (manual_amount>0 or c.enabled and c.manual_held)
        and (front_support and prior_throw>=.1 or self.free_lift and not rear_support) then slowed=true end
    local manual_engaged=false
    if rear_support and c.enabled and contacts[2].status=="hit" then
        if front_support then
            manual_engaged=manual_amount>0 and brake_wanted<=0 and
                (not free or not slowed and (prior_manual or manual_amount>=FREE_LIFT)) and
                (prior_manual and manual_speed>=t.manual_min_speed or not slowed and manual_speed>=t.manual_start_speed)
        else
            manual_engaged=prior_manual or not slowed and manual_amount>0 and manual_speed>=t.manual_min_speed
            if free and not prior_manual then prior_throw=t.manual_pull_seconds end
        end
    end
    -- Measured support can disappear before the accepted forecast's rear contact does. Keep only the target
    -- already adopted on that wheel, and only while its current geometry still proves actual support.
    local manual_intent_allowed=c.enabled and c.manual_held and manual_engaged and not slowed and not front_support
        and hop_normals[2]~=nil and c.nose_manual==0 and c.hop_strength==0 and brake_wanted<=0 and not c.rotation_reserved
    local retained_manual_amount=manual_intent_allowed and prior_manual and manual_amount==0 and c.manual_held_amount>0
        and c.manual_held_amount==prior_manual_held_amount and prior_manual_held_amount or 0
    local manual_target_amount=manual_amount>0 and manual_amount or retained_manual_amount
    local manual_wanted=manual_engaged and manual_target_amount>0 and manual_speed>=t.manual_min_speed
    -- It is set on the step such a manual ends on both wheels: up a grade or on the flat the front comes down under
    -- a walk, so that is where it ends. Set on the rear wheel alone as well, one kerb bevel row under it ({0,.35,
    -- -.94}) tilted the balance frame's forward nearly upright for its step, read 1.6 to 2.5 m/s as .53 to .84, and
    -- the manual it then dropped for that step never came back with the stick held.
    slowed=slowed or prior_manual and front_support and manual_amount>0 and brake_wanted<=0 and manual_speed<t.manual_min_speed
    local carving=manual_engaged and not front_support
    -- The rear tyre pushes along the surface's normal, so the balance is the centre of mass over the contact along
    -- that normal. Measured level instead, a bike rolling down a 15% ramp looped out and one going up 8% chattered
    -- at the bottom of the window; along the normal all of them hold the same manual against the surface.
    -- How far ahead it sits against the ground the lift started from as well: the surface under the rear wheel
    -- when the front last had support, held while the front is up. A bump's or a kicker's face met during the lift
    -- does not tilt it, and on a uniform grade it is the grade, so there the two offsets are the same.
    local manual_d,manual_v,manual_level,manual_ground=0,0,0,nil
    if manual_engaged then
        if not balance_frame then return out end
        local rel=M.sub(measured.center_of_mass,contacts[2].point)
        manual_d,manual_v=M.dot(rel,forward),M.dot(rel,up)
        manual_ground=not front_support and prior_ground or up
        local level=M.unit(M.sub(body_forward,M.mul(manual_ground,M.dot(body_forward,manual_ground))))
        manual_level=level and M.dot(rel,level) or manual_d
    end
    -- Whether the front has come up to the stick's offset since it left the ground: the throw above 17.9 degrees
    -- is the lift's only (see manual_pull).
    local risen=prior_risen and manual_engaged and not front_support
    -- Let go below the balance point, the ordinary spring sets the front down. Past it, the law brings the bike
    -- back toward the low target, under the same limits, so letting go is no save beyond what the rider can do.
    -- The step a hop pops, the rider pushes the bars forward as they spring, on either side of the balance, so the
    -- spring takes the pitch there too. With the law past the balance, a hop from just above it took a 156 N*m
    -- nudge and landed at 33 to 37 degrees on the back wheel, and one from just below took the spring's 900 and
    -- landed at 9.
    local popping=c.enabled and out.grounded and c.hop_event_id>self.last_hop_event and math.clamp(c.hop_strength,0,1)>0
    local manual_law=manual_engaged and (manual_wanted or manual_d<0 and not popping)
    -- A nose manual is the same on the front wheel: it starts there with the stick forward in its band, from
    -- manual_start_speed on both wheels and not with B held, lasts while the rear is up, and ends in the air, on the
    -- rear alone, or on both wheels with the stick let go. A manual on the rear wheel comes first. The walk latch is
    -- the manual's, on its own stick (nose_manual_held). Its offset is how far the centre of mass sits behind the
    -- front contact, along the surface under the front wheel and against the ground the lift started from.
    local nose_amount=c.enabled and math.clamp(c.nose_manual,0,1) or 0
    local nose_cap=self.nose_throw_cap
    if settled and prior_nose and prior_nose_throw>=t.manual_pull_seconds
        and prior_nose_throw<=t.manual_pull_seconds+.12 then prior_nose,prior_nose_throw,nose_cap=false,0,nil end
    local nose_slowed=prior_nose_slowed and (nose_amount>0 or c.enabled and c.nose_manual_held)
    if free and prior_nose and (nose_amount>0 or c.enabled and c.nose_manual_held)
        and (rear_support and prior_nose_throw>=.1 or self.free_lift and not front_support) then nose_slowed=true end
    local nose_engaged=false
    if not manual_engaged and front_support and c.enabled and contacts[1].status=="hit" then
        if rear_support then
            nose_engaged=nose_amount>0 and brake_wanted<=0 and
                (not free or not nose_slowed and (prior_nose or nose_amount>=FREE_LIFT)) and
                (prior_nose and manual_speed>=t.manual_min_speed or not nose_slowed and manual_speed>=t.manual_start_speed)
        else
            nose_engaged=prior_nose or not nose_slowed and nose_amount>0 and manual_speed>=t.manual_min_speed
            if free and not prior_nose then prior_nose_throw=t.manual_pull_seconds end
        end
    end
    -- Measured input can lose a wheel before the accepted command forecast does. Keep only an already admitted
    -- analog target on its current actual front contact; the held bit alone cannot choose a target or start one.
    local nose_intent_allowed=c.enabled and c.nose_manual_held and nose_engaged and not nose_slowed and not rear_support
        and hop_normals[1]~=nil and c.manual==0 and c.hop_strength==0 and brake_wanted<=0 and not c.rotation_reserved
    local retained_nose_amount=nose_intent_allowed and prior_nose and nose_amount==0 and c.nose_manual_held_amount>0
        and c.nose_manual_held_amount==prior_nose_held_amount and prior_nose_held_amount or 0
    local nose_target_amount=nose_amount>0 and nose_amount or retained_nose_amount
    local nose_wanted=nose_engaged and nose_target_amount>0 and brake_wanted<=0 and manual_speed>=t.manual_min_speed
    nose_slowed=nose_slowed or prior_nose and rear_support and nose_amount>0 and brake_wanted<=0 and manual_speed<t.manual_min_speed
    -- A bank can interrupt a free nose manual with the rear still up.
    -- Keep steering on the front contact until the rear comes down.
    -- The interrupted lift stays spent and the pitch spring sets it down.
    local nose_recovery=prior_steering.nose_recovery or 0
    local can_recover=free and c.enabled and not rear_support and not popping
        and not c.crash and not c.trick_rotation and not c.rotation_reserved and not prior_turn.active
    local recovering_nose=can_recover and not nose_engaged and nose_recovery>0 and front_support and balance_frame
        and manual_speed>=t.manual_min_speed and M.dot(body_forward,up)<-.1
    local nose_carving=nose_engaged and not rear_support or recovering_nose
    local nose_d,nose_v,nose_level,nose_ground=0,0,0,nil
    if nose_engaged then
        if not balance_frame then return out end
        local rel=M.sub(measured.center_of_mass,contacts[1].point)
        nose_d,nose_v=-M.dot(rel,forward),M.dot(rel,up)
        nose_ground=not rear_support and prior_nose_ground or up
        local level=M.unit(M.sub(body_forward,M.mul(nose_ground,M.dot(body_forward,nose_ground))))
        nose_level=level and -M.dot(rel,level) or nose_d
    elseif recovering_nose then
        nose_d=-M.dot(M.sub(measured.center_of_mass,contacts[1].point),forward)
    end
    local nose_risen=prior_nose_risen and nose_engaged and not rear_support
    -- Let go below the balance, the spring sets the rear down; past it the law brings the bike back to nose_low
    -- under the same limits, and the step a hop pops the spring takes the pitch, as for the manual.
    local nose_law=nose_engaged and (nose_wanted or nose_d<0 and not popping)
    local nose_throw=brake_wanted<=0 and (rear_support or prior_nose_throw<t.manual_pull_seconds)
    local nose_catch_left,nose_catching=prior_nose_catch<t.nose_catch_seconds,false
    local nose_air_aim=nil
    -- The throw is the rider's for manual_pull_seconds below the hold, and not while braking.
    local throw=brake_wanted<=0 and (front_support or prior_throw<t.manual_pull_seconds)
    -- This is a body-local joint angle, so its accepted history remains valid
    -- when support disappears. Slew the same joint through loss/reacquisition;
    -- support, balance and raw air-trick intent keep their independent gates.
    -- The slew keeps the rate of the lock before a walk widens it: at that lock's rate the joint never moves further in
    -- a step than it did.
    local steer_gain=t.steer_limit/(1+math.abs(speed)/t.steer_speed_scale) local steer_u=math.clamp(math.abs(speed)/30,0,1)
    local rate_delta=(5-3*steer_u*steer_u*(3-2*steer_u))*steer_gain*h
    -- On a bank the front wheel could turn in faster than the bike could
    -- lean and leave the ground. Near centre the lean per radian at the
    -- bars is speed squared over gravity times wheelbase. Keep the demand
    -- near 1.6 rad/s across the bank, without delaying a release.
    -- Riding fakie reverses yaw but the lean into a turn still depends on
    -- speed squared. Give the rider the same lead and tyre limits once both
    -- wheels are rolling. Keep that lead as the rider brakes.
    local fakie=speed< -1 and support_mask==3 and skid==0 and not prior_turn.flying and not prior_landed
        and out.landing_recovery_mask==0
        -- Start with the bars near centre. A stalled ramp rollback can
        -- already be at full lock before the wheels turn backwards.
        and (prior_steering.fakie or math.abs(prior_steering.angle or 0)<.06)
    local corner_speed=fakie and -speed or speed
    if balance_frame and corner_speed>1 and prior_steering.valid and out.requested_front_steer_angle~=0
        and support_mask==3 and not manual_engaged and not nose_engaged then
        local bank=M.dot(M.cross(up,forward),gravity_up)
        local slow=math.clamp((math.abs(bank)-.1)/.15,0,1)
        local bank_delta=1.6*M.length(t.gravity)*t.wheelbase*h/(speed*speed)
        -- Let the bars straighten sooner when turning back up the bank.
        if bank*steer<0 then bank_delta+=math.max(0,-bank*prior_steering.angle) end
        rate_delta+=slow*(math.min(rate_delta,bank_delta)-rate_delta)
    end
    if c.enabled and prior_steering.valid then
        -- The front tyre trails in reverse. On a bank, lingering
        -- steering after release pulled the bike across the slope.
        -- Let the bars return sooner, keeping the joint's rate limit.
        local response=6
        if prior_steering.bank_slide and speed< -1 and not manual_engaged and not nose_engaged
            and brake_wanted==0 and support_mask==3 and math.abs(steer)<.3
            and math.abs(out.requested_front_steer_angle)<math.abs(prior_steering.angle) then
            local release=math.clamp(-speed-1,0,1)*math.min(prior_steering.bank_slide/.25,1)
            response+=8*release*(1-math.abs(steer)/.3)
        end
        local joint_delta=math.clamp(response*h,0,1)*math.abs(out.requested_front_steer_angle-prior_steering.angle)
        local delta=math.min(rate_delta,joint_delta) out.front_steer_angle=math.clamp(out.requested_front_steer_angle,prior_steering.angle-delta,prior_steering.angle+delta)
    end
    -- When the front comes down under braking on a bank, turning the
    -- bars straight to the new lock can kick both tyres off the surface.
    -- Ease the bars towards centre for uphill lock only. Applying this
    -- downhill as well makes it harder to reverse a slow turn.
    local rear_bank=0
    if not free and manual_engaged and manual_speed>0 and hop_normals[2]
        and not popping and not c.crash and not c.trick_rotation
        and not c.rotation_reserved and M.length(samples[2].contact.surface_velocity)<.01 then
        rear_bank=manual_bank(up,forward,manual_ground,gravity_up)
    end
    local set_down=0
    if not free and brake_wanted>0 and balance_frame and not popping and not c.crash
        and not c.trick_rotation and not c.rotation_reserved and not nose_engaged then
        if carving then
            set_down=.12*rear_bank
        elseif front_support and M.length(samples[1].contact.surface_velocity)<.01
            and (not rear_support or M.length(samples[2].contact.surface_velocity)<.01) then
            set_down=math.max(0,(prior_steering.set_down or 0)-h)
        end
        if set_down>0 and steer*M.dot(M.cross(up,forward),gravity_up)<0 then
            local angle=out.front_steer_angle*(1-.4*math.min(set_down/.06,1))
            if prior_steering.valid then
                angle=math.clamp(angle,prior_steering.angle-2*rate_delta,prior_steering.angle+2*rate_delta)
            end
            out.front_steer_angle=angle
        end
    end
    local candidate_angle=out.front_steer_angle
    local brake_share=prior_brake_share+math.clamp(brake_wanted-prior_brake_share,-h/BRAKE_SQUEEZE_SECONDS,h/BRAKE_SQUEEZE_SECONDS)
    local front_heading=contacts[1].status=="hit" and not contacts[1].normal_only and contacts[1].forward or body_forward
    local function heading(angle)
        local front=balance_frame and M.basis(up,M.around(front_heading,axis,angle)) or nil if not front then return nil end
        local value=math.atan2(M.dot(up,M.cross(forward,front.forward)),math.clamp(M.dot(forward,front.forward),-1,1))
        return M.finite(value) and math.abs(value)<1.4 and value or nil
    end
    if balance_frame and M.dot(body_up,up)>.2 then
        local turn=heading(out.front_steer_angle) if turn==nil then return out end
        -- Across a bank, leaning uphill uses up the tyre's camber before the
        -- ordinary steering lock. Leave room for the contact to move. At 15
        -- degrees of bank the front used to lose and regain support every step.
        local limit=t.lean_limit
        if not manual_engaged and not nose_engaged and corner_speed>0 then
            local bank=math.asin(math.clamp(M.dot(M.cross(up,forward),gravity_up),-1,1))
            local uphill=bank*math.sign(turn)
            local room=math.min(limit,bank_lean_room(uphill))
            -- Keep the lock to catch a bike already falling the other way.
            local opposite=M.dot(body_left,gravity_up)*math.sign(turn)
            limit=room+(limit-room)*math.clamp((opposite-.04)/.12,0,1)
        end
        local maximum=math.atan2(M.length(t.gravity)*t.wheelbase*math.tan(limit)*(1-t.brake_lateral_cut*brake_share),speed*speed)
        if math.abs(turn)>maximum then
            local low,high=0,1 for _=1,40 do local middle=(low+high)*.5 local trial=heading(candidate_angle*middle) if trial==nil then return out end if math.abs(trial)<=maximum then low=middle else high=middle end end
            out.front_steer_angle=candidate_angle*low out.steering_limited=true turn=heading(out.front_steer_angle) if turn==nil then return out end
        end
        out.turning_lean_angle=math.atan(-speed*speed*math.tan(turn)/(M.length(t.gravity)*t.wheelbase))
    end
    -- The lifted front corners nothing: its row is normal only. The lean the bars asked for leaned the bike and
    -- yawed it the wrong way (+.48 rad/s at 29 degrees). In a manual the bars carve: a yaw rate the rider turns the
    -- bike through, and the lean that turn needs.
    if carving then
        out.manual_carve_rate=-steer*t.manual_carve_rate*math.clamp(math.abs(speed)/2,0,1)
        out.turning_lean_angle=math.atan(-speed*out.manual_carve_rate/M.length(t.gravity))
        -- Full uphill lean unloaded the only tyre for two steps on a
        -- 15 degree bank. Leave it room without slowing the requested turn.
        local bank=M.dot(M.cross(up,forward),gravity_up)
        local uphill=bank*math.sign(out.manual_carve_rate)
        -- Downhill, too much lean on the first pull can unload the tyre
        -- as the stick reverses. Keep the full yaw request either way.
        local room=uphill<0 and .24 or math.max(.1,.36-uphill)
        local blend=math.clamp(uphill<0 and (-uphill-.2)/.12 or uphill/.12,0,1)
        out.turning_lean_angle+=blend*(math.clamp(out.turning_lean_angle,-room,room)-out.turning_lean_angle)
        -- A reversal on a steep bank can lift the rear tyre too. Bound
        -- the change of lean across the slope, leaving flat turns alone.
        if prior_steering.carve then
            local step=h/math.max(.01,math.abs(bank))
            out.turning_lean_angle=math.clamp(out.turning_lean_angle,prior_steering.carve-step,prior_steering.carve+step)
        end
        -- The lifted front steers nothing, so the bars turn no further than the path the carve takes the front hub
        -- along, a wheelbase ahead of the rear contact, as a nose manual's keep to its own; the rider turns them there
        -- at no more than twice the stick's rate. Left at the stick's lock, a full-lock manual drew them .55 rad round
        -- at 1.6 m/s, .52 at 2 and .44 at 2.5, where the bike's own yaw takes the front along .20 to .22 rad: now .25.
        if balance_frame and M.dot(body_up,up)>.2 then
            local most=math.atan(math.abs(out.manual_carve_rate)*t.wheelbase/math.max(math.abs(speed),.5))
            local turn=heading(out.front_steer_angle)
            if turn and math.abs(turn)>most then
                local low,high=0,1
                for _=1,40 do local middle=(low+high)*.5 local trial=heading(out.front_steer_angle*middle) if trial==nil then return out end
                    if math.abs(trial)<=most then low=middle else high=middle end end
                local limited=out.front_steer_angle*low
                if prior_steering.valid then limited=math.clamp(limited,prior_steering.angle-2*rate_delta,prior_steering.angle+2*rate_delta) end
                out.front_steer_angle=limited out.steering_limited=true
            end
        end
    end
    -- Down on its back wheel alone with the nose up, no manual held and no turn of the rider's in the air, the lifted
    -- front corners nothing either, and the lean follows the yaw the bike has, as a nose manual's does. On the ground
    -- law below, 0.6 of the stick pushed 0.2 s before the pop off a 15 degree, 0.3 m kicker at 7 m/s and held past the
    -- landing came down on the back wheel 41 degrees nose up with the bars at 0.12 rad: the law asked 0.36 rad of lean
    -- for a corner the lifted front was not making, the roll yawed the bike the other way at 1.31 rad/s, and it tipped
    -- over to 83 degrees. Of 7448 light and part steers into hops, 147 fell that ride with no stick, and 6 now.
    -- Followed at any pitch, as the back wheel rolls off a lip as well, full lock without a hop off 30 and 40 degree
    -- kickers at 7.5 m/s fell on 4 rides more, and off kickers and ledges it turned up to 15 degrees less. It is for a
    -- bike rolling forward, and it waits while the front wheel is about to come down (LEAN_FRONT_SECONDS). Stalled on
    -- a 35 degree, 1.3 m kicker's face at 5 m/s with full lock, the bike rolls back down and reaches the flat on its
    -- back wheel; leaned for its yaw rolling backward, it turned 244.5 degrees and came off 55.6 off its line, where
    -- with no lean it turns 188.1 and comes off 6.5 off. The full stick carved into a 25 degree, 0.5 m kicker at
    -- 7.5 m/s from 0.4 s before the pop lands on its back wheel 47 degrees round; leaned as the front came down, it
    -- went over 55 steps later, and it rides on now.
    local front_soon=false
    do
        local f=samples[1] local n=f.contact.status=="hit" and M.unit(f.contact.normal)
        if n and M.finite(f.separation) and M.vec(f.contact.point) and M.vec(f.contact.surface_velocity,50) then
            local closing=-M.dot(M.sub(M.point_velocity(measured,f.contact.point),f.contact.surface_velocity),n)
            front_soon=closing>0 and f.separation<closing*LEAN_FRONT_SECONDS
        end
    end
    if rear_support and not front_support and not carving and not (prior_turn.flying and prior_turn.active)
        and M.dot(body_forward,up)>LEAN_NOSE_UP and manual_speed>0 and not front_soon then
        local yaw=M.dot(measured.angular_velocity,up)
        out.turning_lean_angle=math.clamp(math.atan(-manual_speed*yaw/M.length(t.gravity)),-t.lean_limit,t.lean_limit)
    end
    -- On its front wheel the rider swings the rear round it. The lean follows the yaw the bike has, and the bars
    -- turn no further than the contact's own path, nose_d ahead of the centre of mass.
    local nose_bank=0
    local cross_slope,fast_bank=0,0
    -- Front tyre grip turns the bike uphill as the rear unloads. Keep the
    -- correction through set-down so releasing the stick cannot kick it off
    -- the bank. In free balance use the faster carve sooner if steering
    -- from the lift. With centred bars it fades in at 7 to 7.5 m/s and
    -- with a hard turn at 4.5 to 5. Keep the blend until the rear lands
    -- so braking and a stick reversal cannot switch the lean response.
    local grip=prior_steering.nose_grip or math.clamp(2*(7.5-manual_speed)-math.min(5,11*math.abs(steer)),0,1)
    if nose_engaged and not popping and not c.crash and not c.rotation_reserved
        and not c.trick_rotation and M.length(samples[1].contact.surface_velocity)<.01 then
        cross_slope=manual_bank(up,forward,nose_ground,gravity_up)
        if free then
            fast_bank=cross_slope*(1-grip)
            cross_slope*=grip*(1-.25*math.abs(steer))
        end
        nose_bank=cross_slope
    end
    local bars_on_path=prior_bars_on_path and (nose_engaged or prior_nose_air>=0 and prior_nose_air<t.nose_air_seconds)
    if nose_carving then
        local full=math.min(t.nose_carve_rate*math.clamp(math.abs(speed)/2,0,1),t.nose_carve_lateral/math.max(math.abs(speed),.1))
        out.manual_carve_rate=-steer*full
        -- The lean follows that yaw either way, up to a quarter more than the carve at full lock. Following all of it,
        -- a yaw a bump gave asked for more lean, the leaned front tyre turned the bike harder, and at 5 to 7.6 m/s it
        -- spun round. Held between none and the carve the bars ask for, it could not follow the yaw once the stick was
        -- let go or eased: at 10 m/s down a hill the lean swung through upright to the other side and the bike fell. Up
        -- to the full-lock carve alone, the lean weaved there and grew to 52 degrees.
        local lean_yaw=math.clamp(M.dot(measured.angular_velocity,up),-1.25*full,1.25*full)
        out.turning_lean_angle=math.atan(-manual_speed*lean_yaw/M.length(t.gravity))
        -- While the rear is up, grip at the front wheel can start an
        -- uphill turn even with the bars pointed downhill. Counter more
        -- of it with the stick centred. Use the requested carve for lean
        -- so the bike does not lean into that unwanted turn and unload
        -- the tyre when the rider reverses the bars.
        if fast_bank>0 then
            -- At a moderate pace, releasing the uphill correction in a
            -- full turn lets the second half of a reversal carry the
            -- rider across the bank. Ease it only at higher speeds.
            local fade=math.clamp(manual_speed-6,0,1)
            nose_bank+=fast_bank*(.8-.45*math.abs(steer)*fade)
            local target=math.atan(-manual_speed*out.manual_carve_rate*.2/M.length(t.gravity))
            out.turning_lean_angle+=(target-out.turning_lean_angle)*fast_bank
        elseif free then
            -- A change of surface or a contact recovered after a gap
            -- may not have a bank shared with the start of the lift.
            local bank=M.dot(M.cross(up,forward),gravity_up)
            local uphill=bank*math.sign(lean_yaw)
            -- On a steep cross slope an uphill turn can unload the tyre at
            -- lower speeds. Other turns only need the trim once the rear is up.
            local excess=math.max(0,math.abs(bank)-.375)
            local lift=math.clamp(manual_speed-8,0,1)*math.clamp((t.nose_hold_forward-nose_d)/t.manual_pull_ramp,0,1)
            if nose_wanted then nose_bank=math.max(nose_bank,math.clamp(excess/.04,0,1)*lift) end
            if bank*out.manual_carve_rate<=0 then excess*=lift end
            local room=uphill<0 and .24 or math.max(.05,.1-excess)
            local blend=math.clamp((math.abs(bank)-.28)/.04,0,1)*math.clamp(manual_speed-8+30*excess,0,1)
            -- Let the rider follow more of the initial uphill yaw while the
            -- downhill turn takes hold, before the front tyre unloads.
            if uphill>0 and out.manual_carve_rate*lean_yaw<0 then
                blend*=1-.5*math.clamp((nose_d-t.nose_hold_forward)/t.manual_pull_ramp,0,1)
            end
            out.turning_lean_angle+=blend*(math.clamp(out.turning_lean_angle,-room,room)-out.turning_lean_angle)
        end
        if cross_slope>0 then
            -- Following unrequested yaw adds lean into the same turn.
            -- A third of the requested lateral acceleration keeps the tyre
            -- loaded through a reversal while letting the rider steer.
            local target=math.atan(-manual_speed*out.manual_carve_rate*.35/M.length(t.gravity))
            out.turning_lean_angle+=(target-out.turning_lean_angle)*cross_slope
        end
        -- A partial uphill turn needs less of the correction against
        -- uphill yaw. Leave centred and full-lock response unchanged.
        if free and nose_bank>0 and M.dot(M.cross(up,forward),gravity_up)*steer<0 then
            nose_bank*=1-1.2*math.abs(steer)*(1-math.abs(steer))
        end
        if balance_frame and M.dot(body_up,up)>.2 then
            local most=math.atan(math.abs(out.manual_carve_rate)*math.max(nose_d,0)/math.max(math.abs(speed),.5))
            local turn=heading(out.front_steer_angle)
            if turn and math.abs(turn)>most then
                local low,high=0,1
                for _=1,40 do local middle=(low+high)*.5 local trial=heading(out.front_steer_angle*middle) if trial==nil then return out end
                    if math.abs(trial)<=most then low=middle else high=middle end end
                -- The rider straightens the bars to that path as the rear comes up, at no more than twice the rate
                -- they turn to the stick. Cut to it in one step, a steered bike's bars snapped up to .18 rad (10
                -- degrees) as its rear lifted. At the stick's own rate they stayed past the path for six steps at 7 m/s:
                -- the yaw grew from 1.10 to 1.34 rad/s and the front tyre left the ground for a step. At twice it the
                -- yaw peaked at 1.16 and the tyre stayed down. Once the bars have reached the path they keep to it for
                -- the rest of the nose manual, the moment in the air off a bump included: slewed back to it on landing as
                -- well, they stayed past it for several steps, and full-lock carves over an 8 cm bump spun round.
                local limited=out.front_steer_angle*low
                if prior_steering.valid and not bars_on_path then
                    limited=math.clamp(limited,prior_steering.angle-2*rate_delta,prior_steering.angle+2*rate_delta)
                end
                bars_on_path=bars_on_path or limited==out.front_steer_angle*low
                out.front_steer_angle=limited out.steering_limited=true
            else bars_on_path=true end
        end
    end
    local wheel_axes={}
    for i=1,2 do
        if contacts[i].status=="hit" and not contacts[i].normal_only then
            if i==1 then contacts[i].forward=M.around(contacts[i].forward,axis,out.front_steer_angle) end
            local wheel_basis=M.basis(contacts[i].normal,contacts[i].forward) if not wheel_basis then return out end
            wheel_axes[i]=wheel_basis.lateral
        else
            -- Retain the zero-camber wheel model using body/joint policy only.
            -- This frame is not observed terrain and never becomes contact geometry.
            if i==1 then
                local wheel_basis=M.basis(body_up,M.around(body_forward,axis,out.front_steer_angle))
                if not wheel_basis then return out end
                wheel_axes[i]=wheel_basis.lateral
            else wheel_axes[i]=body_left end
        end
    end
    -- A tyre grips under its own section, not under the hub. A leaned wheel rolls onto its shoulder, which brings
    -- the side force in under the rider: with the point under the hub the balance spring held 273 N*m through a
    -- turn, and let go of it at every hop.
    for i=1,2 do local contact=contacts[i]
        if contact.status=="hit" and not contact.normal_only and samples[i].wheel_center then
            local n,sine=contact.normal,M.dot(contact.normal,body_left)
            local down=M.mul(M.sub(n,M.mul(body_left,sine)),-1/math.sqrt(math.max(1e-6,1-sine*sine)))
            local tangent=M.sub(down,M.mul(n,M.dot(down,n)))
            local lateral=M.cross(n,contact.forward)
            local want=(wheels[i].radius-t.tyre_section_radius)*M.dot(tangent,lateral)
            local have=M.dot(M.sub(contact.point,samples[i].wheel_center),lateral)
            contact.point=M.add(contact.point,M.mul(lateral,want-have))
        end
    end
    local motor_speed=math.max(0,speed,wheels[2].angular_speed*wheels[2].radius)
    local brake=prior_squeeze+math.clamp(brake_wanted-prior_squeeze,-h/BRAKE_RELEASE_SECONDS,h/BRAKE_SQUEEZE_SECONDS)
    local braking=brake>0 and (t.front_brake_torque>0 or t.rear_brake_torque>0)
    -- The brake takes priority over a held pedal. Feed the same decision to
    -- the motor, pump and drawn crank rather than driving against the brake.
    -- Keeping the existing latch still prevents a brake tap from resetting
    -- a spin-out while speed remains above the resume threshold. A manual
    -- coasts: the drive at the rear contact, about a metre under the centre of
    -- mass, lifts the nose by 170 to 300 N*m, more than the 156 N*m the rider
    -- can lean forward, so a pedalled manual loops out at once. The cranks then
    -- stay still with it, and the top-speed latch is left as it was. A nose
    -- manual coasts too: its driven rear wheel is in the air. Each of these, and
    -- a climb, ends the latch's least coast (pedal_cadence).
    local climbing=forward~=nil and -M.dot(t.gravity,forward)>PEDAL_CLIMB*M.length(t.gravity)
    local cadence,next_latch=F.pedal_cadence(prior_latch,{enabled=c.enabled,pedal=(braking or manual_engaged or nose_engaged) and 0 or math.clamp(c.pedal,0,1),motor_speed=motor_speed,
        top_speed=t.pedal_top_speed,resume_speed=t.pedal_resume_speed,seconds=h,slowed=braking or manual_engaged or nose_engaged or climbing})
    if not cadence.valid then return out end out.pedaling=cadence.pedaling
    local pedal_scale=math.clamp((t.pedal_cutoff-motor_speed)/(t.pedal_cutoff-t.pedal_fade_start),0,1)
    -- Torque times wheel speed is the rider's power; past rider_power the push falls as the bike goes faster.
    pedal_scale*=math.min(1,t.rider_power*wheels[2].radius/(t.pedal_torque*math.max(motor_speed,.01)))
    local pedal=cadence.pedaling and math.clamp(c.pedal,0,1)*pedal_scale or 0
    local pitch=c.enabled and math.clamp(c.nose_manual,0,1)-math.clamp(c.manual,0,1) or 0
    local assist={0,0,0} local world_up=M.unit(M.mul(t.gravity,-1)) if not world_up then return out end
    local turn_seconds,turn_active,flight=0,false,nil
    local corner,roll_recovery=0,nil
    -- Let the timer survive two missed ground reports. Steering, a fresh
    -- hop or another trick always ends it, including between contacts.
    local bank_brake,bank_gain=0,prior_steering.bank_gain or 0
    local bank_fakie=prior_steering.bank_fakie
    local bank_rise=prior_steering.bank_rise
    -- Across a bank a quarter turn puts one tyre much higher than the
    -- other. The high tyre can take a lateral impulse one step before
    -- it qualifies as support. Start the slide on that contact, without
    -- granting any balance torque until there is real support.
    local grade_brake=0
    local bank_slide,slide_grip=0,1
    if c.enabled and not popping and not c.crash and not c.air_turn_released
        and not c.trick_rotation and not c.rotation_reserved and not manual_engaged and not nose_engaged
        and not c.manual_held and not c.nose_manual_held
        -- The bars still steer during a sideways touchdown. Base the
        -- slide on actual slip and rotation, even with the stick held.
        and (prior_steering.bank_slide or prior_turn.flying and prior_turn.active
            and prior_turn.settled and prior_turn.dropped and not prior_turn.wall and prior_turn.plane
            and M.dot(measured.center_of_mass,prior_turn.plane)<prior_turn.height-1.5) then
        bank_slide=math.max(0,(prior_steering.bank_slide or 0)-h)
        for i=1,2 do
            local tyre=contacts[i]
            if tyre.status=="hit" and not tyre.normal_only then
                if M.length(samples[i].contact.surface_velocity)>landing.stationary_speed then
                    bank_slide,slide_grip=0,1
                    break
                end
                -- Measure the slide of the frame first. Steering by
                -- itself must not start or extend the slide.
                local side=M.unit(M.cross(tyre.normal,body_forward))
                local slip=side and math.abs(M.dot(measured.linear_velocity,side)) or 0
                -- Look for a broadside landing. Facing uphill the bike
                -- can turn further before it starts rolling backwards.
                local rise=M.dot(tyre.forward,world_up)
                local along=prior_turn.heading and M.dot(body_forward,prior_turn.heading)
                local across=along and along<.5 and along>(rise>0 and -.6 or -.34)
                if not prior_steering.bank_slide and M.dot(tyre.normal,world_up)>=.8
                    and (across or math.abs(steer)<=t.air_turn_deadband and c.air_yaw==0)
                    and math.abs(rise)>.2
                    and slip>1.3 and math.abs(speed)<slip*.8 then
                    bank_slide=1.55
                end
                -- Avoid a sudden return of grip while sliding backwards.
                if bank_slide>0 and not braking and manual_speed< -2 then
                    local lateral=math.clamp((slip-.5)/.75,0,1)
                    bank_slide=math.max(bank_slide,.25*math.min(1,(-manual_speed-2)/1.5*lateral))
                end
                -- In reverse, the frame can stop sliding before the
                -- steered front tyre does. Match the return of grip to
                -- the sideways speed at its contact patch.
                if i==1 and bank_slide>0 and manual_speed< -1 and not braking and steer~=0 then
                    local across=M.unit(M.cross(tyre.normal,tyre.forward))
                    if across then
                        local velocity=M.sub(M.point_velocity(measured,tyre.point),tyre.surface_velocity)
                        local scrub=math.abs(M.dot(velocity,across))
                        local gain=math.clamp(-manual_speed-1,0,1)*math.clamp(math.abs(steer)/.4,0,1)
                        -- Bound the contribution so full lock still has grip.
                        slip+=gain*math.clamp(scrub-slip,0,.4)
                    end
                end
                -- Restore full grip as the slide slows. A single tyre
                -- cannot take as much side load as a pair.
                if bank_slide>0 and slip>.25 then
                    local gain=math.min(1,(slip-.25)/.75,bank_slide/.12)
                    slide_grip=math.min(slide_grip,1-(1-(support_mask==3 and .4 or .08))*gain)
                end
            end
        end
    end
    if prior_steering.bank_brake and c.enabled and not popping and not c.crash and not c.air_turn_released
        and not c.trick_rotation and not c.rotation_reserved and not manual_engaged and not nose_engaged
        and not c.manual_held and not c.nose_manual_held and steer==0 and c.air_yaw==0
        and (support_mask~=0 or (prior_steering.bank_gap or 0)<2) then
        bank_brake=prior_steering.bank_brake-h
    end
    local ramp_pop=false
    if support_mask~=0 then
        if not balance_frame then return out end out.balance_reference_up=up
        if M.dot(body_up,up)>.2 then
            -- Two wheels fix pitch to the surface, but nothing fixes roll to it. A bike's roll is set by gravity and
            -- the corner, so crossing a bank it stays near plumb instead of adding the bank to its lean. The limit
            -- is the most camber allowed against the surface, which keeps the tyres on a very steep one.
            local lateral=M.cross(up,forward)
            local plumb=M.unit(M.sub(world_up,M.mul(forward,M.dot(world_up,forward))))
            local neutral=plumb and math.atan2(M.dot(forward,M.cross(up,plumb)),M.dot(up,plumb)) or 0
            -- In reverse the bars can turn faster than the sliding
            -- tyres can follow. Limit lean to the turn actually made.
            if bank_slide>0 and manual_speed<0 then
                local rate=M.dot(measured.angular_velocity,up)
                local actual=math.atan(-manual_speed*rate/M.length(t.gravity))
                local want=out.turning_lean_angle
                local cap=math.clamp(math.sign(want)*actual,0,math.abs(want))
                local weight=math.clamp(-manual_speed/0.5,0,1)
                out.turning_lean_angle+=(math.sign(want)*cap-want)*weight*math.min(1,bank_slide/.25)
            end
            local roll=math.clamp(neutral+out.turning_lean_angle,-MAXIMUM_CAMBER,MAXIMUM_CAMBER)
            -- In a manual the spring keeps only the roll: it is aimed at the body's own pitch, and what pitch it
            -- has left is taken out below, where the manual law sets the pitch instead.
            local tilt=(manual_law or nose_law) and math.atan2(M.dot(body_up,forward),M.dot(body_up,up)) or 0
            local desired=M.around(M.around(up,lateral,tilt),forward,roll)
            out.desired_balance_up=desired
            local omega=M.sub(measured.angular_velocity,M.mul(up,M.dot(measured.angular_velocity,up)))
            local desired_omega=M.sub(out.desired_support_angular_velocity,M.mul(up,M.dot(out.desired_support_angular_velocity,up)))
            -- Below the camber limit, the roll target follows plumb and the corner,
            -- rather than the bank. Following the bank's roll rate as well made the
            -- damper push sideways against that target on every surface change.
            -- Pitch still follows the road, and a camber-clamped target follows
            -- the bank because the tyre contact then limits how upright it can be.
            -- One-wheel manuals keep their coupled roll and yaw controller.
            if not manual_engaged and not nose_engaged and math.abs(neutral+out.turning_lean_angle)<MAXIMUM_CAMBER then
                desired_omega=M.sub(desired_omega,M.mul(forward,M.dot(desired_omega,forward)))
            end
            local spring=M.cross(body_up,desired)
            local velocity=M.sub(omega,desired_omega)
            assist=M.sub(M.mul(spring,t.balance_stiffness),M.mul(velocity,t.balance_damping))
            -- On a broadside touchdown, lateral tyre grip below the rider
            -- can throw the bike into a roll before the rider leans back.
            -- Damp only motion away from the balance target. Yield to a
            -- carve, hop or manual and never apply the extra couple in air.
            if support_mask==3 and not popping and not manual_engaged and not nose_engaged
                and c.enabled and not c.crash and not c.trick_rotation and not c.rotation_reserved
                and math.abs(steer)<.25 and M.dot(up,world_up)>.98 and math.abs(speed)<1.5 then
                local across=math.abs(M.dot(M.sub(measured.linear_velocity,surface),lateral))
                local remaining=prior_steering.roll_recovery or 0
                if prior_turn.flying and prior_turn.active and prior_turn.touch==0
                    and math.abs(prior_turn.turned)>=math.rad(45) and across>1 then remaining=.6 end
                if remaining>0 and across>.2 then
                    roll_recovery=remaining-h
                    local rate=M.dot(velocity,forward)
                    if rate*M.dot(spring,forward)<=0 then
                        local gain=math.min(1,(across-.2)/.8,(1.5-math.abs(speed))/.5,remaining/.1)
                        assist=M.sub(assist,M.mul(forward,gain*460*rate))
                    end
                end
            end
            -- With both tyres on one stationary slope, move the rider
            -- uphill under braking to keep the trailing tyre loaded. Ease
            -- off with steering or as soon as the bike climbs again.
            local brace_gain=math.min(1,bank_slide/.25)
            if braking and support_mask==3 and c.enabled and not popping and not c.crash
                and not c.air_turn_released and not c.trick_rotation and not c.rotation_reserved
                and not manual_engaged and not nose_engaged and not c.manual_held and not c.nose_manual_held
                and hop_normals[1] and hop_normals[2]
                and M.dot(contacts[1].normal,contacts[2].normal)>.995
                and math.abs(M.dot(M.sub(contacts[1].point,contacts[2].point),up))<.05
                and M.length(samples[1].contact.surface_velocity)<=landing.stationary_speed
                and M.length(samples[2].contact.surface_velocity)<=landing.stationary_speed
                and math.abs(steer)<.2 then
                local rise=M.dot(forward,world_up)
                local downhill=math.clamp(1-manual_speed*math.sign(rise)/.15,0,1)
                local rider=downhill*(1-math.abs(steer)/.2)
                local load=rider*brake*math.clamp((math.abs(rise)-.2)/.12,0,1)
                grade_brake=math.sign(rise)*rider*math.clamp((math.abs(rise)-.3)/.12,0,1)
                -- A braking skid can outlast the initial landing. Keep the
                -- tyre slip allowance only if the bike was already sliding.
                if bank_slide>0 then bank_slide=math.max(bank_slide,.25*load) end
                brace_gain=math.max(brace_gain,load)
                local shift=.2*math.sign(rise)
                assist=M.add(assist,M.mul(lateral,load*measured.mass*M.length(t.gravity)*shift))
            end
            -- Resist unwanted yaw without changing the landing direction.
            if brace_gain>0 then
                local span=h*(c.command_steps==2 and 2 or 1)
                local inverse=M.dot(up,M.tensor(measured,up,true))
                local rate=M.dot(measured.angular_velocity,up)
                -- Let the bars turn the bike. Only resist excess yaw,
                -- including when the rider steers while rolling backwards.
                local turn=manual_speed*math.tan(out.front_steer_angle)/t.wheelbase
                if rate*turn>0 then rate-=math.sign(rate)*math.min(math.abs(rate),math.abs(turn)) end
                local yaw=math.clamp(.85*rate/(span*inverse),-250,250)
                local brace=1700*M.dot(spring,forward)-260*M.dot(velocity,forward)
                assist=M.add(assist,M.mul(M.sub(M.mul(forward,brace),M.mul(up,yaw)),brace_gain))
            end
            -- One tyre can be driving the nose up to the ramp's angle just as R3 fires.
            -- Keep pitch damping at takeoff, without that last push from the spring.
            ramp_pop=popping and support_mask~=3 and c.hop_kind=="quick" and c.hop_strength==1
                and not manual_engaged and not nose_engaged and not c.crash and not c.air_turn_released
                and not c.rotation_reserved and not c.trick_rotation and c.steer==0 and c.air_yaw==0 and c.hop_side==0
                and M.dot(body_forward,world_up)>0 and M.dot(body_forward,up)<0
                and M.dot(measured.linear_velocity,world_up)>0 and M.dot(measured.angular_velocity,body_left)<-.35
            if ramp_pop then
                local rate=M.dot(measured.angular_velocity,lateral)
                local extra=math.max(0,-rate*t.balance_damping-M.dot(assist,lateral))
                assist=M.add(assist,M.mul(lateral,extra))
            end
            -- A sideways landing kicks the bike into a roll. On a buffered
            -- hop we get just one step with both tyres down to arrest it.
            -- Damp most of the roll in that step, keeping pitch, heading,
            -- the torque cap and the ordinary catch on later hops.
            if support_mask==3 and popping and c.hop_give_back and c.hop_kind=="quick"
                and skid>0 and prior_turn.flying and prior_turn.touch==1
                and not manual_engaged and not nose_engaged and not c.crash and not c.air_turn_released
                and not c.rotation_reserved and not c.trick_rotation and M.dot(body_up,world_up)>.96 and M.dot(up,world_up)>.98 then
                skid_launch=true
                local span=h*(c.command_steps==2 and 2 or 1)
                local inverse=M.dot(forward,M.tensor(measured,forward,true))
                local extra=math.max(0,.92/(span*inverse)-t.balance_damping)
                assist=M.sub(assist,M.mul(forward,extra*M.dot(velocity,forward)))
            end
            -- The front tyre pushes the bike out of a new turn before the bars
            -- get there. Shift weight with the stick, damping roll through the
            -- return to centre. Keep the existing pitch and torque limits.
            if support_mask==3 and not manual_engaged and not nose_engaged and out.landing_recovery_mask==0
                and c.enabled and not popping and not c.crash and not c.trick_rotation and not prior_landed then
                corner=math.max(math.min(1,2*math.abs(steer)),(prior_steering.corner or 0)-h,0)
                -- Ease in over two native steps so a late input at a lip cannot kick the bike sideways.
                corner=math.min(corner,(prior_steering.corner or 0)+30*h)
                -- Keep the lead across the bank. Coming back out of a downhill
                -- turn on a 25 degree bank, cutting it as soon as on a climb
                -- left the bike rolling outwards even after the stick centred.
                local grade=M.dot(forward,world_up)
                local bank_gain=math.max(math.clamp((.21-math.abs(neutral))/.16,0,1),
                    .8*math.clamp((M.dot(up,world_up)-.84)/.05,0,1))
                local gain=corner*math.clamp((corner_speed-1)/2,0,1)*bank_gain
                    *math.clamp(math.min((.35-grade)/.20,(.42+grade)/.17),0,1)
                if gain>0 then
                    local request=heading(out.requested_front_steer_angle)
                    if request then
                        local lean=math.clamp(math.atan(-speed*speed*math.tan(request)/(M.length(t.gravity)*t.wheelbase)),-t.lean_limit,t.lean_limit)
                        local room=bank_lean_room(neutral*math.sign(lean))
                        lean=math.clamp(lean,-room,room)
                        local lead=math.clamp(1400*(lean-out.turning_lean_angle),-400,400)
                        local more=1000*M.dot(spring,forward)-250*M.dot(velocity,forward)+lead-250*out.turning_lean_angle
                        assist=M.add(assist,M.mul(forward,gain*more))
                    end
                end
            end
            -- On a bank the rear can slide downhill as the rider brakes
            -- after a small uphill spin. Dampen the yaw while both tyres
            -- support the rider. Let the first impact settle before adding
            -- a little extra roll support, then fade both out together.
            -- After a half turn, braking while rolling backwards can
            -- pull the rear wheel downhill on either side of the bank.
            if bank_brake>0 and support_mask==3 and braking
                and M.dot(contacts[1].normal,contacts[2].normal)>.995
                and math.abs(neutral)>.15
                and (bank_rise or bank_fakie and speed<0 or not bank_fakie and speed>0 and M.dot(forward,world_up)>.02)
                and M.length(samples[1].contact.surface_velocity)<=landing.stationary_speed
                and M.length(samples[2].contact.surface_velocity)<=landing.stationary_speed then
                local span=h*(c.command_steps==2 and 2 or 1)
                local inverse=M.dot(up,M.tensor(measured,up,true))
                local yaw=M.dot(measured.angular_velocity,up)
                local torque=math.clamp(.8*yaw/(span*inverse),-250,250)
                local extra=0
                local gain=bank_gain*math.clamp(bank_brake/.2,0,1)
                if bank_rise then
                    -- Braking across a steep bank can turn either wheel
                    -- downhill, even as the rider comes to a stop.
                    gain*=math.clamp((M.dot(up,world_up)-.8)/.02,0,1)
                else
                    if not bank_fakie then
                        extra=math.clamp((1-bank_brake)/.1,0,1)*(500*M.dot(spring,forward)-45*M.dot(velocity,forward))
                    end
                    gain*=math.clamp((M.dot(up,world_up)-.89)/.012,0,1)^2
                end
                assist=M.add(assist,M.mul(M.sub(M.mul(forward,extra),M.mul(up,torque)),gain))
            end
            -- On a steep bank the loaded front can turn the bike uphill
            -- before the wheels are rolling together. Resist that yaw near
            -- centre, fading out by half stick. Leave braking and landings alone.
            if support_mask==3 and c.enabled and speed>8 and not braking and not manual_engaged and not nose_engaged
                and not prior_landed and not prior_turn.flying and not c.crash then
                local gain=math.clamp((speed-8)/1.5,0,1)*math.clamp((math.abs(neutral)-.30)/.08,0,1)
                    *math.clamp(1-2*math.abs(steer),0,1)
                local correction=math.min(25*speed,400)*M.dot(measured.angular_velocity,up)
                assist=M.sub(assist,M.mul(up,gain*math.clamp(correction,-250,250)))
            end
            assist=M.limited(assist,t.balance_torque_limit)
            local weight=measured.mass*math.max(0,-M.dot(t.gravity,up))
            if manual_law then
                -- Only the rider's weight shift sets pitch. The assist compensates
                -- the present lever and turns toward the requested offset.
                assist=M.sub(assist,M.mul(lateral,M.dot(assist,lateral)))
                local rate=-M.dot(measured.angular_velocity,lateral)
                -- A road falling away under the lift adds to the pitch the rider
                -- already asked for. Resist that extra rotation during the pull.
                -- Ignore sharp changes in the normal at kerbs and leave the
                -- free hold to the stick, including on a downhill grade.
                if free and manual_wanted and prior_throw<math.min(t.manual_pull_seconds,REAR_PULL_SECONDS) then
                    local downhill=M.dot(out.desired_support_angular_velocity,lateral)
                    rate+=3.5*math.clamp(math.min(downhill,.22-downhill),0,.1)
                end
                -- Less effort lifts the front across a bank, especially at
                -- speed as it flattens out. Ease only the initial pull
                -- (2.2% at 15 degrees and 7 m/s). The rider balances the hold.
                local bank=M.dot(lateral,world_up)
                -- More trim beyond 8 m/s set the front down early in a turn.
                local trim=(.2+.065*math.clamp(math.abs(manual_speed)-5,0,3))*bank*bank
                local couple,target=manual_drive(t,weight,manual_d,manual_v,rate,
                    manual_wanted and manual_target_amount or 0,prior_throw,false,free,trim)
                -- On the way up the throw fades out above manual_hold_back, once the front is up below it; until
                -- then on no more than manual_face_offset past the offset against the ground the lift started from.
                local fade=risen and t.manual_hold_back or t.manual_hold_back-t.manual_pull_ramp
                local judged=risen and manual_d or math.min(manual_d,manual_level+t.manual_face_offset)
                local ramp=throw and math.clamp((judged-fade)/t.manual_pull_ramp,0,1) or 0
                local up_cap=weight*t.manual_hold_back+ramp*math.max(0,t.manual_pull-weight*t.manual_hold_back)
                couple=math.clamp(couple,-weight*t.manual_hold_forward,up_cap)
                assist=M.add(assist,M.mul(lateral,-couple))
                out.manual_target_offset=target
                if not front_support and math.min(manual_d,manual_level)<=target+t.manual_risen_slack then risen=true end
            end
            if nose_law then
                -- The same law mirrored: the couple is nose down positive (along lateral), the throw pushes the
                -- front down to lift the rear, and the pull back is the rider's static limit, or the catch.
                assist=M.sub(assist,M.mul(lateral,M.dot(assist,lateral)))
                local rate=M.dot(measured.angular_velocity,lateral)
                -- Discount the bank itself from the lean in an uphill turn.
                -- Ease the initial push even at speed. At walking pace with
                -- the tyre tracking straight, keep enough push to lift the rear.
                local bank=M.dot(lateral,world_up)
                local shallow=math.clamp((.32-math.abs(bank))/.04,0,1)
                local across=steer*math.sign(bank)
                local uphill=math.max(0,-across)*shallow
                local straight=.35-.06*cross_slope*math.clamp(5-manual_speed,0,1)
                -- A fast downhill carve pitches the rider forward during the
                -- lift. Ease that push before braking can carry the rider over
                -- the bars. Once up, the rider alone controls the weight shift.
                local fast=math.clamp(manual_speed-4,0,1)
                local downhill=.55*math.max(0,across)
                -- Part lock uphill still needs some of the straight-line
                -- trim. At full lock the carve already checks the pitch.
                local partial=.65*math.max(0,-across)*(1-math.abs(steer))
                local trim=bank^2*(straight*(1-math.abs(steer))+.5*uphill+fast*(downhill+partial))
                local lean=math.max(0,math.abs(M.dot(body_left,up))-math.abs(bank)*uphill)
                local couple,target,delta,remaining=manual_drive(t,weight,nose_d,nose_v,rate,
                    nose_wanted and nose_target_amount or 0,prior_nose_throw,true,free,trim,
                    M.dot(measured.angular_velocity,up),lean,nose_cap)
                nose_cap=remaining
                local fade=nose_risen and t.nose_hold_forward or t.nose_hold_forward-t.manual_pull_ramp
                local judged=nose_risen and nose_d or math.min(nose_d,nose_level+t.manual_face_offset)
                local ramp=nose_throw and math.clamp((judged-fade)/t.manual_pull_ramp,0,1) or 0
                local down_cap=weight*t.nose_hold_forward+ramp*math.max(0,t.manual_pull-weight*t.nose_hold_forward)
                -- Tipping on over the bars faster than the law asks, the rider snaps the weight back. Only the steps
                -- it pulls past the static limit spend nose_catch_seconds: counted from the first step it was
                -- allowed, the lift itself spent 17 to 22 steps of it and the catch was gone when a kerb came.
                local catch=not free and nose_catch_left and math.clamp((rate-t.nose_catch_rate)/t.nose_catch_span,0,1) or 0
                local back_cap=math.max(weight*t.nose_hold_back,catch*t.nose_catch_torque)
                if not rear_support and couple< -weight*t.nose_hold_back and catch>0 then nose_catching=true end
                couple=math.clamp(couple,-back_cap,down_cap)
                assist=M.add(assist,M.mul(lateral,couple))
                out.manual_target_offset=target
                -- The angle to the ground the lift started from that the law aims at, for the air hold.
                nose_air_aim=math.asin(math.clamp(-M.dot(body_forward,nose_ground),-1,1))+delta
                if not rear_support and math.min(nose_d,nose_level)<=target+t.manual_risen_slack then nose_risen=true end
            end
            if nose_carving or nose_bank>0 then
                local twist=nose_bank*measured.mass*math.max(nose_d,0)*M.dot(t.gravity,lateral)
                if nose_carving then
                    -- Front grip acts nose_d ahead of the centre of mass. Cancel
                    -- the yaw it feeds back, then turn at the requested rate.
                    local yaw_rate=M.dot(measured.angular_velocity,up)
                    local lever=measured.mass*math.max(manual_speed,0)*math.max(nose_d,0)
                    assist=M.sub(assist,M.mul(up,M.dot(assist,up)))
                    assist=M.add(assist,M.mul(forward,M.dot(assist,forward)*(t.nose_roll_gain-1)))
                    twist+=-lever*yaw_rate+t.nose_yaw_damping*(out.manual_carve_rate-yaw_rate)
                end
                out.nose_yaw_couple=math.clamp(twist,-t.nose_yaw_torque,t.nose_yaw_torque)
                -- The body pitched on its front wheel does not turn about the axis it is twisted about: the twist
                -- about up rolled it too, the roll spring's answer yawed it further, and past the twist's limit that
                -- ran away. So the twist is the torque that gives the yaw it would have given, about up alone.
                local spin=M.dot(up,M.tensor(measured,M.mul(up,out.nose_yaw_couple),true))
                assist=M.add(assist,M.tensor(measured,M.mul(up,spin),false))
            end
            if carving then
                local yaw_rate=M.dot(measured.angular_velocity,up)
                -- With the front up, the roll spring kept turning the bike the
                -- old way after the stick reversed. Leave yaw to the carve.
                local twist=t.manual_carve_damping*(out.manual_carve_rate-yaw_rate)
                assist=M.sub(assist,M.mul(up,M.dot(assist,up)))
                -- The rear tyre holding the bike on a bank turns it downhill.
                -- While the stick is centred, counter the rest of that moment
                -- and correct drift using the direction of travel. Pitching up
                -- on a bank can swing the frame without changing that direction.
                twist-=.65*measured.mass*manual_d*M.dot(t.gravity,lateral)
                local line=prior_steering.manual_line
                if line and rear_bank>0 and steer==0 then
                    local counter=measured.mass*manual_d*M.dot(t.gravity,lateral)
                    local travel=M.sub(measured.linear_velocity,surface)
                    local error=M.dot(M.cross(travel,line),up)/math.max(1,manual_speed)
                    local correct=math.clamp(1000*error,-65,65)-140*yaw_rate
                    twist+=rear_bank*(correct-.35*counter)
                end
                assist=M.add(assist,M.mul(up,math.clamp(twist,-t.manual_carve_torque,t.manual_carve_torque)))
            end
            if manual_engaged or nose_engaged then
                assist=M.limited(assist,t.balance_torque_limit)
                -- The step a hop pops, the rider's push on the bars is more than the spring (see hop_pitch_push), and
                -- for that one step more than balance_torque_limit too: the arms shove as the legs jump, where the limit
                -- is the weight the rider can shift. Measured on the pop from manuals at 2.5 to 7 m/s, the couple is
                -- 1009 N*m from the lowest stick (.3) and 1430 from the highest, over 1200 from .75 up; from nose
                -- manuals 942 to 1208. Held inside the limit, a hop from the highest manual landed at 13.7 degrees on
                -- the back wheel against 7.3, and from .9 at 11.3 against 6.1. torque_limit still bounds the step.
                if popping then assist=M.add(assist,M.mul(lateral,M.dot(assist,lateral)*(t.hop_pitch_push-1))) end
                -- What the pose shows: the pitch couple this step applies, nose up positive, as the rider's shift.
                out.manual_couple=-M.dot(assist,lateral)
                out.manual_shift=weight>0 and out.manual_couple/weight or 0
            end
            out.balance_torque=assist
        end
    elseif c.enabled then assist=M.mul(body_left,pitch*t.air_pitch_torque)
        -- The air turn (air_turn_rate). A flight begins on the first step off the ground after more than a touch of
        -- it, and it is the rider's if a hop popped just before, the turn had the bike as it came down just before
        -- (AIR_TURN_POP), or the bike left a face (steep_face) going up off it by air_turn_face or more.
        flight=prior_turn
        if not flight.flying then
            local going=speed<0 and M.mul(body_forward,-1) or body_forward
            -- The ground comes back at the height the flight began, or, off ground that falls away ahead as a hill
            -- does, on that ground's slope (a hop's ground is kept from its pop, when the wheels were last on it).
            -- On the height alone a full lock hop down a 6 percent hill at 4 m/s was seen landing in 0.62 s, too
            -- soon for a 180, and did not turn at all; the hill gave it the flat's 0.75 s.
            local below=flight.pop>=0 and flight.below or falling_ground(left_ground,going,world_up) or world_up
            -- Without a hop it is the ground and the way the bike goes off it that make a face, not the bike's own
            -- pitch: on its pitch a manual rolled off a ledge, pitched 31 to 38 degrees on flat ground, armed the
            -- turn and landed 43 to 57 degrees off its line at 4 to 6 m/s.
            local face=flight.face
            if flight.pop<0 then
                face=steep_face(left_ground,going,world_up,t.air_turn_face)
                if M.dot(measured.linear_velocity,world_up)<math.sin(t.air_turn_face)*M.length(measured.linear_velocity) then face=nil end
            end
            -- Off a face going across the ground no faster than a walk, up a quarter pipe's wall, the bike comes
            -- down on that face, sooner than at the height it left where it drifts in toward the wall: off an 80
            -- degree, 2 m quarter pipe at 5 m/s it came back after 0.63 s, the face's slope gave 0.73 and the height
            -- 0.89. Faster across it the bike goes on over its lip, as off a kicker, and comes down on the ground.
            -- The rays do not see the wall, and how soon it comes back depends on how it curves above the bike:
            -- off 1.5 and 2 m transitions to 60 to 80 degrees at 4 to 6.5 m/s, rides the face gave 0.74 to 0.77 s
            -- came back after anything from 0.47 to 0.75. So the rider plans on AIR_TURN_FACE of it and turns only
            -- off a wall that promises more air. On 0.85 of it, 7 of 336 quarter pipe rides fell that do not fall
            -- with the stick doing nothing: 180s off 1.5 and 2 m transitions at 4 and 4.5 m/s landed 7 to 26 degrees
            -- short still turning 3 to 5 rad/s, and one at 6.5 m/s lined up and fell a second later. On 0.8 none
            -- did, and of the 80 degree, 2 m quarter pipe's 180s those from 6 m/s up are left.
            local wall=face~=nil and M.length(M.sub(measured.linear_velocity,M.mul(below,M.dot(measured.linear_velocity,below))))<t.air_turn_walk
            local plane=wall and face or below
            local carried=flight.spun>=0
            flight={flying=true,seconds=0,active=carried,armed=flight.pop>=0 or face~=nil or carried,
                slow=(flight.pop>=0 and flight.speed or math.abs(speed))<t.air_turn_walk,pop=-1,speed=0,touch=0,
                height=M.dot(measured.center_of_mass,plane),below=below,face=face,plane=plane,wall=wall,heading=body_forward,lift_up=flight.lift_up,ramp_lift=flight.ramp_lift,
                turned=carried and flight.turned or 0,settled=false,aligned=false,spun=-1,dropped=carried and flight.dropped==true}
            -- A rear tyre that actually touched down can end the hop. Keep the
            -- pitch recovery separate from permission to turn or score a trick.
            if not flight.armed and previous_mask==2 and not prior_manual and not prior_nose
                and M.vec(left_ground[2].normal,2) and M.dot(left_ground[2].normal,world_up)>.98
                and speed-M.dot(measured.linear_velocity,world_up)*M.dot(body_forward,world_up)>1
                and not c.rotation_reserved and c.manual==0 and c.nose_manual==0
                and not c.manual_held and not c.nose_manual_held and not c.trick_rotation and steer==0 and c.air_yaw==0
                and M.dot(body_forward,world_up)<-.2 and M.dot(measured.linear_velocity,world_up)<-EDGE_DESCENT
                and M.dot(measured.angular_velocity,body_left)>0 and samples[1].contact.status=="clear"
                and samples[2].contact.status=="clear" then flight.rear_edge=true end
        end
        flight.touch=0
        -- A crash has the bike: the rider lets go of the turn and it does not come back in this flight.
        -- Something else carrying the bike has it the same way (air_turn_released: ForceStage sets it while Ride's
        -- measured peg contact owns the bike on a rail or a ledge). The wheels are clear there, so the flight
        -- goes on, but the rider neither turns the bike nor stops a turn on a line while it grinds, and the turn
        -- waits for the next flight a hop or a face begins. The contact marker itself stays uninterpreted here.
        if c.crash or c.air_turn_released then flight.armed,flight.active,flight.rear_edge=false,false,nil end
        turn_seconds=flight.seconds+h flight.seconds=turn_seconds
        -- Input sends the stick once it is armed (input.lua air_turn_wind_seconds). At a walk the stick turns the bike
        -- however long it was held, and Input does not know the speed, so the kernel takes it from the steer.
        local stick=math.clamp(c.air_yaw,-1,1)
        if stick==0 and flight.slow then stick=steer end
        -- Ease into small in-air corrections as soon as the mapper arms.
        -- Keep the familiar quarter-turn and full-lock rates beyond the blend.
        local amount=math.abs(stick)
        local push=math.clamp((amount-t.air_turn_deadband)/(1-t.air_turn_deadband),0,1)
        if t.air_turn_deadband==.18 then
            push=amount<.4 and math.max(0,amount-.18)*(.2/.22) or (amount-.25)/.75
        end
        push*=.5+.5*push
        turn_active=flight.armed and not c.trick_rotation and (push>0 or flight.active)
        -- Let go while the turn has the bike, the stick is no longer the turn's: pushed again it steers once down
        -- (dropped, and turn_landed below). Taken for the turn's, half to all of the stick pushed again as the
        -- wheels touched kept the bars straight as long as it was held, and the bike turned 0.0 to 0.5 degrees in the
        -- 2 s after the landing, where now 38 to 124. The stick and not the air yaw: carried into a new flight by a
        -- touch, Input arms the turn afresh and sends no air yaw for a stick held from before (input.lua), and taken
        -- as let go, a 180 held through a three-step touch steered on after the landing and ended 154 to 160 degrees
        -- round.
        if turn_active and math.abs(steer)<t.air_turn_deadband then flight.dropped=true end
        if flight.armed then
            local rate=M.dot(measured.angular_velocity,body_up)
            local inertia=M.dot(body_up,M.tensor(measured,body_up,false))
            local most=t.air_turn_torque*math.clamp(turn_seconds/t.air_turn_ramp,0,1)
            local brake=AIR_TURN_MARGIN*t.air_turn_torque/inertia
            -- The way the bike is going across the ground, the level or the hill it left (falling_ground).
            local below=flight.below or world_up
            local travel=M.sub(measured.linear_velocity,M.mul(below,M.dot(measured.linear_velocity,below)))
            -- When the bike will be on the ground again: the soonest of each wheel ray's ground, falling from where
            -- the bike is, and the height the flight began at, a hill's slope or a quarter pipe's face (the flight's
            -- plane). The rays look straight down and do not see the wall: held on, a 180 off one went to 278
            -- degrees. A ray's ground that rises the way the bike is going is taken as level where the ray met
            -- it: carried on, the face of a kicker under a bike that had hopped off its lip was seen coming back
            -- long before the flat beyond it did. Met behind the bike's middle, it is a face the bike has gone over
            -- and is left out: a back wheel's ray still on a 20 degree kicker's face as the bike went over its lip at
            -- 7.5 m/s took 0.13 s off the landing for a few steps, the turn gave up the 180 and went back for it, and
            -- it landed 165 degrees round; left out, 175.5.
            -- On floor the landing brake has (the approach above) a wheel falls freely only until it meets the brake's
            -- curve, sqrt(ah^2+2*a*gap)-ah, inside its reach, and rides that curve down to the contact band, so it is
            -- down later than the fall alone says. That is counted step by step as the kernel steps it, which on the
            -- flat gives the hop's 44 steps in the air exactly. Timed on the fall alone, the turn was stopped for a
            -- touchdown that came up to 0.13 s later: 180s off a 35 degree, 0.3 m kicker at 4 m/s and a 15 degree one
            -- at 7.5 m/s crawled their last 15 to 25 degrees and landed 159 to 174 degrees round.
            local cushion,cushion_band,cushion_gap=landing.approach_acceleration,landing.approach_gap,landing.contact_gap
            local function floored(s)
                return landing_selected and c.enabled and M.length(s.contact.surface_velocity)<=landing.stationary_speed
                    and M.dot(M.unit(s.contact.normal),gravity_up)>=.5
            end
            local function down_in(gap,closing,fall,braked)
                local free=(math.sqrt(closing*closing+2*fall*gap)-closing)/fall
                if not braked or gap<=cushion_gap then return free end
                local ah=cushion*h
                local s,v=gap,closing
                for n=1,240 do
                    v+=fall*h
                    if s<=cushion_band then v=math.min(v,math.sqrt(ah*ah+2*cushion*s)-ah) end
                    if v>0 and s-v*h<=cushion_gap then return (n-1+(s-cushion_gap)/(v*h))*h end
                    s-=v*h
                end
                return free
            end
            local landing=math.huge
            for i=1,2 do
                local s=samples[i] local n=s.contact.status=="hit" and M.unit(s.contact.normal)
                if n and M.finite(s.separation) and s.separation>0 and M.vec(s.contact.surface_velocity,50) then
                    local gap,passed=s.separation,false
                    local level=M.dot(n,world_up)
                    if M.dot(n,travel)<-1e-6 and level>.1 then
                        passed=M.vec(s.contact.point) and M.dot(M.sub(s.contact.point,measured.center_of_mass),travel)<0
                        gap=(gap+F.wheel_radius)/level-F.wheel_radius n=world_up
                    end
                    local closing=-M.dot(M.sub(measured.linear_velocity,s.contact.surface_velocity),n)
                    local fall=-M.dot(t.gravity,n)
                    if fall>0 and gap>0 and not passed then
                        landing=math.min(landing,down_in(gap,closing,fall,floored(s)))
                    end
                end
            end
            local plane=flight.plane or below
            local rise,fall=M.dot(measured.linear_velocity,plane),-M.dot(t.gravity,plane)
            local spread=rise*rise+2*fall*(M.dot(measured.center_of_mass,plane)-flight.height)
            if fall>0 and spread>=0 and rise+math.sqrt(spread)>0 then
                local above=M.dot(measured.center_of_mass,plane)-flight.height
                if flight.wall then landing=math.min(landing,(rise+math.sqrt(spread))/fall*AIR_TURN_FACE)
                elseif above>0 then landing=math.min(landing,down_in(above,-rise,fall,landing_selected and c.enabled and M.dot(plane,gravity_up)>=.5))
                else landing=math.min(landing,(rise+math.sqrt(spread))/fall) end
            end
            -- The seconds of the full cap before then: the cap still building takes off what it has yet to give.
            local left=math.max(0,t.air_turn_ramp-turn_seconds)
            local time=landing<math.huge and landing-(landing>=left and left*left or 2*left*landing-landing*landing)/(2*t.air_turn_ramp) or math.huge
            if turn_active then
                -- Give a partial push a partial turn. On release, brake on the
                -- remaining momentum alone. Never steer toward a fixed heading.
                local want=-math.sign(stick)*push*t.air_turn_rate
                local can=brake*math.max(time-h,0)
                local slowing=math.abs(want)>can
                want=math.clamp(want,-can,can)
                local response=(slowing or want==0) and h or t.air_turn_time
                out.air_turn_couple=math.clamp(inertia*(want-rate)/response,-most,most)
                assist=M.add(assist,M.mul(body_up,out.air_turn_couple))
                -- Correct bank independently of the amount turned.
                local n=flight.plane or below
                local upness,side=M.dot(body_up,n),M.dot(body_left,n)
                if upness>.2 and math.abs(side)>AIR_TURN_LEVEL then
                    local hold=AIR_TURN_HOLD*t.air_turn_time
                    local roll=M.dot(body_forward,M.tensor(measured,body_forward,false))*(-side/(hold*upness)-M.dot(measured.angular_velocity,body_forward))/t.air_turn_time
                    assist=M.add(assist,M.mul(body_forward,math.clamp(roll,-t.air_pitch_torque,t.air_pitch_torque)))
                end
                -- Only the steering handoff uses how far the wheels have turned.
                flight.turned+=rate*h
                flight.settled=math.abs(rate+h*out.air_turn_couple/inertia)<SETTLED_RATE
                local path=M.length(travel)>=math.max(t.air_turn_walk,.1) and travel or flight.heading
                local aim=M.unit(M.sub(path,M.mul(n,M.dot(path,n))))
                local nose=M.unit(M.sub(body_forward,M.mul(n,M.dot(body_forward,n))))
                flight.aligned=aim~=nil and nose~=nil and math.abs(M.dot(aim,nose))>=math.cos(math.rad(12))
            end
        end
        flight.active=turn_active
        out.air_turn_active=turn_active out.air_control_torque=assist
        -- Thrown off the front by a bump or a kerb's top from a nose manual, the stick still held and no hop
        -- popping, the rider holds the angle the law last aimed at against the ground the lift started from.
        if not free and prior_nose_air>=0 and prior_nose_air<t.nose_air_seconds and c.nose_manual_held and prior_nose_ground and c.hop_event_id<=self.last_hop_event then
            local now=math.asin(math.clamp(-M.dot(body_forward,prior_nose_ground),-1,1))
            local want=math.clamp(t.manual_gain*(prior_nose_air_target-now),-t.manual_rate,t.manual_rate)
            out.nose_air_couple=math.clamp(t.manual_damping*(want-M.dot(measured.angular_velocity,body_left)),-t.air_pitch_torque,t.air_pitch_torque)
            assist=M.add(assist,M.mul(body_left,out.nose_air_couple)) out.air_control_torque=assist
        end
    end
    local intent=c.rotation_reserved or c.manual~=0 or c.nose_manual~=0 or c.steer~=0 or c.air_yaw~=0 or c.brake>0
    local launch=c.rotation_reserved or c.manual~=0 or c.nose_manual~=0 or c.brake>0
    local neutral=reservation(air,c.recovery_step_verified,c.enabled,false,intent,launch)
    out.air_rotation_reserved=air.reserved==true
    -- Long landing rays may hit while neither tyre supports the bike. Keep
    -- ordinary steering from leaving that unsupported angular motion undamped.
    -- This is passive torque only, outside impact recovery; it grants no support
    -- and leaves explicit air rotations and the existing damping cap unchanged.
    -- While the air turn has the yaw about the bike's up, the damping keeps to
    -- the rest of the spin, so a turning bike still lands level. A stick the
    -- turn has not armed sends no air yaw, so it leaves the damping as it was.
    local passive_landing=landing_selected and c.enabled and support_mask==0 and out.landing_recovery_mask==0
        and not c.rotation_reserved and c.manual==0 and c.nose_manual==0
    if (neutral and contacts[1].status=="clear" and contacts[2].status=="clear") or passive_landing then
        local rate=t.neutral_air_damping_rate local cap=math.min(t.air_pitch_torque,t.air_turn_torque)
        local spin=measured.angular_velocity
        if turn_active then spin=M.sub(spin,M.mul(body_up,M.dot(spin,body_up))) end
        if rate>0 and cap>0 then out.air_damping_torque=M.limited(M.mul(M.tensor(measured,spin,false),-rate/(1+rate*h)),cap) end
        out.neutral_air_damping_active=M.length(out.air_damping_torque)>0 assist=M.add(assist,out.air_damping_torque)
    end
    -- Popping while a wheel is still lifting can carry the throw into the hop.
    -- Follow through on the bars during the rise only. At the normal air
    -- damping rate a full hop carries about .31 seconds of the current pitch
    -- rate. Leave the last 15 degrees to the ordinary landing response.
    if flight and flight.lift_up then
        -- A ramp adds upward speed to the hop. Follow its longer rise to the apex.
        local rising=flight.ramp_lift and M.dot(measured.linear_velocity,world_up)>0
        if not flight.armed or (flight.seconds>.28 and not rising) or not passive_landing or c.trick_rotation then
            flight.lift_up=nil
        else
            local raised=math.asin(math.clamp(M.dot(body_forward,flight.lift_up),-1,1))
            local direction=math.sign(raised)
            local closing=M.dot(measured.angular_velocity,body_left)*direction
            local excess=math.abs(raised)-.31*closing-math.rad(15)
            -- Share the pitch limit with passive damping. Leave yaw and roll alone.
            local left=t.air_pitch_torque-M.dot(assist,body_left)*direction
            if excess<=0 then flight.lift_up=nil
            elseif left>0 then
                local extra=M.mul(body_left,direction*math.min(left,620*excess))
                assist=M.add(assist,extra)
                out.air_control_torque=M.add(out.air_control_torque,extra)
            end
        end
    end
    -- Past a level takeoff a knock during a long descent can leave the bike
    -- rotating until first contact. Let the rider damp the pitch with the same
    -- spring at reduced damping. Keep the restoring pull within the normal
    -- air control range, and leave commanded rotation, walls and ramps alone.
    if passive_landing and not c.crash and not c.trick_rotation and not c.air_turn_released
        and not c.manual_held and not c.nose_manual_held and steer==0 and c.air_yaw==0
        and M.dot(body_up,world_up)>.7 and recover_pitch(flight,measured,world_up,body_forward,body_left,samples) then
        local raised=math.asin(math.clamp(M.dot(body_forward,world_up),-1,1))
        local rate=M.dot(measured.angular_velocity,body_left)
        local pull=math.clamp(t.balance_stiffness*raised,-t.air_pitch_torque,t.air_pitch_torque)
        local cap=math.min(t.balance_torque_limit,4*t.air_pitch_torque)
        local target=math.clamp(pull-.65*t.balance_damping*rate,-cap,cap)
        local extra=M.mul(body_left,target-M.dot(assist,body_left))
        assist=M.add(assist,extra)
        out.air_control_torque=M.add(out.air_control_torque,extra)
    end
    local prediction=M.copy(measured) local gravity_delta=M.mul(t.gravity,h) prediction.linear_velocity=M.add(prediction.linear_velocity,gravity_delta)
    prediction.linear_velocity=M.add(prediction.linear_velocity,M.mul(measured.linear_velocity,-t.air_drag*M.length(measured.linear_velocity)*h/measured.mass))
    out.pump=pump:step(h,{enabled=c.enabled,operator_available=c.pump_operator_available,supported=out.grounded,inhibited=c.pump_inhibited or c.hop_strength>0,
        input=c.ground_pump,manual=c.manual,nose_manual=c.nose_manual,world_upward_speed=measured.linear_velocity[2],pedal=cadence.pedaling and c.pedal or 0})
    if not out.pump.valid then return result() end
    out.pump_force={0,-measured.mass*out.pump.down_acceleration,0}
    prediction.linear_velocity=M.add(prediction.linear_velocity,M.mul(out.pump_force,h/measured.mass))
    -- Roll the front wheel down with the slope while the back
    -- tyre compresses on the flat. Ease off once the frame is
    -- pitching down fast enough. Keep the usual balance limit.
    if reverse_exit>0 and out.grounded then
        local rate=M.dot(measured.angular_velocity,body_left)
        local need=math.clamp((3.6+0.5*steep_exit-rate)*500,0,1100)
        assist=M.limited(M.add(assist,M.mul(body_left,reverse_exit*need)),t.balance_torque_limit)
        out.balance_torque=assist
    end
    -- A command that stands for two steps carries the rider's couple for both. Ride sets command_steps for a
    -- command that follows a step with none, and that is now the fallback: every command of a ride that goes
    -- every other step, on a runtime whose inbox holds one command, and the command after a single unsent step on
    -- any runtime. A steady ride on an inbox of two has a command every step and never sets it (ride_runtime.lua
    -- command_backpressure). So it was in game trials t21 and t22 (2026-11-14): the trial copy's count of
    -- commands standing for two steps read 0 on every 120-step line of ten rides, and the four that sent each
    -- command behind a queued one, which on an inbox of one go every other step, stood hands off 7 to 13 s with
    -- the y of the bike's left axis within 0.01 after their first second.
    -- The balance spring and the manual laws are forces that act all
    -- the time, and a command that reaches the body one step in two gave half of them. The spring then held 800
    -- N*m a radian against the 904 gravity tips the bike with, and a hands-off bike rolled over: in game t14
    -- (2026-11-14) at 0.466 a second from standing through 0.64 m/s, down 13.6 s after its mount, and in
    -- ride_fall_tests' harness at 0.47 a second at rest and 0.62 at 6 m/s. In game t18 the same day, with the
    -- couple taken twice, the two rides that ran every other step stood hands off 12.5 and 13 s with no lean to
    -- read (the y of the bike's left axis -0.01 on the second's first line and 0.00 after it). Stopped leaning
    -- 0.18, full lock held for the first 1.5 s, the second was back to 0.01 in 6 s, where a ride with a command
    -- every step in the same trial came back from 0.11 in 1 s: slower, and the log does not say why. In t19 one
    -- more such ride held full lock for 1.5 s from 2.98 m/s, up a 7 to 8 percent rise: the heading swung about 58
    -- degrees, the left axis's y read 0.10, 0.19 and then 0.03 on the log's half-second lines, and the speed fell
    -- to 0.20 m/s. A turn entered faster in such a ride has not been seen in game, only in ride_fall_tests'
    -- harness. There a coasting full-lock weave loses speed faster than with a command every step (the work
    -- below; the cause is not found): 1.45 to 1.96 times over 6 s from 5 m/s with the stick flipped every 2 s to
    -- every second, and flipped every half second or quicker the bike is stopped in 6 s or less; at half lock, 1.0
    -- to 1.4 times. A hop popped from a manual has its one-step shove counted twice and kept to
    -- ForceStage's 2000 N*m, landing a few degrees flatter. Only on the ground, one tyre or two: in the air the
    -- turn's brake stops the turn in one step, and taken twice it would turn it back. So in the air such a ride
    -- still gets the couple one step in two, which no trial has looked at.
    local cover=support_mask~=0 and c.command_steps==2 and 2 or 1
    prediction.angular_velocity=M.add(prediction.angular_velocity,M.tensor(measured,M.mul(assist,h*cover),true))
    -- The balance couple is the rider shifting their weight on the bike. That moves energy between the lean and the
    -- speed but cannot make any, and the couple was making it: the spring's work on the lean came back as speed
    -- through the tyres' side forces. In the bike_physics_tests harness, 20 s of coasting from 7.5 m/s with full
    -- lock flipped every second took about 4 kJ from the couple and ended at 6.80 m/s where a straight coast ended
    -- at 3.96; paid as below, it ends at 2.39. So the work the couple does on the lean this step is taken from the speed along the ground, and work
    -- it takes out is given back as far as it is owed. Only the lean: the tyres hold the pitch, and charging the couple's pitch work cost
    -- speed over a 2 cm step in the road. Only on both wheels: a nose manual steered at 7 m/s into a face turned 15
    -- degrees went over sideways (66.6 degrees) when the steps on one wheel were charged too. The first steps of a
    -- touchdown belong to the landing, so manuals, nose manuals and landings keep their own laws.
    if support_mask==3 and balance_frame and out.landing_recovery_mask==0 and not manual_engaged and not nose_engaged then
        -- The work is done on the lean's rate midway through the step. The bike leans about its tyres, so that half
        -- step uses the roll inertia about the line through them (about 96 kg m^2) and not the free body's (10):
        -- with the free body's a weaving coast stopped dead.
        -- A couple taken for two steps does both steps' work on the lean.
        local roll=M.dot(assist,forward)*cover
        local arm=M.sub(measured.center_of_mass,M.mul(M.add(contacts[1].point,contacts[2].point),.5))
        arm=M.sub(arm,M.mul(forward,M.dot(arm,forward)))
        local inertia=M.dot(forward,M.tensor(measured,forward,false))+measured.mass*M.dot(arm,arm)
        local work=roll*(M.dot(measured.angular_velocity,forward)+.5*h*roll/inertia)*h
        local along=M.dot(M.sub(measured.linear_velocity,surface),forward)
        local fade=math.clamp((math.abs(along)-BALANCE_WORK_FADE_LOW)/BALANCE_WORK_FADE_SPAN,0,1) fade=fade*fade*(3-2*fade)
        if fade>0 then
            -- Never more than a quarter of the speed in one step, so one hard catch cannot stop or launch the bike.
            -- Work the couple takes back out of the lean is given back only up to what is owed: the work it put in,
            -- charged from the speed. A lean something else gave the bike, a knock from the side, owes nothing, and its
            -- catch is the rider's to soak up. Given back in full, a knock of 2.5 rad/s about the roll axis rolling
            -- straight at 1.2 m/s sent the bike on .23 m/s faster than it was going, at 1.6 m/s .23 and at 3 m/s .12;
            -- owed, it gains nothing. In a held corner or a weave a knock can still be paid from what the rider's lean is
            -- owed. Knocked at 2 to 3 rad/s from .8 to 7 m/s, a corner held at full lock got at most .033 m/s over the
            -- speed at the knock (2 m/s), .016 to .022 at .8 to 1.6 m/s, and .012 at steer .5. A weave gives more the
            -- slower it flips: knocked at 2 to 3 rad/s either way at six points of the flip, coasting weaves of half,
            -- .7 and full lock flipped every .6 to 2.5 s at 2 to 7 m/s, still under 30 degrees 3 s on, ended at most
            -- .15 m/s faster than the same weave unknocked flipped every second or faster (.065 at 2 m/s, full lock,
            -- .19 at a moment), .22 every 1.1 to 1.5 s, and .497 at full lock every 1.8 s at 7 m/s (.483 at 6.5, .475
            -- at 6, .416 at 5.5; .400 at .7, .236 at half), .574 at a moment. That is mostly the knock moving the weave
            -- against the stick: within 1.5 s the knocked bike rose at most .27 m/s over its speed at the knock past
            -- the unknocked weave's rise (2.5 m/s, full lock every 1.7 s), at 5.5 to 7 m/s .15. A lean that has
            -- stopped moving owes nothing either: without that a weave's credit was kept, and a knock three seconds
            -- after 6 s of weaving at 6 m/s still sent the bike on .08 m/s faster.
            -- The roll's own kinetic energy (a factor of .5 here) is too tight: a coast from 7.5 m/s weaving full lock
            -- every second ended at 1.41 m/s against 2.37 owed in full. A factor of 2 ended a weave of .7 every .6 s from
            -- 6 m/s at 1.87, 4 and 8 both at 1.93 (2.24 owed in full), so at 4 the cap only bites as the lean stops.
            local share=BALANCE_WORK_SHARE*math.abs(along)
            local rate=M.dot(measured.angular_velocity,forward)
            local owed=math.min(prior_credit,BALANCE_CREDIT_ROLL*inertia*rate*rate)
            local paid=-work*fade
            if paid>0 then paid=math.min(paid,owed) end
            local dv=math.clamp(paid/(measured.mass*along),-share,share)
            prediction.linear_velocity=M.add(prediction.linear_velocity,M.mul(forward,dv))
            local energy=measured.mass*along*dv
            credit=math.max(0,owed-energy)
            out.balance_work=-energy
        end
    end
    local new_event=c.hop_event_id>self.last_hop_event
    if new_event and c.enabled and out.grounded and math.clamp(c.hop_strength,0,1)>0 then
        -- An unmodified quick hop leaves along world up. Keep that explicit
        -- request separate from a full-strength flick, which retains this adapter's
        -- agreed-plane direction. Older callers without a kind keep that direction.
        -- Only current supporting tyres may choose the plane; balance normals,
        -- continuation and distant landing rays cannot grant takeoff support.
        local hop_up=world_up
        local front,rear=hop_normals[1],hop_normals[2]
        if c.hop_kind~="quick" and front and rear and M.dot(front,rear)>=math.cos(math.rad(10))
            and M.dot(front,world_up)>=.5 and M.dot(rear,world_up)>=.5 then
            hop_up=M.unit(M.add(front,rear)) or world_up
        end
        if c.hop_side~=0 and not prior_manual and not prior_nose and c.manual==0 and c.nose_manual==0
            and not c.manual_held and not c.nose_manual_held and not c.rotation_reserved and not c.trick_rotation and not c.crash then
            local pop=t.hop_delta_speed*math.clamp(c.hop_strength,0,1)
            local direction=side_pop(measured,body_forward,world_up,front,rear,samples,c.hop_side,pop)
            if direction then hop_up=direction;out.hop_side=c.hop_side end
        end
        -- Normalizing changes direction only. The pop keeps its existing delta-speed and energy from rest.
        out.hop_impulse=M.mul(hop_up,measured.mass*t.hop_delta_speed*math.clamp(c.hop_strength,0,1))
        -- The give-back (Mapping's hop_give_back: an early hop, or R3 on a landing's first grounded updates). Such a
        -- hop pops before the landing has taken the fall out: the pop adds hop_delta_speed to what is left, and once
        -- the tyres separate nothing more is taken out, so in round 16's trials it took off at 3.12 and 2.87 m/s
        -- against 3.39 from rest. It also gets back the speed the bike still has into the ground under its supporting
        -- tyres, along their mean normal and against that ground's own motion (the sample's surface velocity, not the
        -- solver's biased copy), up to HOP_GIVE_BACK_LIMIT. Only on ground at least landing.floor_cosine near world
        -- up: on a steeper face that speed is the bike running into it. With the study's 0.9 the cap could go 0.42 m/s
        -- sideways on a side slope (round 17's skeptic), and the study measured pitch 52 to 58 after 25 degree landings.
        -- Each tyre is gated, not their mean: with only the mean, a front tyre meeting a 30 degree kerb face with the
        -- rear on flat gave the cap back while the bike rolled at 4 m/s with no fall at all (round 17's physics review,
        -- probe_bp3: 0.69 at 20 degrees, 1.0 at 30 and 35), and a landing hop onto a kicker's foot rose 0.98 m.
        if c.hop_give_back then
            local front_surface=front and samples[1].contact.surface_velocity
            local rear_surface=rear and samples[2].contact.surface_velocity
            local n=front and rear and M.unit(M.add(front,rear)) or front or rear
            if n and (not front or M.dot(front,world_up)>=landing.floor_cosine) and (not rear or M.dot(rear,world_up)>=landing.floor_cosine) then
                local ground=front_surface and rear_surface and M.mul(M.add(front_surface,rear_surface),.5) or front_surface or rear_surface
                local back=math.clamp(-M.dot(M.sub(measured.linear_velocity,ground),n),0,HOP_GIVE_BACK_LIMIT)
                if back>0 then
                    out.hop_impulse=M.add(out.hop_impulse,M.mul(n,measured.mass*back))
                    out.hop_give_back=back
                end
            end
        end
        prediction.linear_velocity=M.add(prediction.linear_velocity,M.mul(out.hop_impulse,1/measured.mass)) out.hop_applied=true out.hop_event_id=c.hop_event_id out.hop_kind=c.hop_kind
    end
    out.wheels=M.copy(wheels)
    local drive_cover=c.command_steps==2 and 2 or 1
    for i=1,2 do
        -- The contact-free drive stage needs an axle, not a fabricated clear plane.
        -- Rolling resistance slows a wheel by its load, and stops it without ever turning it backward.
        local spin=out.wheels[i].angular_speed
        local rolling=-(spin>=0 and 1 or -1)*math.min(t.rolling_resistance*prior_load[i]*wheels[i].radius*h,math.abs(spin)*wheels[i].inertia)
        -- The pedal's torque and the brake's (below) stand for the same steps, on the ground and in the air.
        -- Rolling resistance and the rear brake's grip limit read the last load, which already carries both
        -- steps' weight: 2079 N for the 1039 N bike and rider in ride_fall_tests' harness. In game t14 A gave
        -- 1.1 m/s2 in the ride that ran every other step and 2.2 to 2.4 in the others; in t18, with this, one
        -- press of A for a second took such a ride from a standstill, 0.08 to 2.27 m/s, and in t19 two more took
        -- another from a standstill, 0.08 to 1.77 m/s in 1 s up a 7 percent rise and 0.08 to 3.39 m/s in 2 s up
        -- an 8 percent rise. One t18 press of 2 s, on ground rising 2.7 to 8.8 percent after a drop in speed the
        -- log does not explain, gave only about 0.7 m/s2. B in such a ride has been pressed only at a standstill
        -- in game, in both trials: in that harness it leaves the bike within 0.25 m/s of a command every step
        -- after half a second from 5 m/s.
        local b,w=Tire.axle_couple(prediction,out.wheels[i],wheel_axes[i],(i==2 and pedal*t.pedal_torque*drive_cover or 0)*h+rolling)
        if not b then return result() end prediction=b out.wheels[i]=w
    end
    local actuated,actuated_wheels=M.copy(prediction),M.copy(out.wheels)
    out.pre_contact_prediction=M.copy(actuated) out.pre_contact_prediction_available=true
    local effects
    -- Last step's load, and no cap in the air, so B still stops the wheels there.
    local rear_grounded=contacts[2].status=="hit" and not contacts[2].normal_only
    local rear_limit=rear_grounded and t.rear_brake_load_share*t.friction.longitudinal_friction*prior_load[2]*wheels[2].radius or nil
    -- On its front wheel past the balance the front brake's pull at the contact pitches the bike on over the bars,
    -- so the rider holds it off there: full at the hold, none past the balance.
    local front_limit=nose_engaged and not rear_support and t.front_brake_torque*math.clamp(nose_d/t.nose_brake_fade,0,1) or nil
    -- In fakie the front wheel trails and braking unloads it. Limit
    -- the brake by its last load so the bars can still guide the tyre.
    if speed< -1 and braking and contacts[1].status=="hit" and not contacts[1].normal_only
        and not manual_engaged and not nose_engaged then
        local share=1-t.rear_brake_load_share*math.min(1,2*corner)
        front_limit=share*t.friction.longitudinal_friction*prior_load[1]*wheels[1].radius
    end
    local slide_share=1
    -- Braking through a fast reversal unloads the rear tyre just as
    -- it needs grip across the road. Ease both brakes while it slides.
    if c.enabled and braking and speed>BRAKE_RELIEF_LOW and rear_limit and not manual_engaged and not nose_engaged
        and not popping and not prior_turn.flying and not prior_landed and skid==0 then
        local relative=M.sub(M.point_velocity(measured,contacts[2].point),contacts[2].surface_velocity)
        local slip=math.abs(M.dot(relative,wheel_axes[2]))
        -- The normal weave reaches .097 m/s laterally. Leave it alone
        -- and keep at least a fifth of the brake through a hard slide.
        local relief=math.clamp((speed-BRAKE_RELIEF_LOW)/BRAKE_RELIEF_SPAN,0,1)
        -- A quarter-turn landing already gives the tyres room to slide
        -- sideways. On a steep descent, easing off as speed builds can
        -- let the bike accelerate with B held. Keep the downhill brake
        -- as the stick centres. Both tyres are still limited by grip.
        if bank_slide>0 and grade_brake<0 then relief*=1+grade_brake end
        slide_share=1-.8*math.clamp((slip-.10)/.10,0,1)*relief
        front_limit=t.front_brake_torque*slide_share
        rear_limit*=slide_share
    end
    -- A tyre that bites sideways at speed can tip the rider over. After a
    -- spin, let the tyres slide until lateral speed falls. Only lateral
    -- grip changes, on this solve only, with no added angular impulse.
    local solve_t,rear_friction=t,nil
    -- Jumping straight out of a skid does not remove the sideways speed.
    -- Count down the existing slide through the hop. A rail, crash or
    -- wheel brush ends it, and the next landing must still be sliding.
    if skid>0 and c.enabled and not c.crash and not c.air_turn_released and
        (skid_launch and out.hop_applied or support_mask==0 and
            (prior_turn.pop>=0 or prior_turn.flying and prior_turn.touch==0)) then
        self.skid_seconds=math.max(0,skid-h)
    end
    if c.enabled and support_mask~=0 and balance_frame and not manual_engaged and not nose_engaged
        and not out.hop_applied and not c.air_turn_released and not c.crash and not c.trick_rotation then
        -- Even within 12 degrees of a 180, a fast landing can slide at over 2 m/s.
        local touchdown=prior_turn.flying and prior_turn.active and prior_turn.touch==0 and (not prior_turn.aligned or manual_speed<0)
            and math.abs(prior_turn.turned)>=math.rad(15)
        if touchdown or skid>0 then
            local slip=M.dot(M.sub(measured.linear_velocity,surface),M.cross(up,forward))
            local slide=math.abs(slip)
            if touchdown then
                -- A fast reverse landing can still be sliding sideways when
                -- the usual 1.4 seconds expire. Estimate how long the tyres
                -- need at sliding grip. The first clean bite still ends it.
                local decel=math.max(1,SKID_GRIP*t.friction.lateral_friction*M.length(t.gravity))
                local extra=math.clamp(slide/decel-SKID_SECONDS,0,SKID_MAX-SKID_SECONDS)
                skid=SKID_SECONDS+extra*math.clamp(-manual_speed/2,0,1)
            end
            -- Near 3 m/s, a first bite with both tyres used to need more
            -- torque than the rider could give before the next R3 hop.
            -- Ease that impact without softening the forward ride-out.
            local impact=touchdown and support_mask==3 and M.dot(up,world_up)>.98
            local low,high=impact and 1.8 or SKID_START,impact and 3.2 or SKID_FULL
            -- Rolling backwards after a partial spin, the tyres can catch
            -- and tip the bike as the slide slows through 2.4 m/s. Blend
            -- grip back over a wider range at higher reverse speeds.
            local reverse=math.clamp((-manual_speed-1)/3,0,1)
            low-=1.4*reverse
            local cut=math.clamp((slide-low)/(high-low),0,1)
            if cut>0 then
                self.skid_seconds=math.max(0,skid-h*cover)
                solve_t=table.clone(t)
                solve_t.friction=table.clone(t.friction)
                local grip=SKID_GRIP
                if support_mask~=3 then
                    -- When a single tyre takes a pitched landing, the sideways
                    -- impulse can roll the bike over before the other tyre lands.
                    -- Let it slide more from about 10 to 20 degrees off the road.
                    local rise=math.abs(M.dot(body_forward,up))
                    grip*=.5-.3*math.clamp((rise-.17)/.17,0,1)
                end
                solve_t.friction.lateral_friction*=1-(1-grip)*cut
                -- In reverse the rear tyre leads. If it grips first it can
                -- turn the bike further across the slide. Allow some extra
                -- slip there in proportion to the difference in sideways
                -- speed between axles. Give steering and braking priority.
                -- Fade the effect toward a broadside landing. Cutting it out
                -- at a speed ratio of .6 let a 126 degree spin unwind by 64
                -- degrees, turning nearly all the backward roll into slip.
                local leading=math.clamp(-manual_speed/slide/.6,0,1)
                if support_mask==3 and leading>0 and reverse>0 and not braking and math.abs(steer)<.5 then
                    local across=math.sign(slip)*M.dot(measured.angular_velocity,up)*t.wheelbase
                    if across>0 then
                        -- Once the tyres are sliding freely, a faster slide
                        -- should not dilute the response to the same yaw.
                        local ease=leading*reverse*(1-2*math.abs(steer))*cut*math.min(.8,7*across/math.min(slide,SKID_FULL))
                        rear_friction=table.clone(solve_t.friction)
                        rear_friction.lateral_friction*=1-ease
                    end
                end
            end
        end
    end
    if slide_grip<1 and slide_grip*t.friction.lateral_friction<solve_t.friction.lateral_friction then
        if solve_t==t then
            solve_t=table.clone(t)
            solve_t.friction=table.clone(t.friction)
        end
        solve_t.friction.lateral_friction=slide_grip*t.friction.lateral_friction
        if rear_friction and rear_friction.lateral_friction>solve_t.friction.lateral_friction then rear_friction=nil end
    end
    -- Braking changes how the front tyre solves grip and load together.
    -- On a steep bank that can push the tyre clear as the rear drops.
    -- Give just that loaded front tyre the usual firm rolling spring.
    if fast_bank>0 and nose_engaged and not rear_support and braking and prior_load[1]>0 then
        local spring=t.recovery_fraction/(landing.stiffness*h*h)
        contacts[1].normal_softness=math.max(contacts[1].normal_softness or 0,fast_bank*spring)
    end
    -- On a bank the first tyre can switch from the impact cushion
    -- to a rigid contact while the far wheel is still in the air.
    -- Keep some compliance on that tyre as the frame pitches
    -- into the slope. A rigid impulse can bounce it clear for three ticks.
    if bank_slide>1.1 and landing_selected and (support_mask==1 or support_mask==2)
        and math.abs(M.dot(contacts[support_mask].forward,world_up))>.2 and out.grounded then
        local tyre=contacts[support_mask]
        local spring=t.recovery_fraction/(landing.stiffness*h*h)
        -- Give the first wheel more travel under reverse steering so
        -- it does not kick the other wheel away from the ramp.
        local reverse_steer=math.clamp(-manual_speed,0,1)*math.clamp(math.abs(steer)/.2,0,1)
        -- On banks steeper than 30 degrees, the first tyre can
        -- rebound before the second touches. Ease that contact only
        -- during the initial slide and only on a rideable bank.
        local up=M.dot(tyre.normal,world_up)
        local steep=up>=.8 and math.clamp((0.866-up)/0.041,0,1) or 0
        -- With the bike facing uphill, releasing the front spring
        -- at 0.35 s can launch it a step before the rear touches.
        -- Let it wind down over six more steps while the rear closes
        -- on the same bank. Neither wheel gets extra contact range.
        -- Fade this out across 34 to 33 degrees. On shallower banks
        -- a softer spring here can start a second bounce.
        local travel=bank_slide>1.2 and 1 or 0
        if travel==0 and support_mask==1 and steep>0 and up<.84
            and M.dot(tyre.forward,world_up)>.2 then
            local rear=samples[2]
            local face=rear.contact
            if face.status=="hit" and rear.separation>0 and rear.separation<0.12
                and M.dot(face.normal,tyre.normal)>.995 and M.length(face.surface_velocity)<=landing.stationary_speed
                and M.dot(M.point_velocity(measured,face.point),face.normal)<0 then
                travel=math.clamp((bank_slide-1.1)*10,0,1)*math.min(1,(.84-up)*100)
            end
        end
        if travel>0 then
            local scale=1.5+.9*reverse_steer+1.55*steep
            tyre.normal_softness=math.max(tyre.normal_softness or 0,spring*scale*travel)
        end
    end
    -- The ordinary brakes together cannot hold the bike on a 25 degree
    -- ramp. Use more of the downhill tyre's grip and leave the uphill
    -- tyre room to steer. The contact solver still caps both by traction.
    if grade_brake~=0 then
        if solve_t==t then solve_t=table.clone(t) end
        local backward=grade_brake>0
        local gain=math.abs(grade_brake)
        local friction=t.friction.longitudinal_friction*slide_share
        local front=(backward and .55 or .8)*friction*prior_load[1]*wheels[1].radius/drive_cover
        local rear=(backward and .8 or .55)*friction*prior_load[2]*wheels[2].radius
        if backward then
            solve_t.rear_brake_torque*=1+gain*7/3
        else
            solve_t.front_brake_torque*=1+gain*1.5
        end
        -- Keep the fast-slide restriction at full grade assistance too.
        if slide_share<1 then front=math.min(front,solve_t.front_brake_torque*slide_share) end
        local cap=front_limit or t.front_brake_torque
        front_limit=cap+(front-cap)*gain
        rear_limit+=(rear-rear_limit)*gain
    end
    -- On a rear-first half turn the tyre grips below the rider and
    -- can roll the frame back and forth as the front comes down.
    -- Bend the knees briefly to shorten the lever without cutting grip.
    if bank_rise and bank_fakie and bank_rise<0 and bank_brake>CROSS_BRAKE_SECONDS-.65
        and contacts[1].status=="hit" and contacts[2].status=="hit"
        and M.dot(contacts[1].normal,contacts[2].normal)>.995
        and M.length(samples[1].contact.surface_velocity)<=landing.stationary_speed
        and M.length(samples[2].contact.surface_velocity)<=landing.stationary_speed then
        local remaining=bank_brake-(CROSS_BRAKE_SECONDS-.65)
        local crouch=.2*math.clamp(-bank_rise/.05,0,1)*math.clamp(remaining/.3,0,1)
        contacts[1].crouch,contacts[2].crouch=crouch,crouch
    end
    -- B and the front brake's hold for the steps the command stands for (drive_cover above).
    prediction,out.wheels,effects=Solver.solve(h,prediction,out.wheels,contacts,solve_t,brake*drive_cover,wheel_axes,rear_limit,
        front_limit and front_limit*drive_cover,rear_friction)
    if not prediction then return result() end
    local base_linear=M.sub(M.mul(M.sub(M.sub(actuated.linear_velocity,measured.linear_velocity),gravity_delta),measured.mass),out.hop_impulse)
    local base_angular=M.tensor(measured,M.sub(actuated.angular_velocity,measured.angular_velocity),false)
    local contact_linear=M.mul(M.sub(prediction.linear_velocity,actuated.linear_velocity),measured.mass)
    local contact_angular=M.tensor(measured,M.sub(prediction.angular_velocity,actuated.angular_velocity),false)
    -- A released turn remains active until the wheels touch. Let the rider
    -- brace once the yaw has settled on a deep drop over a single bank.
    -- Judge the remaining turn on the takeoff plane. A full revolution
    -- comes back onto the same line. A half turn can also line up,
    -- but the rider needs a straighter approach to brace in reverse.
    local brace,heading_error=0,math.pi
    local same_bank=out.landing_approach_mask~=0 and prior_turn.flying
        and prior_turn.plane and M.dot(measured.center_of_mass,prior_turn.plane)<prior_turn.height-1.5
        and samples[1].contact.status=="hit" and samples[2].contact.status=="hit"
        and M.length(samples[1].contact.surface_velocity)<=landing.stationary_speed
        and M.length(samples[2].contact.surface_velocity)<=landing.stationary_speed
        and M.dot(contacts[1].normal,contacts[2].normal)>.995
        and math.abs(M.dot(M.sub(samples[1].contact.point,samples[2].contact.point),contacts[1].normal))<.05
    if same_bank and prior_turn.active and prior_turn.dropped and prior_turn.settled
        and c.air_yaw==0 and math.abs(M.dot(measured.angular_velocity,body_up))<SETTLED_RATE then
        local cross_slope=math.abs(M.dot(M.cross(contacts[1].normal,contacts[1].forward),world_up))
        local plane,heading=prior_turn.plane,prior_turn.heading
        local start=heading and M.unit(M.sub(heading,M.mul(plane,M.dot(heading,plane))))
        local finish=M.unit(M.sub(body_forward,M.mul(plane,M.dot(body_forward,plane))))
        if start and finish then heading_error=math.acos(math.clamp(M.dot(start,finish),-1,1)) end
        local alignment=math.clamp((math.rad(40)-heading_error)/math.rad(15),0,1)
        if start and finish and heading_error>math.rad(165) and M.dot(measured.linear_velocity,start)>1 then
            alignment=math.clamp((heading_error-math.rad(165))/math.rad(8),0,1)
        end
        brace=alignment*math.clamp((cross_slope-.08)/.2,0,1)
    end
    -- A landing cushion pushing normal to a bank also shoves the rider downhill.
    -- Have the rider resist that slip through the same centre of mass.
    -- On an angled landing, use the remaining grip to soften the first
    -- tyre bite. Stop at zero slip and leave normal and angular impulses alone.
    if out.landing_approach_mask~=0 and prior_turn.flying and not prior_turn.wall
        and M.dot(measured.linear_velocity,world_up)<-landing.settle_speed
        and (brace>0 or not turn_active and not prior_turn.active)
        and not c.crash and not c.air_turn_released and not c.rotation_reserved and not c.trick_rotation
        and not c.manual_held and not c.nose_manual_held and not manual_engaged and not nose_engaged
        and steer==0 and not popping then
        if brace>0 then
            bank_fakie=heading_error>math.pi/2
            bank_gain=bank_fakie and brace or math.clamp((math.rad(30)-heading_error)/math.rad(5),0,1)
            if bank_gain>0 and M.dot(contacts[1].normal,world_up)>.89 then
                bank_brake,bank_rise=1.25,nil
            end
        end
        -- Only brace straight drops and settled half turns across one
        -- steep face. Leave angled slides and the rider's steering alone.
        if same_bank and (not prior_turn.active or brace>0 and bank_fakie) then
            local slope=M.dot(contacts[1].normal,world_up)
            local rise=M.dot(contacts[1].forward,world_up)
            if slope>.8 and slope<=.89 and math.abs(rise)<.105 then
                bank_fakie=prior_turn.active
                bank_brake,bank_rise,bank_gain=CROSS_BRAKE_SECONDS,rise,bank_fakie and brace or 1
            end
        end
        for i=1,2 do
            local load=effects[i].solved.approach_impulse or 0
            if load>0 then
                local contact=contacts[i]
                local across=M.cross(contact.normal,contact.forward)
                local bank=M.dot(across,world_up)
                local uphill=M.mul(across,math.sign(bank))
                local slip=-M.dot(M.add(actuated.linear_velocity,M.mul(contact_linear,1/measured.mass)),uphill)
                if slip>0 then
                    local grip=prior_turn.active and brace*t.friction.lateral_friction
                        or math.min(t.friction.lateral_friction,math.abs(bank)/M.dot(contact.normal,world_up))
                    contact_linear=M.add(contact_linear,M.mul(uphill,math.min(slip*measured.mass,load*grip)))
                end
            end
        end
    end
    local force_budget,torque_budget=t.force_limit*h*(1-1e-6),t.torque_limit*h*(1-1e-6)
    local amount=math.min(fraction(base_linear,contact_linear,force_budget),fraction(M.add(base_linear,out.hop_impulse),contact_linear,force_budget),fraction(base_angular,contact_angular,torque_budget))
    for i=1,2 do amount=math.min(amount,fraction({actuated_wheels[i].angular_speed,0,0},{braking and out.wheels[i].angular_speed-actuated_wheels[i].angular_speed or effects[i].spin,0,0},t.wheel_speed_limit)) end
    if amount<0 then return result("output_limit") end out.contact_scale=amount
    out.linear_impulse=M.add(base_linear,M.mul(contact_linear,amount)) out.angular_impulse=M.add(base_angular,M.mul(contact_angular,amount))
    out.force=M.mul(out.linear_impulse,1/h) out.torque=M.mul(out.angular_impulse,1/h)
    out.motor_torque=M.sub(M.mul(base_angular,1/h),M.mul(assist,cover)) out.contact_torque=M.mul(contact_angular,amount/h)
    for i=1,2 do
        out.wheels[i].angular_speed=actuated_wheels[i].angular_speed+amount*(braking and out.wheels[i].angular_speed-actuated_wheels[i].angular_speed or effects[i].spin)
        out.brake_impulse[i]=amount*effects[i].brake out.normal_impulse[i]=amount*effects[i].solved.normal_impulse out.normal_load[i]=out.normal_impulse[i]/h
        out.longitudinal_impulse[i]=amount*effects[i].solved.longitudinal_impulse out.lateral_impulse[i]=amount*effects[i].solved.lateral_impulse
        out.approach_normal_impulse[i]=amount*(effects[i].solved.approach_impulse or 0)
        out.approach_normal_force[i]=out.approach_normal_impulse[i]/h
    end
    if not M.vec(out.force) or not M.vec(out.torque) or M.length(out.force)>t.force_limit or M.length(M.mul(M.add(out.linear_impulse,out.hop_impulse),1/h))>t.force_limit or
        M.length(out.torque)>t.torque_limit or math.abs(out.wheels[1].angular_speed)>t.wheel_speed_limit or math.abs(out.wheels[2].angular_speed)>t.wheel_speed_limit then return result("output_limit") end
    if new_event then self.last_hop_event=c.hop_event_id end
    if support_mask~=0 and not out.hop_applied and c.enabled then
        for i=1,2 do next_normals[i].normal_load=out.normal_load[i] end self.normals=next_normals self.travel_direction=direction~=0 and direction or prior_direction
    end
    local loaded=false for i=1,2 do loaded=loaded or (out.normal_load[i]>0 and F.eligible_support(measured,samples[i],.005,t.maximum_penetration)) end
    if loaded and not out.hop_applied then reservation(air,c.recovery_step_verified,c.enabled,true,intent,launch) end
    self.air=air out.air_rotation_reserved=air.reserved==true
    if c.enabled then
        self.steering={valid=true,angle=out.front_steer_angle,corner=corner,roll_recovery=roll_recovery,fakie=fakie,carve=carving and out.turning_lean_angle or nil}
        if bank_slide>0 then
            -- Allow a brief skip while the other tyre comes down.
            local gap=support_mask==0 and (prior_steering.slide_gap or 0)+h or 0
            if gap<.15 then self.steering.bank_slide,self.steering.slide_gap=bank_slide,gap end
        end
        if bank_brake>0 then
            self.steering.bank_brake,self.steering.bank_gain=bank_brake,bank_gain
            self.steering.bank_fakie=bank_fakie
            self.steering.bank_rise=bank_rise
            if support_mask==0 and brace==0 then self.steering.bank_gap=(prior_steering.bank_gap or 0)+1 end
        end
        if free and nose_engaged then self.steering.nose_grip=grip end
        if set_down>0 then self.steering.set_down=set_down end
        -- Forget the old line immediately when the rider steers or hops.
        if rear_bank>0 and steer==0 and not out.hop_applied then
            self.steering.manual_line=prior_steering.manual_line or forward
        end
        -- Keep the steer through at most two missed contacts. Neither an
        -- airborne sample nor the history alone can apply a steering torque.
        if can_recover and not out.hop_applied then
            if nose_carving then self.steering.nose_recovery=3
            elseif not front_support and nose_recovery>1 then self.steering.nose_recovery=nose_recovery-1 end
        end
    end
    self.brake_share=brake_share self.brake_squeeze=brake self.lean_credit=credit
    -- A deliberate hop at riding speed starts a new attempt even if the
    -- previous manual came down before the rider clicked the stick.
    if free and out.hop_applied and manual_speed>=t.manual_start_speed then slowed,nose_slowed=false,false end
    self.free_lift=free and not out.hop_applied and (manual_engaged or nose_engaged) and (support_mask==3 or self.free_lift)
    self.nose_throw_cap=free and nose_engaged and nose_cap or nil
    out.manual_active=manual_engaged out.manual_offset=manual_d self.manual_engaged=manual_engaged self.manual_slowed=slowed
    self.manual_throw_seconds=manual_engaged and (free or not front_support and manual_d>t.manual_hold_back) and prior_throw+h or 0
    self.manual_risen=risen self.manual_ground=manual_ground
    -- The admitted input strength is positive even when its target sits behind the contact at a negative offset.
    self.manual_held_amount=manual_intent_allowed and manual_wanted and manual_law and manual_target_amount or 0
    out.nose_manual_active=nose_engaged out.nose_manual_offset=nose_d self.nose_engaged=nose_engaged self.nose_slowed=nose_slowed
    self.nose_throw_seconds=nose_engaged and (free or not rear_support and nose_d>t.nose_hold_forward) and prior_nose_throw+h or 0
    self.nose_risen=nose_risen self.nose_ground=nose_ground self.nose_bars_on_path=bars_on_path
    self.nose_catch_spent=nose_engaged and not rear_support and prior_nose_catch+(nose_catching and h or 0) or 0
    -- This scalar travels with the preview and is adopted only with that accepted controller state.
    self.nose_held_amount=nose_intent_allowed and nose_wanted and (free or out.manual_target_offset>0) and nose_target_amount or 0
    -- The air hold's clock: 0 on a step on the front with the rear up, counting in the air after one, off otherwise.
    if out.hop_applied or free then self.nose_air_clock,self.nose_air_target=-1,0
    elseif nose_engaged and not rear_support then self.nose_air_clock,self.nose_air_target=0,nose_air_aim or prior_nose_air_target
    elseif support_mask==0 and prior_nose_air>=0 then self.nose_air_clock,self.nose_air_target,self.nose_ground=prior_nose_air+h,prior_nose_air_target,prior_nose_ground
    else self.nose_air_clock,self.nose_air_target=-1,0 end
    -- The air turn's flight for the next step: a pop starts the wait for one, a step in the air is one, a touch of
    -- the ground keeps it (AIR_TURN_TOUCH), and a landing the turn still had starts the wait for its next one.
    if out.hop_applied then
        local going=speed<0 and M.mul(body_forward,-1) or body_forward
        local f=no_flight() f.pop,f.speed=0,math.abs(speed)
        -- Only R3 during a rising throw or ramp entry gets follow-through.
        -- A held balance, a short flick and a natural launch keep their pitch.
        if c.hop_kind=="quick" and c.hop_strength==1 and (manual_engaged or nose_engaged)
            and M.dot(up,world_up)>.94 and (manual_engaged and -1 or 1)*M.dot(measured.angular_velocity,body_left)>.35 then
            f.lift_up=up
        elseif ramp_pop then
            f.lift_up=world_up
            f.ramp_lift=true
        end
        f.below=falling_ground(next_normals,going,world_up) f.face=steep_face(next_normals,going,world_up,t.air_turn_face) self.air_turn=f
    elseif support_mask==0 then self.air_turn=flight or no_flight()
    elseif prior_turn.flying and prior_turn.touch<AIR_TURN_TOUCH then prior_turn.touch+=1 prior_turn.lift_up=nil prior_turn.rear_edge=nil self.air_turn=prior_turn
    elseif prior_turn.pop>=0 and prior_turn.pop+h<=AIR_TURN_POP then
        local f=no_flight() f.pop,f.speed,f.below,f.face=prior_turn.pop+h,prior_turn.speed,prior_turn.below,prior_turn.face
        f.lift_up=prior_turn.lift_up f.ramp_lift=prior_turn.ramp_lift self.air_turn=f
    elseif prior_turn.flying and prior_turn.active and not prior_turn.settled then
        local f=no_flight() f.spun=0 f.turned=prior_turn.turned f.dropped=prior_turn.dropped
        self.air_turn=f
    elseif prior_turn.spun>=0 and prior_turn.spun+h<=AIR_TURN_POP then
        local f=no_flight() f.spun=prior_turn.spun+h f.turned=prior_turn.turned f.dropped=prior_turn.dropped
        self.air_turn=f
    else self.air_turn=no_flight() end
    -- Keep a steady stick from immediately carving out of an aligned landing.
    local turned_round=support_mask~=0 and prior_turn.flying and prior_turn.active and prior_turn.aligned
        and prior_turn.touch>=AIR_TURN_TOUCH and not prior_turn.dropped and math.abs(prior_turn.turned)>=TURN_LANDED_ROUND
    local held=c.enabled and math.abs(steer)>=t.air_turn_deadband
    local since=M.finite(self.turn_landed_seconds) and self.turn_landed_seconds+h or math.huge
    if held and turned_round then self.turn_landed,self.turn_landed_steer,self.turn_landed_seconds=true,steer,0
    elseif held and prior_landed and since<=TURN_LANDED_SECONDS and M.finite(self.turn_landed_steer)
        and math.abs(steer-self.turn_landed_steer)<=t.air_turn_deadband then self.turn_landed,self.turn_landed_seconds=true,since
    else self.turn_landed,self.turn_landed_steer,self.turn_landed_seconds=false,0,0 end
    self.pump=pump self.pedal_latch=next_latch out.valid=true out.issue="none" return out
end
function Controller:_recovery_mask(h,body,samples,c,baseline)
    local t=self.tuning
    if not c.recovery_step_verified or not c.enabled or baseline.balance_support_mask==3 or baseline.hop_applied or c.hop_strength>0 or
        c.manual~=0 or c.nose_manual~=0 or c.steer~=0 or c.air_yaw~=0 then return 0 end
    local q=M.normalized(body.orientation) local up,forward=M.turn(q,{0,1,0}),M.turn(q,{0,0,1})
    local gravity_up=M.unit(M.mul(t.gravity,-1)) if not gravity_up then return 0 end
    local platform,mask={0,0,0},0
    for i=1,2 do
        local prior,s=self.normals[i],samples[i] local contact=s.contact
        if not prior.valid or not prior.recovery_seeded or not prior.verified_plane or prior.normal_load<=0 or not s.verified_plane or contact.status~="hit" or
            not s.balance_normal_available or baseline.normal_load[i]<=0 or s.separation>=0 or prior.separation>=0 or s.separation<=prior.separation or
            prior.recovery_velocity<=0 or prior.recovery_seconds+h>.2 then return 0 end
        local basis,face=M.basis(contact.normal,contact.forward),M.unit(s.balance_normal)
        if not basis or not face or M.dot(face,basis.normal)<math.cos(.002) or M.dot(prior.normal,basis.normal)<math.cos(.002) or
            M.dot(prior.balance_normal,face)<math.cos(.002) or M.dot(up,face)<.95 or M.dot(face,gravity_up)<.5 then return 0 end
        local delta=M.sub(M.sub(contact.point,prior.point),M.mul(prior.surface_velocity,h))
        if M.length(delta)>F.wheel_radius or math.abs(M.dot(delta,prior.normal))>.0025 or math.abs(M.dot(delta,basis.normal))>.0025 or
            M.length(M.sub(contact.surface_velocity,prior.surface_velocity))>1e-6 then return 0 end
        local relative=M.sub(M.point_velocity(body,contact.point),contact.surface_velocity)
        local opening,gravity_normal=M.dot(relative,basis.normal),M.dot(t.gravity,basis.normal)
        local allowance=math.min(.025,-gravity_normal*h*t.recovery_fraction)
        if not M.vec(relative) or opening<=0 or gravity_normal>=0 or math.abs(opening-prior.recovery_velocity)>allowance then return 0 end
        platform=M.add(platform,contact.surface_velocity)
        if not F.eligible_support(body,s,.005,t.maximum_penetration) then mask=bit32.bor(mask,2^(i-1)) end
    end
    local speed=M.dot(M.sub(body.linear_velocity,M.mul(platform,.5)),forward)
    if self.travel_direction~=0 and speed*self.travel_direction<0 then return 0 end return mask
end
function Controller:_adopt(other)
    self.last_hop_event=other.last_hop_event self.normals=other.normals self.landing_impact=other.landing_impact self.landing_bank=other.landing_bank self.travel_direction=other.travel_direction
    self.air=other.air self.steering=other.steering self.pump=other.pump self.pedal_latch=other.pedal_latch
    self.brake_share=other.brake_share self.brake_squeeze=other.brake_squeeze self.lean_credit=other.lean_credit
    self.manual_engaged=other.manual_engaged
    self.manual_throw_seconds=other.manual_throw_seconds self.manual_risen=other.manual_risen self.manual_slowed=other.manual_slowed
    self.manual_ground=other.manual_ground
    self.manual_held_amount=other.manual_held_amount
    self.nose_engaged=other.nose_engaged self.nose_throw_seconds=other.nose_throw_seconds self.nose_risen=other.nose_risen
    self.nose_slowed=other.nose_slowed self.nose_ground=other.nose_ground self.nose_catch_spent=other.nose_catch_spent
    self.nose_air_clock=other.nose_air_clock self.nose_air_target=other.nose_air_target self.nose_bars_on_path=other.nose_bars_on_path
    self.free_lift=other.free_lift self.nose_throw_cap=other.nose_throw_cap
    self.nose_held_amount=other.nose_held_amount
    self.skid_seconds=other.skid_seconds
    self.air_turn=other.air_turn self.turn_landed=other.turn_landed self.turn_landed_steer=other.turn_landed_steer self.turn_landed_seconds=other.turn_landed_seconds
end
function Controller:step(h,body,wheels,samples,controls,speculative)
    local c=F.controls(controls) local baseline_controller=self:clone()
    for _,proof in speculative or {} do
        if proof.selected then
            -- The private speculative normal law is deliberately outside this
            -- ordinary-kernel slice. Never silently fall back to invented support.
            c.contact_compliance_available=true
            c.landing_contact_compliance_selected=false
        end
    end
    local baseline=baseline_controller:_impl(h,body,wheels,samples,c,0)
    local mask=baseline.valid and self:_recovery_mask(h,body,samples,c,baseline) or 0
    if mask~=0 then
        local assisted_controller=self:clone() local assisted=assisted_controller:_impl(h,body,wheels,samples,c,mask)
        if assisted.valid and M.finite(assisted.normal_load[1]) and M.finite(assisted.normal_load[2]) and assisted.normal_load[1]>0 and assisted.normal_load[2]>0 then
            self:_adopt(assisted_controller) return assisted
        end
    end
    self:_adopt(baseline_controller) return baseline
end
-- The eventual native adapter must adopt this model copy only after actual SDK
-- acceptance/receipts; a preview does not consume the committed event/history.
function Controller:preview(h,body,wheels,samples,controls,speculative)
    local candidate=self:clone() return candidate:step(h,body,wheels,samples,controls,speculative),candidate
end
return F
