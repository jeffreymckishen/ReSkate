-- Inactive subordinate: Core alone owns Source, body, Follow and lifecycle.
-- Construction and observation make no native calls while this literal is false.
local ACTIVATION_QUALIFIED = true
local Mapping = require("./ride_input_mapping")
local Forces = require("./forces")
local M = require("./force_math")
local Identity = require("./lease_identity")
local Geometry = require("./bike_geometry")
local InFlight = require("./ride_inflight")
local TrickAdapter = require("./trick_adapter")
local ModScore = require("./score_runtime")
local MeasuredLanding = require("./measured_landing")
local HeldScore = require("./held_score")
local GrindProbe = require("./grind_probe")
local Grind = require("./grind_runtime")
local Ride, Object = {}, {}
Ride.controller_input = table.freeze({settle_full_flick=true})
-- Each Ride's state, which the Ride keeps through its own metatable (HOLDER). Luau's weak keys are not ephemerons:
-- the table would still mark a state, and a state reaches its own Ride (its api leads back to the Core that holds it),
-- so with weak keys alone every Ride of the launch stayed, with its Core. Weak both ways, the table keeps nothing.
local states = setmetatable({}, {__mode="kv"})
local HOLDER = {}
local MAX_SAFE = 9007199254740991
-- The most commands Ride holds whose receipts it has not acknowledged. The SDK's receipt ring has four rows, queued
-- ones included, and Core takes no fourth of its own (bike_runtime_core.lua FORCE_PIPELINE_CAPACITY), so with three
-- here no submit meets a full ring. In ride_fall_tests' model of the SDK's inbox a steady ride holds two after each
-- submit, whichever way its frames run: the command just sent and the one before it, whose receipt cannot be
-- acknowledged before the sample after its step has been read. The game's logs do not count what Ride holds. In
-- trials t21 and t22 (2026-11-14) none of ten rides had a step held back for this or for anything else, the four
-- that sent behind a queued command among them (backpressure_steps 0 on the trial copy's line every 120 steps).
local MAX_PENDING = 3
-- The rider tripwire's cadence in measured epochs: every second one.
local TRIPWIRE_EVERY = 2
local METRIC_SAMPLE_LIMIT, METRIC_TRANSITION_LIMIT = 24, 16
local METRIC_STOP_REASON_LIMIT, METRIC_STOP_KEY_BYTES = 8, 1024
-- Stop measured bodies outside playable tilt or local-roll bounds. The old
-- 15 deg/1 rad/s lab bounds clipped normal kernel lean (about 27 deg) and
-- steering reversals (about 1.6 rad/s). These fixed limits retain a
-- measured-body stop beyond ordinary riding. Roll rate is read before any
-- query. Tilt needs the wheel rays, because a ramp is not a fall.
local TILT_STOP_DEG = 55
-- A body this far from both world up and the surface under a wheel, for this
-- many steps, has fallen. The steps let a bike be saved, or really go down,
-- rather than the ride cutting off half way over.
local FALL_SURFACE_DEG, FALL_STEPS = 65, 18
-- With no surface under a wheel, a ramp can throw a body past TILT_STOP_DEG.
-- It gets a second and a half to come back, and no further than this.
local AIR_TILT_STOP_DEG, UNSUPPORTED_TILT_STEPS = 120, 90
-- A wheel ray that lands this far under the tyre has met a step the bike is
-- riding onto, not a wall. Flat tops get more, because a kerb is flat. The
-- row keeps its true depth and pushes from a depth the kernel admits.
local HELD_DEPTH, HELD_FLOOR, HELD_FLAT_FLOOR = .095, .19, .24
-- Such a wheel climbs out at the kernel's recovery rate, .25 to .6 s on a kerb, and a hard landing sinks one a few
-- centimetres. The bike is drawn with each wheel lifted out of what its ray measured, presentation alone: the
-- body, its rays and every force stay where they are, and the rider's hands and feet go with the bars and pedals
-- drawn. The first centimetre is left, as a rolling tyre is drawn about 5 mm into the road, so ordinary riding
-- draws nothing. A drawn wheel moves at most this fast, in m/s, so a ray that drops out for a step does not flicker it.
-- Nor is a rise under LIFT_LEAST drawn: the kernel's spring holds a wheel no deeper than its 15 mm maximum deflection
-- (forces.lua landing), and in a manual the rear alone carries the weight and sinks 10.4 mm, just past the slack.
-- Drawn, that published a sub-millimetre lift every step, and the rider was composed afresh every tick, never mapped
-- from its memo (mounted_pose.lua compose_memo): 380 to 480 us a tick against 40 to 85.
-- The drawn bike is lifted along the ground's normal, which in a manual stands 20 to 36 degrees from the bike's own
-- up; LIFT_TILT bounds that direction, past any manual. The direction turns no faster than LIFT_TURN, in rad/s:
-- 2.5 degrees a step, which moves a hub drawn 23 cm up, the most Ride draws, under 1 cm along the ground.
local LIFT_SLACK, LIFT_RATE, LIFT_LEAST, LIFT_TILT, LIFT_TURN = .01, 3, .005, math.rad(45), math.rad(150)
-- A wheel whose ray has crossed a kerb's face from beside it is not on that kerb. Rolled slowly off a kerb, the body's
-- front hub, 64 cm under its centre of mass, swings back toward the kerb as the nose goes down, and its ray, straight
-- down, finds the top again with the tyre under it; drawn up out of that, the bike was lifted, pitched and set down
-- within three ticks: in game trial t82 TRIAL_KERB n=587 to 589 published pitch -0.054, -0.108, -0.054 rad and lift
-- 0.040, 0.078, 0.040 m, and t79 and t81 logged the rider's hips stepping 4.5 to 4.8 cm a tick (TRIAL_BODY hipjump,
-- t79 n=587 to 590, t81 n=586 to 589). Asking only whether the hub was falling, as before, let go of a hub the kernel's
-- held row bounced up while its ray was still over the top (kerb_fit_tests, closed loop: 0.2 m/s off 20 cm, the hub
-- coming down at 0.6 m/s, then up at 0.14, drew pitch -0.054 for a tick), and held a wheel that came down onto the top
-- from above (a hop landed just past the edge, drawn sunk 2 to 6 cm into it for three ticks).
-- So the reading is judged once, on the step the ray first finds ground more than FIT_JUMP, in metres, higher than the
-- step before's (its gap closing by more than its hub came down), by where the tyre was the step before. A tyre that
-- was no more than FIT_ABOVE under that ground's level came onto it from above, a landing, and is drawn as always. One
-- further under it, whose hub was falling faster than FIT_FALL in m/s against gravity and moving across the ground
-- against the bike's travel, came past the face from beside it: it is drawn where the body has it for as long as its ray
-- stays on that ground and its tyre more than FIT_ABOVE under it, and no longer than FIT_HOLD seconds, after which it
-- is drawn up from its ray again, at LIFT_RATE. A wheel meeting a kerb's face to climb it is not falling, or, just
-- landed in front of one, moves with the bike, and is drawn as before; so is a wheel at a kerb's foot whose ray finds
-- the top every other step, which is not falling. A 2 mm bob on the kernel's 100000 N/m spring under half the bike's
-- mass moves a hub about 0.09 m/s, under FIT_FALL. FIT_JUMP, 2.5 cm, lets a seam of 2 cm on a kerb's top through and
-- is under the lowest kerb ridden: at 3 cm, ground exactly FIT_JUMP higher was not judged, and a crawl off a 3 cm
-- top drew the wheel 2 cm up and down again (kerb_fit_tests, closed loop).
-- Falling alone misses a crawl. Off a 15 cm top at 0.02 m/s the front hub swings back over it at under 0.2 m/s, and a
-- rear hub crawling off moves with the bike; both were drawn up 10 to 15 cm out of the top for a tick or more
-- (kerb_fit_tests, the review's rides A1 to A3, B1 and B2, closed loop). So each hub also remembers the ground its tyre
-- last stood on, within ON_GROUND of it on the same ground two steps running, from the step its ray leaves that ground
-- (by more than FIT_JUMP, or onto nothing): that ground's point and normal, where the hub was, and which way it went
-- across the ground. A ray that comes back onto that ground, within FIT_JUMP of its level, with the tyre more than
-- FIT_ABOVE under it the step before, is beside the kerb the tyre left if the hub is moving against the bike's travel,
-- or still out along the way it left and no further out than it was then: it is held as above. What is remembered is
-- forgotten once the hub is more than a wheel radius across the ground from where it left, so a tyre that rolled on
-- and comes onto other ground of the same height is drawn as before. A hub that moves more than FIT_LEAP, in metres,
-- from where its own velocity takes it in a step (a teleport, a respawn) forgets it all and is not held; so do both
-- hubs when both rays find ground more than FIT_JUMP higher on one step, the ground coming up under the whole bike (a
-- level change) rather than a kerb under one wheel.
-- A wheel stalled at a kerb's lip is neither falling nor clearly going either way. Game trials t95 and t98 saw the
-- drawn bike pop there, and t112 recorded it (TRIAL_FIT: every input of this function, every tick): the front crept
-- over a kerb's lip under short taps of the pedal, stalled and rolled back, for 1.8 s its hub within 1.3 cm, across
-- the ground, of where its tyre left the top, and its tyre touching nothing (n=2250 to 2356). Its ray found the top for
-- three ticks about every twelve. Most were held as falling, but at n=2327, 2336 and 2343 the hub came down at 0.21
-- and 0.09 m/s, then went up at 0.09, and its travel along the bike, under 0.3 mm a step, was noise with its step back
-- along the way it left. f95c455c drew each as a climb: the bike lifted 8.8 and 7.5 cm and set down within six ticks,
-- then 5.6 cm and let down over 14 (published lift, n=2329, 2337 and 2344). So a hub also keeps whether its tyre is away from the ground it left: from the step that ground is
-- remembered until its ray finds ground within ON_GROUND of its tyre on a step it is not held. While it is away it
-- keeps where its hub was last held beside that top (flick); a ray that comes back onto the top's level is then held
-- whichever way the hub goes, and the top is forgotten only past a wheel radius both from where the tyre left it and
-- from where the hub was last held. A tyre that has touched down since is judged by its travel, as above.
-- A hold lasts no longer than FIT_HOLD seconds, the most of the kernel's climb out of a kerb (.25 to .6 s): t112's
-- last ran 16 steps (0.267 s) as its tyre came up to the top, past the quarter second this was, and a stall that
-- sits longer at the lip is held as long as the slowest climb. A hold that runs out is not let go at once, which
-- drew the wheel up out of the top at LIFT_RATE, 5 cm a step: it is eased up toward its ray at FIT_EASE, in m/s, 5 mm
-- a step, about the rate the kernel lifted t112's front tyre there (5.4 to 5.8 mm a tick at n=2346 to 2352), while
-- its ray stays on that top with its tyre under it, then drawn as before. A held tyre is drawn at most 0.24 m inside
-- the top, where the body has it (HELD_FLAT_FLOOR bounds a held row).
local FIT_FALL, FIT_JUMP, FIT_ABOVE, FIT_HOLD = .25, .025, .01, .6
local FIT_EASE = .3
local FIT_LEAP = .25
-- A tyre that strikes a kerb loses speed to it, where the held row alone lifted the wheel and let it roll on as if
-- the kerb were not there. A wheel whose gap closes by CURB_STEP or more onto a flat top (normal up at least
-- CURB_FLAT), rolled or hopped into it, has struck a step that high: the least of how far its gap closed, how far
-- the ground came up and how far the tyre is into it, at the step's end and halfway through. It costs this share of
-- the speed along the ground per wheel radius of step, up to the whole radius, paid against the travel at no more
-- than CURB_FORCE a step. The share is a feel value, not a measured one: 15 cm at 7.4 m/s costs 1 m/s a wheel.
local CURB_STEP, CURB_FLAT, CURB_SHARE, CURB_FORCE = .025, .95, .25, 5400
-- Speed lost along the travel over this many steps. ForceStage's caps take at
-- most 3.8 m/s over them, on a landing, so this much is the world stopping the
-- body: a pillar took 7.5 m/s in two steps, and left the rider sitting on a
-- bike with its nose against it and no way back.
local HIT_DROP, HIT_STEPS = 4, 2
-- The rider's weight carries on over the bars. The bike pitches nose down at
-- this rate per m/s of the hit, up to the limit, on this much torque (ForceStage
-- keeps 2000 of the 4000 N*m a packet may carry). The ride ends this far over,
-- where the game's own fall takes the rider, or after this many steps if
-- whatever the bike hit will not let it go over. Ended level, the rider just
-- stood up beside the pillar.
local CRASH_RATE, CRASH_RATE_LIMIT, CRASH_TORQUE = .5, 4, 1900
local CRASH_TILT_DEG, CRASH_STEPS = 75, 60
-- What the bike's own body rolls through and the rider does not: a parked car. Ridden into one at 7.6 m/s, the
-- rider stopped dead at the bumper and the bike went on 3.9 m through it. Rays ahead along the travel, at the
-- rider's knees and either side of them, on the wheels' own lane, saw the car's front from 6 m out. Each lane is
-- across, height, and how far the bike reaches in it from its origin: the front tyre in the middle, the bar ends
-- either side. A ray starts this far behind that, so a face pressed against the bike is still seen.
-- The fourth ray reads the ramp before the face. On the ground also check
-- the leading tyre just above its axle. The bar lanes cover the entire
-- width independently of the tyre, which leads the bars by 37 cm and
-- follows a different line when sliding. A low rolling kerb stays clear.
-- In the air keep four rays so neither peg approaches nor the landing
-- probes spend their remaining casts on this wider ground check.
local AHEAD_RAYS = {
    {0,.5,.73,"front_axle"},{-.28,.5,.36,"right_grip"},{.28,.5,.36,"left_grip"},
    {0,.15,.73},
    {0,.275,.73,"front_axle",true},
    -- A low ledge can overhang its base. The axle sees the underside
    -- of the bevel and the knee ray passes over the top.
    {0,.38,.73,"front_axle",true},
}

-- Keep adjacent lanes 4.3 cm apart so a 6 cm post cannot pass between
-- them on a straight approach. The first four rays also serve air steps.
-- On the ground even a buried wheel needs at most 29 rays including
-- the rider check, leaving room for the camera and native retries.
local AHEAD_RECHECK={1,2,3,5,6}
for i=1,11,2 do
    local offset=.28*i/13
    table.insert(AHEAD_RAYS,{-offset,.5,.36,"right_grip"})
    table.insert(AHEAD_RAYS,{offset,.5,.36,"left_grip"})
end
local AHEAD_BEHIND, AHEAD_MIN, AHEAD_MAX = .13, 1, 6
-- Slower than this a nose manual's lanes travel with all of the front hub's swing; from it, with its pitch alone.
local AHEAD_NOSE_TURNING = 2.5
-- A face is steep against the bike's own up and against the ground under the front wheel, and it faces the bike
-- more than this: a wall met at a glance is ridden along. A ray low along the road in front of the tyre finds a
-- ramp or a tight quarter pipe the bike will roll onto before it reaches what the high rays see, and then they
-- see the same curve further up, not a wall.
local AHEAD_FACE_UP, AHEAD_FACING = .5, .25
-- In a manual the lanes lie on the ground under the rear wheel. A new ground this close to the last one taken (the
-- cosine of the kernel's curvature_step_limit, .2 rad in a step) is the same surface curving, as up a quarter pipe.
-- One the rear has stood on for AHEAD_GROUND_ROWS rows in a row, each this close to the one before, is ground too.
local AHEAD_GROUND_TURN = math.cos(.2)
local AHEAD_GROUND_ROWS = 3
-- The stop is the landing law turned sideways, on the forecast this step's command acts on: closing speed is let
-- through down to what this deceleration can still take out before the face, on at most this force.
-- Just unload the tyre at walking speed so touching a wall does not launch the bike backwards.
-- A low barrier seen only at axle height allows a braced stop. Full height
-- faces and abrupt measured stops retain the usual impact threshold.
-- Closing at crash speed when braking starts is a crash once the front reaches the face, as a
-- wall would make it; a hop or a turn that takes the rays off the face first lets the ride go on.
local LOW_BARRIER_CRASH_SPEED = 4.7
local AHEAD_DECEL, AHEAD_FORCE, AHEAD_REBOUND, AHEAD_PEDAL_GAP = 45, 5400, .05, .25
-- Going over the bars, the tyre jammed at the face stops the bike there while it is this near the face.
local AHEAD_HOLD_REACH = 2.5
-- A nose manual the stop pushes within this gap of a face, moving slower than this along the bike, is brought to rest
-- there: the rider stalls on the brakes with the front tyre at the face until the bike is level and still, for at most
-- this many steps, or until the front hub is this far off the face (m).
local AHEAD_STALL_GAP, AHEAD_STALL_SPEED, AHEAD_STALL_STEPS, AHEAD_STALL_OFF = .03, .6, 90, .08
-- Steps in a row the force model may refuse before Ride stops: a second and a half.
local MAX_REFUSED_STEPS = 90
local ROLL_STOP_RATE = 14
-- Authored display gearing for the drawn cranks: ride_composer's
-- Composer.crank_ratio (a 25/9 BMX drive), written here so Ride does not load
-- the composer; ride_runtime_presentation_tests pins the two together. Only
-- the presentation pose reads it.
local CRANK_RATIO = 25 / 9
local TAU = 2 * math.pi
-- A rider who stops pedalling sets the cranks level, feet at 3 and 9 o'clock, as one coasts, hops and manuals, rather
-- than leaving them wherever the last stroke stopped: in six trials (mn5, mn8, mn10, nb2, rr2, photo3) the cranks sat
-- 8 to 84 degrees off level through 26 coasts of half a second or more, a median of 38, and 84 through an 8 s manual.
-- After CRANK_SETTLE_DELAY of not pedalling, so cranks let go for less than that between pushes hold where they are,
-- they go to the nearer level at no more than CRANK_SETTLE_RATE (rad/s, a quarter turn in about a fifth of a second,
-- under the 10.5 rad/s of pedalling at top speed), gaining and losing that speed at CRANK_SETTLE_ACCEL, and stay there.
-- Back is a free backpedal, never more than a quarter turn. Forward they go no faster than the rear wheel turns them
-- through the gearing, so the freewheel never drives the wheel and nothing the physics does is drawn otherwise: a
-- stopped wheel lets them only back, and short of the level ahead they wait for it. A wheel turning backward takes
-- them back with it (cranks). Not finishing a stroke (below), from any phase they are within 5 degrees of level in at
-- most a tenth of a second and a quarter turn at the slower of CRANK_SETTLE_RATE and the wheel's pace: letting go
-- at 24 phases, ride_fall_tests measures .38 s at 8 m/s, .42 at 4 and 1.17 at 1, where the wheel turns them at
-- 1.37 rad/s. A stroke of A let go (cranks) is finished forward when the wheel turns the rest of it within
-- CRANK_WAIT (s), a whole half turn from about 1.15 m/s up, so a tap from level takes longer than that bound.
local CRANK_WAIT = 2
-- A rear wheel turning the cranks back slower than this (rad/s, 2 degrees a second, the bike rolling back under about
-- 2.5 cm/s) has stopped to the eye: a bike settling after a stop creeps back at .007 to .05 rad/s of the rear wheel,
-- .0025 to .018 of the cranks.
local CRANK_STILL = math.rad(2)
local CRANK_SETTLE_DELAY, CRANK_SETTLE_RATE, CRANK_SETTLE_ACCEL = .1, 7, 60
-- Cranks this close short of a level are level to the eye: a rear wheel creeping back a hair at a standstill takes
-- them 0.02 degrees in 10 s on the flat. A push of A from there is a stroke to the level half a turn on (cranks),
-- so a stroke can be half a turn and this much. Taken as a stroke to the level just ahead, a push at 4 m/s from .98
-- degrees short went on to the next at once and, held 183.7 degrees, was let go past it and backpedalled 2.67. With
-- strokes held to half a turn, one at 1.2 m/s from 1.77 short was plain pedalling, and pushed 6.3 degrees and let
-- go it went back 4.57 (ride_fall_tests). Stopped there, the cranks stay because the level ahead is the nearer one
-- (cranks), not because of this.
local CRANK_LEVEL_SLACK = math.rad(2)
-- The most the rider shifts the weight in a manual, forward and back (forces.lua manual_hold_forward and
-- manual_hold_back).
local RIDER_SHIFT_FORWARD, RIDER_SHIFT_BACK = .15, .20
-- The most the rider is drawn shifted forward in a nose manual: MP.manual_rider's own limit. A held nose manual asks
-- .23 at most (forces.lua nose_low), so only the throw that lifts the rear reaches it.
local RIDER_SHIFT_NOSE = .30
-- The drawn shift follows the physics' as a critically damped spring of RIDER_SHIFT_OMEGA rad/s, moving no faster
-- than RIDER_SHIFT_RATE (m/s) and gaining or losing speed no faster than RIDER_SHIFT_ACCEL (m/s2), so the hips start
-- and stop at rest, and it is at rest once within RIDER_SHIFT_REST (m) and slow. MP.manual_rider moves the hips 1.3
-- times a back shift, so they move at most 32.5 mm a step. A manual's throw takes the physics' shift to .2 within a
-- tenth of a second; the drawn one is .13 at .1 s, .19 at .2 s and at rest in .35. Eased a tenth of a second first
-- order, the hips moved 36 to 39 mm on a manual's first step in mn8, mn10 and photo3, and 54 to 67 mm a step coming
-- out. At 20 rad/s, .6 m/s and 15 m/s2 the throw was drawn .06 at .1 s and .12 at .2, and replayed through mn8,
-- mn10, photo3 and mn5 the drawn shift trailed the physics' by 100 to 133 ms, within 7.5 mm of it on 766 of 2080
-- manual steps; now 67 ms and 991, with hips still for a step between moving ones once in the four (base 12).
-- What it follows is the physics' shift held to the centimetre, moved on only once the physics' is RIDER_SHIFT_HOLD
-- from it, so a held manual's drawn shift comes to rest and the rider is mapped from the pose memo (MP.manual_rider
-- keeps the millimetre; to the centimetre, a moving shift drew the hips in 12 mm stairs with still steps between).
-- A step the drawn rider moves is a step the memo composes the rider again (.27 ms a compose in the test runner):
-- 1532 of those 2080 manual steps, against 1582 at the slower follower and 1003 eased, which drew the moves as jumps.
-- Snapped to rest from 5 mm, 1161, but a slowly moving shift was drawn in 13 mm stairs again (28 in the four).
local RIDER_SHIFT_OMEGA, RIDER_SHIFT_RATE, RIDER_SHIFT_ACCEL, RIDER_SHIFT_HOLD, RIDER_SHIFT_REST = 30, 1.5, 40, .0075, .001
-- The rider stands up on the pedals for a manual and sits back down after it the same way, standing following 0 or 1
-- as a spring of RIDER_STAND_OMEGA, at most RIDER_STAND_RATE a second and RIDER_STAND_ACCEL a second squared. On a
-- bike drawn pitched 8.6 degrees on a kerb a standing rider turns with all of the drawn bike, so that bounds the turn:
-- .23 degrees a tick at most there (ride_fall_tests), and the hips 12.8 mm. Up from sitting takes half a second.
-- MP.manual_rider stands the rider at least as far as a back shift needs to clear the saddle.
local RIDER_STAND_OMEGA, RIDER_STAND_RATE, RIDER_STAND_ACCEL = 25, 4, 40
-- rider_nose, 0 to 1, follows as a spring of RIDER_NOSE_OMEGA, at most RIDER_NOSE_RATE a second.
local RIDER_NOSE_OMEGA, RIDER_NOSE_RATE, RIDER_NOSE_ACCEL = 12, 1.5, 10
-- rider_over is how far the hips go forward over the bars in a nose manual (MP.manual_rider) rather than up: all the
-- way only with the cranks within NOSE_OVER_OPEN of level, none from NOSE_OVER_CLOSED. Over the bars at level cranks
-- the knees, thighs and shins keep 8.5 cm or more off the bars at every hold to .25 m (7.9 at .30), 5 cm at 10
-- degrees off, and 5 cm or more on the gate's line between; all the way over at a pedal high in front they met them,
-- while hips up kept 10 cm at every phase. The cranks only move toward the level they go to in a manual, so the gate
-- only opens (a stroke a stopped wheel sends back goes to the nearer level). Up to over the bars moves the hips .825
-- of the shift, so over follows (RIDER_OVER_OMEGA) no faster than moves them RIDER_OVER_HIPS (m/s), 6 mm a step, and
-- never faster than RIDER_OVER_RATE a second.
local RIDER_OVER_OMEGA, RIDER_OVER_RATE, RIDER_OVER_ACCEL, RIDER_OVER_HIPS = 20, 4, 40, .36
local NOSE_OVER_OPEN, NOSE_OVER_CLOSED = math.rad(10), math.rad(25)

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, child in pairs(value) do
        if type(child) == "table" then result[key] = copy(child) else result[key] = child end
    end
    return result
end
-- Tables frozen whole by freeze or detached: frozen, with no metatable, and
-- every table inside them frozen whole too, so none of them can change.
-- detached shares them instead of copying; a status, frame or staged input
-- copied each step was most of Ride's own cost (S1 profile).
local whole = setmetatable({}, {__mode="k"})
local function freeze(value)
    if type(value) ~= "table" or whole[value] then return value end
    local all = getmetatable(value) == nil
    for _, child in pairs(value) do
        freeze(child)
        if type(child) == "table" and not whole[child] then all = false end
    end
    if not table.isfrozen(value) then table.freeze(value) end
    if all then whole[value] = true end
    return value
end
-- A table its maker froze all through, with no metatable anywhere, is marked
-- whole as it is, without freezing or copying anything; otherwise nil.
local function frozen_whole(value)
    if whole[value] then return value end
    if type(value) ~= "table" or not table.isfrozen(value) or getmetatable(value) ~= nil then return nil end
    for _, child in pairs(value) do
        if type(child) == "table" and not frozen_whole(child) then return nil end
    end
    whole[value] = true
    return value
end
-- The same tables as freeze(copy(value)), except that what is already frozen
-- whole is shared rather than copied.
local function detached(value)
    if type(value) ~= "table" then return value end
    if whole[value] then return value end
    local result = {}
    for key, child in pairs(value) do
        if type(child) == "table" then result[key] = detached(child) else result[key] = child end
    end
    table.freeze(result)
    whole[result] = true
    return result
end
local function detail(value) return string.sub(tostring(value or "unavailable"), 1, 180) end
local function wrap(angle)
    angle %= TAU
    if angle > math.pi then angle -= TAU end
    return angle
end
-- The bike's articulation, as bike_visual draws it. A refused barspin step
-- holds the last accepted angle; the separate candidate publishes only after
-- exact advancing force admission and force-history adoption.
local NEUTRAL_POSE = table.freeze({steer=0,front_wheel_phase=0,rear_wheel_phase=0,crank_phase=0,
    barspin=0,tailwhip=0,movement_bike_pitch=0,movement_bike_roll=0})
local TRICK_RELEASES = table.freeze({"barspin_release","release_left_hand","release_right_hand","tailwhip_release","release_left_foot","release_right_foot"})
-- Names are set only while a limb lets go. Keep the fields here so every
-- target is cleared on landing, with the allowed names in MP.POSE_TARGETS.
local TRICK_TARGETS = table.freeze({left_hand_target=true,right_hand_target=true,
    left_foot_target=true,right_foot_target=true})
-- The most an adopted target may roll the drawing (pose.trick_roll, part I): the Invert's INVERT_ROLL, pi/2
-- (trick_adapter.lua), with 1e-9 for the rounding of pi/2 times a phase of 1. bike_visual draws up to pi; Ride is
-- the stricter.
local INVERT_ROLL_LIMIT=math.pi/2+1e-9
-- How far a wheel is drawn up out of the ground its row measured: its true
-- depth (ray_separation on a held row) less LIFT_SLACK, along the ground's
-- normal as the bike's own pitch sees it (rise_tilt). A row's depth is a
-- sphere's, and a leaning tyre is a disc whose rim stands clear of that
-- sphere, so lifting it the depth itself never draws it into the ground nor
-- further off it than it rolls. A clear wheel, or one off the ground, is
-- drawn where the body has it, and so is one under LIFT_LEAST into it.
local function ground_rise(row)
    if type(row)~="table" or type(row.contact)~="table" or row.contact.status~="hit" then return 0 end
    local depth=row.ray_separation or row.separation
    if not M.finite(depth) then return 0 end
    local rise=math.min(-depth-LIFT_SLACK,HELD_FLAT_FLOOR-LIFT_SLACK)
    if rise<=LIFT_LEAST then return 0 end
    -- Spring deflection stays undrawn. Ease into the correction above it so a
    -- tiny change in a fresh ray cannot lift the whole bike by five millimetres.
    local u=math.min(1,(rise-LIFT_LEAST)/LIFT_LEAST)
    return rise*(u*u*(3-2*u))
end
-- How far a row's tyre stands off the ground its ray found, or math.huge for a ray that found none. A wheel no more
-- than ON_GROUND off it is on the ground, as fall() and ahead() count one.
local ON_GROUND = .02
local function clearance(row)
    if type(row)=="table" and type(row.contact)=="table" and row.contact.status=="hit" and M.finite(row.separation) then
        return row.separation
    end
    return math.huge
end
local function on_ground(row) return clearance(row)<=ON_GROUND end
-- The direction the drawn wheels rise along, in the world: the normal of the ground under the wheels on it, as
-- fall() sums it, or world up with neither on it, so a wheel drawn up off a kerb in a manual comes down the way it
-- went up when the bike leaves it.
local function ground_normal(samples,up)
    local sum,count={0,0,0},0
    for i=1,2 do
        local row=samples[i]
        if on_ground(row) and M.vec(row.contact.normal,2) then sum=M.add(sum,row.contact.normal);count+=1 end
    end
    return count>0 and M.unit(sum) or up
end
-- The unit direction from, turned toward the unit direction to by at most most radians. Both are near world up.
local function turned_toward(from,to,most)
    local c=math.clamp(M.dot(from,to),-1,1)
    local angle=math.acos(c)
    if angle<=most or angle>3 then return to end
    local s=math.sin(angle)
    return M.unit(M.add(M.mul(from,math.sin(angle-most)/s),M.mul(to,math.sin(most)/s)))
end
-- That direction as Geometry.hub_rise's tilt, from the bike's up toward its forward. Only its part in the bike's
-- own plane counts: a lean is still lifted along the bike's up, as ground_rise says. A bike square to the ground
-- under it has a tilt of 0 and is drawn as it was before.
local function rise_tilt(n,orientation)
    if not n or type(orientation)~="table" then return 0 end
    local q=M.normalized(orientation)
    local seen=M.turn({-q[1],-q[2],-q[3],q[4]},n)
    if not M.vec(seen) or seen[2]*seen[2]+seen[3]*seen[3]<1e-6 then return 0 end
    return math.clamp(math.atan2(seen[3],seen[2]),-LIFT_TILT,LIFT_TILT)
end
-- x following target as a critically damped spring of omega rad/s, its speed v held to rate and its change of speed
-- to accel a second, one step of h on: the new x and v. Within tolerance of the target, and slow, it comes to rest
-- on it exactly, so a held pose stays the same to the bit and is mapped from the pose memo.
local function follow(x,v,target,h,omega,rate,accel,tolerance)
    local a=math.clamp(omega*omega*(target-x)-2*omega*v,-accel,accel)
    v=math.clamp(v+a*h,-rate,rate)
    x+=v*h
    if math.abs(target-x)<=tolerance and math.abs(v)<=2*omega*tolerance then return target,0 end
    return x,v
end
-- The crank phase with the left foot forward and both cranks level, from the geometry the bike is drawn with: the
-- left spindle about the bottom bracket in (y, z), as bike_visual turns the cranks about +X by crank_phase (a point
-- at angle a from +Z toward +Y is drawn at a - crank_phase). -0.908 rad for bike_geometry; adding pi puts the right
-- foot forward. nil for a geometry without its pedals.
local function crank_level(geometry)
    if type(geometry)~="table" or type(geometry.pedals)~="table" then return nil end
    local p,b=geometry.pedals[1],geometry.bottom_bracket
    if not M.vec(p,10) or not M.vec(b,10) then return nil end
    return math.atan2(p[2]-b[2],p[3]-b[3])
end
-- The drawn cranks one step on, and how they are moving, for the next step: turned by the rear wheel through the
-- gearing while the rider pedals, otherwise set level (CRANK_SETTLE_DELAY). The level is chosen as they start to
-- move: the nearer one, back as a backpedal or forward at the freewheel's pace, so the rider never backpedals more
-- than a quarter turn to it. Chosen as the one reached sooner, a wheel slower than the backpedal sent cranks short of
-- the level ahead back nearly half a turn: let go 2.7 degrees short of it as the bike stopped at a crawl, they went
-- back 177 degrees, and let go under .6 m/s as it slowed at 1 m/s^2 to a stop, 9 of 24 phases went back more than a
-- quarter turn, up to 162. A push of A from cranks let go is a stroke to the level they go to, or, from on it
-- (within CRANK_LEVEL_SLACK), to the next one half a turn on, and a stroke the push carries past its level goes on
-- to the next one, once. From a stop short of the level ahead it is a stroke whichever way the stopped wheel crept
-- last: started only from cranks moving toward their level, a push after a step the wheel crept back was a plain one,
-- and let go at 1.75 or 2.35 m/s the rider backpedalled the cranks 5.9 to 88 degrees. Let go before the cranks reach
-- the level, they finish it forward with no pause, rather than go back to the level the push left or just passed.
-- Taps of A of 1 to 6 steps at 2, 4 and 7 m/s drew them 4 to 37 degrees forward and, a tenth of a second later, back to
-- where they started; quick taps (3 steps every 12 or 15 at 4 m/s) that caught them going back to a level turned them
-- back 120 and 196 degrees in 6 s, reversing 41 and 21 times; and taps at 6 and 7 m/s that carried them 11 to 15
-- degrees past a level ended there and were backpedalled onto it a tenth of a second later, 193 degrees back in 6 s
-- with 17 reversals (6 steps every 20 at 7 m/s). Held on through a second level the push is pedalling, and let go the
-- rider takes the nearer level. motion is {stroke = radians still to the level ahead, renewed = true once it went on to
-- the next} while a stroke is pedalled, nil while any other pedalling, else {coast = seconds not pedalling, target =
-- the chosen level, nil until they move, rate = rad/s, still = seconds the rear wheel has turned them slower than
-- CRANK_STILL}. Pedalling again starts from wherever the cranks are drawn, so nothing jumps.
local function cranks(phase,pedaling,wheel_rate,h,level,motion)
    if pedaling and level and motion and (motion.stroke or motion.target) then
        local step=wheel_rate*h/CRANK_RATIO
        local left,renewed=motion.stroke,motion.renewed
        if left==nil then
            local gap=wrap(motion.target-phase)
            left=gap>CRANK_LEVEL_SLACK and gap or gap+math.pi
        end
        left-=step
        if left<=1e-6 and not renewed then left,renewed=left+math.pi,true end
        if left>1e-6 and left<=math.pi+CRANK_LEVEL_SLACK then return wrap(phase+step),{stroke=left,renewed=renewed} end
    end
    if pedaling then return wrap(phase+wheel_rate*h/CRANK_RATIO),nil end
    -- A freewheel lets the wheel run ahead of the cranks but not behind them: not pedalled, they never turn forward
    -- faster than the rear wheel turns them through the gearing (forward_most), so a rear wheel turning backward,
    -- rolling back after a 180 or off a ramp the bike stalled on, takes the cranks round backward with it, A held or
    -- not, and the rider cannot hold them level.
    local drive=wheel_rate/CRANK_RATIO
    if not level then return wheel_rate<0 and wrap(phase+drive*h) or phase,nil end
    local free=math.max(0,drive)
    local forward_most=math.min(CRANK_SETTLE_RATE,drive)
    -- Let go in a stroke that the wheel turns them through within CRANK_WAIT, they carry on to the level ahead from
    -- the pace they were pedalled at. Otherwise they are let go as from any other pedalling: they hold a tenth of a
    -- second and go to the nearer level, for a short push the one it left.
    if motion and motion.stroke then
        if motion.stroke<math.pi-1e-6 and forward_most>1e-6 and motion.stroke/forward_most<=CRANK_WAIT then
            motion={coast=CRANK_SETTLE_DELAY-h,target=wrap(phase+motion.stroke),rate=free}
        else motion=nil end
    end
    local coast,target,rate=(motion and motion.coast or 0)+h,motion and motion.target,motion and motion.rate or 0
    local still=math.abs(drive)<CRANK_STILL and (motion and motion.still or 0)+h or 0
    local gap
    if coast>=CRANK_SETTLE_DELAY-1e-9 then
        if target==nil then
            local ahead=(level-phase)%math.pi
            target=wrap(phase+(ahead<=math.pi/2 and ahead or ahead-math.pi))
        end
        gap=wrap(target-phase)
        -- Only a stroke goes forward more than a quarter turn. One whose wheel slows under it so that it would not
        -- finish within twice CRANK_WAIT goes back to the level behind instead, which is then the nearer, once. At
        -- the wait itself, a 1 m/s wheel's step to step wobble in ride_fall_tests (3.6 to 4.1 rad/s) took a tap
        -- forward a step and then back. Any other forward move whose wheel slows or stops under it creeps on or
        -- waits: sent back to the other level once forward was much the slower, cranks a bike stopped under 11
        -- degrees short of level were backpedalled 169 degrees (ride_fall_tests, stopped at 24 phases). A wheel
        -- turning back that takes them more than a quarter turn short of the level ahead gives it up the same way.
        if gap>math.pi/2 and (forward_most<1e-6 or gap/forward_most>2*CRANK_WAIT) then
            target=wrap(target-math.pi);gap=wrap(target-phase)
        end
    end
    -- Rolling backward they go round with the wheel at its own pace, and stop with it. The rider backpedals faster
    -- than that only to finish a backpedal already under way, or to a level behind once the wheel has stopped to the
    -- eye, turning them slower than CRANK_STILL either way for CRANK_SETTLE_DELAY: never more than a quarter turn.
    -- Sent to the level behind at the backpedal's 7 rad/s, they went 100 to 179 degrees and then stood still on the
    -- wheel still rolling back. Held to the wheel whenever it turned back at all, cranks backpedalling to level as a
    -- bike braked to a stop from 2 m/s stopped 60 degrees short of it for 1.3 s, the bike rocking back with its rear
    -- turning back at .02 to .05 rad/s; and rolled back at up to 1.5 m/s and stopped, 47 of 72 rides were left up to
    -- 88 degrees past the level behind, the rear still turning back at .007 rad/s a second after the stop. Let
    -- backpedal to a level behind that the wheel would take more than CRANK_WAIT to bring them to, every roll back
    -- slower than about .56 m/s did it: the wheel dragged them a quarter turn past level and the rider kicked them back
    -- to it at 7 rad/s, over and over (14 of 22 rolls back to a stop on the flat, up to 89 degrees each, from .2 to
    -- .56 m/s). Taken from one step, a posed bike rolling back at .2 m/s, its rear wheel turning .034 and .58 rad/s
    -- back on alternate steps, had them kicked back to level on a slow step (ride_fall_tests).
    if wheel_rate<0 and not (gap and gap<0 and (rate<drive or still>=CRANK_SETTLE_DELAY-1e-9)) then
        return wrap(phase+drive*h),{coast=coast,target=target,rate=0,still=still}
    end
    if gap then
        local most=gap>0 and forward_most or CRANK_SETTLE_RATE
        local want=(gap>0 and 1 or -1)*math.min(most,math.sqrt(2*CRANK_SETTLE_ACCEL*math.abs(gap)))
        rate=math.clamp(rate+math.clamp(want-rate,-CRANK_SETTLE_ACCEL*h,CRANK_SETTLE_ACCEL*h),math.min(-CRANK_SETTLE_RATE,forward_most),forward_most)
        local step=rate*h
        -- A backpedal that reaches its level as the wheel turns back past it goes on back with the wheel.
        if math.abs(gap)<1e-4 or (gap>0 and step>=gap) or (gap<0 and step<=gap) then
            phase,rate=drive<0 and gap>drive*h and wrap(phase+drive*h) or target,0
        else phase=wrap(phase+step) end
    end
    return phase,{coast=coast,target=target,rate=rate,still=still}
end
-- How far the drawn cranks are from the level they are going to, or from the nearer one until they move: the gate
-- on a nose manual's hips over the bars. Let go, they go to the nearer level, and a stroke only comes nearer its own,
-- so the gate opens as they come level. A rear wheel turning backward takes them round with it, past a level and away
-- from one, and the gate is open only while they are near the level chosen.
local function crank_off_level(phase,level,motion)
    if not level then return 0 end
    if motion and motion.target then return math.abs(wrap(motion.target-phase)) end
    local off=(phase-level)%math.pi
    return math.min(off,math.pi-off)
end
local NO_MOTION=table.freeze({})
-- How far a wheel's tyre is from the ground its ray found, the true depth of a held row; huge with nothing found.
local function wheel_gap(row)
    if type(row)~="table" or type(row.contact)~="table" or row.contact.status~="hit" then return math.huge end
    local gap=row.ray_separation or row.separation
    return M.finite(gap) and gap or math.huge
end
-- The presentation pose after an accepted step: the front steer angle the
-- kernel commanded, each wheel turned by its accepted angular speed over the
-- step, and the cranks turned by the rear wheel through CRANK_RATIO only while
-- the kernel's pedal latch says the rider pedals (forces.lua pedal_cadence);
-- a coast or a held pedal at top speed sets them level (cranks), and a rear
-- wheel turning backward takes them round backward with it, as a freewheel
-- does (cranks). These are
-- accepted Lua predictions drawn on the measured body, never native wheel
-- state. ForceStage's zero stage commands nothing and reports no steer or
-- cadence: the bars hold, and the cranks too unless the rear wheel turns
-- backward. One new table a step, which status
-- shares; nil for a model that reports either malformed. orientation is the
-- measured body's and up is world up, for the direction a wheel is drawn up.
-- ground is the direction the ground was followed to last step, nil at first;
-- the second result is this step's, for the next. motion is how the drawn
-- cranks and rider were moving after the last accepted step, nil at first, and
-- the third result is this step's: Ride keeps it beside the pose, so the pose
-- keeps ordinary riding's eight fields. It also keeps where each hub was and
-- its gap to its ground (fit, below). body is the measured body, for how fast
-- each hub moves and which way the bike travels. centers are the two hubs this
-- step's rays were cast from, front then rear.
local function presentation(previous,model,wheels,h,samples,geometry,orientation,up,ground,motion,body,centers)
    motion=motion or NO_MOTION
    local steer,pedaling=model.front_steer_angle,model.pedaling
    if steer==nil then steer=previous.steer
    elseif not M.finite(steer) or math.abs(steer)>1 then return nil end
    local level=crank_level(geometry)
    if pedaling==nil then pedaling=false;level=nil elseif type(pedaling)~="boolean" then return nil end
    local rear=wheels[2].angular_speed*h
    local crank_phase,crank_motion=cranks(previous.crank_phase,pedaling,wheels[2].angular_speed,h,level,motion.cranks)
    local pose={steer=steer,front_wheel_phase=wrap(previous.front_wheel_phase+wheels[1].angular_speed*h),
        rear_wheel_phase=wrap(previous.rear_wheel_phase+rear),crank_phase=crank_phase,
        barspin=previous.barspin,tailwhip=previous.tailwhip,movement_bike_pitch=0,movement_bike_roll=0,
        crankflip=previous.crankflip,left_hand_target=previous.left_hand_target,right_hand_target=previous.right_hand_target,
        left_foot_target=previous.left_foot_target,right_foot_target=previous.right_foot_target,
        -- The Invert's drawn roll, kept like the crankflip so an air step with no candidate does not stand the bike
        -- up; on a grounded step observe's grounded clear has taken it out of previous before this.
        trick_roll=previous.trick_roll}
    -- A refused candidate holds the same accepted hand releases as its angle.
    -- Omitted zero releases keep ordinary riding's eight-field pose unchanged.
    for _,name in ipairs(TRICK_RELEASES) do pose[name]=previous[name] end
    -- Each drawn wheel moves from where the last pose drew it toward what this
    -- step's rays measured under the body being drawn, no faster than
    -- LIFT_RATE. A rigid bike lifts a wheel by pitching and lifting the whole
    -- of it, and the shift keeps the wheel it turns about where the body has it
    -- across the ground. Nothing in Ride or the kernel reads the pitch, lift or shift back.
    -- Only a wheel on the ground holds the drawn bike. One off it, the front in a manual, has nothing under it to
    -- keep it down: it takes the other's rise, so the whole bike is lifted by the rear's rise with no drawn pitch.
    -- Drawn as if the front still stood on the road, a manual climbing a kerb nodded 7 degrees nose down about its
    -- airborne front wheel for a third of a second, the body at 30 up.
    -- It takes no more of that rise than it stands clear of the ground beyond ON_GROUND, so one just off it still
    -- holds the bike nearly as one on it does: a tyre an instant off a kerb's top is not drawn floating over it,
    -- and one hovering about the 2 cm line does not flick 5 cm up and down a step.
    -- Whatever holds it, the bike turns about the lower hub (Geometry.pitch_lift). With equal rises it does not turn,
    -- and with the cap binding the lower hub is the one turned about with both wheels on the ground, so nothing
    -- moves at the 2 cm line. Turned about the wheel on the ground instead, a level bike with its rear in a kerb was
    -- drawn 1.1 cm along itself back and forth every step its front hovered about that line.
    local front_down,back_down=on_ground(samples[1]),on_ground(samples[2])
    local want={ground_rise(samples[1]),ground_rise(samples[2])}
    -- A wheel whose ray came past a kerb's face from beside it is drawn where the body has it (FIT_FALL to FIT_HOLD,
    -- above). Its hub is centers[i], where its ray was cast from (wheel_plan, the steered front hub), there
    -- whether its ray hit or not, and gap - moved is how far its tyre stood off this step's ground the step before.
    -- Falling is coming down against
    -- gravity, not along the ground's normal: a manual's rear hub rolling at 4 m/s into a kerb's 45 degree bevel comes
    -- 2.8 m/s along that normal, and is a wheel meeting a kerb (ride_fall_tests). Against the bike's travel is across
    -- the ground, so a hub that is falling does not count its fall as travel. fit keeps each hub, its true gap, the
    -- point and normal its ray found, how long it has been held, whether its tyre stood on its ground and the ground it
    -- last left (left), whether its tyre has stayed off that ground since (away) and where its hub was last held
    -- meanwhile (flick), and how far a hold run out has been eased up (eased), for the next step.
    local fit=motion.fit or NO_MOTION
    local hubs,step={},{}
    for i=1,2 do
        local row,gap,last=samples[i],wheel_gap(samples[i]),fit[i]
        local went=last and M.sub(centers[i],last.at)
        if went and M.length(M.sub(went,M.mul(M.point_velocity(body,centers[i]),h)))>FIT_LEAP then last=nil end
        local moved=last and gap~=math.huge and M.dot(went,row.contact.normal) or nil
        step[i]={last=last,went=went,gap=gap,moved=moved,came=moved and last.gap and last.gap+moved}
    end
    local a,b=step[1],step[2]
    if a.came and b.came and a.gap<a.came-FIT_JUMP and b.gap<b.came-FIT_JUMP then a.last,b.last=nil,nil end
    for i=1,2 do
        local row,at,t=samples[i],centers[i],step[i]
        local last,went,gap,moved,came=t.last,t.went,t.gap,t.moved,t.came
        local beside,eased,left=nil,nil,last and last.left
        if left then
            local function across(p) local off=M.sub(at,p) return M.length(M.sub(off,M.mul(left.normal,M.dot(off,left.normal)))) end
            if across(left.at)>geometry.wheel_radius and not (last.flick and across(last.flick)<=geometry.wheel_radius) then left=nil end
        end
        if last and moved then
            if last.beside or last.eased then
                if math.abs(gap-came)<=FIT_JUMP and gap< -FIT_ABOVE then
                    if last.beside and last.beside+h<=FIT_HOLD then beside=last.beside+h
                    else
                        eased=(last.eased or 0)+FIT_EASE*h
                        if eased<want[i] then want[i]=eased else eased=nil end
                    end
                end
            elseif (not came or gap<came-FIT_JUMP) and gap-moved< -FIT_ABOVE then
                local v=body.linear_velocity
                local along=M.dot(went,v)-M.dot(went,up)*M.dot(v,up)
                if came and along<=0 and M.dot(M.point_velocity(body,at),up)< -FIT_FALL then beside=h
                elseif left and math.abs(M.dot(M.sub(row.ray_point or row.contact.point,left.point),left.normal))<=FIT_JUMP
                    and (along<=0 or last.flick~=nil or M.dot(went,left.out)>=0 and M.dot(M.sub(at,left.at),left.out)<=M.dot(left.out,left.out)) then beside=h end
            end
            if beside then want[i]=0 end
        end
        local away=left~=nil and last.away
        if last and last.on and (not moved or gap>came+FIT_JUMP) then
            left={point=last.point,normal=last.normal,at=last.at,out=M.sub(went,M.mul(last.normal,M.dot(went,last.normal)))}
            away=true
        end
        local hit=gap~=math.huge
        local on=came~=nil and math.abs(gap)<=ON_GROUND and math.abs(gap-came)<=FIT_JUMP
        hubs[i]={at=at,gap=hit and gap or nil,point=hit and (row.ray_point or row.contact.point) or nil,
            normal=hit and row.contact.normal or nil,beside=beside,eased=eased,left=left,on=on}
        if away and (beside or not (hit and math.abs(gap)<=ON_GROUND)) then hubs[i].away,hubs[i].flick=true,beside and at or last.flick end
    end
    local want_front,want_back=want[1],want[2]
    if front_down and not back_down then want_back=math.min(want_front,clearance(samples[2])-ON_GROUND)
    elseif back_down and not front_down then want_front=math.min(want_back,clearance(samples[1])-ON_GROUND) end
    local was=previous.movement_bike_pitch~=0 or previous.movement_bike_lift~=nil
    -- The direction a drawn bike is lifted along turns from the last step's no faster than LIFT_TURN, and is followed
    -- every step, drawn or not, from world up at the start. It is kept in the world, so the body turning under it does
    -- not hold it back. Lifted along each step's normal as measured, a ray that found a kerb's 25 degree bevel for one
    -- step under a rear tyre drawn 14 cm up threw the drawn bike 6.4 cm along the ground and back: LIFT_RATE bounds
    -- only the rise along the new direction, and the lower hub is kept where the body has it across that direction,
    -- so the whole lift turned with it. Taken as measured on the first step drawn, a manual's rear whose first row in
    -- a kerb was its 45 degree bevel drew the bike lifted along that for 18 steps, the rear hub 9 cm behind the body's
    -- and the tyre 4 cm into the kerb. Ordinary riding, with nothing drawn and nothing to draw, skips the tilt.
    local measured,from=ground_normal(samples,up),ground or up
    local followed=measured and from and turned_toward(from,measured,LIFT_TURN*h) or measured
    local normal,tilt=nil,0
    if was or want_front~=0 or want_back~=0 then
        normal=followed
        tilt=rise_tilt(normal,orientation)
    end
    local front,back=0,0
    if was then
        front,back=Geometry.hub_rise(geometry,previous.movement_bike_pitch,previous.movement_bike_lift or 0,
            previous.movement_bike_shift or 0,tilt)
        if not front then front,back=0,0 end
    end
    local most=LIFT_RATE*h
    front+=math.clamp(want_front-front,-most,most)
    back+=math.clamp(want_back-back,-most,most)
    if front~=0 or back~=0 then
        local pitch,lift,shift=Geometry.pitch_lift(geometry,front,back,tilt)
        -- On one wheel the bike is lifted whole, its shift the rise times the tilt's sine, 16 cm at most. Only
        -- hubs drawn far apart at a steep tilt pass what bike_visual draws (its SHIFT_LIMIT), and a bike with
        -- both wheels on the ground stands near square to it; the clamp keeps any pose one the visual takes.
        if pitch then
            pose.movement_bike_pitch,pose.movement_bike_lift,pose.movement_bike_shift=pitch,lift,math.clamp(shift,-.25,.25)
            pose.movement_bike_normal=normal
        end
    end
    -- In a manual the rider's hips go where the physics holds the weight: the kernel's pitch couple over the weight,
    -- held to the centimetre and followed (RIDER_SHIFT_OMEGA), so the hips start and stop at rest rather than jump on
    -- a step's change. Out of it the shift follows back to none, and the fields go once it is there and the rider is
    -- sat down.
    -- The rider stands up on the pedals for a manual and sits back down after it: rider_standing follows 1 in one
    -- and 0 out of it (RIDER_STAND_OMEGA), and goes with the shift. A standing rider turns and lifts with all of a
    -- bike drawn on a kerb and a seated one with its seat, so on a bike drawn pitched 8.6 degrees the rider stood up
    -- or sat down in one tick turned its hips 7.6 to 8.3 degrees in it.
    -- In a nose manual the shift is forward, and rider_nose, 0 to 1, takes the hips from the manual's line toward
    -- the bars to the nose manual's own pose (MP.manual_rider). It moves nothing while no forward shift is drawn, so
    -- with none it is set at once: 1 in a nose manual, 0 in a rear manual. With a forward shift drawn, into a nose
    -- manual it follows up to 1, and in a rear manual it holds until the shift is back. Out of both the nose is left
    -- where it was, so the hips come straight back as the shift eases out instead of swinging toward the bars first.
    -- rider_over takes the nose manual's hips from up over the bars to forward over them, as far as the cranks are
    -- level (NOSE_OVER_OPEN): set at once with no forward shift drawn, followed with one, and held out of it.
    local shift,standing,nose,over=previous.rider_shift,previous.rider_standing or 0,previous.rider_nose or 0,previous.rider_over or 0
    local was=motion.rider or NO_MOTION
    local shift_rate,stand_rate,nose_rate,over_rate,held=was.shift_rate or 0,was.stand_rate or 0,was.nose_rate or 0,
        was.over_rate or 0,was.held
    local on_nose=model.nose_manual_active==true and model.manual_active~=true
    local active=model.manual_active==true or on_nose
    local target=0
    if active then
        if not M.finite(model.manual_shift) then return nil end
        local wanted=math.clamp(model.manual_shift,on_nose and -RIDER_SHIFT_NOSE or -RIDER_SHIFT_FORWARD,RIDER_SHIFT_BACK)
        if held==nil or math.abs(wanted-held)>=RIDER_SHIFT_HOLD then held=math.floor(wanted*100+.5)/100 end
        target=held
        local gate=math.clamp((NOSE_OVER_CLOSED-crank_off_level(crank_phase,level,crank_motion))/(NOSE_OVER_CLOSED-NOSE_OVER_OPEN),0,1)
        if (shift or 0)>=0 then
            nose,nose_rate=on_nose and 1 or 0,0
            over,over_rate=on_nose and gate or 0,0
        elseif on_nose then
            nose,nose_rate=follow(nose,nose_rate,1,h,RIDER_NOSE_OMEGA,RIDER_NOSE_RATE,RIDER_NOSE_ACCEL,.005)
            local most=math.min(RIDER_OVER_RATE,RIDER_OVER_HIPS/(.825*math.max(-shift,.01)))
            over,over_rate=follow(over,over_rate,gate,h,RIDER_OVER_OMEGA,most,RIDER_OVER_ACCEL,.005)
        else nose_rate,over_rate=0,0 end
    else held,nose_rate,over_rate=nil,0,0 end
    if active or shift~=nil then
        shift,shift_rate=follow(shift or 0,shift_rate,target,h,RIDER_SHIFT_OMEGA,RIDER_SHIFT_RATE,RIDER_SHIFT_ACCEL,RIDER_SHIFT_REST)
        standing,stand_rate=follow(standing,stand_rate,active and 1 or 0,h,RIDER_STAND_OMEGA,RIDER_STAND_RATE,RIDER_STAND_ACCEL,.005)
        if standing<=0 or standing>=1 then standing,stand_rate=math.clamp(standing,0,1),0 end
        nose,over=math.clamp(nose,0,1),math.clamp(over,0,1)
        if not active and shift==0 and standing==0 then shift=nil end
    end
    pose.rider_shift=shift
    pose.rider_standing=shift~=nil and standing or nil
    pose.rider_nose=shift~=nil and nose>0 and nose or nil
    pose.rider_over=shift~=nil and nose>0 and over>0 and over or nil
    local rider=shift~=nil and {shift_rate=shift_rate,stand_rate=stand_rate,nose_rate=nose_rate,over_rate=over_rate,held=held} or nil
    return pose,followed,{cranks=crank_motion,rider=rider,fit=hubs}
end
-- The measured tilt of the body's up axis from world up, in degrees, and its
-- roll rate about its own forward axis, in rad/s; nil when either is unknown.
local function attitude(body,gravity)
    local down=M.unit(gravity)
    if not down then return nil end
    local q=M.normalized(body.orientation)
    local u1,u2,u3=M.turn3(q[1],q[2],q[3],q[4],0,1,0)
    local f1,f2,f3=M.turn3(q[1],q[2],q[3],q[4],0,0,1)
    local w=body.angular_velocity
    local tilt=math.deg(math.acos(math.clamp(-(u1*down[1]+u2*down[2]+u3*down[3]),-1,1)))
    local roll=w[1]*f1+w[2]*f2+w[3]*f3
    if not M.finite(tilt) or not M.finite(roll) then return nil end
    return tilt,roll
end
-- Whether this step's wheels show a fall, as the angle and limit to report, or
-- nil. Tilt from the surface alone would end a ride on the bevel of a kerb,
-- with the bike level, so it only ever excuses a tilt from world up: a stop
-- here is one that world up would have made as well. Air and ground count
-- apart, so time in the air does not spend a landing's chance to be saved.
-- Only coming back in bounds clears them, so a fall that keeps losing and
-- finding its wheels still ends.
local function fall(s,body,tilt,contact)
    local sum,count={0,0,0},0
    for _,row in ipairs(contact.samples) do
        if row.contact.status=="hit" and row.separation<=.02 then sum=M.add(sum,row.contact.normal);count+=1 end
    end
    local surface=count>0 and M.unit(sum) or nil
    local angle,limit,steps=tilt,TILT_STOP_DEG,UNSUPPORTED_TILT_STEPS
    if surface then
        local from_surface=attitude(body,M.mul(surface,-1))
        if from_surface and from_surface<angle then angle=from_surface end
        limit,steps=FALL_SURFACE_DEG,FALL_STEPS
    end
    if angle<=limit then s.fall_steps,s.air_fall_steps=0,0;return nil end
    local count=surface and "fall_steps" or "air_fall_steps"
    s[count]=(s[count] or 0)+1
    if s[count]>=steps or not surface and tilt>AIR_TILT_STOP_DEG then return angle,limit end
    return nil
end
-- The torque a bike that has hit something gets this step: nose down, or tail
-- down if it hit rolling backward, because the rider's weight carries on the
-- way the bike was going. For each step the command stands for (command_steps,
-- below): in a ride whose commands go every other step the kernel's answer to
-- the pitch came for both steps and this for one, and in ride_fall_tests'
-- harness the nose stopped 28 degrees down and the ride ended on CRASH_STEPS,
-- from 4.5 to 11 m/s. Two steps' torque is kept to the room the kernel's own
-- torque (sent) leaves in the 4000 N*m a packet may carry, and never under one
-- step's: hit in a manual, the kernel brings the nose down as well with all
-- its 2000, and packet() refused the whole command, once or twice a hit.
-- Harness only: no game trial has had this torque for two steps. And head-on
-- only: of 27 hits on a face turned 30 to 65 degrees, at 6 to 12 m/s in that
-- harness, 13 ended more than 6 steps apart between the two cadences, 4 with
-- the every-other-step bike left nose down on CRASH_STEPS where the other went
-- over the bars and 3 the other way about.
local function crash_torque(s,body,steps,sent)
    local over=M.mul(M.turn(M.normalized(body.orientation),{1,0,0}),s.crash.way)
    local rate=math.min(s.crash.speed*CRASH_RATE,CRASH_RATE_LIMIT)
    local torque=CRASH_TORQUE*steps
    if steps>1 and M.vec(sent) then
        local along=M.dot(sent,over)
        torque=math.clamp(math.sqrt(math.max(3999*3999-M.dot(sent,sent)+along*along,0))-along,CRASH_TORQUE,torque)
    end
    return M.mul(over,M.dot(body.angular_velocity,over)<rate and torque or 0)
end
-- The speed and velocity this step's body had when it hit something, or nil.
local function hit(s,body)
    local history=s.speed_history or {}
    s.speed_history=history
    local v,old=body.linear_velocity,history[HIT_STEPS]
    table.insert(history,1,v)
    history[HIT_STEPS+1]=nil
    if not old then return nil end
    local speed=math.sqrt(old[1]*old[1]+old[3]*old[3])
    if speed>=HIT_DROP and speed-(v[1]*old[1]+v[3]*old[3])/speed>=HIT_DROP then return speed,old end
    return nil
end
-- Adds what a kerb struck this step costs to what is still to pay. Each wheel keeps its true gap from the last
-- step, not the held depth, and the point and normal its ray found. A gap that closes is a kerb only when the
-- ground came up under the wheel by as much, along the new surface's normal and the old one's both, and only for
-- as far as the tyre is now into the new surface. A landing closes its gap with the wheel coming down onto ground
-- that stayed where it was. On a hill, or onto a ramp met from flat, the new point lies on or under the plane the
-- wheel was on, and over a crest, a knuckle landed on among them, it lies under the plane of the old surface. A
-- wheel hopped at a kerb pays for the part of it the tyre did not clear, so a hop that clears its top costs
-- nothing and one a few centimetres off the road costs nearly the whole kerb. A wheel coming down as its hub passes
-- the edge is deeper at the end of the step than it was there, by the drop after it. At a steady speed its depth at
-- the edge lies between where its tyre was under the new surface a step before, from its hub then, and where it is
-- now, so it pays the depth halfway between: wrong by at most half a step's fall either way, wherever in the step
-- the edge lay. The lesser of the two would let a tyre that came down well short go free whenever the edge lay late
-- in the step. So a tyre that cleared the top at the edge pays nothing, unless it came down more than twice
-- CURB_STEP in the step and cleared it by less than that error, and then it pays a little. The step's contact
-- metrics name the height a wheel struck.
local function curb_strike(s,body,contact)
    local last,rows=s.curb_rows or {},{}
    local up=M.unit(M.mul(s.force.tuning.gravity,-1))
    for i,row in ipairs(contact.samples) do
        if row.contact.status=="hit" then
            local gap,point,normal=row.ray_separation or row.separation,row.ray_point or row.contact.point,row.contact.normal
            local before=last[i]
            rows[i]={gap=gap,point=point,normal=normal,center=row.wheel_center}
            if before and up and M.dot(normal,up)>=CURB_FLAT then
                local d=M.sub(point,before.point)
                -- The tyre's depth under the new surface from last step's hub, measured as gap is.
                local was=-(M.dot(M.sub(before.center,point),normal)-s.geometry.wheel_radius)
                local step=math.min(before.gap-gap,M.dot(d,normal),M.dot(d,before.normal),-gap,(was-gap)/2)
                if step>=CURB_STEP then
                    local v=body.linear_velocity
                    local speed=M.length(M.sub(v,M.mul(up,M.dot(v,up))))
                    s.curb_loss=(s.curb_loss or 0)+CURB_SHARE*speed*math.min(step/s.geometry.wheel_radius,1)
                    s.metrics_step.contact[i==1 and "front_curb" or "rear_curb"]=step
                end
            end
        end
    end
    s.curb_rows=rows
end
-- The push that pays a kerb strike this step, against the forecast's travel along the ground, and the speed it
-- takes; nil when nothing is owed. Ride takes the speed off what is owed once the command carrying it is admitted.
local function curb_push(s,b,h)
    local owed=s.curb_loss
    if not owed or owed<=0 then return nil end
    local down=M.unit(s.force.tuning.gravity)
    local travel=down and M.sub(b.linear_velocity,M.mul(down,M.dot(b.linear_velocity,down)))
    local moving=travel and M.length(travel) or 0
    -- A bike already stopped has nothing left for the kerb to take.
    if moving<=.05 then s.curb_loss=nil;return nil end
    local paid=math.min(owed,moving,CURB_FORCE*h/b.mass)
    return M.mul(travel,-paid*b.mass/(h*moving)),paid
end
local function array(value)
    if typeof(value) ~= "vector" then return nil end
    local result = {value.x, value.y, value.z}
    return M.vec(result) and result or nil
end
local function native(value) return vector.create(value[1], value[2], value[3]) end
local function clock(s, now)
    if not M.finite(now) or now < 0 or now > MAX_SAFE or s.now and now < s.now then return false end
    s.now = now
    return true
end
local function invoke(s, fn, ...)
    if type(fn) ~= "function" then return {false, "callback unavailable", n=2} end
    local generation = s.generation
    local result = table.pack(pcall(fn, ...))
    result.current = generation == s.generation
    return result
end
local function exact_true(result) return result[1] and result[2] == true and result.current end
local function score_plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function score_number(v,lo,hi) return M.finite(v) and v>=lo and v<=hi end
local function score_count(v,hi) return score_number(v,0,hi) and v%1==0 end
-- Project the bounded mod view before putting it in status. A scoring fault
-- must not introduce callback tables, cycles or unbounded data into Ride.
-- Key lists the checks below walk, made once rather than on every call.
local SCORE_TOTALS=table.freeze({"pending_points","pending_score","eligible_pending_score","banked_total","best_combo","landed_combos"})
local SCORE_TRICK_COUNTS=table.freeze({"tricks","observed_command_tricks"})
-- The channels score_runtime.lua banks (its channels table); a row on any other turns the score view off.
local SCORE_CHANNELS=table.freeze({barspin=true,tailwhip=true,one_hander=true,one_footer=true,crankflip=true,no_hander=true,
    invert=true,frontflip=true,backflip=true})
local function score_snapshot(v)
    if not score_plain(v) or v.scope~="authored_mod_score_only" or v.calibration~="C0_UNRUN"
        or v.native_score~=false or type(v.active)~="boolean" or type(v.stopped)~="boolean"
        or type(v.issue)~="string" or #v.issue>180 then return nil end
    local out={scope=v.scope,calibration=v.calibration,native_score=false,active=v.active,stopped=v.stopped,issue=v.issue}
    for _,name in ipairs(SCORE_TOTALS) do
        if not score_count(v[name],999999999) then return nil end
        out[name]=v[name]
    end
    for _,name in ipairs(SCORE_TRICK_COUNTS) do
        if not score_count(v[name],16) then return nil end
        out[name]=v[name]
    end
    if not score_number(v.multiplier,1,4) or not score_number(v.combo_factor,1,2) or not score_plain(v.rows) then return nil end
    out.multiplier,out.combo_factor,out.rows=v.multiplier,v.combo_factor,{}
    local n,high=0,0
    for k in next,v.rows do
        n+=1;if n>4 or not score_count(k,4) or k==0 then return nil end
        high=math.max(high,k)
    end
    if n~=high then return nil end
    for i=1,n do
        local r=v.rows[i]
        if not score_plain(r) or type(r.name)~="string" or #r.name==0 or #r.name>80
            or not SCORE_CHANNELS[r.channel]
            or not Identity.is_nonzero_u64(r.body_serial) or not Identity.is_nonzero_u64(r.accepted_sequence)
            or (r.state~="prediction_only" and r.state~="force_applied_observed") then return nil end
        out.rows[i]={name=r.name,channel=r.channel,body_serial=r.body_serial,accepted_sequence=r.accepted_sequence,state=r.state}
    end
    if v.last_closed~=nil then
        local c=v.last_closed
        if not score_plain(c) or (c.outcome~="lost" and c.outcome~="landed")
            or type(c.reason)~="string" or #c.reason==0 or #c.reason>100
            or not score_count(c.score,999999999) or not score_count(c.points,999999999)
            or not score_count(c.tricks,16) or c.authored~=true or c.native_score~=false or c.native_landing~=false
            or c.multiplier~=nil and not score_number(c.multiplier,1,4)
            or c.combo_factor~=nil and not score_number(c.combo_factor,1,2) then return nil end
        out.last_closed={outcome=c.outcome,reason=c.reason,score=c.score,points=c.points,tricks=c.tricks,
            authored=true,native_score=false,native_landing=false,multiplier=c.multiplier,combo_factor=c.combo_factor}
        if c.rows~=nil then
            if not score_plain(c.rows) then return nil end
            local rows,count,high={},0,0
            for k in next,c.rows do
                count+=1;if count>4 or not score_count(k,4) or k==0 then return nil end
                high=math.max(high,k)
            end
            if count~=high or count>c.tricks then return nil end
            for i=1,count do
                local r=c.rows[i]
                if not score_plain(r) or type(r.name)~="string" or #r.name==0 or #r.name>80
                    or not SCORE_CHANNELS[r.channel]
                    or not Identity.is_nonzero_u64(r.body_serial) or not Identity.is_nonzero_u64(r.accepted_sequence)
                    or (r.state~="prediction_only" and r.state~="force_applied_observed") then return nil end
                -- Only these scalar fields may survive the display boundary.
                -- Unknown/nested keys, including cycles, are not closed labels.
                local fields=0
                for key in next,r do
                    fields+=1
                    if fields>5 or (key~="name" and key~="channel" and key~="body_serial"
                        and key~="accepted_sequence" and key~="state") then return nil end
                end
                rows[i]={name=r.name,channel=r.channel,body_serial=r.body_serial,
                    accepted_sequence=r.accepted_sequence,state=r.state}
            end
            out.last_closed.rows=rows
        end
    end
    return freeze(out)
end
local function score_disable(s,why)
    if s.score_disabled then return end
    s.score_disabled=true;s.score_stopped=true;s.score_issue=detail(why);s.score_sequences={}
    if s.score_ledger then pcall(s.score_ledger.cancel,s.score_ledger,s.score_issue) end
    if s.score_landing then pcall(s.score_landing.cancel,s.score_landing,s.score_issue) end
    -- Held points go with the air points: what was held is lost, and the held ledger is off for the ride.
    if s.held then pcall(s.held.lose,s.held,s.score_issue);s.held=nil end
    local old=s.mod_score
    s.mod_score=freeze({scope="authored_mod_score_only",calibration="C0_UNRUN",native_score=false,
        active=false,stopped=true,issue=s.score_issue,pending_points=0,pending_score=0,eligible_pending_score=0,
        tricks=0,observed_command_tricks=0,multiplier=1,combo_factor=1,rows={},
        banked_total=old and old.banked_total or 0,best_combo=old and old.best_combo or 0,
        landed_combos=old and old.landed_combos or 0,last_closed=old and old.last_closed or nil})
end
local function score_refresh(s)
    if not s.score_ledger or s.score_disabled then return end
    local out=table.pack(pcall(s.score_ledger.view,s.score_ledger))
    local view=out[1] and out.n==2 and score_snapshot(out[2]) or nil
    if not view then score_disable(s,"mod score view unavailable");return end
    s.mod_score=view
end
local function score_stop(s,why,held_crash_observed)
    if s.score_stopped then return end
    s.score_stopped=true;s.score_sequences={};s.score_accept_catches=false;s.score_frame_serial=nil
    if s.score_ledger then pcall(s.score_ledger.cancel,s.score_ledger,detail(why)) end
    if s.score_landing then pcall(s.score_landing.cancel,s.score_landing,detail(why)) end
    if s.held and not held_crash_observed then pcall(s.held.lose,s.held,detail(why)) end
    score_refresh(s)
end
local function score_action(s,name,...)
    if not s.score_ledger or s.score_disabled or s.score_stopped then return nil end
    local generation=s.generation
    local out=table.pack(pcall(s.score_ledger[name],s.score_ledger,...))
    if s.generation~=generation or s.stopped then return nil end
    if not out[1] or out.n~=3 or type(out[2])~="boolean"
        or (type(out[3])~="string" and type(out[3])~="table") then
        score_disable(s,"mod score "..name.." unavailable");return nil
    end
    s.score_issue=type(out[3])=="string" and detail(out[3]) or "none"
    score_refresh(s)
    if s.mod_score and s.mod_score.stopped then score_stop(s,s.mod_score.issue) end
    return out[2],out[3]
end
local function score_queue(s,frame,presentation,completed_flip)
    if not s.score_ledger or s.score_disabled or s.score_stopped or s.stopped then return end
    if not presentation.authored_events and not completed_flip then return end
    if s.score_frame_serial~=frame.serial or s.score_accept_catches~=true then
        s.score_issue="mod landing air unavailable";return
    end
    -- Repeated buffered hops can fill the ledger without a settled
    -- landing. Keep those catches pending and resume on the next line.
    local events=presentation.authored_events
    local count=(completed_flip and 1 or 0)+(score_plain(events) and #events or 0)
    if s.mod_score and s.mod_score.tricks+count>ModScore.rules.maximum_events then
        s.score_issue="combo_full"
        return
    end
    local accepted=score_action(s,"queue",frame,presentation,completed_flip)
    if accepted and not s.score_stopped and s.mod_score and s.mod_score.active then
        s.score_sequences[presentation.accepted_sequence]=true
    end
end
-- One measured frame for the held ledger (held_score.lua), under score_frame's gate. Each wheel's support is the
-- same measured test the landing producer uses (measured_landing.lua contact_facts). The manual flags and the peg
-- facts are the last accepted step's, used only while that step is at most 2 serials old, so a ride whose steps go
-- unsent cannot keep a manual or a grind going. Touch is the accepted grind result's own reason, not its phase:
-- support_steps starts again after any skipped serial (grind_runtime.lua), so a ride that runs every other step
-- would stay in peg_contact. A held ledger that raises is off for the rest of the ride; the air points go on.
local function held_frame(s,frame,contact,verdict)
    local samples=contact.samples
    local front_sample=type(samples)=="table" and samples[1] or nil
    local rear_sample=type(samples)=="table" and samples[2] or nil
    local front=type(front_sample)=="table" and type(front_sample.contact)=="table"
        and Forces.eligible_support(frame.body,front_sample,.005,.10) or false
    local rear=type(rear_sample)=="table" and type(rear_sample.contact)=="table"
        and Forces.eligible_support(frame.body,rear_sample,.005,.10) or false
    local fresh_model=Identity.bounded_delta(frame.serial,s.held_model_serial,2)
    fresh_model=fresh_model==1 or fresh_model==2
    local fresh_grind=Identity.bounded_delta(frame.serial,s.held_grind_serial,2)
    fresh_grind=fresh_grind==1 or fresh_grind==2
    local velocity=type(frame.body)=="table" and frame.body.linear_velocity
    local vx,vz=type(velocity)=="table" and velocity[1] or 0,type(velocity)=="table" and velocity[3] or 0
    local ground_speed=M.finite(vx) and M.finite(vz) and math.clamp(math.sqrt(vx*vx+vz*vz),0,12) or 0
    local rail_speed=M.finite(s.held_rail_speed) and math.clamp(s.held_rail_speed,0,12) or 0
    local ok=pcall(s.held.step,s.held,frame.time,frame.seconds,contact.grounded==true,front==true,rear==true,ground_speed,
        fresh_model and s.manual_active==true,fresh_model and s.nose_manual_active==true,
        fresh_grind and s.held_touch==true,rail_speed,fresh_grind and s.held_peg_hop==true,s.crash~=nil,verdict)
    if not ok then s.held=nil end
end
local function score_frame(s,frame,contact,proofs,authored_steer)
    if not s.score_ledger or s.score_disabled or s.score_stopped or s.stopped or not frame or not contact then return end
    -- A latched crash can keep sending forces for the fall animation. Those
    -- frames cannot settle the trick, even if a wheel is still supported.
    if s.crash then
        -- The held ledger distinguishes a crash from a session shutdown.
        -- Give it the measured crash before cancelling any pending catch.
        if s.held and not pcall(held_frame,s,frame,contact,0) then s.held=nil end
        score_stop(s,"rider crashed",true)
        return
    end
    s.score_frame_serial=frame.serial;s.score_accept_catches=false
    for _,proof in ipairs(proofs or {}) do
        local row=proof.receipt
        if s.score_sequences[row.sequence] then
            local accepted,why=score_action(s,"observe",frame,row)
            if accepted and why=="pending_landing" then s.score_sequences[row.sequence]=nil end
            if s.score_disabled or s.score_stopped or s.stopped then return end
        end
    end
    -- The held ledger's landing verdict this frame: 0 none, 1 qualified, 2 any other.
    local verdict=0
    if s.score_landing then
        local generation=s.generation
        local out=table.pack(pcall(s.score_landing.step,s.score_landing,frame,contact,{applied_successors=proofs or {},authored_steer=authored_steer}))
        if s.generation~=generation or s.stopped then return end
        local value=out[1] and out.n==2 and out[2] or nil
        if not score_plain(value) or value.serial~=frame.serial or type(value.landed)~="boolean" or type(value.accepting_catches)~="boolean"
            or type(value.phase)~="string" or #value.phase>80 then
            score_disable(s,"measured mod landing unavailable");return
        end
        s.score_landing_phase=value.phase;s.score_accept_catches=value.accepting_catches
        if value.landed then
            if s.mod_score and s.mod_score.active then
                local quality=score_plain(value.quality) and value.quality or {available=false}
                local banked=score_action(s,"land",frame,quality)
                if banked==false then
                    s.landing_notice=quality.cause=="sideways" and "No score - sideways landing"
                        or quality.cause=="hard_impact" and "No score - hard impact"
                        or quality.cause=="off_balance" and "No score - off balance"
                        or value.issue=="landing_settle_window_expired" and "No score - unstable landing"
                        or "No score"
                    s.landing_until=frame.time+1.3
                end
                -- Preserve the failed measurement for the ride report. Later
                -- frames without a pending trick cannot replace this cause.
                if s.score_issue=="landing_quality_unavailable" and type(value.issue)=="string" and value.issue~="none" then
                    s.score_issue=detail(value.issue)
                end
            end
            s.score_sequences={}
            s.combo_names=nil
        end
        -- The producer answers landed on every frame while its air observations have failed, airborne ones too
        -- (measured_landing.lua), so only a grounded frame's answer is a landing.
        if value.landed and contact.grounded==true then
            verdict=type(value.quality)=="table" and value.quality.qualified==true and 1 or 2
        end
    else
        -- Pending HUD facts may still be shown without a landing producer.
        -- Known recontact discards them; missing quality never becomes credit.
        s.score_accept_catches=contact.grounded==false
        if s.score_grounded==false and contact.grounded==true then
            if s.mod_score and s.mod_score.active then score_action(s,"land",frame,{available=false}) end
            s.score_sequences={}
            verdict=2
        end
    end
    if s.held and not pcall(held_frame,s,frame,contact,verdict) then s.held=nil end
    s.score_grounded=contact.grounded
end
local pad_keys={left_x=true,left_y=true,right_x=true,right_y=true,left_trigger=true,right_trigger=true,playstation=true,buttons=true}
local button_keys={up=true,down=true,left=true,right=true,start=true,back=true,left_stick=true,right_stick=true,
    lb=true,rb=true,a=true,b=true,x=true,y=true}
local PAD_STICKS=table.freeze({"left_x","left_y","right_x","right_y"})
local PAD_TRIGGERS=table.freeze({"left_trigger","right_trigger"})
local PAD_REQUIRED_BUTTONS=table.freeze({"a","b","right_stick","lb","rb"})
local function pad_copy(pad)
    if type(pad)~="table" or getmetatable(pad)~=nil or type(pad.buttons)~="table" or getmetatable(pad.buttons)~=nil then return nil end
    for name in pairs(pad) do if not pad_keys[name] then return nil end end
    local out={buttons={}}
    for _,name in ipairs(PAD_STICKS) do
        if not M.finite(pad[name]) or math.abs(pad[name])>1 then return nil end
        out[name]=pad[name]
    end
    for _,name in ipairs(PAD_TRIGGERS) do
        if not M.finite(pad[name]) or pad[name]<0 or pad[name]>1 then return nil end
        out[name]=pad[name]
    end
    if pad.playstation~=nil and type(pad.playstation)~="boolean" then return nil end
    out.playstation=pad.playstation
    for name,value in pairs(pad.buttons) do
        if not button_keys[name] or type(value)~="boolean" then return nil end
        out.buttons[name]=value
    end
    for _,name in ipairs(PAD_REQUIRED_BUTTONS) do if type(out.buttons[name])~="boolean" then return nil end end
    return out
end
local SOURCE_KEY_U64=table.freeze({"sequence","source_epoch","context_generation","observation_serial","observed_ms"})
local SAME_SOURCE_KEYS=table.freeze({"lease_handle","generation","user","sequence","source_epoch","context_generation"})
local OBSERVATION_KEYS=table.freeze({"observation_serial","observed_ms","packet"})
local function source_key(frame)
    if type(frame) ~= "table" or getmetatable(frame)~=nil or frame.input_ok ~= true or type(frame.lease_handle) ~= "userdata"
        or type(frame.generation) ~= "number" or frame.generation < 0 or frame.generation > MAX_SAFE
        or frame.generation % 1 ~= 0 or type(frame.sample) ~= "table" or getmetatable(frame.sample)~=nil then return nil end
    local sample = frame.sample
    if type(sample.user) ~= "number" or sample.user < 0 or sample.user > 3 or sample.user % 1 ~= 0 then return nil end
    for _, name in ipairs(SOURCE_KEY_U64) do
        if not Identity.is_nonzero_u64(sample[name]) then return nil end
    end
    if not M.finite(sample.packet) or sample.packet<0 or sample.packet>4294967295 or sample.packet%1~=0 then return nil end
    local pad=pad_copy(sample.pad)
    if not pad then return nil end
    return {lease_handle=frame.lease_handle,generation=frame.generation,user=sample.user,
        sequence=sample.sequence,source_epoch=sample.source_epoch,context_generation=sample.context_generation,
        observation_serial=sample.observation_serial,observed_ms=sample.observed_ms,packet=sample.packet,pad=pad}
end
local function same_source(a, b)
    if not a or not b then return false end
    for _, name in ipairs(SAME_SOURCE_KEYS) do
        if a[name] ~= b[name] then return false end
    end
    return true
end
local function equal_tree(x,y)
    if type(x)~=type(y) then return false end
    if type(x)~="table" then return x==y end
    for key,value in pairs(x) do if not equal_tree(value,y[key]) then return false end end
    for key in pairs(y) do if x[key]==nil then return false end end
    return true
end
local function same_input(a,b)
    if not same_source(a,b) then return false end
    for _,name in ipairs(OBSERVATION_KEYS) do if a[name]~=b[name] then return false end end
    return equal_tree(a.pad,b.pad)
end
local function same_observation(a,b)
    if not same_source(a,b) then return false end
    for _,name in ipairs(OBSERVATION_KEYS) do if a[name]~=b[name] then return false end end
    return true
end
local function stage_input(s,frame,key)
    local previous=s.staged_last
    if previous then
        local order=Identity.compare(key.observation_serial,previous.observation_serial)
        if order<0 then return false,"selected input observation regressed" end
        if order==0 then return same_input(key,previous),"selected duplicate input changed" end
        if Identity.compare(key.observed_ms,previous.observed_ms)<0 then return false,"selected input clock regressed" end
    end
    if #s.input_queue>=32 then return false,"selected input staging capacity exceeded" end
    local first=s.input_queue[1]
    if first and not Identity.bounded_delta(key.observed_ms,first.sample.observed_ms,100) then
        return false,"selected input staging window exceeded"
    end
    -- One detached copy of the key; the queued sample is that copy less its
    -- handle and generation, sharing its frozen pad.
    local staged=detached(key)
    local selected=table.clone(staged)
    selected.lease_handle,selected.generation=nil,nil
    s.input_queue[#s.input_queue+1]=detached({input_ok=true,lease_handle=key.lease_handle,generation=key.generation,sample=selected})
    s.staged_last=staged
    s.input_staged+=1
    return true
end
local function sample_copy(raw)
    if type(raw) ~= "table" or getmetatable(raw)~=nil or type(raw.epoch) ~= "userdata" or not Identity.is_nonzero_u64(raw.serial)
        or not M.finite(raw.time) or raw.time < 0 or not M.finite(raw.seconds)
        or math.abs(raw.seconds - Forces.native_seconds) > 1e-8 then return nil end
    local body = {mass=raw.mass,center_of_mass=array(raw.position),orientation=copy(raw.rotation),
        linear_velocity=array(raw.velocity),angular_velocity=array(raw.angular_velocity),inertia_body=array(raw.inertia)}
    if not M.valid_body(body) or not M.vec(body.center_of_mass,100000) or not M.vec(body.linear_velocity,50)
        or not M.vec(body.angular_velocity,40) then return nil end
    local sample = {epoch=raw.epoch,serial=raw.serial,time=raw.time,seconds=raw.seconds,position=raw.position,
        rotation=copy(raw.rotation),velocity=raw.velocity,angular_velocity=raw.angular_velocity,inertia=raw.inertia,mass=raw.mass}
    -- Both tables and everything in them were made here: frozen in place,
    -- they are what detaching them would copy.
    return freeze(sample), freeze(body)
end
local function receipt_sample_copy(raw)
    -- Cleanup checks native record shape/correlation, not drive policy limits.
    -- SDK observe_checked bounds pose rings to 1e6 and velocity/spin to 100;
    -- its quaternion squared norm admits [.9,1.1]. A tighter ride refusal must
    -- not withhold an otherwise exact native terminal acknowledgement.
    if type(raw)~="table" or getmetatable(raw)~=nil or type(raw.epoch)~="userdata"
        or not Identity.is_nonzero_u64(raw.serial) or not M.finite(raw.time) or raw.time<0
        or not M.finite(raw.seconds) or math.abs(raw.seconds-Forces.native_seconds)>1e-8
        or not M.finite(raw.mass) or raw.mass<=0 or type(raw.rotation)~="table" then return nil end
    local bounds={position=1000000,velocity=100,angular_velocity=100}
    for name,bound in pairs(bounds) do
        local v=raw[name]
        if typeof(v)~="vector" or not M.finite(v.x) or not M.finite(v.y) or not M.finite(v.z)
            or math.abs(v.x)>bound or math.abs(v.y)>bound or math.abs(v.z)>bound then return nil end
    end
    local inertia=raw.inertia
    if typeof(inertia)~="vector" or not M.finite(inertia.x) or not M.finite(inertia.y) or not M.finite(inertia.z)
        or inertia.x<=0 or inertia.y<=0 or inertia.z<=0 then return nil end
    local norm=0
    for i=1,4 do if not M.finite(raw.rotation[i]) then return nil end;norm+=raw.rotation[i]^2 end
    if not M.finite(norm) or norm<.9 or norm>1.1 then return nil end
    return detached({epoch=raw.epoch,serial=raw.serial,time=raw.time,seconds=raw.seconds,mass=raw.mass,
        position=raw.position,rotation=copy(raw.rotation),velocity=raw.velocity,angular_velocity=raw.angular_velocity,inertia=raw.inertia})
end
local function equal_sample(a,b)
    if a.serial ~= b.serial or a.time ~= b.time or a.seconds ~= b.seconds or a.position ~= b.position
        or a.velocity ~= b.velocity or a.angular_velocity ~= b.angular_velocity or a.inertia ~= b.inertia
        or a.mass ~= b.mass then return false end
    for i=1,4 do if a.rotation[i] ~= b.rotation[i] then return false end end
    return true
end
local function wheel_copy(wheels,previous)
    if type(wheels)~="table" then return nil end
    local out={}
    for i=1,2 do
        local wheel=wheels[i]
        if not M.valid_wheel(wheel) or wheel.radius~=previous[i].radius or wheel.inertia~=previous[i].inertia then return nil end
        out[i]={radius=wheel.radius,inertia=wheel.inertia,angular_speed=wheel.angular_speed}
    end
    return detached(out)
end
local function new_metrics()
    local out={version=1,stop_counts={},stop_counts_overflow=0,steps=0,fresh_report_steps=0,steps_without_report=0,
        max_steps_without_report=0,report_gap_count=0,largest_report_gap_ms=0,report_gap_unbounded=0,
        grounded_changes_with_report=0,grounded_changes_without_report=0,grounded_transition_total=0,
        grounded_transition_omitted=0,grounded_transitions={},samples_total=0,samples_omitted=0,samples={},
        inflight=0,max_inflight=0,applied_delay_one=0,applied_delay_other=0}
    for _,prefix in ipairs({"submitted","applied"}) do
        for _,suffix in ipairs({"count","delta_count","delta_one","delta_other","delta_max","delta_unbounded"}) do
            out[prefix.."_"..suffix]=0
        end
    end
    return out
end
local function metrics_inflight(s)
    local count=0
    for _,p in ipairs(s.pending) do if not p.acknowledged then count+=1 end end
    s.metrics.inflight=count
    s.metrics.max_inflight=math.max(s.metrics.max_inflight,count)
    return count
end
local function metrics_serial(s,prefix,serial)
    local m=s.metrics
    m[prefix.."_count"]+=1
    local previous=s["metrics_"..prefix.."_serial"]
    if previous then
        m[prefix.."_delta_count"]+=1
        local delta=Identity.bounded_delta(serial,previous,MAX_SAFE)
        if delta then
            local kind=delta==1 and "_delta_one" or "_delta_other"
            m[prefix..kind]+=1
            m[prefix.."_delta_max"]=math.max(m[prefix.."_delta_max"],delta)
        else m[prefix.."_delta_unbounded"]+=1 end
    end
    s["metrics_"..prefix.."_serial"]=serial
end
local function metrics_report(s,key)
    local m=s.metrics
    s.metrics_step.report=true
    s.metrics_step.input_observed_ms=key.observed_ms
    if s.metrics_report_ms then
        m.report_gap_count+=1
        local delta=Identity.bounded_delta(key.observed_ms,s.metrics_report_ms,MAX_SAFE)
        if delta then m.largest_report_gap_ms=math.max(m.largest_report_gap_ms,delta)
        else m.report_gap_unbounded+=1 end
    end
    s.metrics_report_ms=key.observed_ms
end
local function metric_ring(m,name,limit,row)
    local stem=name=="grounded_transitions" and "grounded_transition" or name
    m[stem.."_total"]+=1
    local ring=m[name]
    if #ring==limit then table.remove(ring,1);m[stem.."_omitted"]+=1 end
    ring[#ring+1]=freeze(row) -- Never changed once kept; status shares it.
end
-- Fixed first report-backed support-classification edge, not collision evidence.
-- V2: at most 96 value slots, depth 3, SDK JSON bound 2948 bytes
-- (2970 including its metrics member). The unchanged 48000-byte ledger owns admission.
local function support_vec(v) return v and {v[1],v[2],v[3]} or nil end
local SUPPORT_SCALARS=table.freeze({"physics_time","front_gap","rear_gap","body_height","front_normal_load","rear_normal_load"})
local SUPPORT_VECTORS=table.freeze({"rear_hub_position","rear_hit_position","rear_hit_normal"})
local function metric_support_row(row,facts)
    local vec=support_vec
    local out={serial=row.serial,physics_time=facts.physics_time,report=row.report,grounded=row.grounded,
        input_observed_ms=facts.input_observed_ms,rear_hub_position=vec(facts.measured_rear_hub),
        rear_hit_position=vec(facts.measured_rear_hit),rear_hit_normal=vec(facts.measured_rear_normal),
        front_hit=row.front_hit,rear_hit=row.rear_hit,front_gap=row.front_separation,rear_gap=row.rear_separation,
        body_height=row.body_height,command_admitted=facts.published_sequence~=nil,
        model_sequence=facts.published_sequence,model_grounded=facts.published_grounded,
        front_normal_load=facts.published_front_load,rear_normal_load=facts.published_rear_load}
    -- SDK JSON converts integral -0 to 0. Keep its sign in a six-bit mask:
    -- time, front gap, rear gap, height, front load, rear load, in that order.
    local negative_zero=0
    for i,name in ipairs(SUPPORT_SCALARS) do
        if out[name]==0 and 1/out[name]==-math.huge then negative_zero+=2^(i-1) end
    end
    -- Preserve the v1 bits 0..5; append hub XYZ, hit XYZ, normal XYZ at bits 6..14.
    for i,name in ipairs(SUPPORT_VECTORS) do
        local value=out[name]
        if value then for axis=1,3 do
            if value[axis]==0 and 1/value[axis]==-math.huge then negative_zero+=2^(5+(i-1)*3+axis) end
        end end
    end
    out.negative_zero_mask=negative_zero
    return freeze(out)
end
local function metrics_support_loss(s,row,step)
    local m=s.metrics
    local first=m.first_support_loss
    if first==nil then
        local previous=s.metrics_support_previous
        if previous and previous.row.grounded==true and row.grounded==false and step.report then
            m.first_support_loss=freeze({version=2,scope="reported_grounded_classification_only",
                rear_normal_provenance="qualified_plane_used_for_gap",input_clock_provenance="selected_sample.observed_ms",
                measured_provenance="measured_rays_authored_wheel_geometry",
                model_provenance="admitted_forecast_model_not_consumption",
                native_collision_contact=false,native_consumption_known=false,time_provenance="body_sample.time",
                prior=metric_support_row(previous.row,previous),loss=metric_support_row(row,step)})
            s.metrics_support_previous=nil
        else
            -- One private reference to the preceding existing ring row and
            -- scalar facts and three small ray-term arrays; no whole model is retained.
            previous=previous or {}
            previous.row=row;previous.physics_time=step.physics_time
            previous.published_sequence=step.published_sequence;previous.published_grounded=step.published_grounded
            previous.published_front_load=step.published_front_load;previous.published_rear_load=step.published_rear_load
            previous.measured_rear_hub=step.measured_rear_hub;previous.measured_rear_hit=step.measured_rear_hit
            previous.measured_rear_normal=step.measured_rear_normal;previous.input_observed_ms=step.input_observed_ms
            s.metrics_support_previous=previous
        end
    elseif first.reacquired==nil and row.grounded==true then
        local complete=table.clone(first)
        complete.reacquired=metric_support_row(row,step)
        m.first_support_loss=freeze(complete)
    end
end
local function metrics_finish_step(s)
    local step=s.metrics_step
    if not step then return end
    s.metrics_step=nil
    local m=s.metrics
    m.steps+=1
    if step.report then
        m.fresh_report_steps+=1;s.metrics_no_report_steps=0
    else
        m.steps_without_report+=1
        s.metrics_no_report_steps=(s.metrics_no_report_steps or 0)+1
        m.max_steps_without_report=math.max(m.max_steps_without_report,s.metrics_no_report_steps)
    end
    local inflight=metrics_inflight(s)
    local row=step.contact
    if not row then return end
    row.report=step.report
    row.inflight=inflight
    -- Speeds are the latest accepted Lua prediction, never native wheel state.
    row.front_speed=s.wheels[1].angular_speed;row.rear_speed=s.wheels[2].angular_speed
    metrics_support_loss(s,row,step)
    if s.metrics_grounded~=nil and row.grounded~=s.metrics_grounded then
        local kind=step.report and "grounded_changes_with_report" or "grounded_changes_without_report"
        m[kind]+=1
        metric_ring(m,"grounded_transitions",METRIC_TRANSITION_LIMIT,
            {serial=step.serial,grounded=row.grounded,report=step.report})
    end
    s.metrics_grounded=row.grounded
    metric_ring(m,"samples",METRIC_SAMPLE_LIMIT,row)
end
local function stop_key_bytes(text)
    -- Count the compact SDK JSON key, including quotes. Refuse new malformed
    -- UTF-8 keys rather than poisoning an otherwise serializable ledger.
    if #text+2>METRIC_STOP_KEY_BYTES or utf8.len(text)==nil then return nil end
    local bytes=#text+2
    for i=1,#text do
        local b=string.byte(text,i)
        if b==34 or b==92 then bytes+=1
        elseif b<32 then
            bytes+=(b==8 or b==9 or b==10 or b==12 or b==13) and 1 or 5
        end
        if bytes>METRIC_STOP_KEY_BYTES then return nil end
    end
    return bytes
end
local function count_stop(s,text)
    local counts=s.metrics.stop_counts
    if counts[text]~=nil then counts[text]+=1;return end
    local bytes=stop_key_bytes(text)
    if bytes and (s.stop_reason_count or 0)<METRIC_STOP_REASON_LIMIT
        and (s.stop_key_bytes or 0)+bytes<=METRIC_STOP_KEY_BYTES then
        counts[text]=1
        s.stop_reason_count=(s.stop_reason_count or 0)+1
        s.stop_key_bytes=(s.stop_key_bytes or 0)+bytes
    else s.metrics.stop_counts_overflow+=1 end
end
local function stop(s, reason)
    -- Count every request, including cleanup observations after the pure
    -- lifecycle latch. Full keys remain distinct; only the first issue uses
    -- the existing display bound. Neither counter capacity nor later reasons
    -- can replace the first cause or advance cancellation generation again.
    local text=tostring(reason or "unavailable")
    count_stop(s,text)
    s.manual_active=false
    s.nose_manual_active=false
    s.balance_notice,s.balance_meter=nil,nil
    if not s.stopped then
        s.stopped=true;s.generation+=1;s.issue=detail(text)
        s.grind:reset()
        s.grind_state={active=false,phase="none",reason="stopped",native_grind=false,wheel_grounded=false}
        s.held_touch=false;s.held_peg_hop=false
        score_stop(s,text)
        if s.accepted_barspin then
            pcall(s.accepted_barspin.cancel,s.accepted_barspin,text)
            local ok,row=pcall(s.accepted_barspin.status,s.accepted_barspin)
            if ok then s.barspin_state=row end
            s.barspin_candidate,s.barspin_preview,s.barspin_presentation=nil,nil,nil;s.barspin_issue="stopped"
            if s.pose then
                -- A crankflip or a target name left behind would draw the cranks half turned or the hands behind
                -- the back after the stop, and an Invert's roll the bike laid over on a body nothing measures.
                local changed=s.pose.barspin~=0 or s.pose.tailwhip~=0 or s.pose.crankflip~=nil or s.pose.trick_roll~=nil or s.pose.trick_pitch~=nil
                for _,name in ipairs(TRICK_RELEASES) do changed=changed or s.pose[name]~=nil end
                for name in next,TRICK_TARGETS do changed=changed or s.pose[name]~=nil end
                if changed then
                    local pose=table.clone(s.pose);pose.barspin=0;pose.tailwhip=0;pose.crankflip=nil;pose.trick_roll=nil;pose.trick_pitch=nil
                    for _,name in ipairs(TRICK_RELEASES) do pose[name]=nil end
                    for name in next,TRICK_TARGETS do pose[name]=nil end
                    s.pose=freeze(pose)
                end
            end
        end
        -- A drawn lift is what the last step's rays measured. Nothing measures the wheels once Ride has
        -- stopped, so the bike is drawn on its body again rather than held up off a body that may be falling.
        if s.pose and (s.pose.movement_bike_pitch~=0 or s.pose.movement_bike_lift) then
            local pose=table.clone(s.pose)
            pose.movement_bike_pitch=0;pose.movement_bike_lift=nil;pose.movement_bike_shift=nil;pose.movement_bike_normal=nil
            s.pose=freeze(pose)
        end
    end
    s.phase="stopped"
    s.input_queue={}
end
-- A step the model refuses (a wheel deep in a parked car, a landing past its envelope) goes unsent, as a
-- backpressured step does, and the next starts over from what is measured. A ride ends only if it stays refused.
local function refused_step(s,why)
    s.refused_steps=(s.refused_steps or 0)+1
    s.refused_issue=why
    if s.refused_steps>MAX_REFUSED_STEPS then return false end
    s.continuity_pending=true
    return true
end
local function discard_barspin(s)
    local candidate=s.barspin_candidate
    s.barspin_candidate,s.barspin_preview=nil,nil
    if candidate and s.accepted_barspin then
        pcall(s.accepted_barspin.discard,s.accepted_barspin,candidate);s.barspin_issue="discarded_unadopted"
    end
end
local function retire(s,pending,disposition)
    if not pending.hop_id or pending.hop_retired then return true end
    local result=invoke(s,s.mapping.retire_hop,s.mapping,pending.hop_id,disposition)
    pending.hop_retired=result[1] and result[2]==true
    s.hop_disposition={id=pending.hop_id,disposition=disposition,confirmed=pending.hop_retired}
    if not pending.hop_retired then s.unknown=true;stop(s,"hop retirement unavailable") end
    return pending.hop_retired
end
local function accepted_hop_owner(s,id)
    for _,pending in ipairs(s.pending) do
        if pending.hop_id==id and Identity.is_nonzero_u64(pending.sequence) and not pending.hop_retired then return true end
    end
    return false
end
local function suppress_hop(s,id)
    local retired=invoke(s,s.mapping.retire_hop,s.mapping,id,"suppressed")
    local confirmed=retired[1] and retired.n==3 and retired[2]==true and retired[3]=="none"
    s.hop_disposition={id=id,disposition="suppressed",confirmed=confirmed==true}
    if not confirmed or not retired.current or s.stopped then
        s.unknown=true;stop(s,"hop suppression unavailable");return false
    end
    return true
end
-- A single fixed-size refusal projection, not a force or collision receipt.
-- Body prediction and ray contacts keep their existing, different provenance.
local function force_refusal(s,issue,d,sample,measured,folded,contact)
    if s.last_force_refusal~=nil then return end
    local function vec(v) return M.vec(v) and {v[1],v[2],v[3]} or nil end
    local function four(v)
        return type(v)=="table" and M.finite(v[1]) and M.finite(v[2]) and M.finite(v[3]) and M.finite(v[4])
            and {v[1],v[2],v[3],v[4]} or nil
    end
    local function pair(v)
        return type(v)=="table" and M.finite(v[1]) and M.finite(v[2]) and {v[1],v[2]} or nil
    end
    local out={version=1,issue=detail(issue),serial=sample.serial,seconds=sample.seconds,
        diagnostic_only=true,command_submitted=false,model_valid=d.valid==true,
        force=vec(d.force),torque=vec(d.torque),
        measured={center_of_mass=vec(measured.center_of_mass),linear_velocity=vec(measured.linear_velocity),
            angular_velocity=vec(measured.angular_velocity),orientation=four(measured.orientation)},
        folded={mass=M.finite(folded.mass) and folded.mass or nil,linear_velocity=vec(folded.linear_velocity),
            angular_velocity=vec(folded.angular_velocity),center_of_mass=vec(folded.center_of_mass),
            orientation=four(folded.orientation),inertia_body=vec(folded.inertia_body)},
        contacts={provenance=contact.support.provenance,native_collision_contact=false,
            landing_quality_available=false,grounded=contact.grounded,wheels={}}}
    if out.force then out.force_norm=M.length(out.force) end
    if out.torque then out.torque_norm=M.length(out.torque) end
    for _,name in ipairs({"balance_torque","contact_torque","motor_torque","air_control_torque","air_damping_torque","pump_force"}) do
        out[name]=vec(d[name])
    end
    for _,name in ipairs({"contact_scale","balance_support_mask","balance_continuation_mask","landing_approach_mask",
        "compliant_normal_mask","landing_recovery_mask"}) do
        if M.finite(d[name]) then out[name]=d[name] end
    end
    for _,name in ipairs({"normal_load","normal_impulse","approach_normal_force"}) do out[name]=pair(d[name]) end
    for i=1,2 do
        local row=contact.samples[i]
        local c=row.contact
        out.contacts.wheels[i]={status=c.status,separation=M.finite(row.separation) and row.separation or nil,
            point=vec(c.point),normal=vec(c.normal),surface_velocity=vec(c.surface_velocity)}
    end
    s.last_force_refusal=freeze(out)
end
-- The held ledger's frozen view for status, or nil with no held ledger or one whose view raises.
local function held_view(s)
    if not s.held then return nil end
    local ok,view=pcall(s.held.view,s.held)
    return ok and type(view)=="table" and view or nil
end
local function status(s)
    metrics_inflight(s)
    local p=s.pending[1]
    local sequences={}
    for _,entry in ipairs(s.pending) do
        sequences[#sequences+1]={sequence=entry.sequence,serial=entry.serial,ack_attempted=entry.ack_attempted==true,
            acknowledged=entry.acknowledged==true,unknown=entry.unknown==true,outcome=entry.outcome}
    end
    -- Opaque body/lease/incarnation/epoch stay private; this is diagnostic only.
    return detached({phase=s.phase,issue=s.issue,activation_qualified=ACTIVATION_QUALIFIED,
        stop_requested=s.stopped==true,force_pending=p~=nil,unknown=s.unknown==true or p and p.unknown==true or false,
        pending_sequence=p and p.sequence,ack_attempted=p and p.ack_attempted==true or false,
        pending_count=#s.pending,pending_commands=sequences,pending_limit=MAX_PENDING,
        backpressure=s.backpressure,backpressure_steps=s.backpressure_steps,last_backpressure_serial=s.last_backpressure_serial,
        inbox_depth=s.inbox_depth,sent_behind_queued=s.sent_behind_queued,
        continuity={pending=s.continuity_pending,skipped_steps=s.continuity_skipped_steps,
            invalidations=s.continuity_invalidations,body_read_recoveries=s.body_read_recoveries,
            gap_wheels="torque_free_coast",native_wheel_state_known=false},
        submitted=s.submitted,acknowledged=s.acknowledged,last_serial=s.last_sample and s.last_sample.serial,
        input_staged=s.input_staged,input_consumed=s.input_consumed,input_queued=#s.input_queue,
        observed_steps=s.observed_steps,model_steps=s.model_steps,receipt=s.last_receipt,
        model_history=s.model_history,hop_disposition=s.hop_disposition,metrics=s.metrics,
        last_force_refusal=s.last_force_refusal,rider_drop_serial=s.rider_drop_serial,
        presentation_pose=s.pose,presentation_trick=s.barspin_presentation,
        -- The rider's body cue of the same accepted step (body_cue), beside the pose: Core poses the rider from both.
        presentation_body=s.body_cue,
        grind=s.grind_state,
        mod_score=s.mod_score,mod_score_issue=s.score_issue,mod_landing_phase=s.score_landing_phase,
        held_score=held_view(s),
        -- The air tricks' counts and last logged flight: frozen whole, so shared, and made again only when they change.
        air_tricks=s.air_tricks,
        spin_notice=s.spin_notice,
        balance_notice=s.balance_notice,
        trick_notice=s.trick_notice,
        landing_notice=s.landing_notice,
        -- The adapter's status is frozen all through; shared, it is not copied each step with its counts.
        model={trick_status=s.trick_status,trick_fallbacks=s.trick_fallbacks,
            accepted_barspin=frozen_whole(s.barspin_state) or s.barspin_state,barspin_issue=s.barspin_issue,
            alignment_status=s.alignment_status,recovery_status=s.recovery_status}})
end
local function receipt_valid(row,p)
    -- Stock ReSkate has no cleanup_disposition. Only a measured successor
    -- can complete an applied command, including while dismounting.
    if type(row)~="table" or getmetatable(row)~=nil or row.sequence~=p.sequence or row.requested_serial~=p.serial
        or not Identity.is_u64(row.produced_serial) or type(row.force_attempted)~="boolean"
        or type(row.torque_attempted)~="boolean" or type(row.retained)~="boolean"
        or type(row.quarantined)~="boolean"
        or (row.cleanup_disposition~=nil and row.cleanup_disposition~="none")
        or (row.outcome~="applied" and row.successor~=nil) then return false end
    if row.outcome=="queued" then return row.produced_serial=="0" and not row.force_attempted and not row.torque_attempted end
    if row.outcome=="applied" then
        return row.force_attempted and row.torque_attempted
            and Identity.bounded_delta(row.produced_serial,p.serial,1)==1
    end
    if row.outcome=="partial" then
        return Identity.is_nonzero_u64(row.produced_serial) and Identity.bounded_delta(row.produced_serial,p.serial,1)==1
            and (row.force_attempted or row.torque_attempted)
    end
    return (row.outcome=="rejected" or row.outcome=="expired") and not row.force_attempted and not row.torque_attempted
end
local function poll_pending(s,frame,contact,authored_steer)
    -- Inspect every retained command before choosing this poll's stop cause
    -- and ACKing its eligible prefix. Retained/quarantined are body-level SDK
    -- flags, so an older generic row must not hide a younger explicit outcome.
    -- Unknown evidence outranks native failure, which outranks park cleanup.
    -- Equal priority keeps receipt order; stop() preserves any earlier latch.
    local causes={}
    local score_proofs=s.score_ledger and {} or nil
    local function propose(reason,rank)
        causes[#causes+1]={reason=reason,rank=rank,order=#causes+1}
    end
    for _,p in ipairs(s.pending) do
        p.ack_ready=false
        if not p.unknown and not p.acknowledged then
            if not p.sequence then
                p.unknown=true;s.unknown=true;propose("force admission has no exact sequence",80)
            else
                if s.now and s.now-p.submitted_at>=1000 then
                    p.watchdog_expired=true;propose("force receipt watchdog expired",20)
                end
                local read=invoke(s,s.api.receipt,p.sequence)
                local row=read[1] and read.n==2 and read[2] or nil
                if not receipt_valid(row,p) then
                    p.unknown=true;s.unknown=true;propose("force receipt unavailable or identity mismatch",80)
                else
                    p.outcome=row.outcome
                    if row.outcome=="applied" and not p.metrics_applied then
                        p.metrics_applied=true
                        metrics_serial(s,"applied",row.produced_serial)
                        local delay=Identity.bounded_delta(row.produced_serial,p.serial,MAX_SAFE)
                        local kind=delay==1 and "applied_delay_one" or "applied_delay_other"
                        s.metrics[kind]+=1
                    end
                    s.last_receipt=freeze({outcome=row.outcome,sequence=row.sequence,requested_serial=row.requested_serial,
                        produced_serial=row.produced_serial,force_attempted=row.force_attempted,torque_attempted=row.torque_attempted,
                        retained=row.retained,quarantined=row.quarantined,successor_available=row.successor~=nil})
                    if row.quarantined then propose("force body retained or quarantined",60)
                    elseif row.retained then propose("force body retained or quarantined",10) end
                    if row.outcome=="applied" then
                        if row.successor~=nil then
                            local successor=receipt_sample_copy(row.successor)
                            local steps=successor and Identity.bounded_delta(successor.serial,p.serial,MAX_SAFE)
                            if not successor or not steps or steps<2 or Identity.compare(successor.serial,row.produced_serial)<=0
                                or successor.seconds~=p.seconds or successor.time<=p.time+p.seconds
                                or math.abs(successor.time-p.time-steps*p.seconds)>1e-6 then
                                p.unknown=true;s.unknown=true;propose("applied successor incoherent",80)
                            else
                                p.ack_ready=true
                                if not sample_copy(row.successor) then propose("native successor outside drive policy",50)
                                elseif score_proofs and frame and contact and not row.retained and not row.quarantined then
                                    score_proofs[#score_proofs+1]={request={sequence=p.sequence,serial=p.serial,
                                        time=p.time,seconds=p.seconds,manual_wheel=p.manual_wheel,hop_applied=p.hop_applied},receipt=row}
                                end
                            end
                        end
                    elseif row.outcome~="queued" then
                        propose("force command "..row.outcome,row.outcome=="partial" and 70 or 30);p.ack_ready=true
                    end
                end
            end
        end
    end
    -- Keep every observed cause for diagnostics, but let the most specific
    -- one reach the first latch before ACK callbacks or another admission.
    table.sort(causes,function(a,b)
        return a.rank>b.rank or a.rank==b.rank and a.order<b.order
    end)
    for _,cause in ipairs(causes) do stop(s,cause.reason) end
    -- Only fresh measured frames may inform local points, before the same ACK loop.
    score_frame(s,frame,contact,score_proofs,authored_steer)
    local index=1
    while index<=#s.pending do
        local p=s.pending[index]
        if p.acknowledged then
            -- Positive ACK frees native capacity but cannot erase uncertainty.
            index+=1
        elseif p.unknown or not p.ack_ready then break
        else
            if p.ack_attempted then p.unknown=true;s.unknown=true;break end
            p.ack_attempted=true -- A thrown call may have completed natively.
            local ack=invoke(s,s.api.acknowledge,p.sequence)
            if not ack[1] or ack.n~=2 or ack[2]~=true then
                p.unknown=true;s.unknown=true;stop(s,"force acknowledgement outcome unknown");break
            end
            p.acknowledged=true;s.acknowledged+=1
            local disposition=p.outcome=="applied" and "accepted"
                or p.outcome=="partial" and "uncertain" or "cancelled"
            local retired=retire(s,p,disposition)
            if p.outcome=="partial" or not retired then
                p.unknown=true;s.unknown=true;index+=1
            else table.remove(s.pending,index) end
            -- ACK never adopts older wheels or resets the newer prediction head.
        end
    end
end
local function mark_backpressure(s,reason,serial)
    s.backpressure=reason;s.backpressure_steps+=1;s.last_backpressure_serial=serial
    s.continuity_pending=true;s.continuity_skipped_steps+=1
    -- The absent command applies no modeled axle torque. Keep virtual wheel
    -- spin as an explicit coast assumption; this is not native wheel evidence.
end
-- Why this step's command must wait, or nil when it may go; with nil, true as well when it goes behind a command
-- that is still queued.
-- A queued command is one the SDK has not yet produced. With an inbox of one (inbox_depth 1) any queued command
-- holds this step's back, as it always has. With an inbox of two the SDK also takes the command for exactly the next
-- sample behind one queued command, so this step's goes when one receipt alone reads queued and its command was made
-- from the sample one serial before this one. Two queued, or one queued from further back (a tick that saw two body
-- steps), still wait: the SDK refuses a third pending command and one that skips a step, and a refused submit ends
-- the ride. The receipts are this tick's, read by poll_pending just before; the SDK can only have produced or
-- expired a command since, which leaves room and never takes it. A command the SDK expires still ends the ride,
-- each on its own receipt (poll_pending, "force command expired"), as with an inbox of one.
-- In game, 2026-11-14 (the fuller account is in the README, What to expect): of ten rides in trials t21, on the
-- two-deep runtime's SYNC_PHASE diagnostic build (93233262), and t22, on its clean build (2764ab39), four sent
-- every command after their first behind a queued one, as far as each ride's last log line of 120 steps (the last
-- 0.4 to 0.8 s of each ride has no count): 4792 commands in 80 s, one for every step, none held back, and no ride
-- ended by a command. In t21's three the runtime counted 120 accepted behind a pending command and 120 consumed in
-- every window of 120 steps after a ride's first, none refused, expired or rejected. The plugin was a trial copy
-- of this one: main.lua with EXPERIMENTAL_ADMITTED and SESSION_RENEWABLE true and ticking trial_rail and
-- trial_down, a manifest also asking for world.physics.follow.session and world.objects, this file with trial log
-- lines, a count of the commands that stand for two steps and a call to trial_box, score_line.lua logging
-- TRIAL_LINE, and the three trial helper files.
-- Not seen in game in such a ride, and still only in ride_fall_tests' model of the inbox (written from the SDK's
-- Mailbox header, runtime a6f6f1ea): a command expired or refused, a tick that saw two body steps, a frame order
-- that changed in mid ride. In that model the frames that expire a command of such a ride are the ones that
-- expire a full-rate ride's: a frame with no synchronizer call, two clock steps with no call between, 100 ms.
local function command_backpressure(s,serial)
    if #s.pending>=MAX_PENDING then return "receipt_capacity" end
    local queued,last=0,nil
    for _,p in ipairs(s.pending) do
        if not p.acknowledged and p.outcome=="queued" then queued+=1;last=p end
    end
    if queued==0 then return nil end
    if s.inbox_depth==2 and queued==1 and Identity.bounded_delta(serial,last.serial,1)==1 then return nil,true end
    return "native_inbox_queued"
end
local function companion_result(s,frame,contact,actions)
    local out = {rotation_reserved=false,requests={},events={}}
    if s.tricks then
        local result = invoke(s,s.tricks.step,s.tricks,frame,contact,actions)
        -- A trick is presentation and its air rotation reservation only. An
        -- adapter that refuses or is unavailable leaves this step without a
        -- trick, decided by the kernel and the recovery below as if Ride had
        -- none. A stop during the call, or a trick bound to another frame or
        -- asking for an unknown effect, still stops. A missing step callback
        -- has no current flag (nothing was called), so only a call that ran
        -- into a stop counts as one.
        if result.current==false then return nil,"stopped during trick adapter" end
        local value = result[1] and result.n == 2 and type(result[2]) == "table" and result[2] or nil
        if not value then
            out.trick_fallback = "trick adapter unavailable"
        elseif value.valid then
            local bound=value.binding
            if type(bound)~="table" or bound.body_handle~=frame.body_handle or bound.physics_epoch~=frame.physics_epoch
                or bound.lease_handle~=frame.source.lease_handle or bound.serial~=frame.serial or bound.time~=frame.time
                or bound.seconds~=frame.seconds or not same_observation(bound.source,frame.source)
                or value.fresh~=true or value.advanced~=true or type(value.requests)~="table"
                or type(value.requests.rotation_reserved)~="boolean" then return nil,"trick frame mismatch" end
            for name in pairs(value.requests) do
                if name~="rotation_reserved" and name~="scope" then return nil,"unknown trick effect request" end
            end
            out.rotation_reserved=value.requests.rotation_reserved
            out.events=copy(value.model_events)
            -- Keep the producer's private binding on the full result. Never
            -- stamp an unbound bare authored target as a measured native pose.
            out.visual_targets=value.visual_targets and copy(value) or nil
            out.trick=copy(value)
        else out.trick_fallback = "trick adapter refused: " .. detail(value.issue) end
    end
    if s.recovery then
        local result = invoke(s,s.recovery.update,s.recovery,frame)
        if not result[1] or result.n ~= 2 or not result.current or type(result[2]) ~= "table" then return nil,"recovery adapter unavailable" end
        out.recovery = copy(result[2])
        if type(result[2].requests)=="table" and result[2].requests.stop then
            return nil,"recovery stop: " .. detail(result[2].requests.stop.reason)
        end
        if result[2].suppress_forces==true then return nil,"recovery retains force suppression" end
    end
    if s.alignment then
        local result = invoke(s,s.alignment.solve,frame,s.geometry,out.visual_targets,s.alignment_options)
        -- Alignment currently returns requested targets only. It has no native
        -- rig/apply receipt; failure here cannot establish or mutate an actor.
        out.alignment = result[1] and result.n==2 and result.current and copy(result[2])
            or {status="unavailable",native_alignment=false}
    end
    return out
end
-- A hard drop can cross most of the ordinary .65 m approach in two
-- updates. Lengthen the same two casts on fast descents. The extra span
-- can slow an approach, but cannot grant support, traction or a landing.
local DROP_SPEED,DROP_REACH,DEEP_FALL=5.25,8,3.25
local function wheel_plan(frame,geometry,gravity,probe_extra,steer,deep_drop)
    if type(geometry)~="table" or not M.vec(geometry.com,10) or not M.vec(geometry.front_axle,10)
        or not M.vec(geometry.rear_axle,10) or not M.finite(geometry.wheel_radius)
        or geometry.wheel_radius<.01 or geometry.wheel_radius>2
        or not M.finite(probe_extra) or probe_extra<.15 or probe_extra>.75 then return nil end
    local down=M.unit(gravity)
    if not down then return nil end
    -- Contact rays follow the last accepted steer drawn on this measured body.
    -- Current input and an unaccepted force preview cannot move their hubs.
    local front=Geometry.front_axle_at(geometry,steer)
    if not front then return nil end
    local rays,centers={},{}
    if deep_drop or M.dot(frame.body.linear_velocity,down)>DROP_SPEED then probe_extra=DROP_REACH end
    for i,axle in ipairs({front,geometry.rear_axle}) do
        local center=M.add(frame.body.center_of_mass,M.turn(frame.body.orientation,M.sub(axle,geometry.com)))
        local target=M.add(center,M.mul(down,geometry.wheel_radius+probe_extra))
        if not M.vec(center,100000) or not M.vec(target,100000) then return nil end
        centers[i]=center
        rays[i]={from=native(center),to=native(target)}
    end
    return freeze(rays),centers
end
local BINDING_SOURCE_KEYS=table.freeze({"generation","user","sequence","source_epoch","context_generation","observation_serial","observed_ms","packet"})
local function contact_binding(s,frame,decoded,count)
    if type(decoded)~="table" or decoded.valid~=true or type(decoded.binding)~="table"
        or decoded.binding.body_handle~=frame.body_handle or decoded.binding.physics_epoch~=frame.physics_epoch
        or decoded.binding.lease_handle~=frame.source.lease_handle or type(decoded.frame)~="table"
        or decoded.frame.serial~=frame.serial or decoded.frame.time~=frame.time or decoded.frame.seconds~=frame.seconds
        or type(decoded.frame.source)~="table"
        or type(decoded.rays)~="table" or #decoded.rays~=count or type(decoded.query)~="table"
        or decoded.query.epoch_matches~=true
        or decoded.query.owned_bodies_excluded~=true or decoded.query.budget_exhausted~=false then
        return nil,"contact decode binding or native exclusions unavailable"
    end
    for _,name in ipairs(BINDING_SOURCE_KEYS) do
        if decoded.frame.source[name]~=frame.source[name] then return nil,"contact selected source identity mismatch" end
    end
    local qualified=invoke(s,s.contact.actor_lane_qualified,decoded.query)
    local expected=s.contact.CATEGORY_WHEEL_LANE_QUALIFIED==true and "named_categories_absent" or "identity"
    if not qualified[1] or qualified.n~=2 or qualified[2]~=true or not qualified.current or s.stopped
        or decoded.query.actor_lane~=expected then return nil,"contact actor lane unavailable" end
    return true
end
-- One shape the contact readers refuse makes the whole native batch unavailable. That costs a wheel a step of
-- support, not the ride: ask again a wheel at a time, on the terrain preset for a wheel that still fails, and
-- carry a wheel neither query can read as clear.
local function wheel_batch(s,epoch,plan,options)
    local probed=invoke(s,s.api.probe_batch,epoch,plan,options)
    if not probed[1] or probed.n~=2 or not probed.current or s.stopped then return probed end
    local batch=probed[2]
    if type(batch)~="table" or batch.status~="unavailable" or batch.reason~="contact_measurement_unavailable" then return probed end
    local function read(ray,query)
        local one=invoke(s,s.api.probe_batch,epoch,{ray},query)
        if not one[1] or one.n~=2 or not one.current or s.stopped then return nil,one end
        local row=one[2]
        if type(row)=="table" and row.status=="available" and type(row.rays)=="table" then return row.rays[1] end
        return nil
    end
    local rays={}
    for i,ray in ipairs(plan) do
        local row,failed=read(ray,options)
        if failed then return failed end
        if not row then
            row,failed=read(ray,{require_contact=true,query_preset="terrain"})
            if failed then return failed end
        end
        rays[i]=row or {status="clear"}
    end
    s.wheel_rereads=(s.wheel_rereads or 0)+1
    return {true,{status="available",native_casts=#plan,budget_exhausted=false,epoch=epoch,local_actor_excluded=false,
        owned_bodies_excluded=true,rays=rays,requested_query_preset=options.query_preset,
        named_actor_categories_absent=options.require_named_actor_categories_absent==true or nil},n=2,current=true}
end
local function held_sample(center,radius,down,basis,ray,separation)
    return {contact={status="hit",point=M.add(center,M.mul(down,(radius-HELD_DEPTH)/-M.dot(down,basis.normal))),
        normal=basis.normal,forward=basis.forward,surface_velocity=copy(ray.surface_velocity)},separation=-HELD_DEPTH,
        ray_point=copy(ray.position),ray_separation=separation,wheel_center=copy(center),wheel_radius=radius,
        verified_plane=false,balance_normal_available=false}
end
local function wheel_contacts(s,frame,decoded,centers,geometry)
    local bound,why=contact_binding(s,frame,decoded,2)
    if not bound then return nil,why end
    local samples,grounded={},false
    local forward=M.turn(frame.body.orientation,{0,0,1})
    for i,ray in ipairs(decoded.rays) do
        if ray.status=="clear" then
            -- The paired clear-aware Forces/Solver accepts this absence.
            samples[i]={contact={status="clear"}}
        elseif ray.status=="hit" and ray.normal_available==true and ray.surface_velocity_available==true
            and ray.motion=="measured" and M.vec(ray.position,100000) and M.vec(ray.normal,1)
            and M.vec(ray.surface_velocity,50) then
            -- A wheel shoved into a kerb or a face it cannot roll on loses a step of support, not the ride.
            local basis=math.abs(M.length(ray.normal)-1)<=.001 and M.basis(ray.normal,forward) or nil
            local separation=basis and M.dot(M.sub(centers[i],ray.position),basis.normal)-geometry.wheel_radius
            if centers[i][2]-ray.position[2]>geometry.wheel_radius+s.wheel_probe_extra+.001 then
                -- Keep the long descent ray intact for drop_push. The tyre's
                -- short probe ends above it, so it supplies no wheel support.
                samples[i]={contact={status="clear"},short_probe_extra=s.wheel_probe_extra}
            elseif basis and M.finite(separation) and separation<-.10
                and separation>-(basis.normal[2]>=.95 and HELD_FLAT_FLOOR or HELD_FLOOR) then
                samples[i]=held_sample(centers[i],geometry.wheel_radius,M.unit(s.force.tuning.gravity),basis,ray,separation)
                grounded=grounded or Forces.eligible_support(frame.body,samples[i],.005,.10)
            elseif basis and M.finite(separation) and separation>=-.10 then
                samples[i]={contact={status="hit",point=copy(ray.position),normal=basis.normal,
                    forward=basis.forward,surface_velocity=copy(ray.surface_velocity)},separation=separation,
                    wheel_center=copy(centers[i]),wheel_radius=geometry.wheel_radius,
                    verified_plane=false,balance_normal_available=false}
                grounded=grounded or Forces.eligible_support(frame.body,samples[i],.005,.10)
            else samples[i]={contact={status="clear"}} end
        else samples[i]={contact={status="clear"}} end
    end
    -- Contact.decode returns a new table frozen all through: kept as it is,
    -- where detaching copied it. Anything else is detached as before.
    return {samples=samples,grounded=grounded,decoded=frozen_whole(decoded) or detached(decoded),
        support={known=true,grounded_known=true,grounded=grounded,epoch=frame.physics_epoch,
            provenance="measured_rays_authored_wheel_geometry",native_collision_contact=false,
            actor_lane=decoded.query.actor_lane,
            actor_tripwire=decoded.query.actor_lane=="identity" and "not_required_identity_lane" or nil,
            landing_quality_available=false,reason="landing_quality_not_qualified"}}
end
-- The authored capsule points below, read only.
local TRIPWIRE_POINTS=table.freeze({table.freeze({0,.89,-.305}),table.freeze({0,1.085,-.225}),table.freeze({0,1.40,.135})})
local function rider_tripwire_plan(frame,geometry)
    -- These authored capsule crossings require P2 before a private trial may
    -- qualify them. Clear rows only avoid this refusal; they grant no identity.
    local lateral=M.mul(M.turn(frame.body.orientation,{1,0,0}),.6)
    local rays={}
    for i,point in ipairs(TRIPWIRE_POINTS) do
        local center=M.add(frame.body.center_of_mass,M.turn(frame.body.orientation,M.sub(point,geometry.com)))
        local a,b=M.sub(center,lateral),M.add(center,lateral)
        if not M.vec(a,100000) or not M.vec(b,100000) then return nil end
        rays[i]={from=native(a),to=native(b)}
    end
    return freeze(rays)
end
local function rider_tripwire(s,frame,options)
    local plan=rider_tripwire_plan(frame,s.geometry)
    if not plan then return nil,"rider tripwire geometry unavailable" end
    local probed=invoke(s,s.api.probe_batch,frame.physics_epoch,plan,options)
    if not probed[1] or probed.n~=2 or not probed.current or s.stopped then return nil,"rider tripwire batch unavailable" end
    local contacted=invoke(s,s.contact.decode,frame,plan,probed[2])
    if not contacted[1] or contacted.n~=2 or not contacted.current or s.stopped then return nil,"rider tripwire decode unavailable" end
    local decoded=contacted[2]
    local bound=contact_binding(s,frame,decoded,3)
    if not bound or decoded.status~="available" then return nil,"rider tripwire lane or binding unavailable" end
    for _,row in ipairs(decoded.rays) do
        if row.status~="clear" then return nil,"rider tripwire hit" end
    end
    return true
end
-- Round eighteen: the landing rays. The trick adapter predicted the touch from the take-off sample alone, right on a
-- flat hop and wrong off a drop, a roll-off or onto a kerb (round 18's contract, "The problem"). On air steps one more
-- read-only batch is cast along the path the tyres will fly, and the adapter turns its first hit into steps to touch.
-- The path is each tyre's bottom under gravity alone, from now until it has fallen LANDING_REACH metres, as
-- LANDING_SEGMENTS chords a hub: 16 rays, front hub's chords first. Nothing else reads them; Forces never does.
-- Amendment 2: chord k runs from p(T*c[k]/16) to p(T*c[k+1]/16) for the cumulative weights below, four chords of
-- T/16, two of T/8 and two of T/4, short where the touch usually is. With four even chords a chord sagged up to
-- 0.15 m under the arc on a full hop, so the landing tyre's first row was often a kerb's face, or ground the arc
-- clears (round18-20261129 contract-amend-2, from 2946 walked flights); the first four now sag under 0.01 m and the
-- next two under 0.04 m. One table, so that a trial can change the layout in one place.
local LANDING_REACH=5
local LANDING_WEIGHTS=table.freeze({0,1,2,3,4,6,8,12,16})
local LANDING_SEGMENTS=#LANDING_WEIGHTS-1
-- Core stops the ride on a fifth batch in one native serial (bike_runtime_core.lua PROBE_BATCHES_PER_SERIAL = 4), and
-- an air step may already ask for four: the wheels, the rider tripwire (every TRIPWIRE_EVERY serials), the pegs (when
-- GrindProbe.plan gives a plan) and the faces ahead, cast later in the step. The landing batch is cast only while
-- the wheel batch and those of the tripwire and the pegs asked for this step number at most this many, so the ahead
-- batch keeps the fourth. On the others the last serial's rows are carried (landing_step).
local LANDING_BATCH_ROOM=2
local function landing_plan(s,body,centers)
    local gravity=s.force.tuning.gravity
    local down=M.unit(gravity)
    local v=body.linear_velocity
    if not down or not M.vec(v,100000) then return nil end
    local g=M.length(gravity)
    local up=-M.dot(v,down)
    local T=(up+math.sqrt(up*up+2*g*LANDING_REACH))/g
    if not M.finite(T) or T<=0 then return nil end
    local r=s.geometry.wheel_radius
    local rays,meta={},{}
    local whole=LANDING_WEIGHTS[LANDING_SEGMENTS+1]
    for hub=1,2 do
        local p0=M.add(centers[hub],M.mul(down,r))
        local from=p0
        for k=1,LANDING_SEGMENTS do
            local t1=T*LANDING_WEIGHTS[k+1]/whole
            local to=M.add(M.add(p0,M.mul(v,t1)),M.mul(gravity,.5*t1*t1))
            if not M.vec(from,100000) or not M.vec(to,100000) then return nil end
            rays[#rays+1]={from=native(from),to=native(to)}
            meta[#rays]={hub=hub,t0=T*LANDING_WEIGHTS[k]/whole,t1=t1}
            from=to
        end
    end
    return freeze(rays),meta,T
end
-- This step's contact.landing (round 18's contract R4), or nil when the step must end here as the peg block's does.
-- With no room, the last serial's rows are carried one serial only: still ground is a plane, so a hit one step old,
-- seen from the hubs now, still says where the tyre meets it; carried_seconds is the step since it was cast. Any
-- other failure costs only the landing data: 'refused' when the native query or its binding said no, 'unread' when
-- nothing could be read (a callback error, an invalid decode, the wrong row count, a path off the world).
-- wheel_clear (amendment 1, R4'): for each hub, whether this step's wheel batch row came back natively clear, before
-- wheel_contacts turns a hit it cannot read into a clear sample. With wheel_extra, this step's s.wheel_probe_extra,
-- it goes on every 'available' table, a carried one too (both this step's, as the centres are): the adapter reads a
-- clear wheel ray whose reach takes in the path's floor as that floor not being under the hub (a kerb's top).
local function landing_step(s,frame,sample,body,centers,query_options,room,wheel_clear)
    local r=s.geometry.wheel_radius
    if not room then
        local last=s.landing_last
        if last and last.landing.status=="available" and Identity.bounded_delta(sample.serial,last.serial,2)==1 then
            local carried,rows=table.clone(last.landing),{}
            for i,row in ipairs(last.landing.rows) do
                local seen=table.clone(row);seen.center=copy(centers[row.hub]);rows[i]=seen
            end
            carried.carried,carried.carried_seconds,carried.rows=true,sample.seconds,rows
            carried.wheel_extra,carried.wheel_clear=s.wheel_probe_extra,wheel_clear
            return freeze(carried)
        end
        return freeze({status="skipped",carried=false,reach=LANDING_REACH,radius=r})
    end
    local plan,meta,T=landing_plan(s,body,centers)
    if not plan then return freeze({status="unread",carried=false,reach=LANDING_REACH,radius=r}) end
    local probed=invoke(s,s.api.probe_batch,sample.epoch,plan,query_options)
    if probed.current==false or s.stopped then return nil end
    local landing={status="unread",carried=false,reach=LANDING_REACH,radius=r,T=T}
    if probed[1] and probed.n==2 then
        local decoded=invoke(s,s.contact.decode,frame,plan,probed[2])
        if decoded.current==false or s.stopped then return nil end
        local d=decoded[1] and decoded.n==2 and decoded[2] or nil
        if type(d)=="table" and d.valid==true and type(d.rays)=="table" and #d.rays==#plan then
            local bound=contact_binding(s,frame,d,#plan)
            if s.stopped then return nil end
            if not bound or d.status~="available" then landing.status="refused"
            else
                local rows={}
                for i,row in ipairs(d.rays) do
                    local m=meta[i]
                    if row.status=="hit" and row.normal_available==true and row.surface_velocity_available==true then
                        rows[i]={hit=true,position=copy(row.position),normal=copy(row.normal),
                            surface_velocity=copy(row.surface_velocity),fraction=row.fraction,
                            hub=m.hub,t0=m.t0,t1=m.t1,center=copy(centers[m.hub])}
                    elseif row.status=="clear" then rows[i]={hit=false,hub=m.hub,t0=m.t0,t1=m.t1,center=copy(centers[m.hub])}
                    else rows[i]={unknown=true,hub=m.hub,t0=m.t0,t1=m.t1,center=copy(centers[m.hub])} end
                end
                landing.status,landing.rows="available",rows
                landing.wheel_extra,landing.wheel_clear=s.wheel_probe_extra,wheel_clear
            end
        end
    end
    landing=freeze(landing)
    s.landing_last={serial=sample.serial,landing=landing}
    return landing
end
-- The flight's landing steps by what they had (round 18's contract R6), kept in s.landing_rays from the flight's
-- first air step (flight_step has not yet set air_time0 on it) and handed to the flight record at the touch.
-- landing nil: an air step the landing block did not reach (a wheel reread or a crash, R1), counted skipped so that
-- the five counts are the flight's air steps; without it a reread step was in none of them (round 18's review).
local function landing_count(s,landing)
    local counts=s.landing_rays
    if s.air_time0==nil or counts==nil then
        counts={fresh=0,carried=0,refused=0,unread=0,skipped=0};s.landing_rays=counts
    end
    local name=landing==nil and "skipped" or landing.carried and "carried" or landing.status=="available" and "fresh"
        or landing.status
    counts[name]+=1
end
-- A hit's remembered speed belongs to its own measured plane and motion, never the next obstacle in view.
local function same_ahead_face(a,b)
    local elapsed=b.time-a.time
    if elapsed<0 or elapsed>.1 and not (a.stationary and b.stationary)
        or M.dot(a.normal,b.normal)<.99999 or M.length(M.sub(a.surface_velocity,b.surface_velocity))>1e-6 then return false end
    local point=M.add(a.point,M.mul(a.surface_velocity,elapsed))
    return math.abs(M.dot(M.sub(b.point,point),a.normal))<=.025
end
-- The face asking for the strongest bounded stop, {gap, closing, face, force}, or nil when the rays found none.
-- Ride passes the forecast this step's command acts on, so last step's push is already in its speed.
-- A batch the lane cannot read stops nothing, and says so: nil, "unread".
local function ahead(s,frame,body,options,contact)
    local q=M.normalized(body.orientation)
    local up=M.turn(q,{0,1,0})
    local forward=M.turn(q,{0,0,1})
    local origin=M.sub(body.center_of_mass,M.turn(q,s.geometry.com))
    -- In a manual the bike is pitched 20 to 36 degrees. Its knee lanes started a metre up and climbed with it, and
    -- from 30 degrees a car's vertical face is too steep to its up to count as one, so a car was ridden into. The
    -- lanes are laid as on the bike set down level about its rear hub, on the ground under the rear wheel; the
    -- front then reads about .12 m ahead of the lifted tyre at 30 degrees, so a car is stopped at slightly early.
    -- The ground is the rear ray's normal only while it is near level, near the last ground taken, or held for
    -- AHEAD_GROUND_ROWS rows: a kerb's lip or bevel under the rear wheel ({0,.35,-.94}) laid the lanes about 70
    -- degrees over for the step, and the car stop saw nothing. Otherwise the last ground stands in, and with none the
    -- lanes stay on the bike. Taken only near level or near the last, a ramp met at a kink steeper than 18 degrees
    -- was never taken: the lanes stayed on the road behind, ran into the ramp ahead, and a car 3 m up a 20 degree
    -- ramp was first seen 13 cm off at 7 m/s, one up 25 degrees not before it was reached.
    -- In a nose manual the front wheel is the one on the ground, so the lanes are laid the same way about the front
    -- hub, and the bar ends lead the tyre at every pitch, so the side lanes reach at least as far ahead as the bar ends
    -- are. Laid on the bike pitched 20 to 36 degrees nose down, a car .5 m past the tyre at 7 m/s asked no push (-29
    -- N), and neither did a corner only a bar end meets. With the side lanes at the level bike's bar lead, that corner
    -- .3 m past the tyre at 20 degrees was braked at -4230 N, against -5429 with them.
    local wheel=s.nose_manual_active and 1 or 2
    local below=contact.samples[wheel]
    local taken=false
    local ground=below and below.contact.status=="hit" and below.separation<=.02 and M.unit(below.contact.normal) or nil
    if ground then
        local world=M.unit(M.mul(s.force.tuning.gravity,-1))
        local last,seen=s.ahead_ground,s.ahead_rear
        local held=seen and M.dot(ground,seen)>=AHEAD_GROUND_TURN and (s.ahead_held or 1)+1 or 1
        s.ahead_rear,s.ahead_held=ground,held
        if world and M.dot(ground,world)>=CURB_FLAT or last and M.dot(ground,last)>=AHEAD_GROUND_TURN or held>=AHEAD_GROUND_ROWS then
            s.ahead_ground,taken=ground,true
        else ground=last end
    else s.ahead_rear,s.ahead_held=nil,nil end
    local bar_lead=AHEAD_RAYS[2][3]
    if (s.manual_active or s.nose_manual_active) and ground then
        local level=M.unit(M.sub(forward,M.mul(ground,M.dot(forward,ground))))
        if level then
            local g=s.geometry
            local axle=s.nose_manual_active and g.front_axle or g.rear_axle
            local hub=M.add(body.center_of_mass,M.turn(q,M.sub(axle,g.com)))
            up=ground
            origin=M.sub(M.sub(hub,M.mul(up,axle[2])),M.mul(level,axle[3]))
            if s.nose_manual_active then
                for _,grip in ipairs({g.left_grip,g.right_grip}) do
                    local at=M.add(body.center_of_mass,M.turn(q,M.sub(grip,g.com)))
                    bar_lead=math.max(bar_lead,M.dot(M.sub(at,origin),level))
                end
            end
        end
    end
    local v=body.linear_velocity
    -- In a nose manual the lanes travel with the front hub, .64 m under the centre of mass. As the rear comes down the
    -- hub swings forward while the centre of mass stays where it is: brought to rest at a car's bumper with the lanes
    -- on the centre of mass's travel, the rear came down and the front tyre rolled .25 to .35 m into the car, and once
    -- a push moved the centre of mass back the lanes looked behind. Held at the bumper by its hub, the centre of mass is
    -- pushed back as the bike levels, and the stall (AHEAD_STALL_GAP) takes that out again. The stop pushes on whichever
    -- of the centre of mass and the parts in the lanes that see the face closes fastest, since on the way up the hub
    -- slows and the bars do not; the closing it reports, which a hit reads, stays the centre of mass's.
    -- Each lane presses with its own part of the bike: the hub in the tyre's lane, a grip in a bar end's. The grips sit
    -- about level with the centre of mass, so the rear coming down hardly moves them; read from the hub, a corner only a
    -- bar end met had the bike shoved .1 to .9 m back off it as the rear came down, where it had rested against it.
    -- From AHEAD_NOSE_TURNING up only the hub's pitch swing counts. The stop pushes at the centre of mass, and against a
    -- hub moving with the bike's roll that push leaned it further over: a nose manual steered at 5.5 to 7.5 m/s into a
    -- face met at a glance went over at 70 to 90 degrees, where it had ridden on. Slower, the bike being brought to rest,
    -- its roll and yaw count as well: pushed along a face turned 40 degrees, the bike leans and turns and its hub swings
    -- in with that, and on the pitch alone the tyre went .2 to .5 m into the car.
    local mass_velocity,turning=v,nil
    if s.nose_manual_active and M.vec(body.angular_velocity,1e5) then
        turning=body.angular_velocity
        if M.length(M.sub(v,M.mul(up,M.dot(v,up))))>=AHEAD_NOSE_TURNING then
            local across=M.turn(q,{1,0,0})
            turning=M.mul(across,M.dot(turning,across))
        end
        v=M.add(v,M.cross(turning,M.turn(q,M.sub(s.geometry.front_axle,s.geometry.com))))
    end
    local along=M.sub(v,M.mul(up,M.dot(v,up)))
    local speed=M.length(along)
    local heading=M.unit(M.sub(forward,M.mul(up,M.dot(forward,up))))
    if not heading then return nil,"unread" end
    -- Near a stop use the bike axis to filter sideways drift. Keep looking
    -- back through a reverse stop until the motion falls inside the same
    -- 3 cm/s rebound allowance used to hold the pedals at a front wall.
    local travel=speed>=.3 and M.mul(along,1/speed) or heading
    if speed<.3 and contact.grounded and not s.manual_active and not s.nose_manual_active
        and not s.crash and M.dot(heading,along)<-.03 then
        travel=M.mul(heading,-1)
    end
    -- The lanes sit on the bike as it points, the end that leads leading, and their rays run along the travel.
    if M.dot(heading,travel)<0 then heading=M.mul(heading,-1) end
    local side=M.unit(M.cross(up,heading))
    if not side then return nil,"unread" end
    local front=contact.samples[1]
    -- In a nose manual the front ray is also the ground's, so a row under it the lanes did not take, a kerb's bevel,
    -- is not the ground a face is steep against either: at 2 m/s a bevel row ({0,.35,-.94}) under the front wheel
    -- hid the car on its step.
    local under=front and front.contact.status=="hit" and (taken or not s.nose_manual_active) and M.unit(front.contact.normal) or nil
    local h=frame.seconds
    local reach=math.clamp(speed*(2*h+.02)+speed*speed/(2*AHEAD_DECEL)+.4,AHEAD_MIN,AHEAD_MAX)
    local plan,parts={},{}
    for i=1,contact.grounded and #AHEAD_RAYS or 4 do
        local ray=AHEAD_RAYS[i]
        local lead=ray[1]~=0 and math.max(ray[3],bar_lead) or ray[3]
        local part=M.add(M.add(origin,M.mul(side,ray[1])),M.add(M.mul(up,ray[2]),M.mul(heading,lead)))
        local from=M.sub(part,M.mul(travel,AHEAD_BEHIND))
        local to=M.add(from,M.mul(travel,reach+AHEAD_BEHIND))
        if not M.vec(from,100000) or not M.vec(to,100000) then return nil,"unread" end
        parts[i],plan[i]=part,{from=native(from),to=native(to)}
    end
    local ordinary=contact.grounded and not s.nose_manual_active and not s.manual_active and not s.crash
    local delayed=ordinary and s.commanded_serial and Identity.bounded_delta(frame.serial,s.commanded_serial,64)==2
    local count=#plan
    -- A deflected wheel can be aimed into a wall while the bike slides
    -- along it. Recheck the tyre and bar ends across the last contact plane.
    local recent=s.near_wall
    s.near_wall=nil
    local facing_wall=ordinary and recent and frame.time>recent.time and frame.time-recent.time<.04
        and -M.dot(heading,recent.normal)>0 and M.mul(recent.normal,-1)
    if facing_wall then
        for _,i in ipairs(AHEAD_RECHECK) do
            local from=M.sub(parts[i],M.mul(facing_wall,.23))
            local to=M.add(parts[i],M.mul(facing_wall,.18))
            if not M.vec(from,100000) or not M.vec(to,100000) then return nil,"unread" end
            plan[#plan+1]={from=native(from),to=native(to)}
        end
    end
    plan=freeze(plan)
    local probed=invoke(s,s.api.probe_batch,frame.physics_epoch,plan,options)
    if not probed[1] or probed.n~=2 or not probed.current or s.stopped then return nil,"unread" end
    local contacted=invoke(s,s.contact.decode,frame,plan,probed[2])
    if not contacted[1] or contacted.n~=2 or not contacted.current or s.stopped then return nil,"unread" end
    local decoded=contacted[2]
    if not contact_binding(s,frame,decoded,#plan) or decoded.status~="available" then return nil,"unread" end
    local function usable(row)
        return row.status=="hit" and row.normal_available==true and M.vec(row.position,100000) and M.vec(row.normal,1)
            and M.length(row.normal)>.5
    end
    local function motion_known(row)
        return row.surface_velocity_available==true and row.motion=="measured" and M.vec(row.surface_velocity,50)
    end
    local low,ramp=decoded.rays[4],nil
    if usable(low) and motion_known(low) and math.abs(M.dot(M.unit(low.normal),up))>=AHEAD_FACE_UP then
        local along=M.dot(travel,low.normal)
        if math.abs(along)>1e-6 then
            ramp=M.dot(M.sub(M.add(low.position,M.mul(low.surface_velocity,h)),parts[4]),low.normal)/along
        end
    end
    local faces,unknown_motion,moving_face_seen={},false,false
    for k=1,#plan do
        local extra=k>count
        local i=extra and AHEAD_RECHECK[k-count] or k
        local axis=extra and facing_wall or travel
        local part_name=AHEAD_RAYS[i][4]
        if not part_name then continue end
        local row=decoded.rays[k]
        if usable(row) then
            local n=M.unit(row.normal)
            local facing=-M.dot(n,axis)
            -- From the part of the bike in that lane to the face, along the travel and then square to the face.
            local reached=M.dot(M.sub(row.position,parts[i]),axis)
            if math.abs(M.dot(n,up))<AHEAD_FACE_UP and (not under or math.abs(M.dot(n,under))<AHEAD_FACE_UP)
                and facing>AHEAD_FACING then
                if not motion_known(row) then unknown_motion=true
                else
                    local velocity=row.surface_velocity
                    -- The bike is forecast one step ahead. Move the measured plane through that same step,
                    -- along its normal: sliding along a face must not change the gap to it.
                    local gap=reached*facing-M.dot(velocity,n)*h
                    local forecast_reached=reached-M.dot(velocity,n)*h/facing
                    local stationary=M.length(velocity)<=1e-6
                    -- Motion along the wall does not move its contact plane.
                    -- Only a fully stationary object may hold the bike or
                    -- supply a direction for the next frame's recheck.
                    local fixed_plane=math.abs(M.dot(velocity,n))<=1e-6
                    moving_face_seen=moving_face_seen or not stationary
                    -- Leaning during a slide can aim the low ray at the same
                    -- ground the tyre is on. Only a change in slope obscures
                    -- a freshly measured wall at the side of the bike.
                    if extra and (not stationary or M.dot(n,recent.normal)<.999
                        or ramp and (not under or M.dot(under,M.unit(low.normal))<.995)
                        or math.abs(M.dot(M.sub(row.position,recent.point),recent.normal))>.025) then continue end
                    if ramp and ramp<forecast_reached then continue end
                    local closing=-M.dot(M.sub(mass_velocity,velocity),n)
                    local pressing=closing
                    -- At an angle the bars can swing into the wall while
                    -- the centre moves away. Include the lane's own motion
                    -- and correct at most half the overlap per 60 Hz step.
                    if ordinary and fixed_plane and math.abs(n[2])<.1 and -M.dot(n,heading)<.98
                        and gap<.15 and closing<HIT_DROP then
                        pressing+=math.clamp(-gap*30,0,1.4)
                        local angular=M.cross(body.angular_velocity,M.sub(parts[i],body.center_of_mass))
                        pressing+=math.clamp(-M.dot(angular,n),0,1.1)
                    end
                    if turning then
                        local at=M.turn(q,M.sub(s.geometry[part_name],s.geometry.com))
                        pressing=math.max(pressing,-M.dot(M.sub(M.add(mass_velocity,M.cross(turning,at)),velocity),n))
                    end
                    local face={gap=gap,normal=n,point=M.add(row.position,M.mul(velocity,h)),surface_velocity=copy(velocity),
                        stationary=stationary,fixed_plane=fixed_plane,time=frame.time,closing=closing,pressing=pressing,
                        axle_only=AHEAD_RAYS[i][5]==true}
                    -- A tyre and bar can press the same face at different speeds. Other faces, or moving
                    -- surfaces with different velocities, cannot lend their speed to that face's response.
                    local joined=false
                    for _,other in ipairs(faces) do
                        if same_ahead_face(other,face) then
                            other.gap=math.min(other.gap,gap)
                            other.pressing=math.max(other.pressing,pressing)
                            other.axle_only=other.axle_only and face.axle_only
                            joined=true;break
                        end
                    end
                    if not joined then faces[#faces+1]=face end
                end
            end
        end
    end
    local out,strongest=nil,-1
    for _,face in ipairs(faces) do
        local pressing,force=face.pressing,0
        local direction=face.normal
        if pressing>0 then
            -- Braking only normal to an angled wall sends the bike sideways. The
            -- tyres then pull it back into the wall. Scrub some speed along
            -- the face within the same force limit. Keep this grip within
            -- 3 cm even when the bike has turned parallel to the face.
            local share=1
            if ordinary and face.fixed_plane and face.closing<HIT_DROP and math.abs(face.normal[2])<.1
                and -M.dot(face.normal,heading)>AHEAD_FACING
                and (-M.dot(face.normal,travel)>AHEAD_FACING or face.gap<=.03) then
                local tangent=M.unit(M.cross({0,1,0},face.normal))
                local slip=M.dot(mass_velocity,tangent)
                local friction=math.clamp(slip/pressing,-1,1)
                share=1/math.sqrt(1+friction*friction)
                direction=M.mul(M.sub(face.normal,M.mul(tangent,friction)),share)
            end
            -- When commands arrive every other step the available braking
            -- force averages half. Allow more room for a controlled stop
            -- without starting the crash response farther from the obstacle.
            local decel=delayed and face.fixed_plane and face.closing<HIT_DROP and AHEAD_DECEL*.5 or AHEAD_DECEL
            local step=AHEAD_DECEL*h*share
            local allowed=face.gap>0 and math.sqrt(step*step+2*decel*share*face.gap)-step or -AHEAD_REBOUND*pressing
            force=math.clamp(body.mass*(pressing-allowed)/(h*share),0,AHEAD_FORCE)
        end
        if force>strongest or force==strongest and face.gap<out.gap then
            out={gap=face.gap,closing=face.closing,face=face,force=force>0 and M.mul(direction,force) or nil}
            strongest=force
        end
    end
    if out and ordinary and out.face.stationary and out.gap<=.18 and math.abs(out.face.normal[2])<.1
        and -M.dot(heading,out.face.normal)<.98 then s.near_wall=out.face end
    return out,unknown_motion and "motion" or nil,moving_face_seen
end
local function stationary_hit(row)
    return row.status=="hit" and row.motion=="measured" and row.normal_available
        and row.surface_velocity_available and M.length(row.surface_velocity)<=.0001
end
-- A hard impact can leave a hub below the street, where its usual
-- downward ray cannot see the road. Spend the spare grounded batch only
-- when the other tyre is carrying the bike on a nearly level surface.
-- Keep this spring out of the measured pair used for hops and scoring.
local function buried_spring(s,frame,centers,options,controls)
    local contact,body=frame.contact,frame.body
    local samples=contact.samples
    local i=samples[1].contact.status=="clear" and 1 or 2
    if samples[i].contact.status~="clear" or s.crash or controls.manual_held or controls.nose_manual_held
        or controls.manual>0 or controls.nose_manual>0 or controls.hop_event_id~=0
        or math.abs(body.linear_velocity[2])>2 or M.length(body.linear_velocity)>5
        or M.turn(body.orientation,{0,1,0})[2]<.83 then return end
    local other=samples[3-i]
    if not Forces.eligible_support(body,other,.005,.10) or other.separation<-.03
        or other.contact.normal[2]<.98 or M.length(other.contact.surface_velocity)>.0001 then return end
    local center,r=centers[i],s.geometry.wheel_radius
    local depth=r-M.dot(M.sub(center,other.contact.point),other.contact.normal)
    if depth<HELD_FLAT_FLOOR-.025 or depth>.505 then return end
    local down=M.unit(s.force.tuning.gravity)
    local a,b=M.sub(center,M.mul(down,.28)),M.add(center,M.mul(down,.06))
    if not M.vec(a,100000) or not M.vec(b,100000) then return end
    local plan=freeze({{from=native(a),to=native(b)}})
    local probe=invoke(s,s.api.probe_batch,frame.physics_epoch,plan,options)
    if not probe[1] or probe.n~=2 or not probe.current or s.stopped then return end
    local result=invoke(s,s.contact.decode,frame,plan,probe[2])
    if not result[1] or result.n~=2 or not result.current or s.stopped then return end
    local decoded=result[2]
    if not contact_binding(s,frame,decoded,1) or decoded.status~="available" or s.stopped then return end
    local ray=decoded.rays[1]
    if not ray or not M.vec(ray.normal,1) or not M.vec(ray.position,100000) or not M.vec(ray.surface_velocity,50)
        or not stationary_hit(ray) or ray.normal[2]<.98 or M.dot(ray.normal,other.contact.normal)<.995 then return end
    local delta=M.sub(ray.position,other.contact.point)
    if math.abs(M.dot(delta,other.contact.normal))>.025 or math.abs(M.dot(delta,ray.normal))>.025 then return end
    local basis=M.basis(ray.normal,M.turn(body.orientation,{0,0,1}))
    if not basis then return end
    local gap=M.dot(M.sub(center,ray.position),basis.normal)-r
    if gap> -HELD_FLAT_FLOOR or gap<-.48 then return end
    local rows=table.clone(samples)
    rows[i]=held_sample(center,r,down,basis,ray,gap)
    return rows
end
local function still_floor(row)
    return stationary_hit(row) and row.normal[2]>=.8
end
local function same_floor(a,b)
    return M.dot(a.normal,b.normal)>=.995 and math.abs(M.dot(a.normal,M.sub(a.position,b.position)))<=.04
end
-- The leading tyre can reach the top of a ramp before the trailing hub
-- clears the lip. Confirm that the same stationary plane continues along
-- the tyre's flight path. Start on a fresh arc. Between casts, the last
-- step's first hit may only continue braking against a fresh hub reading.
local function drop_edge(body,rays,landing,active)
    if not landing or landing.status~="available" or (landing.carried and not active) then return nil end
    local v=body.linear_velocity
    local forward=M.turn(body.orientation,{0,0,1})
    local speed=forward[1]*v[1]+forward[3]*v[3]
    if math.abs(speed)<1 then return nil end
    local lead=speed>0 and 1 or 2
    local a,b=rays[lead],rays[3-lead]
    if not still_floor(a) then return nil end
    -- On a downhill ramp the trailing ray can see the steep end face.
    -- Only its distance below the confirmed top matters. The end face
    -- supplies neither the braking normal nor an estimate of the gap.
    if b.status~="clear" and (not stationary_hit(b) or M.dot(a.normal,M.sub(a.position,b.position))<.08) then return nil end
    for _,row in ipairs(landing.rows) do
        if row.hub==lead then
            if row.unknown then return nil end
            if row.hit then
                if row.normal[2]<.8 or M.length(row.surface_velocity)>.0001 or not same_floor(a,row) then return nil end
                local d=M.sub(row.position,a.position)
                if d[1]^2+d[3]^2<.08^2 or d[1]*v[1]+d[3]*v[3]<=0 then return nil end
                return lead
            end
        end
    end
    return nil
end
-- A quarter turn can put both hubs outside a raised bank until a
-- couple of steps before impact. Only slow the descent when both
-- fresh wheel paths enter the same stationary bank. These paths
-- never supply wheel contact or authorize a rider correction.
local function crossing_bank(body,rays,landing)
    if not landing or landing.status~="available" or landing.carried then return end
    local v=body.linear_velocity
    local speed2=v[1]^2+v[3]^2
    local axis=M.turn(body.orientation,{0,0,1})
    if speed2<1 or (axis[1]*v[1]+axis[3]*v[3])^2>speed2*.25 then return end
    local seen,over={},0
    for _,row in ipairs(landing.rows) do
        if not seen[row.hub] then
            if row.unknown then return end
            if row.hit then
                if row.normal[2]<.8 or row.normal[2]>.98 or M.length(row.surface_velocity)>.0001 then return end
                local d=M.sub(row.position,row.center)
                if d[1]*v[1]+d[3]*v[3]<=0 then return end
                local wheel=rays[row.hub]
                if wheel.status~="clear" then
                    if not stationary_hit(wheel) then return end
                    if same_floor(row,wheel) then over+=1
                    elseif M.dot(row.normal,M.sub(row.position,wheel.position))<.08 then return end
                end
                seen[row.hub]=row
            end
        end
    end
    if over<2 and seen[1] and seen[2] and same_floor(seen[1],seen[2]) then return seen end
end
-- Work on the forecast so we do not pay for an impulse already in the
-- queue. Push vertically through the centre of mass to avoid kicking
-- the rider sideways or rotating the handlebars.
local function drop_push(body,rays,geometry,gravity,h,steer,active,paid,landing,continuing)
    local descending=-body.linear_velocity[2]
    if descending<=(active and 0 or DROP_SPEED) or M.turn(body.orientation,{0,1,0})[2]<.65 then return nil end
    local a,b=rays[1],rays[2]
    local edge,approach
    if active and descending>1.5 then approach=crossing_bank(body,rays,landing) end
    if approach then
        rays=approach
    elseif not (still_floor(a) and still_floor(b) and same_floor(a,b)) then
        edge=drop_edge(body,rays,landing,continuing)
        if not edge then return nil end
    end
    local n=rays[edge or 1].normal
    local gap=math.huge
    local front=Geometry.front_axle_at(geometry,steer)
    if not front then return nil end
    -- Both tyres will cross this plane. On a downslope the trailing
    -- tyre gets there first, even though it sees the ramp last.
    for i,axle in ipairs({front,geometry.rear_axle}) do
        local center=M.add(body.center_of_mass,M.turn(body.orientation,M.sub(axle,geometry.com)))
        gap=math.min(gap,M.dot(M.sub(center,rays[edge or i].position),n)-geometry.wheel_radius)
    end
    local law=Forces.LANDING_LAW
    if gap<=law.contact_gap or not active and gap<=law.approach_gap then return nil end
    local closing=-M.dot(body.linear_velocity,n)
    if closing<=0 then return nil end
    -- Skate can knock down a followed rider with both tyres still 14 cm
    -- clear. Limit the peak descent and finish slowing before that band.
    -- Recheck both rays every tick, even after the speed has fallen.
    -- Leave the ordinary roll-off and trick timing law intact on shallow
    -- drops. Estimate equivalent fall distance from the remaining gap and
    -- kinetic energy before the cushion has removed any speed.
    local deep=active or gap+descending^2/(-2*gravity[2])>=DEEP_FALL
    if edge and not deep then return nil end
    local target,band,allowed=DROP_SPEED,law.approach_gap,nil
    if deep then
        target,band=1.25,.44
        allowed=math.min(6.25,math.sqrt(target^2+2*12*math.max(0,gap-band-closing*h)))
    else
        local accel=law.approach_acceleration
        allowed=math.sqrt((accel*h)^2+2*accel*gap)-accel*h
    end
    local change=math.min((closing-allowed)/n[2],descending-target)
    if approach then
        -- Let the hub rays finish the landing once they see the bank.
        change=math.min(change,descending-1.5)
    end
    if change<=0 then return nil,deep,gap,closing,approach~=nil end
    local required=(closing^2-target^2)/(2*math.max(gap-band,h*closing))
    local brake=math.min(change/h,math.max(law.approach_acceleration,required)/n[2])
    -- The ordinary short-range solver may already be slowing this step.
    -- Pay only what is missing. It alone handles actual contact and grip.
    local force=math.min(body.mass*(brake-gravity[2]),10000)-math.max(0,paid)
    if force<=0 then return nil,deep,gap,closing,approach~=nil end
    return {0,force,0},deep,gap,closing,approach~=nil
end
local function packet(model,companions,h,crash,push,peg_response)
    if type(model) ~= "table" or model.valid ~= true or not M.vec(model.force) or not M.vec(model.torque)
        or not M.vec(model.hop_impulse) then return nil end
    local torque = crash and M.add(model.torque,crash) or copy(model.torque)
    local request_count=0
    for key in pairs(companions.requests or {}) do
        if type(key)~="number" or key%1~=0 or key<1 or key>#companions.requests then return nil end
        request_count+=1
    end
    if request_count~=#(companions.requests or {}) then return nil end
    for _, request in ipairs(companions.requests or {}) do
        if type(request) ~= "table" or request.kind ~= "torque" or not M.vec(request.torque,4000) then return nil end
        torque = M.add(torque,request.torque)
    end
    local force,impulse = push and M.add(model.force,push) or model.force,model.hop_impulse
    if peg_response and (M.length(force)>Grind.force_limit or M.length(torque)>Grind.torque_limit) then
        return nil,"combined peg force limit"
    end
    if M.length(force)>40000 or M.length(torque)>4000 or M.length(impulse)>600
        or M.length(M.add(force,M.mul(impulse,1/h)))>40000 then return nil end
    local command = {force=native(force),torque=native(torque)}
    if model.hop_applied then
        if type(model.hop_event_id) ~= "number" or model.hop_event_id < 1
            or model.hop_event_id > 4294967295 or model.hop_event_id % 1 ~= 0 then return nil end
        command.impulse,command.impulse_id = native(impulse),model.hop_event_id
    elseif M.length(impulse) ~= 0 then return nil end
    return freeze(command)
end
local function invalidate_authored_tricks(s,frame,reason,failure)
    s.flip,s.flip_done,s.ramp_flip=nil,nil,nil
    if not s.accepted_barspin then return true end
    local adapter=s.accepted_barspin
    local invalidated=invoke(s,adapter.invalidate_support,adapter,frame,reason)
    if invalidated.current==false or s.stopped then return false end
    local qualified=invalidated[1] and invalidated.n==3 and invalidated[2]==true and invalidated[3]=="support_invalidated"
    local status=qualified and invoke(s,adapter.status,adapter) or nil
    if status and (status.current==false or s.stopped) then return false end
    if not status or not status[1] or status.n~=2 or type(status[2])~="table" then qualified=false end
    if not qualified then
        -- Authored proof is optional to riding. If its own chronology cannot
        -- be reset, fence those channels until a new Ride instead of turning
        -- a presentation refusal into a new force or fall stop.
        local cancelled=invoke(s,adapter.cancel,adapter,failure)
        if cancelled.current==false or s.stopped then return false end
        status=invoke(s,adapter.status,adapter)
        if status.current==false or s.stopped then return false end
        s.accepted_barspin=nil
        s.barspin_state=status[1] and status.n==2 and type(status[2])=="table" and status[2].stopped==true and status[2] or nil
    else s.barspin_state=status[2] end
    s.barspin_candidate,s.barspin_preview,s.barspin_presentation=nil,nil,nil
    s.barspin_issue=qualified and reason or failure
    -- Interrupted support revokes the authored release even when no force command
    -- can be admitted. It must not leave hands or feet frozen off the bike.
    if s.pose then
        local changed=s.pose.barspin~=0 or s.pose.tailwhip~=0 or s.pose.crankflip~=nil or s.pose.trick_roll~=nil or s.pose.trick_pitch~=nil
        for _,name in ipairs(TRICK_RELEASES) do changed=changed or s.pose[name]~=nil end
        for name in next,TRICK_TARGETS do changed=changed or s.pose[name]~=nil end
        if changed then
            local pose=table.clone(s.pose);pose.barspin=0;pose.tailwhip=0;pose.crankflip=nil;pose.trick_roll=nil;pose.trick_pitch=nil
            for _,name in ipairs(TRICK_RELEASES) do pose[name]=nil end
            for name in next,TRICK_TARGETS do pose[name]=nil end
            s.pose=freeze(pose)
        end
    end
    return true
end
-- The air tricks' flights, for the flight line bike_runtime_core writes (air_tricks in status). A flight runs from
-- the first observed step off the ground to the next one on it, as Input and the trick adapter read support. Its
-- take-off and landing read the adapter's and Input's counts; the steps between keep only scalars, so a flight
-- with no hop and no trick input makes no table but Mapping's status read at its landing.
local NO_TRICKS=freeze({})
-- R3 leaves the ground 2 steps after its command and a flick the same (bike_physics_tests full_hop).
local HOP_TAKEOFF_SECONDS=.1
local function count_change(after,before,name)
    local a=type(after)=="table" and after[name] or 0
    local b=type(before)=="table" and before[name] or 0
    if type(a)~="number" or type(b)~="number" or not (a>=b) then return 0 end
    return a-b
end
-- The adapter's frozen counts and this flight's tricks, read without a status (trick_adapter.lua counts, flight).
local function adapter_read(s)
    local adapter=s.accepted_barspin
    if type(adapter)~="table" or type(adapter.counts)~="function" or type(adapter.flight)~="function" then return nil,nil end
    local ok,counts=pcall(adapter.counts,adapter)
    local done,flight=pcall(adapter.flight,adapter)
    return ok and type(counts)=="table" and counts or nil,done and type(flight)=="table" and flight or nil
end
-- Round eighteen: the adapter's landing record for this flight (trick_adapter.lua landing: the air steps each source
-- decided, the air steps whose path estimate came from a face, and the first path hit's step), copied for the landing
-- line; nil from an adapter without one.
local function adapter_landing(s)
    local adapter=s.accepted_barspin
    if type(adapter)~="table" or type(adapter.landing)~="function" then return nil end
    local ok,landing=pcall(adapter.landing,adapter)
    if not ok or type(landing)~="table" then return nil end
    local out={}
    for _,name in ipairs({"flat","path","bound","wheel","face","first_path_step"}) do
        local v=landing[name]
        out[name]=type(v)=="number" and v or nil
    end
    return out
end
-- Input's frozen counts through Mapping's status (ride_input_mapping.lua), which passes Input's own table on.
local function input_counts(s)
    local mapping=s.mapping
    if type(mapping)~="table" or type(mapping.status)~="function" then return nil end
    local ok,row=pcall(mapping.status,mapping)
    return ok and type(row)=="table" and type(row.trick_counts)=="table" and row.trick_counts or nil
end
local function air_tricks_view(s,last)
    s.air_tricks=freeze({flights=s.air_flights,landed_mid_turn=s.landed_mid_turn,
        committed_not_started=s.committed_not_started,input=s.input_counts,adapter=s.air_counts,
        last_flight=last or (s.air_tricks and s.air_tricks.last_flight)})
end
-- Round nineteen (R1-S0): the body cue, what the rider's body is drawn from (rider_body.lua, in Core's pose step), made
-- on each accepted step from facts Ride already has. It is kept beside the pose (s.body_cue, published as the status's
-- presentation_body) and never in it: the walk tests' TRACE line hashes the pose's numeric fields, and nothing the
-- bike is drawn with, the physics or a decision reads the cue. Fields: serial and h, the accepted step's; charge, how
-- far the hop is charged (Input's preload, 0 to 1); popped, true on the step whose command pops a hop; airborne, the
-- absence of wheel or load-bearing peg support; air_steps, the accepted air steps so far this flight, and on the first
-- grounded step after a flight that flight's count; touch_steps, the adapter's safe time left over the step, on an
-- adopted air step where it has one (nil otherwise: no candidate, the pegs, or no rule knew); vy_touch, on that first
-- grounded step, the body's least (fastest down) vertical speed over the flight's accepted air steps (R1-S2; it was
-- the last air step's, which reads the touch already under way); speed, the body's speed along the
-- bike (either way); pedalling, the kernel's; strength, on the popped step, the hop's (R1-S2).
local function body_cue(s,sample,body,grounded,model,controls,safe)
    local h,v=sample.seconds,body.linear_velocity
    local forward=M.turn(M.normalized(body.orientation),{0,0,1})
    local speed=math.abs(M.dot(v,forward))
    local actions=type(controls)=="table" and type(controls.actions)=="table" and controls.actions or nil
    local preload=actions and actions.preload
    local cue={serial=sample.serial,h=h,charge=M.finite(preload) and math.clamp(preload,0,1) or 0,
        popped=model.hop_applied==true,airborne=not grounded,air_steps=0,
        speed=M.finite(speed) and speed or 0,pedalling=model.pedaling==true}
    -- R1-S2: the popped hop's strength (Mapping's, 1 for R3 and the flick's for a flick), on the popped step only.
    if cue.popped then
        local hop=type(controls)=="table" and controls.hop or nil
        local strength=type(hop)=="table" and hop.strength or nil
        cue.strength=M.finite(strength) and math.clamp(strength,0,1) or 1
    end
    if not grounded then
        s.body_air_steps=(s.body_air_steps or 0)+1
        -- R1-S2: the fastest the body came down over the flight's air steps, not the last one's: on the walker's flights
        -- the body is already slowing for 4 to 6 steps before the measured rays read the touch (a flat R3 hop peaks at
        -- -2.82 m/s and its last air step reads -0.76), so the last step's speed would size every landing alike.
        if M.finite(v[2]) then s.body_air_vy=math.min(s.body_air_vy or v[2],v[2]) end
        cue.air_steps=s.body_air_steps
        if M.finite(safe) and safe>=0 and M.finite(h) and h>0 then cue.touch_steps=safe/h end
    elseif (s.body_air_steps or 0)>0 then
        cue.air_steps,cue.vy_touch=s.body_air_steps,s.body_air_vy
        s.body_air_steps,s.body_air_vy=0,nil
    end
    return freeze(cue)
end
local BALANCE_TUNING=Forces.tuning()
-- Follow the angle the rider sees, including a changing grade. The old
-- rate measured the sine of the angle and called even a tip near 90
-- degrees steady. Give a correction only after a sustained drift and
-- after the first throw. Releasing or switching wheels needs no prompt.
local function balance_line(s,sample,lift,model,c,body)
    local nose=s.nose_manual_active
    local m=s.balance_meter
    if not m or m.nose~=nose or sample.time-m.time>2*sample.seconds+1e-6 then
        m={nose=nose,start=sample.time,time=sample.time,lift=lift,drift=0}
        s.balance_meter=m
    end
    local dt=sample.time-m.time
    local rate=dt>0 and (lift-m.lift)/dt or 0
    local way=rate>.03 and 1 or rate<-.03 and -1 or 0
    m.drift=way*dt+(way*m.drift>0 and m.drift or 0)
    m.time,m.lift=sample.time,lift
    local motion=way>0 and "rising" or way<0 and "lowering" or "steady"
    local amount=nose and c.nose_manual or c.manual
    local d=nose and model.nose_manual_offset or model.manual_offset
    local t=BALANCE_TUNING
    local limit=nose and t.nose_hold_back or t.manual_hold_forward
    local reach=nose and t.nose_hold_forward or t.manual_hold_back
    if lift>math.rad(60) or M.finite(d) and d< -limit and way>=0 then
        motion="tipping"
    elseif M.finite(d) and M.finite(amount) and amount>0 and c.brake==0 and d<reach
        and sample.time-m.start>=.75 and math.abs(m.drift)>=.08 and M.length(body.linear_velocity)>=t.manual_min_speed then
        if way>0 then motion="ease off"
        elseif d>0 and amount<.95 then motion=nose and "push forward" or "pull back" end
    end
    return string.format("%s  %d deg  %s  /  Free balance",nose and "Nose manual" or "Manual",math.round(math.deg(lift)),motion)
end
-- Measure the frame's actual heading through touchdown. Unwrap each step
-- so that crossing north and turns beyond a full revolution both work.
local function spin_step(s,sample,body)
    if s.spin_angle==nil then return end
    local nose=M.turn(M.normalized(body.orientation),{0,0,1})
    if math.abs(nose[2])>.97 or s.crash or (s.spin_time and sample.time-s.spin_time>.1) then
        s.spin_angle=nil
        return
    end
    local heading=math.atan2(-nose[1],nose[3])
    if s.spin_heading then
        local delta=(heading-s.spin_heading+math.pi)%(2*math.pi)-math.pi
        s.spin_angle+=delta
    end
    s.spin_heading,s.spin_time=heading,sample.time
end
-- Like the Invert, pitch the complete rider and bike around a shared pivot.
-- The measured wheels still own contacts. Only an accepted air step can
-- start a turn, and it needs enough measured flight left to get upright.
local function flip_step(s,sample,pose,actions,safe,blocked,front_only,rising)
    -- A front tyre can brush the ramp again after R3. Preserve a fresh
    -- vertical push across that touch only while the rider holds it.
    local carry=s.ramp_flip
    if carry and (s.crash or not s.accepted_barspin or sample.time-carry.start>.24
        or type(actions)~="table" or carry.side and actions.flip_held~=carry.side) then
        s.ramp_flip=nil
        carry=nil
    end
    if blocked or s.crash or not s.air_time0 or not s.accepted_barspin then
        if carry and front_only and rising then carry.touched=true else s.ramp_flip=nil end
        s.flip,s.flip_done=nil,nil
        return
    end
    local left=M.finite(safe) and safe>=0 and safe or nil
    local intent=type(actions)=="table" and actions.flip
    local now=sample.time
    if carry and (intent==1 or intent==-1) then carry.side=intent end
    local continued=carry and carry.touched and carry.side and s.air_vy0>0
    if continued then intent=carry.side end
    if not s.flip and not s.flip_used and (intent==1 or intent==-1)
        and left and left>=.55 and (s.air_flip_lift>=2.7 or continued) and now-s.air_time0<=.24 then
        s.ramp_flip=nil
        -- When the landing comes up sooner than a full roll, leave a
        -- little more room for the tyre swinging down ahead of contact.
        local margin=.05+math.clamp(.66-left,0,.05)
        s.flip={side=intent,phase=0,last=now-sample.seconds,finish=now+math.min(.66,left-margin)}
        s.flip_used=true
    end
    local f=s.flip
    if f then
        -- Spend only the remaining arc over a revised landing estimate.
        -- A newly visible bank can cut the forecast to a single tick. It
        -- cannot rotate the bike faster than the shortest admitted flip.
        local dt=math.min(sample.seconds,now-f.last)
        local remaining=1-f.phase
        local fastest=dt/.45
        -- During takeoff a probe can briefly see the ramp lip instead
        -- of the runout. Hold the tuck until the lip clears. Keep
        -- enough time to turn at the normal rate after it clears.
        local short=left and left+dt<remaining*.45 and f.phase<.5
        if short and rising and not f.recover then
            f.finish+=dt
        elseif short then
            -- Before inversion, tuck back toward takeoff when the landing
            -- is too close to get around. Keep this hop's input consumed.
            f.recover=true
        elseif left then
            f.finish=math.min(f.finish,now+math.max(0,left-.035))
        end
        local u=f.phase
        if f.recover then
            u=math.max(0,f.phase-fastest)
            if u==0 then s.flip=nil;return end
        elseif not short then
            local budget=math.max(dt,f.finish-f.last)
            u=f.phase+math.min(fastest,remaining*dt/budget)
        end
        f.last,f.phase=now,u
        local angle=2*math.pi*u
        if u>=1 then
            s.flip=nil
            s.flip_done=f.side>0 and "Frontflip" or "Backflip"
            -- Only this step finishes the whole turn. A partial roll or an
            -- interrupted pose never enters the score ledger.
            return f.side>0 and "frontflip" or "backflip"
        else
            pose.trick_pitch=f.side*(angle-.55*math.sin(angle))
        end
    elseif not s.flip_used and left and type(actions)=="table" and M.finite(actions.air_pitch) then
        -- Gentle nose adjustment away from the lip. Ease out before contact.
        local blend=math.clamp(math.min(now-s.air_time0,left-.06)/.14,0,1)
        local previous=s.pose.trick_pitch or 0
        local limit=math.rad(120)*sample.seconds
        local desired=math.clamp(actions.air_pitch,-1,1)*math.rad(11)*blend
        local pitch=previous+math.clamp(desired-previous,-limit,limit)
        if left<=.035 then pitch=0 end
        if pitch~=0 then pose.trick_pitch=pitch end
    end
end
-- The turn survives up to two steps of wheel contact (forces.lua
-- AIR_TURN_TOUCH). Let a kerb interrupt the flight record and scoring
-- normally, but keep measuring heading until the wheels stay down.
local SPIN_TOUCH_STEPS=2
local function flight_step(s,sample,body,grounded)
    s.flight_touched=nil
    if s.spin_notice and (not grounded or sample.time>=s.spin_until) then s.spin_notice=nil end
    -- A buffered second hop can be airborne again in 33 ms. Keep the
    -- previous name readable until its timeout or the next touchdown.
    if s.trick_notice and (s.crash or sample.time>=s.trick_until or (grounded and s.air_time0)) then
        s.trick_notice=nil
    end
    if s.landing_notice and (s.crash or sample.time>=s.landing_until or (not grounded and s.hop_popped_time)) then
        s.landing_notice=nil
    end
    if s.spin_pending then
        if not grounded or s.crash then s.spin_pending=nil
        elseif sample.time-s.spin_time>=SPIN_TOUCH_STEPS*sample.seconds-2e-6 then
            s.spin_notice,s.spin_pending=s.spin_pending,nil
        end
    end
    local y=body.center_of_mass[2]
    if not grounded then
        if s.air_time0==nil then
            s.air_time0,s.air_vy0,s.air_top=sample.time,body.linear_velocity[2],y
            local continuing=s.spin_armed and s.spin_angle and not s.hop_popped_time
                and sample.time-s.spin_time<=SPIN_TOUCH_STEPS*sample.seconds+2e-6
            if not continuing then s.spin_heading,s.spin_time,s.spin_angle,s.spin_armed=nil,nil,0,false end
            s.flip,s.flip_used,s.flip_done=nil,false,nil
            local popped=s.hop_popped_time
            s.air_flip_lift=s.air_vy0
            s.air_side=nil
            if popped and sample.time-popped>=0 and sample.time-popped<=HOP_TAKEOFF_SECONDS+1e-9 then
                s.air_side=s.hop_popped_side
                s.air_hop_kind,s.air_hop_strength,s.air_hop_early=s.hop_popped_kind,s.hop_popped_strength,s.hop_popped_early
                s.air_hop_back=s.hop_popped_back
                -- A full hop on a descent clears the road as fast as one on the flat.
                -- Keep world-up speed for the flight log and the landing estimate.
                if s.hop_popped_floor and s.air_vy0>0 then
                    s.air_flip_lift=math.max(s.air_vy0,M.dot(body.linear_velocity,s.hop_popped_floor))
                end
                if s.air_hop_kind=="quick" and s.air_hop_strength==1 and s.air_flip_lift>=2.7 then
                    s.ramp_flip={start=sample.time}
                end
                -- The bike's pitch on this take-off sample, nose down negative, in degrees: half of round 16's plaza
                -- hops were made astride a 0.2 m step, pitched about -12 (the study's modes probe), and the line says
                -- so (bike_runtime_core.lua flight_line). Read once a flight, for a hop only.
                local along=M.dot(M.turn(M.normalized(body.orientation),{0,0,1}),M.unit(M.mul(s.force.tuning.gravity,-1)))
                s.air_hop_pitch=M.finite(along) and math.deg(math.asin(math.clamp(along,-1,1))) or nil
            else s.air_hop_kind,s.air_hop_strength,s.air_hop_early,s.air_hop_back,s.air_hop_pitch=nil,nil,nil,nil,nil end
            s.hop_popped_time,s.hop_popped_side,s.hop_popped_floor=nil,nil,nil
            s.air_counts0,s.air_flight0=adapter_read(s)
        elseif y>s.air_top then s.air_top=y end
        spin_step(s,sample,body)
        return
    end
    -- The rise is taken from the last grounded sample, where the hop was made, as bike_physics_tests' full_hop
    -- measures it: from the first air sample, already 5.7 cm up, a full hop read 0.56 m against its 0.61.
    local ground_y=s.air_ground_y
    s.air_ground_y=y
    if s.air_time0==nil then return end
    spin_step(s,sample,body)
    local spin
    local flip=not s.crash and s.flip_done or nil
    s.flip,s.flip_done=nil,nil
    -- A light deliberate nudge turns the bike about ten degrees on a
    -- flat hop. Leave smaller heading noise out of the landing readout.
    if s.spin_armed and s.spin_angle and math.abs(s.spin_angle)>=math.rad(5) then
        spin=math.deg(s.spin_angle)
        s.spin_notice=string.format("Spin  %d deg %s",math.round(math.abs(spin)),spin<0 and "left" or "right")
        s.spin_until=sample.time+1.1
    end
    if flip then
        s.spin_notice=spin and (flip.."  +  "..s.spin_notice) or flip
        s.spin_until=sample.time+1.1
    end
    if spin then s.spin_pending,s.spin_notice=s.spin_notice,nil end
    -- A wheel back on the ground zeroes a turn still going (trick_adapter.lua Model.advance on a grounded sample):
    -- the last accepted state the adapter reported was still rotating.
    local mid=s.barspin_state~=nil and s.barspin_state.rotation_reserved==true
    if mid then s.landed_mid_turn+=1 end
    local counts,tricks=adapter_read(s)
    local before,input=s.input_counts,input_counts(s)
    if input then s.input_counts=input end
    local counts0,flight0=s.air_counts0,s.air_flight0
    s.air_counts=counts or s.air_counts
    -- The adapter empties its list at the take-off's adopt, after flight0 was read, so an empty list is this flight
    -- having none: taken by identity alone, a quiet flight after a trick flight was given a record and a line.
    if tricks==nil or #tricks==0 or rawequal(tricks,flight0) then tricks=NO_TRICKS end
    local trick_input=not rawequal(counts,counts0) or tricks~=NO_TRICKS
        or count_change(input,before,"fired")>0 or count_change(input,before,"held")>0
    if s.air_hop_kind~=nil or trick_input or spin or flip then
        local started=count_change(counts,counts0,"started_barspin")+count_change(counts,counts0,"started_tailwhip")
            +count_change(counts,counts0,"started_one_hander")+count_change(counts,counts0,"started_one_footer")
            +count_change(counts,counts0,"started_crankflip")+count_change(counts,counts0,"started_no_hander")
            +count_change(counts,counts0,"started_invert")
        local too_late,busy=count_change(counts,counts0,"too_late"),count_change(counts,counts0,"busy")
        local unprimed=count_change(counts,counts0,"unprimed")
        -- Selections Input sent that no channel started and no refusal counted: lost unseen, as a pulse on a step
        -- whose command was not admitted, or on a sample the adapter never previewed (a peg candidate).
        local not_started=math.max(0,count_change(input,before,"committed")-started-too_late-busy-unprimed)
        s.committed_not_started+=not_started
        s.air_flights+=1
        -- Project the actual displacement onto the rider's right at take-off.
        -- A turn in the air must not rotate the axis used to measure the hop.
        local side=s.air_side
        air_tricks_view(s,freeze({number=s.air_flights,air=sample.time-s.air_time0,
            spin_degrees=spin,flip=flip,
            rise=ground_y and s.air_top-ground_y or nil,
            across=side and M.dot(M.sub(body.center_of_mass,side.origin),side.right) or nil,
            up=s.air_vy0,hop=s.air_hop_kind or "none",hop_strength=s.air_hop_strength,tricks=tricks,
            too_late=too_late,no_modifier=count_change(input,before,"no_modifier"),
            unbuilt=count_change(input,before,"unbuilt"),same=count_change(input,before,"same"),busy=busy,
            unprimed=unprimed,invalidated=count_change(counts,counts0,"invalidated"),not_started=not_started,
            mid_turn=mid and 1 or 0,
            -- Slice 2: the early hop's age (input.lua hop_early_seconds), the landing manuals and early tricks Input
            -- counted, and the poses the adapter let go by themselves; a count a side does not have reads 0.
            hop_early=s.air_hop_early,land_manual=count_change(input,before,"land_manual"),
            early=count_change(input,before,"early"),released=count_change(counts,counts0,"released"),
            -- Slice 3: the m/s an early or landing R3 hop got back (forces.lua hop_give_back, 0 for any other hop)
            -- and the bike's pitch on the take-off sample in degrees; both nil for a flight with no hop.
            hop_give_back=s.air_hop_back,takeoff_pitch=s.air_hop_pitch,
            -- Round 18: the flight's air steps by what the landing rays had (landing_count), for the landing line
            -- written beside the flight line; nil when no air step reached them. The flight line does not read it.
            landing_rays=s.landing_rays and table.clone(s.landing_rays) or nil,
            -- and the adapter's sources for those steps, read before this touch step's adopt (adapter_landing).
            landing_decided=adapter_landing(s)}))
        s.flight_touched=s.air_tricks.last_flight
    elseif mid then air_tricks_view(s) end
    s.air_time0,s.air_counts0,s.air_flight0,s.landing_rays=nil,nil,nil,nil
end
-- The record is made before the adapter adopts the touch step, and that adopt marks a turn still re-gripping
-- "late" (trick_adapter.lua). Read after it on the same step, the list is taken whole: without this a turn the
-- adapter called late went to the log as "caught". A touch step whose command was not admitted keeps the record.
local function flight_touch(s,sample)
    local last=s.flight_touched
    s.flight_touched=nil
    if last==nil or not s.air_tricks or not rawequal(s.air_tricks.last_flight,last) then return end
    local _,tricks=adapter_read(s)
    if type(tricks)~="table" or #tricks~=#last.tricks then return end
    if not rawequal(tricks,last.tricks) then
        local record=table.clone(last)
        record.tricks=tricks
        air_tricks_view(s,freeze(record))
    end
    -- Name the linked moves after the catch verdict, without awarding a
    -- landing. The score still depends on the measured ride-out.
    if s.crash then return end
    local notice
    if last.too_late>0 then
        notice=#tricks>0 and "Start the next trick sooner" or "Start the trick sooner"
    elseif last.busy>0 then
        notice="Let the first trick finish"
    elseif last.unprimed>0 and #tricks==0 then
        notice="Center the right stick on clear ground before hopping"
    elseif #tricks>0 then
        -- Only a pending measured landing can span more than one hop.
        -- Keep the last three names readable on the one-line display.
        local pending=s.mod_score and s.mod_score.active
        local names=pending and s.combo_names or {}
        for _,move in ipairs(tricks) do
            if type(move)~="table" or type(move.name)~="string" then return end
            if move.outcome~="caught" and move.outcome~="done" then
                notice="Start the trick sooner"
                break
            end
            names[#names+1]=move.id==56 and "Tailwhip Left" or move.id==52 and "Tailwhip Right"
                or move.id==24 and "Suicide No Hander" or move.name
        end
        while #names>3 do table.remove(names,1) end
        if pending then s.combo_names=names end
        notice=notice or table.concat(names," + ")
    end
    s.trick_notice,s.trick_until=notice,sample.time+1.3
end
-- A low kerb can leave both tyres clear for two ticks between rolling
-- off the rear wheel and picking up the front. Require the measured step
-- down before the gap, then two consecutive contacts on the lower road.
-- A lip, rail, bounce or deep wheel correction breaks this sequence.
local function kerb_phase(s,body,contact,front_only,tilt,roll,rail)
    local steps=s.kerb_steps
    s.kerb_steps=nil
    local vy=body.linear_velocity[2]
    -- On the 20 cm kerb by the crossing, a measured drop of 20.01 cm
    -- tipped the bike to 11.34 degrees before the front tyre settled.
    -- Allow a millimetre of ray error and the pitch of the wheelbase.
    if rail or s.crash or tilt>=13 or math.abs(roll)>=1 or vy>=0 or vy< -1.5 then return end
    local front,rear=contact.samples[1],contact.samples[2]
    if front.contact.status~="hit" or rear.contact.status~="hit" or front.ray_point or rear.ray_point
        or front.contact.normal[2]<.98 or rear.contact.normal[2]<.98 then return end
    local drop=rear.contact.point[2]-front.contact.point[2]
    if contact.grounded and not front_only and front.separation>.005 and drop>=.04 and drop<=.201 then
        s.kerb_steps=0
        return
    end
    if not steps or math.abs(drop)>.04 or front.separation>.20 or rear.separation>.20 then return end
    local left=M.turn(M.normalized(body.orientation),{1,0,0})
    if math.abs(M.dot(body.linear_velocity,left))>=1.8 then return end
    if not contact.grounded then
        if steps>=0 and steps<8 then
            s.kerb_steps=steps+1
            return "gap"
        end
    elseif steps>0 then
        s.kerb_steps=-1
        return "touch"
    elseif steps==-1 then
        return "settled"
    end
end
local function observe(s,source_frame,raw,context)
    if not ACTIVATION_QUALIFIED or s.stopped then return end
    if type(context)~="table" or not clock(s,context.now_ms) then stop(s,"caller watchdog clock invalid");return end
    if context.focused~=true or context.menu_open~=false or context.loaded~=true then
        stop(s,"current readiness unavailable");return
    end
    local key=source_key(source_frame)
    if not key then stop(s,"exact selected source unavailable");return end
    if s.bound_source and not same_source(key,s.bound_source) then stop(s,"selected source identity changed");return end
    local staged,why=stage_input(s,source_frame,key)
    if not staged then stop(s,why);return end
    -- stage_input has just made staged_last a detached copy of this key, or
    -- found it field for field equal to it (same_input); either way it is the
    -- detached key.
    s.bound_source=s.staged_last
    -- Stage even on duplicate bodies and while a command receipt is pending.
    local sample,body=sample_copy(raw)
    if not sample then stop(s,"native body sample invalid");return end
    if context.body_read_recovered==true then
        -- Core recovered its one guarded read, not an unobserved model step.
        -- Keep every pending receipt, accepted hop and predicted wheel state;
        -- only derivative history is invalidated before the next preview.
        s.continuity_pending=true;s.body_read_recoveries+=1
    end
    if s.last_sample then
        local order=Identity.compare(sample.serial,s.last_sample.serial)
        if order==0 then
            if not equal_sample(sample,s.last_sample) then stop(s,"changed duplicate native sample") end
            poll_pending(s)
            return
        end
        if order<0 or sample.time<=s.last_sample.time or sample.seconds~=s.last_sample.seconds then
            stop(s,"native sample regressed");return
        end
        local steps=Identity.bounded_delta(sample.serial,s.last_sample.serial,64)
        if not steps or math.abs(sample.time-s.last_sample.time-steps*sample.seconds)>steps*1e-6 then
            -- No manufactured update(0), missed step, heading or landing.
            stop(s,"unobserved native body step gap");return
        end
        -- A frame long enough to run two physics steps is a hitch to ride through: this model step starts from
        -- what is measured now, with no derivative across the gap.
        if steps>1 then s.continuity_pending=true;s.step_gaps=(s.step_gaps or 0)+1 end
    end
    s.last_sample=sample -- Consume before callbacks. This native serial cannot submit twice.
    -- A rolling body stops here, on its consumed sample, before any query or
    -- command (ROLL_STOP_RATE). A tipping body stops once the rays say what it
    -- is tipping from (fall).
    local tilt,roll=attitude(body,s.force.tuning.gravity)
    if not tilt then stop(s,"measured tilt unavailable");return end
    if math.abs(roll)>ROLL_STOP_RATE then
        stop(s,string.format("measured roll rate %.2f rad/s over the %d rad/s Ride stop",math.abs(roll),ROLL_STOP_RATE));return
    end
    if not s.crash then
        local hit_speed,travel=hit(s,body)
        if hit_speed then
            local forward=M.turn(M.normalized(body.orientation),{0,0,1})
            s.crash={speed=hit_speed,steps=0,way=M.dot(travel,forward)<0 and -1 or 1}
        end
    end
    if s.crash then
        s.crash.steps+=1
        if tilt>CRASH_TILT_DEG or s.crash.steps>CRASH_STEPS then
            stop(s,string.format("hit something at %.1f m/s",s.crash.speed));return
        end
    end
    s.observed_steps+=1
    s.metrics_step={serial=sample.serial,physics_time=sample.time,report=false}
    -- Check observed limits before prediction, model work or command
    -- backpressure can conceal them. Exact accepted receipts remain drainable.
    if s.admit_measured then
        local admitted=invoke(s,s.admit_measured,s.force,detached(body))
        if not admitted[1] or admitted.n~=3 or not admitted.current or s.stopped
            or type(admitted[2])~="boolean" or type(admitted[3])~="string"
            or admitted[2] and admitted[3]~="none" or not admitted[2] and (admitted[3]=="none" or admitted[3]=="") then
            stop(s,"measured body admission unavailable");return
        end
        if not admitted[2] then stop(s,"measured body refused: "..admitted[3]);return end
    end
    -- One exact queued observation per body step preserves non-hop selection /
    -- release ordering without stepping Trick twice at one native epoch. Bind
    -- the frame to that real observation, never restamp it as the latest poll.
    local input_frame=s.input_queue[1]
    -- A key source_key makes is new and is never changed, so it is frozen in
    -- place: the frame and model_source below then share it uncopied.
    local model_source=input_frame and source_key(input_frame) or s.model_source
    if input_frame and model_source then freeze(model_source) end
    if not model_source then stop(s,"no staged model input observation");return end
    local frame=detached({valid=true,fresh=true,body_handle=s.body,physics_epoch=sample.epoch,
        serial=sample.serial,time=sample.time,seconds=sample.seconds,body=body,sample=sample,source=model_source,
        owner={body_handle=s.body,lease_handle=model_source.lease_handle},gates={focused=true,menu_open=false},
        now_ms=s.now,active=true,loaded=true,telemetry=copy(context.telemetry),observed=copy(context.observed)})
    s.grind_state={active=false,phase="none",reason="awaiting_acceptance",native_grind=false,wheel_grounded=false}
    local authored_steer=s.pose.steer
    -- A lip can interrupt the ray pair for a step after braking has
    -- reduced the fall speed. Remember the distance actually fallen
    -- this flight, never the old floor or force. Every step still needs
    -- a new surface measurement before it can brake or cue the rider.
    local falling=s.deep_drop or (s.air_time0~=nil and s.air_top-body.center_of_mass[2]>=DEEP_FALL)
    local plan,centers=wheel_plan(frame,s.geometry,s.force.tuning.gravity,s.wheel_probe_extra,authored_steer,falling)
    if not plan then stop(s,"authored wheel geometry unavailable");return end
    local category_lane=s.contact.CATEGORY_WHEEL_LANE_QUALIFIED==true
    local query_options=category_lane
        and {require_contact=true,query_preset="camera",require_named_actor_categories_absent=true}
        or {require_contact=true,exclude_local_actor=true}
    local rereads=s.wheel_rereads
    local probed=wheel_batch(s,sample.epoch,plan,query_options)
    if not probed[1] or probed.n~=2 or not probed.current or s.stopped then stop(s,"native contact batch unavailable");return end
    local contacted=invoke(s,s.contact.decode,frame,plan,probed[2])
    if not contacted[1] or contacted.n~=2 or not contacted.current or s.stopped then stop(s,"contact decode unavailable");return end
    local contact,issue=wheel_contacts(s,frame,contacted[2],centers,s.geometry)
    if not contact then stop(s,issue);return end
    -- THE GROUNDED CLEAR. The user allowed the Invert's drawn roll in the air only ("Yes, in the air"): on a step the
    -- wheels measure grounded the drawing is the physics, whatever then happens to the step's command. Made here,
    -- before anything below can return, because a refused, backpressured or candidate-less step keeps s.pose, and
    -- without this a touch on such a step drew the bike laid over on the ground. Every later return either keeps
    -- this cleared pose or stops; the pose built further down for a grounded step takes no roll either. A step with
    -- no roll pays one table read.
    if contact.grounded and (s.pose.trick_roll~=nil or s.pose.trick_pitch~=nil) then
        local pose=table.clone(s.pose);pose.trick_roll=nil;pose.trick_pitch=nil
        s.pose=freeze(pose)
    end
    local fallen,fall_limit=fall(s,body,tilt,contact)
    if fallen then
        stop(s,string.format("measured tilt %.1f deg over the %d deg Ride stop",fallen,fall_limit));return
    end
    -- Which of this step's optional batches were asked for, whatever came back: the landing batch below may only
    -- take a slot that leaves the ahead batch its own (LANDING_BATCH_ROOM).
    local tripped,pegged=false,false
    if category_lane then
        -- The tripwire is cast on the first wheel batch and then every
        -- TRIPWIRE_EVERY measured epochs. Only a clear query qualifies authored
        -- catch and landing facts, including its one-epoch cache. A hit or an
        -- unread query revokes that proof while the wheel lane may keep riding.
        local since=s.tripwire_serial and Identity.bounded_delta(sample.serial,s.tripwire_serial,TRIPWIRE_EVERY-1)
        if since and since>0 then
            contact.support.actor_tripwire=s.tripwire_clear and "authored_rider_crossings_clear_previous_epoch_v1"
                or "authored_rider_crossings_not_clear_previous_epoch_v1"
        else
            -- Scenery need not stop the wheel force path, but only a complete
            -- clear crossing may qualify this frame or the next frame's cache.
            tripped=true
            local clear,why=rider_tripwire(s,frame,query_options)
            if s.stopped then return end
            s.tripwire_serial,s.tripwire_clear=sample.serial,clear==true
            contact.support.actor_tripwire=clear==true and "authored_rider_crossings_clear_v1"
                or why=="rider tripwire hit" and "authored_rider_crossings_hit_v1"
                or "authored_rider_crossings_unavailable_v1"
        end
        if not s.tripwire_clear and not invalidate_authored_tricks(s,frame,"actor_support_continuity_lost","actor_support_history_unavailable") then return end
    end
    s.ahead=nil
    -- Wheel diagnostics follow the complete wheel binding. The independent
    -- tripwire marker separately says whether authored actor proof is clear.
    s.metrics_step.contact={serial=sample.serial,body_height=body.center_of_mass[2],
        front_hit=contact.samples[1].contact.status=="hit",rear_hit=contact.samples[2].contact.status=="hit",
        front_separation=contact.samples[1].separation,rear_separation=contact.samples[2].separation,
        grounded=contact.grounded,tilt=tilt,roll_rate=roll,steer=authored_steer}
    s.metrics_step.measured_rear_hub=centers[2]
    s.metrics_step.measured_rear_hit=contact.samples[2].contact.point
    s.metrics_step.measured_rear_normal=contact.samples[2].contact.normal
    curb_strike(s,body,contact)
    -- Wheel support already owns ordinary rolling. Airborne peg checks use
    -- the one remaining batch beside wheel, rider and ahead queries; the
    -- wheel fallback has spent that allowance and cannot borrow another.
    local peg_facts
    if not contact.grounded and not s.crash and s.wheel_rereads==rereads then
        local peg_plan=GrindProbe.plan(frame,s.pose)
        if peg_plan then
            pegged=true
            local queried=invoke(s,s.api.probe_batch,sample.epoch,peg_plan.rays,query_options)
            if queried.current==false or s.stopped then return end
            if queried[1] and queried.n==2 then
                local decoded=invoke(s,s.contact.decode,frame,peg_plan.rays,queried[2])
                if decoded.current==false or s.stopped then return end
                if decoded[1] and decoded.n==2 then peg_facts=GrindProbe.decode(peg_plan,decoded[2]) end
            end
        end
    end
    local peg_supported=GrindProbe.supported(peg_facts,frame)
    local peg_candidate=peg_facts~=nil and peg_facts.available and peg_facts.pair~=nil
    -- Peg candidates interrupt the authored air interval. Observe that boundary
    -- without advancing a trick, so leaving the rail cannot keep old releases
    -- or strand the next preview behind a permanent body-serial gap.
    if peg_candidate and not invalidate_authored_tricks(s,frame,"peg_support_interrupts_air_tricks","peg_support_history_unavailable") then return end
    -- The landing rays (landing_step), read by the trick adapter as contact.landing. Not on a step whose wheels took
    -- the slow path, which may have spent the serial's batches; never on the ground, where the last cast is dropped.
    if not contact.grounded and not s.crash and s.wheel_rereads==rereads and category_lane then
        -- The decoded wheel batch wheel_contacts read (its binding held there: 2 rows), for each row's native status.
        local wheel_rays=contacted[2].rays
        local landing=landing_step(s,frame,sample,body,centers,query_options,
            1+(tripped and 1 or 0)+(pegged and 1 or 0)<=LANDING_BATCH_ROOM,
            freeze({wheel_rays[1].status=="clear",wheel_rays[2].status=="clear"}))
        if landing==nil then return end
        contact.landing=landing
        landing_count(s,landing)
    elseif contact.grounded then s.landing_last=nil
    elseif category_lane then landing_count(s,nil) end
    -- The frame is frozen whole, so a shallow copy shares everything in it.
    local enriched=table.clone(frame)
    -- contact is complete here and only read from now on (the fold and the
    -- kernel copy what they change), so it is frozen in place.
    enriched.contact,enriched.support=freeze(contact),detached(contact.support)
    frame=freeze(enriched)
    -- The front wheel alone on the ground, as in a nose-first landing: Input cannot pop an early hop there (input.lua
    -- hop_early_seconds). Off a 35 degree, 0.5 m kicker at 6 m/s the bike comes down 39 degrees nose down on its
    -- front wheel, and a hop sent there threw it over the bars (tilt 155 degrees, the Ride stop).
    local rear_sample=contact.samples[2]
    local front_only=contact.grounded==true and not (type(rear_sample)=="table" and type(rear_sample.contact)=="table"
        and Forces.eligible_support(frame.body,rear_sample,.005,.10))
    local front_first=s.front_only
    s.front_only=front_only
    local kerb=kerb_phase(s,body,contact,front_only,tilt,roll,peg_supported or peg_candidate)
    if input_frame then
        table.remove(s.input_queue,1)
        s.input_consumed+=1
        metrics_report(s,model_source)
        -- Only let a held R3 follow a front-first touch on two measured
        -- tyres, nearly upright and below the sideways skid threshold.
        local pair=false
        if front_first and contact.grounded and not front_only and not peg_supported and not s.crash and tilt<10
            and Forces.eligible_support(body,contact.samples[1],.005,.10) then
            local left=M.turn(M.normalized(body.orientation),{1,0,0})
            pair=math.abs(M.dot(body.linear_velocity,left))<1.8
        end
        local mapped=invoke(s,s.mapping.observe,s.mapping,input_frame,{grounded=contact.grounded,hop_supported=peg_supported,
            front_only=front_only,paired_hop=pair,kerb=kerb,focused=true,menu_open=false,rotation_reserved=false})
        if not mapped[1] or mapped.n~=2 or not mapped.current or s.stopped or type(mapped[2])~="table" then
            stop(s,"input mapping unavailable");return
        end
        s.model_source=detached(model_source)
    end
    local controlled=invoke(s,s.mapping.controls,s.mapping,{physics_epoch=sample.epoch,h=sample.seconds,
        grounded=contact.grounded,hop_supported=peg_supported,front_only=front_only,rotation_reserved=false})
    local controls=controlled[1] and controlled.n==2 and controlled[2] or nil
    if not controlled.current or s.stopped then return end
    if type(controls)~="table" or controls.valid~=true or controls.submission_allowed~=true then
        -- Once a model has advanced, silently omitting an observed physics
        -- epoch would make its later chronology false. Initial neutral prime
        -- may wait; a later unavailable action frame terminates this instance.
        if s.model_steps>0 then stop(s,"non-initial model cadence unavailable") end
        poll_pending(s);return
    end
    if controls.physics_epoch~=sample.epoch or controls.h~=sample.seconds or not same_observation(controls.source,model_source) then
        stop(s,"mapped native frame mismatch");return
    end
    -- Polling below can retire this accepted event while controls still holds
    -- its earlier projection. Remember its owner before consuming receipts.
    local hop_owned=controls.hop and accepted_hop_owner(s,controls.hop.id) or false
    if controls.hop and (s.hop_policy=="suppress"
        or s.hop_policy=="grounded_once" and not contact.grounded and not peg_supported and not hop_owned) then
        local id=controls.hop.id
        if not suppress_hop(s,id) then return end
        -- Refresh the same pure action projection after local retirement. No
        -- source observation, body step, force receipt or native hop is made.
        local refreshed=invoke(s,s.mapping.controls,s.mapping,{physics_epoch=sample.epoch,h=sample.seconds,
            grounded=contact.grounded,hop_supported=peg_supported,front_only=front_only,rotation_reserved=false})
        local next_controls=refreshed[1] and refreshed.n==2 and refreshed[2] or nil
        if not refreshed.current or s.stopped or type(next_controls)~="table" or next_controls.valid~=true
            or next_controls.submission_allowed~=true or next_controls.physics_epoch~=sample.epoch
            or next_controls.h~=sample.seconds or not same_observation(next_controls.source,model_source)
            or next_controls.hop~=nil or type(next_controls.force_controls)~="table"
            or next_controls.force_controls.hop_event_id~=0 or next_controls.force_controls.hop_strength~=0
            or type(next_controls.actions)~="table" or next_controls.actions.hop_pressed~=false
            or next_controls.actions.hop_strength~=0 then
            s.unknown=true;stop(s,"hop suppression controls unavailable");return
        end
        controls=next_controls
    end
    if controls.hop and not hop_owned and not Identity.bounded_delta(key.observed_ms,controls.hop.observed_ms,100) then
        stop(s,"hop request expired before body progress");return
    end
    if s.tricks and type(controls.actions)~="table" then stop(s,"bound trick action snapshot unavailable");return end
    local companions,companion_issue=companion_result(s,frame,contacted[2],controls.actions)
    if not companions then stop(s,companion_issue);return end
    if s.stopped then return end
    s.model_steps+=1
    flight_step(s,sample,body,contact.grounded)
    s.trick_status=companions.trick and companions.trick.issue or companions.trick_fallback
    if companions.trick_fallback then s.trick_fallbacks+=1 end
    s.alignment_status=companions.alignment and companions.alignment.status or nil
    s.recovery_status=companions.recovery and companions.recovery.phase or nil
    -- This new path observes the already qualified ray frame before the gate,
    -- while the existing companions above retain their observed-step policy.
    -- It changes no accepted trick state until the command is admitted below.
    if s.accepted_barspin and not peg_candidate then
        local prepared=invoke(s,s.accepted_barspin.preview,s.accepted_barspin,frame,controls.actions)
        if prepared.current==false or s.stopped then return end
        local value=prepared[1] and type(prepared[2])=="table" and prepared[2] or nil
        if value and value.valid==true and prepared.n==3 and type(prepared[3])=="table" then
            s.barspin_candidate,s.barspin_preview=prepared[3],value;s.barspin_issue="candidate"
        else s.barspin_issue=value and detail(value.issue) or "adapter unavailable" end
    end
    -- Every coherent observed model step happens before the command gate.
    poll_pending(s,frame,contact,authored_steer)
    if s.stopped or s.unknown then return end
    local behind_queued
    s.backpressure,behind_queued=command_backpressure(s,sample.serial)
    if s.backpressure then
        -- This measured step is visible but uncommanded. Never replay it or
        -- advance a force preview as though a packet had been accepted.
        mark_backpressure(s,s.backpressure,sample.serial)
        return
    end
    if s.continuity_pending then
        local invalidated=invoke(s,s.force.invalidate_continuity,s.force)
        if not invalidated[1] or invalidated.n~=1 or not invalidated.current or s.stopped then
            s.unknown=true;stop(s,"force history continuity invalidation unavailable");return
        end
        s.continuity_pending=false;s.continuity_invalidations+=1
    end
    local force_controls=copy(controls.force_controls)
    force_controls.manual_unassisted=s.manual_unassisted
    -- Going over the bars the rider lets go of everything: the front is left to the ordinary spring and the crash
    -- torque, never held up by a manual. The stick is let go too, or the nose manual's air hold could keep the
    -- bike's angle while it goes over the bars, and the kernel is told, so the air turn does not stop the bike's
    -- turn as a rider letting go of the stick would (forces.lua air_turn_rate).
    if s.crash then
        force_controls.pedal,force_controls.manual,force_controls.nose_manual,force_controls.nose_manual_held=0,0,0,false
        force_controls.air_yaw,force_controls.crash=0,true
    end
    -- Bars and tail rotate relative to the frame. Keep their joint reservation
    -- through the catch, but let the left stick turn and brake the whole bike.
    -- A companion that controls body rotation still has priority.
    force_controls.trick_rotation=companions.rotation_reserved==true
    force_controls.rotation_reserved=force_controls.rotation_reserved or force_controls.trick_rotation
        or (s.barspin_preview~=nil and s.barspin_preview.requests.rotation_reserved==true)
    -- Solve from the state this command will act on. Accepted commands
    -- younger than InFlight.VISIBLE_STEPS are not in the sample yet; fold them in first.
    local inflight={}
    for _,q in ipairs(s.pending) do
        local age=q.sequence and q.force and q.torque and Identity.bounded_delta(sample.serial,q.serial,64)
        if age and age<InFlight.VISIBLE_STEPS and (q.outcome==nil or q.outcome=="queued" or q.outcome=="applied") then
            inflight[#inflight+1]={age=age,force=q.force,torque=q.torque,impulse=q.impulse,impulse_id=q.impulse_id}
        end
    end
    local springs
    if contact.grounded and s.wheel_rereads==rereads and (not category_lane or s.tripwire_clear) then
        springs=buried_spring(s,frame,centers,query_options,force_controls)
        if s.stopped then return end
    end
    local folded=invoke(s,InFlight.fold,sample.seconds,s.force.tuning.gravity,inflight,body,springs or contact.samples)
    if not folded[1] or not folded.current or s.stopped or type(folded[2])~="table" or type(folded[3])~="table" then
        if folded[1] and folded.current and not s.stopped and refused_step(s,tostring(folded[3])) then return end
        stop(s,"in-flight fold unavailable: "..tostring(folded[3]));return
    end
    -- The forecast can carry a wheel past the depth the kernel admits, in the
    -- same step its ray did not. Hold it at the same depth as wheel_contacts.
    for _,row in ipairs(folded[3]) do
        if row.contact.status=="hit" and row.separation< -HELD_DEPTH and row.wheel_center then
            local down=M.unit(s.force.tuning.gravity)
            row.separation=-HELD_DEPTH
            row.contact.point=M.add(row.wheel_center,M.mul(down,(row.wheel_radius-HELD_DEPTH)/-M.dot(down,row.contact.normal)))
        end
    end
    -- Faces ahead of the forecast. One batch more, but not on a step whose wheels already took the slow path:
    -- a serial allows four.
    local looked=s.wheel_rereads==rereads
    local unread,moving_face_seen
    if looked then s.ahead,unread,moving_face_seen=ahead(s,frame,folded[2],query_options,contact) end
    if s.stopped then return end
    -- Cached holds have a stationary point. Fresh motion, or a face whose motion is unknown, cannot keep one.
    if unread=="motion" or moving_face_seen then
        s.ahead_stall=nil
        if s.crash then s.crash.face=nil end
    end
    -- Brought to rest at a face in a nose manual, the rider stalls there on the brakes while the rear comes down. The
    -- body is rigid, so as it levels about the front hub held at the face its centre of mass has to go back .34 m, the
    -- rider's weight going back over the bike, and the push that does that left it rolling back at 1.2 to 1.5 m/s once
    -- the rear was down: 5 to 7.5 m off a parked car 10 s later. While it stalls, on any step with no push to answer the
    -- hub's travel along the ground is taken out: while the nose is up only when the hub moves off the face, so the stop
    -- still has the bike when it presses in, and once the rear is down whichever way it moves. With that the centre of
    -- mass goes back the .34 m and at a square face the bike is still .07 s after the rear lands, the front tyre within
    -- .03 m of the bumper. At a face turned 40 degrees it is rolling at under .05 m/s a second after, settling the lean
    -- the turned face gave it.
    do
        local b,g=folded[2],s.geometry
        local q=M.normalized(b.orientation)
        if not s.crash and s.nose_manual_active and s.ahead and s.ahead.face.stationary and s.ahead.force and s.ahead.gap<=AHEAD_STALL_GAP
            and math.abs(M.dot(b.linear_velocity,M.turn(q,{0,0,1})))<AHEAD_STALL_SPEED then
            s.ahead_stall=s.ahead_stall or {face=s.ahead.face,steps=0}
        end
        local stall=s.ahead_stall
        if stall then
            stall.steps+=1
            local r=M.turn(q,M.sub(g.front_axle,g.com))
            local n=stall.face.normal
            local hub=M.add(b.linear_velocity,M.cross(b.angular_velocity,r))
            local off=M.dot(M.sub(M.add(b.center_of_mass,r),stall.face.point),n)-g.wheel_radius
            local still=not s.nose_manual_active and M.length(b.linear_velocity)<.03 and M.length(b.angular_velocity)<.05
            if s.crash or stall.steps>AHEAD_STALL_STEPS or off>AHEAD_STALL_OFF or still then s.ahead_stall=nil
            elseif (M.dot(hub,n)>0 or not s.nose_manual_active) and not (s.ahead and s.ahead.force) then
                local down=M.unit(s.force.tuning.gravity)
                local away=M.sub(hub,M.mul(down,M.dot(hub,down)))
                local moving=M.length(away)
                if moving>1e-6 then
                    local hold=M.mul(away,-math.min(b.mass/sample.seconds,AHEAD_FORCE/moving))
                    if s.ahead then s.ahead.force=hold
                    else s.ahead={gap=math.max(off,0),closing=-M.dot(b.linear_velocity,n),face=stall.face,force=hold} end
                end
            end
        end
    end
    local closing_face=s.ahead~=nil and s.ahead.closing>0
    if s.ahead and s.ahead_hit_face and not same_ahead_face(s.ahead_hit_face,s.ahead.face) then
        s.ahead_hit,s.ahead_hit_face=nil,nil
    end
    -- Only a grounded tyre can brace against a low obstacle. An airborne
    -- collision still interrupts a spin at the original impact speed.
    local crash_speed=contact.grounded and s.ahead and s.ahead.face.axle_only and LOW_BARRIER_CRASH_SPEED or HIT_DROP
    if s.ahead and s.ahead.force and s.ahead.closing>=crash_speed then
        s.ahead_hit=math.max(s.ahead_hit or 0,s.ahead.closing)
        s.ahead_hit_face=s.ahead.face
    elseif looked and not unread and not closing_face then s.ahead_hit,s.ahead_hit_face=nil,nil
    elseif s.ahead and s.ahead_hit then s.ahead_hit_face=s.ahead.face end
    if s.ahead_hit and not s.crash and closing_face and s.ahead.gap<AHEAD_PEDAL_GAP then
        local forward=M.turn(M.normalized(body.orientation),{0,0,1})
        s.crash={speed=s.ahead_hit,steps=0,way=M.dot(body.linear_velocity,forward)<0 and -1 or 1,
            face=s.ahead.face.stationary and s.ahead.face or nil}
        -- The rider lets go from this first step too, as for a crash already running. Set after that was done
        -- above, the step still sent the manual that holds the front up.
        force_controls.pedal,force_controls.manual,force_controls.nose_manual,force_controls.nose_manual_held=0,0,0,false
        force_controls.air_yaw,force_controls.crash=0,true
    end
    -- Going over the bars tips the rays off the face. The tyre jammed at it stops the bike there: its travel
    -- along the ground is taken out while it is near the face, and only that, so it still falls.
    if s.crash and s.crash.face and not (s.ahead and s.ahead.force) then
        local b,face=folded[2],s.crash.face
        local down=M.unit(s.force.tuning.gravity)
        local travel=M.sub(b.linear_velocity,M.mul(down,M.dot(b.linear_velocity,down)))
        local moving=M.length(travel)
        if moving>.05 and math.abs(M.dot(M.sub(b.center_of_mass,face.point),face.normal))<AHEAD_HOLD_REACH then
            s.ahead={gap=0,closing=-M.dot(b.linear_velocity,face.normal),face=face,
                force=M.mul(travel,-math.min(b.mass/sample.seconds,AHEAD_FORCE/moving))}
        end
    end
    -- A stopped bike can alternate between tiny closing and separating
    -- speeds. Feeding the pedal on those separating steps walks the tyre
    -- through the wall. Keep the pedal off at a stationary face until
    -- the bike turns away, hops clear or rolls back.
    local at_wall=contact.grounded and s.ahead and s.ahead.face.stationary and s.ahead.gap<=.025
        and s.ahead.closing>=-.03 and M.dot(M.turn(M.normalized(folded[2].orientation),{0,0,1}),s.ahead.face.normal)<-AHEAD_FACING
    if s.crash or at_wall or closing_face and s.ahead.gap<AHEAD_PEDAL_GAP then force_controls.pedal=0 end
    if s.metrics_step.contact and s.ahead then
        s.metrics_step.contact.ahead_gap,s.metrics_step.contact.ahead_closing=s.ahead.gap,s.ahead.closing
    end
    local peg_controls=copy(force_controls)
    if s.crash then peg_controls.enabled=false end
    -- With the hop taken away the give-back goes too: Stage refuses a true with no hop (invalid_hop_give_back).
    if hop_owned then
        peg_controls.hop_event_id,peg_controls.hop_strength,peg_controls.hop_side=0,0,0
        peg_controls.hop_give_back=false
    end
    local grind_result,grind_candidate=s.grind:preview(frame,peg_facts,folded[2],peg_controls,contact.grounded)
    local peg_response=grind_result.valid and (grind_result.active or grind_result.hop_applied)
    local force_samples=folded[3]
    if peg_response then
        -- Pegs own this contact. The tire solver sees no wheel support and
        -- cannot add its separate landing cushion or air steering to it.
        force_samples={{contact={status="clear"}},{contact={status="clear"}}}
        force_controls.pedal,force_controls.brake,force_controls.steer=0,0,0
        force_controls.manual,force_controls.nose_manual=0,0
        force_controls.manual_held,force_controls.nose_manual_held=false,false
        force_controls.air_yaw,force_controls.ground_pump=0,0
        force_controls.rotation_reserved=true
        -- Keep measured contact ownership separate from the raw/operator rotation flag.
        force_controls.contact_rotation_reserved=true
        force_controls.hop_event_id,force_controls.hop_strength,force_controls.hop_give_back=0,0,false
        force_controls.hop_side=0
    end
    -- The steps this command stands for: itself, and the step before it when that one had no command. This is
    -- now the fallback. On a runtime whose inbox holds two commands (inbox_depth 2, command_backpressure above) a
    -- command goes on every step whichever way the frame runs, and this is 1 throughout: that is what
    -- ride_fall_tests' model of that inbox shows, and what game trials t21 and t22 (2026-11-14) showed on such a
    -- runtime: the trial copy's count of commands standing for two steps read 0 on every 120-step line of all ten
    -- rides, the four that sent each command behind a queued one included. This still counts on a runtime whose
    -- inbox holds one, where some rides go every other step, and on either for a single step that went unsent.
    -- On an inbox of one, in some rides the receipt of the last command still reads queued when this tick reads
    -- the next sample; the gate above then sends nothing (native_inbox_queued), every second step goes without a
    -- command, and each command's force acts for one step in two. In game t14 (2026-11-14) the third ride ran
    -- like that from its mount: its commands came 30 a second where the first two rides' came 60, A gave 1.1
    -- m/s2 where it gave 2.2 to 2.4, and the bike, hands off, rolled over at 0.46 a second and fell 13.6 s after
    -- the mount.
    -- What the game has shown with command_steps, the same day. In t18 two rides of seven ran like that from
    -- mount to end: 60 commands in every 120 samples, each applied a step after it was made, and no tick that saw
    -- two body steps, so the step without a command is this gate's and not a slow tick's. Both stood hands off,
    -- 12.5 and 13 s, with no lean. One press of A for a second took the second from a standstill, 0.08 to 2.27
    -- m/s. A later press of 2 s, on ground rising 2.7 to 8.8 percent and after a drop in speed the log does not
    -- explain, gave only about 0.7 m/s2. Stopped leaning 0.18, full lock held for the first 1.5 s, it was back
    -- to 0.01 in 6 s, where a ride with a command every step in the same trial came back from 0.11 in 1 s:
    -- slower, and the log does not say why. Of the five rides with a command every step two went through pedal,
    -- full-lock turn and brake; one was knocked down standing and two hit something before the brake. In t19,
    -- on the committed files, one more ride ran every other step, 26 s from its mount to an explicit return, and
    -- the cause was seen directly: in such a ride no synchronizer call comes between the clock edge and the tick.
    -- That ride had two more clean presses of A from a standstill, 0.08 to 1.77 m/s in 1 s up a 7 percent rise
    -- and 0.08 to 3.39 m/s in 2 s up an 8 percent rise, and a full-lock turn up the same rise: held 1.5 s from
    -- 2.98 m/s, it swung the heading about 58 degrees and took the speed down to 0.20 m/s, the y of the bike's
    -- left axis reading 0.10, 0.19 and then 0.03 on the log's half-second lines. (Coasting up that rise after
    -- the first press the bike lost 0.8 m/s a second, 1.77 to 0.16 m/s in 2 s.)
    -- Not seen in game in a ride that runs every other step: B above a standstill (both trials pressed it
    -- stopped), a turn entered above 3 m/s, and the crash torque for both steps, which is newer than both trials.
    -- The kernel takes the rider's couple on the ground, the pedal and the brake twice for such a command
    -- (forces.lua command_steps), and Ride the crash torque (crash_torque above). Nothing else: air drag, the
    -- pump, a stop's or a kerb's push, the pegs' force and the air turn still act one step in two there.
    -- Known in that harness and left as they are. A coasting full-lock weave loses speed faster than with a
    -- command every step, the cause not found: from 5 m/s over 6 s, 1.45 times the speed with the stick flipped
    -- every 2 s and 1.96 times every second, and flipped every half or quarter second the bike is stopped after
    -- 6 s or 4 s, where the other still rolls at 3.2 and 3.8 m/s; from 7.5 m/s flipped every second it is
    -- stopped after 14 s, and from 3 m/s it is at 0.17 m/s after 6 s; at half lock, 1.0 to 1.4 times. A hop
    -- popped from a manual has its one-step shove counted twice and kept to ForceStage's 2000 N*m, and lands a
    -- few degrees flatter. Pedalling into a wall goes about 6 cm deeper, the pedal counted twice and the stop's
    -- push once. A glancing hit can end differently (crash_torque above).
    -- Two samples from the last accepted command any other way count the same: after a command the SDK refused,
    -- or on a tick that saw two body steps, which neither trial showed. Three or more are a hitch, and count once.
    do
        local gap=s.commanded_serial and Identity.bounded_delta(sample.serial,s.commanded_serial,64)
        force_controls.command_steps=gap==2 and 2 or 1
    end
    local preview=invoke(s,s.force.preview,s.force,sample.seconds,folded[2],s.wheels,force_samples,force_controls)
    local model,candidate=preview[2],preview[3]
    if not preview[1] or preview.n~=3 or not preview.current or s.stopped or type(candidate)~="table" then
        stop(s,"force preview unavailable");return
    end
    if peg_response and type(model)=="table" and model.valid==true then
        model=table.clone(model)
        model.force=M.add(model.force,grind_result.force)
        model.torque=M.add(model.torque,grind_result.torque)
        model.hop_impulse=copy(grind_result.hop_impulse)
        model.hop_applied=grind_result.hop_applied;model.hop_event_id=grind_result.hop_event_id
    end
    -- A kerb's push rides with a stop's, added to it: both are the world taking speed off the bike.
    local push=s.ahead and s.ahead.force
    local curb,curb_paid=curb_push(s,folded[2],sample.seconds)
    if curb then push=push and M.add(push,curb) or curb end
    local active,gap,closing,approach=falling,nil,nil,nil
    local continuing=s.deep_drop
    s.deep_drop=nil
    if not push and not s.crash and not contact.grounded and not peg_candidate and not peg_response
        and s.wheel_rereads==rereads and body.linear_velocity[2]<-(active and 0 or DROP_SPEED)
        and type(model)=="table" and model.valid and not model.hop_applied and M.vec(model.force) then
        push,s.deep_drop,gap,closing,approach=drop_push(folded[2],contacted[2].rays,s.geometry,s.force.tuning.gravity,
            sample.seconds,authored_steer,active,model.force[2],contact.landing,continuing)
    end
    if active and not contact.grounded then
        s.metrics_step.contact.drop_gap=gap
        s.metrics_step.contact.drop_force=s.deep_drop and push and push[2] or nil
    end
    local command,packet_issue=packet(model,companions,sample.seconds,
        s.crash and crash_torque(s,body,force_controls.command_steps,type(model)=="table" and model.torque) or nil,push,peg_response)
    if not command then -- Name the ForceStage refusal and the unsent magnitudes.
        local d=type(model)=="table" and (type(model.diagnostic)=="table" and model.diagnostic or model) or {}
        local b=folded[2]
        local why=packet_issue or (type(model)=="table" and tostring(model.issue) or "no model")
        force_refusal(s,why,d,sample,body,b,contact)
        if M.vec(d.force) and M.vec(d.torque) then why..=string.format(" |F| %.0f N |T| %.0f N*m",M.length(d.force),M.length(d.torque)) end
        if M.vec(b.linear_velocity) and M.vec(b.angular_velocity) then
            local v,w=b.linear_velocity,b.angular_velocity
            why..=string.format(" v(%.2f,%.2f,%.2f) w(%.2f,%.2f,%.2f)",v[1],v[2],v[3],w[1],w[2],w[3])
        end
        if refused_step(s,why) then return end
        stop(s,"bounded force packet unavailable: "..why);return
    end
    s.refused_steps=0
    local wheels=wheel_copy(model.wheels,s.wheels)
    if not wheels then stop(s,"bounded wheel model unavailable");return end
    local pose,ground,motion=presentation(s.pose,model,wheels,sample.seconds,contact.samples,s.geometry,body.orientation,
        M.unit(M.mul(s.force.tuning.gravity,-1)),s.drawn_ground,s.drawn_motion,body,centers)
    if not pose then stop(s,"bounded presentation model unavailable");return end
    if peg_response then
        -- Preserve the exact fork/frame articulation that the fresh rays
        -- measured. The body's measured rotation still moves the whole bike.
        for _,name in ipairs({"steer","barspin","tailwhip","crankflip","movement_bike_pitch","movement_bike_roll",
            "movement_bike_lift","movement_bike_shift","movement_bike_normal"}) do pose[name]=s.pose[name] end
        -- Not the Invert's roll: on the pegs the drawing is the physics, as on the wheels.
        pose.trick_roll=nil
    end
    local p={serial=sample.serial,time=sample.time,seconds=sample.seconds,submitted_at=s.now,
        hop_id=model.hop_applied and model.hop_event_id or nil,wheels=wheels,
        force=array(command.force),torque=array(command.torque),impulse=array(command.impulse),impulse_id=command.impulse_id}
    -- Core's closures enforce exact live ownership before AND after effects.
    -- This local reservation survives stop during submit and unknown admission.
    table.insert(s.pending,p)
    local submitted=invoke(s,s.api.submit,sample.epoch,command)
    if submitted[1] and submitted.n==4 and submitted[2]==true and submitted[3]==nil
        and Identity.is_nonzero_u64(submitted[4]) then
        local sequence=submitted[4]
        if s.last_sequence and Identity.compare(sequence,s.last_sequence)~=1 then
            -- Never alias an older receipt when an admitted ID repeats/regresses.
            p.returned_sequence=sequence;p.unknown=true;s.unknown=true
            stop(s,"force admission sequence did not advance");return
        end
        p.sequence=sequence;s.last_sequence=sequence;s.submitted+=1
        if behind_queued then s.sent_behind_queued+=1 end
        s.commanded_serial=p.serial
        -- Use the same two fresh rays and accepted step as the bike's cushion.
        -- Arm once per flight and leave time for a physics tick before contact.
        if contact.grounded then
            s.rider_drop_used=nil
        elseif s.deep_drop and not approach and gap and gap<=1.2 and not s.rider_drop_used then
            -- Over a ramp lip the gap can skip the usual 55 cm window.
            -- Keep two steps clear for the rider to reattach. Riding
            -- uphill can close the gap faster than falling vertically.
            local travel=2*sample.seconds*math.max(closing,-folded[2].linear_velocity[2])
            if gap>math.max(.14,travel+Forces.LANDING_LAW.contact_gap) then
                s.rider_drop_serial=p.serial
                s.rider_drop_used=true
            end
        end
        if curb_paid then s.curb_loss-=curb_paid end
        metrics_serial(s,"submitted",p.serial)
        -- The returned sequence is command admission, not application or consumption.
        local metric_step=s.metrics_step
        metric_step.published_sequence=sequence
        if type(model.grounded)=="boolean" then metric_step.published_grounded=model.grounded end
        local loads=model.normal_load
        if type(loads)=="table" then
            if M.finite(loads[1]) then metric_step.published_front_load=loads[1] end
            if M.finite(loads[2]) then metric_step.published_rear_load=loads[2] end
        end
        -- Prediction follows exact acceptance order, independent of later ACK.
        -- Actual N+1 application and N+2+ proof remain separate receipt facts.
        local adopted=invoke(s,s.force._adopt,s.force,candidate)
        if not adopted[1] or adopted.n~=1 then
            p.history_unknown=true;s.unknown=true;stop(s,"accepted force history adoption unavailable");return
        end
        if not submitted.current or not adopted.current or s.stopped then
            stop(s,"stopped during force admission");return
        end
        if grind_candidate then
            s.grind:adopt(grind_candidate,sequence)
            s.grind_state={active=grind_result.active,phase=grind_result.phase,side=grind_result.side,
                reason=grind_result.reason,speed=grind_result.speed,support_steps=grind_result.support_steps,
                class=grind_result.class,front_separation=grind_result.front_separation,rear_separation=grind_result.rear_separation,
                forecast_front_separation=grind_result.forecast_front_separation,forecast_rear_separation=grind_result.forecast_rear_separation,
                serial=sample.serial,accepted_sequence=sequence,hop_applied=grind_result.hop_applied,
                native_grind=false,wheel_grounded=false,prediction_only=true,scope="measured_peg_support"}
            -- The next frames' held ledger reads these, as the reset at the top of the step replaces grind_state
            -- before score_frame runs.
            s.held_touch=grind_result.active==true and grind_result.reason=="measured_double_peg_support"
            s.held_rail_speed=math.abs(grind_result.speed or 0)
            s.held_peg_hop=grind_result.hop_applied==true
            s.held_grind_serial=sample.serial
        end
        local safe_left,score_presentation
        if s.barspin_candidate then
            local accepted=invoke(s,s.accepted_barspin.adopt,s.accepted_barspin,s.barspin_candidate,sequence)
            local value=accepted[1] and accepted.n==3 and accepted[2]==true and accepted[3] or nil
            local target=type(value)=="table" and value.visual_targets or nil
            if not accepted.current or s.stopped or type(value)~="table" or value.serial~=sample.serial
                or value.accepted_sequence~=sequence or value.realized~=false or value.completion_qualified~=false
                or type(target)~="table" or target.realized~=false or target.completion_qualified~=false
                or not M.finite(target.barspin) or math.abs(target.barspin)>math.pi
                or not M.finite(target.tailwhip) or math.abs(target.tailwhip)>math.pi
                or not M.finite(target.crankflip) or math.abs(target.crankflip)>math.pi
                or not M.finite(target.trick_roll) or math.abs(target.trick_roll)>INVERT_ROLL_LIMIT then
                stop(s,"accepted barspin adoption unavailable");return
            end
            -- Forward the adapter's names. mounted_pose refuses unknown targets, and
            -- bike_visual reads none. Written out rather than looped, as this runs on every accepted step.
            pose.left_hand_target,pose.right_hand_target=target.left_hand_target,target.right_hand_target
            pose.left_foot_target,pose.right_foot_target=target.left_foot_target,target.right_foot_target
            pose.crankflip=target.crankflip~=0 and target.crankflip or nil
            -- The Invert's roll, nil when 0 so ordinary riding keeps its eight fields, and never on a grounded step or
            -- on the pegs: the adapter's is 0 on the ground already (it resets there), and the drawing must be the
            -- physics whatever an adapter reports.
            local roll=target.trick_roll
            pose.trick_roll=roll~=0 and not contact.grounded and not peg_response and roll or nil
            for _,name in ipairs(TRICK_RELEASES) do
                local release=target[name]
                if not M.finite(release) or release<0 or release>1 then
                    stop(s,"accepted barspin release unavailable");return
                end
                pose[name]=release~=0 and release or nil
            end
            pose.barspin=target.barspin;pose.tailwhip=target.tailwhip
            safe_left=value.safe_left
            s.barspin_presentation=freeze(value);s.barspin_state=s.accepted_barspin:status()
            flight_touch(s,sample)
            score_presentation=value
            s.barspin_issue="predictive_accepted"
            s.barspin_candidate,s.barspin_preview=nil,nil
        end
        s.wheels=wheels
        if s.air_time0 then
            if grind_result.active then s.spin_angle=nil end
            if model.air_turn_active then s.spin_armed=true end
        end
        -- The hop this admitted command pops, R3 or a flick and its strength, for the flight line.
        if model.hop_applied==true and type(controls.hop)=="table" then
            -- Only an applied wheel hop can link two short contacts.
            p.hop_applied=contact.grounded and not peg_response and not s.crash
            s.hop_popped_kind,s.hop_popped_strength,s.hop_popped_time=controls.hop.kind,controls.hop.strength,sample.time
            s.hop_popped_early=controls.hop.early
            -- Stage's result is a copy of Forces' output: the m/s given back on the step the hop is applied.
            s.hop_popped_back=model.hop_give_back
            s.ramp_flip=nil
            local normal=M.vec(model.balance_reference_up) and M.unit(model.balance_reference_up)
            s.hop_popped_floor=controls.hop.kind=="quick" and controls.hop.strength==1
                and model.balance_support_mask==3 and normal and normal[2]>=.95 and normal or nil
            s.hop_popped_side=nil
            if M.finite(model.hop_side) and model.hop_side~=0 then
                local along=M.turn(M.normalized(body.orientation),{0,0,1})
                local right=M.unit(M.cross(along,{0,1,0}))
                if right then s.hop_popped_side={origin=table.clone(body.center_of_mass),right=right} end
            end
        end
        -- The accepted step's manual, which the next step's look ahead reads.
        s.manual_active=model.manual_active==true
        s.nose_manual_active=model.nose_manual_active==true
        s.balance_notice=nil
        local look_down=0
        if (s.manual_active or s.nose_manual_active) and not s.crash then
            -- A grade alone is not a wheel lift. Read pitch and its rate
            -- against the same support normal as the balance forces.
            local up=M.vec(model.balance_reference_up) and M.unit(model.balance_reference_up) or {0,1,0}
            local forward=M.turn(M.normalized(body.orientation),{0,0,s.nose_manual_active and -1 or 1})
            local along=M.dot(forward,up)
            local lift=math.asin(math.clamp(along,0,1))
            if not s.nose_manual_active then look_down=math.min(lift,math.pi/6) end
            if s.manual_unassisted and not model.hop_applied then
                s.balance_notice=balance_line(s,sample,lift,model,force_controls,body)
            end
        end
        if not s.balance_notice then s.balance_meter=nil end
        -- Keep looking down the road through a rear lift. Ease out on release
        -- or a hop, and let the poser reuse a held angle through small vibrations.
        local previous=s.pose.rider_pitch or 0
        if look_down>0 or previous>0 then
            local limit=math.pi*sample.seconds
            local pitch=previous+math.clamp((look_down-previous)*.5,-limit,limit)
            if math.abs(look_down-pitch)<math.rad(.25) then pitch=look_down end
            pitch=math.min(math.pi/6,math.rad(math.round(math.deg(pitch)*4)/4))
            pose.rider_pitch=pitch>0 and pitch or nil
        end
        -- Keep deliberate balance on the local command record. The force model
        -- can stay active briefly on release, so require the stick as well.
        -- Only a matching applied successor can offer this to landing scoring.
        if not s.crash and not peg_response and not model.hop_applied then
            if s.manual_active and not s.nose_manual_active and force_controls.manual_held and force_controls.manual>0 then
                p.manual_wheel=2
            elseif s.nose_manual_active and not s.manual_active and force_controls.nose_manual_held and force_controls.nose_manual>0 then
                p.manual_wheel=1
            end
        end
        s.held_model_serial=sample.serial
        -- The pose follows the accepted prediction, with the wheels it adopts;
        -- model_history names that step.
        local completed_flip=flip_step(s,sample,pose,controls.actions,safe_left,contact.grounded or peg_response or grind_result.active,
            front_only and not peg_response and not grind_result.active,body.linear_velocity[2]>0)
        if score_presentation then score_queue(s,frame,score_presentation,completed_flip) end
        s.pose=freeze(pose);s.drawn_ground=ground;s.drawn_motion=motion
        -- The rider absorbs a landing on the pegs even while both wheels are clear. Require measured
        -- support and an accepted response, since an approach alone can miss the rail. A peg hop
        -- starts from that same support. Wheel physics and scoring still use contact.grounded.
        local rider_supported=contact.grounded or (peg_supported and peg_response)
        s.body_cue=body_cue(s,sample,body,rider_supported,model,controls,safe_left)
        s.model_history=freeze({kind="predictive_accepted",serial=p.serial,sequence=sequence,
            reason="exact_force_admission",native_wheel_state_known=false})
        if s.hop_policy=="grounded_once" then
            if p.hop_id then
                local claimed=invoke(s,s.mapping.claim_hop,s.mapping,p.hop_id)
                if not claimed[1] or claimed.n~=3 or claimed[2]~=true or claimed[3]~="none"
                    or not claimed.current or s.stopped then
                    -- The exact sequence still permits receipt cleanup. Pure
                    -- ownership uncertainty must not quarantine that transport.
                    p.hop_claim_unknown=true;s.unknown=true;stop(s,"accepted hop ownership unavailable");return
                end
            elseif controls.hop and not hop_owned and model.hop_applied==false then
                -- The forecast can already be airborne while measured contact
                -- is grounded. Its accepted preview consumed this local ID.
                if not suppress_hop(s,controls.hop.id) then return end
            end
        end
        if not submitted.current or not adopted.current or s.stopped then stop(s,"stopped during force admission") end
    elseif submitted[1] and submitted.n==3 and submitted[2]==false and type(submitted[3])=="string" then
        table.remove(s.pending,#s.pending)
        if submitted[3]=="force_pipeline_full" then
            mark_backpressure(s,"core_receipt_capacity",sample.serial)
        else retire(s,p,"cancelled");stop(s,"force admission refused") end
    else
        p.unknown=true;s.unknown=true;retire(s,p,"uncertain");stop(s,"force admission outcome unknown")
    end
end

-- How many commands the SDK's inbox holds for a body: 2 on a runtime whose reskate.world.physics has limits and
-- whose limits() answers {pending_commands = 2}, and 1 otherwise. Core hands the SDK's limits over as the force
-- api's (bike_runtime_core.lua create_ride) and Ride reads it here, once for the ride. A runtime before the
-- two-deep inbox (the beta's 8eb8cb00) has no limits at all, and there a second command behind a queued one is
-- refused, which ends the ride: so anything but exactly the number 2, and a limits that throws or answers no
-- table, is 1, the gate as it was. In game it has read 2 on the two-deep runtime, on every 120-step line of all
-- ten rides of trials t21 (the diagnostic build, 93233262) and t22 (the clean build, 2764ab39), 2026-11-14. It
-- has not run in the game on a runtime without limits.
local function inbox_depth(force_api)
    local ok,depth=pcall(function()
        local limits=force_api.limits
        return type(limits)=="function" and limits().pending_commands or 1
    end)
    return ok and depth==2 and 2 or 1
end
function Ride.new(force_api,models,options)
    models,options=models or {},options or {}
    -- A test may hand in its own adapter as it does the mapping and the force model: the adapter always wraps its
    -- angles, so only an injected one reaches the adoption guard's range checks (round 17's reviews).
    local accepted_barspin=type(models.accepted_barspin)=="table" and models.accepted_barspin or TrickAdapter.new()
    if models.accepted_barspin==false then accepted_barspin=nil end
    local meta={__index=Object}
    local object=setmetatable({},meta)
    local s={api=force_api,body=options.body_handle,incarnation=options.incarnation,
        manual_unassisted=options.manual_unassisted==true,
        mapping=models.mapping or Mapping.new(options.input),force=models.force or Forces.new(options.force),
        grind=Grind.new(),grind_state={active=false,phase="none",reason="unobserved",native_grind=false,wheel_grounded=false},
        contact=models.contact,tricks=models.tricks,recovery=models.recovery,alignment=models.alignment,
        accepted_barspin=accepted_barspin,barspin_state=accepted_barspin and accepted_barspin:status() or nil,
        alignment_options=detached(options.alignment),geometry=detached(options.geometry or Geometry),
        wheels=Forces.proposed_wheels(),phase="inert",issue="native qualification required",generation=0,
        pose=freeze(NEUTRAL_POSE),trick_fallbacks=0,manual_active=false,nose_manual_active=false,
        submitted=0,acknowledged=0,pending={},metrics=new_metrics(),backpressure_steps=0,
        inbox_depth=1,sent_behind_queued=0,
        continuity_pending=false,continuity_skipped_steps=0,continuity_invalidations=0,body_read_recoveries=0,
        input_queue={},input_staged=0,input_consumed=0,observed_steps=0,model_steps=0,
        air_flights=0,landed_mid_turn=0,committed_not_started=0,
        score_sequences={},score_issue=models.scoring==false and "disabled" or "waiting_for_mod_catch",score_landing_phase="unavailable"}
    air_tricks_view(s)
    -- Pure optional services. Failure disables only local points; it never
    -- grants or withholds force, body, Source, Follow or cleanup authority.
    if models.scoring~=false then
        s.score_ledger=models.scoring
        if s.score_ledger==nil then
            local made=table.pack(pcall(ModScore.new))
            s.score_ledger=made[1] and made.n==2 and made[2] or nil
        end
        if type(s.score_ledger)~="table" then
            s.score_ledger=nil;s.score_issue="mod score construction unavailable"
        else
            local valid=true
            for _,name in ipairs({"queue","observe","land","cancel","view"}) do
                if type(s.score_ledger[name])~="function" then valid=false end
            end
            if not valid then score_disable(s,"mod score capability unavailable")
            else
                if models.score_landing~=false then
                    s.score_landing=models.score_landing
                    if s.score_landing==nil then
                        local landing=table.pack(pcall(MeasuredLanding.new))
                        s.score_landing=landing[1] and landing.n==2 and landing[2] or nil
                    end
                    if type(s.score_landing)~="table" or type(s.score_landing.step)~="function"
                        or type(s.score_landing.cancel)~="function" then
                        s.score_landing=nil;s.score_issue="measured mod landing unavailable"
                    end
                end
                -- Held tricks keep a ledger of their own beside the air points, and only beside them. false: none.
                if models.held_score~=false then
                    s.held=models.held_score
                    if s.held==nil then
                        local held=table.pack(pcall(HeldScore.new))
                        s.held=held[1] and held.n==2 and held[2] or nil
                    end
                    if type(s.held)~="table" or type(s.held.step)~="function" or type(s.held.lose)~="function"
                        or type(s.held.view)~="function" then s.held=nil end
                end
                score_refresh(s)
            end
        end
    end
    if ACTIVATION_QUALIFIED then
        -- Snapshot an immutable model capability once. Raw Forces has no hop
        -- policy and retains its receipt-owned hop behavior unchanged.
        s.hop_policy=s.force.hop_policy
        s.admit_measured=s.force.admit_measured
        s.wheel_probe_extra=.15
        local valid=type(s.body)=="userdata" and s.incarnation~=nil and type(force_api)=="table"
            and type(s.contact)=="table" and type(s.contact.decode)=="function" and type(s.contact.actor_lane_qualified)=="function"
            and (s.hop_policy==nil or s.hop_policy=="suppress" or s.hop_policy=="grounded_once")
            and (s.admit_measured==nil or type(s.admit_measured)=="function")
        if s.hop_policy=="grounded_once" then
            local extra
            if type(s.force.tuning)=="table" then extra=s.force.tuning.wheel_probe_extra else valid=false end
            if extra~=nil then
                if M.finite(extra) and extra>=.15 and extra<=.75 then s.wheel_probe_extra=extra
                else valid=false end
            end
            valid=valid and type(s.mapping.claim_hop)=="function"
        end
        if valid then
            for _,name in ipairs({"probe_batch","submit","receipt","acknowledge"}) do
                if type(force_api[name])~="function" then valid=false end
            end
        end
        if valid then
            s.inbox_depth=inbox_depth(force_api)
            s.phase,s.issue="observing","waiting for exact Core samples"
        else stop(s,"restricted force capability or private binding unavailable") end
    end
    states[object]=s;meta[HOLDER]=s
    table.freeze(object);meta.__metatable="locked";table.freeze(meta)
    return object
end
function Object:observe(source_frame,body_sample,context)
    local s=states[self]
    if not ACTIVATION_QUALIFIED or s.stopped then return status(s) end
    if s.busy then stop(s,"reentrant observe");return status(s) end
    s.busy=true
    local ok,why=pcall(observe,s,source_frame,body_sample,context)
    if not ok then stop(s,"observe exception: "..detail(why)) end
    -- Every early/refused/backpressured path releases its unadopted candidate.
    discard_barspin(s)
    metrics_finish_step(s)
    s.busy=false
    return status(s)
end
function Object:drain()
    local s=states[self]
    if not ACTIVATION_QUALIFIED or #s.pending==0 then return status(s) end
    if s.busy then stop(s,"reentrant drain");return status(s) end
    s.busy=true
    local ok,why=pcall(poll_pending,s)
    if not ok then
        s.unknown=true;for _,p in ipairs(s.pending) do if not p.acknowledged then p.unknown=true end end
        stop(s,"drain exception: "..detail(why))
    end
    s.busy=false
    return status(s)
end
function Object:stop(reason) local s=states[self];stop(s,reason or "Core stop");return status(s) end
function Object:status() return status(states[self]) end
function Object:score_view() local s=states[self];return s.mod_score,s.score_issue,s.score_landing_phase end
return table.freeze(Ride)
