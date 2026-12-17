-- The rider's body on the bike (round nineteen): what mounted_pose.lua's rider fields are, step by step, from Ride's
-- body cue (ride_runtime.lua body_cue, the status's presentation_body). Core makes one Body for the ride, steps it once
-- for each new accepted step's cue and asks it for the rider to compose (bike_runtime_core.lua pose_step). Drawing
-- only: nothing here reaches the physics, the controls, the trick timing or Ride's pose, and it calls nothing of the
-- reskate API. Pure maths and its own state; nothing runs on require.
--
-- What it draws today is the riding stance (R2-S3, which they approved: "Yes, stand up"): above walking pace, or
-- pedalling, the rider is up off the saddle, the hips a little up and back, the chest further over the bars and the
-- elbows out (mounted_pose.lua STANCE.stance_elbow_pole); slow or stopped he sits as before. The weight of the stance
-- follows its target as a slow spring, so a rider stands up and sits down over about a second, and a hysteresis keeps
-- it from flickering at the threshold. A settled stance is held still to the thousandth, so a coast in it is mapped by
-- the pose memo as a seated coast is.
--
-- On top of the stance, the hop's body (R1-S2, RB.HOP): the rider sinks as the hop charges, springs up on the pop,
-- tucks in the air, reaches for the ground in the last steps before the touch where the adapter knows them, and sinks
-- on the landing by how hard it is, then rises back; the tuck and reach fade by an Invert's lay-over, whose own body
-- (R1-S1) is mounted_pose.lua's (STANCE.invert_counter, invert_body), driven by trick_roll, and the whole hop's body
-- fades by a let-go foot's release (a folded leg with no pedal under it crossed the other one). Each flight's record
-- is the "[BMX] Body: ..." line Core prints beside the flight line (RB.body_line).
--
-- The fixer's review (round nineteen): the hop's crouch and lean are drawn by how far the rider is in the stance
-- (RB.HOP.seat: seated, a tucked knee came up into the forearm), a hop or its charge stands the rider up, the reach is a
-- straight blend over its steps, the lean moves at most LEAN_STEP a step, and Body:rider holds the cap on what it
-- sends with a manual's fields under it too (a manual's own moves stay as they were).
--
-- Every authored number here is ours, from how a person rides a BMX, settled by the stance's and the hop's sweeps in
-- Test/rider_body_tests.lua (knees, reach, grips and pedals, the saddle, the bars and the top tube, the hips' step).
--
-- TO ADD A MOTION (braking or a pump later; the hop's body below is one):
-- 1. Read what it needs from the cue (body_cue's fields; add one there, beside the pose, if Ride must give more).
-- 2. Give it its own state in Body.new and step it in Body:step after the stance, with h, in whole steps where it
--    counts steps (the game's step is a hair under 1/60: never compare a sum of steps with a duration).
-- 3. Add its offsets in Body:offsets_of: hip (metres, in the bike's frame: x left, y up, z forward), lean (radians on
--    top of the stance's), standing, and crouch (metres down, the larger of a manual's and the body's is taken, the
--    body's faded out where a manual has the hips far forward: RB.HOP.nose).
-- 4. Every hip change of the sum is capped at HIP_STEP a step, and the lean at LEAN_STEP, in Body:step, and again on
--    what Body:rider adds to a manual's fields; a manual's own fields go as they did, and the body's other fields
--    fade out by the manual's standing.
-- 5. A motion that moves every tick costs a full compose a tick unless its fields are in the memo's key
--    (mounted_pose.lua MEMO_RIDER: crouch is not; quantize what is).
-- 6. Give it a sweep and a mutant in Test/rider_body_tests.lua.
local MP = require("./mounted_pose")

local RB = {}

local function finite(x) return type(x) == "number" and x == x and math.abs(x) < math.huge end
local function clamp(x, low, high) return math.max(low, math.min(high, x)) end
local function freeze(t)
    for _, v in t do if type(v) == "table" and not table.isfrozen(v) then freeze(v) end end
    return table.freeze(t)
end

-- The game's step, float32 0x3C888888, a hair under 1/60 s: the h of a cue that carries none.
RB.STEP = .01666666567325592
-- The most the body's own offsets move the hips in one step, metres (the judge's cap; ride_fall_tests' limit for the
-- composed hips on a kerb manual is 33 mm). A manual's own fields are not capped here: they move as they always did.
RB.HIP_STEP = .020
-- The most the body's own lean moves in one step, radians (the fixer's review): the hips' cap alone let the head go
-- 45 to 48 mm a tick at the reach, where with no body nothing in the upper body moved more than 22.5. The chest's top
-- is about .6 m over the hips, so .025 is 15 mm there; the stance, the tuck, the reach and the absorb all lean slower.
RB.LEAN_STEP = .025
-- The riding stance. The target is 1 (standing) at up_speed (m/s along the bike) or more, or while pedalling; 0
-- (seated, today's pose) once the bike has gone sit_steps accepted steps in a row under down_speed without pedalling;
-- between the two the target holds, so a speed held at either threshold changes it at most once. The weight follows
-- the target as a critically damped spring of omega (rad/s), no faster than rate a second and gaining or losing speed
-- no faster than accel, so it starts and ends at rest: 0 to 1 in about a second. It is taken to the thousandth
-- (quantum), and a settled stance is exactly 0 or 1. At a weight w the rider's fields are, on today's seated ones:
-- standing w*standing, hip_offset w*hip, lean MP.STANCE.lean + w*lean, and the elbow pole w of the way to the stance's
-- (mounted_pose.lua rider.stance). The judge's starting numbers were omega 6, rate 1.2, standing .85, hip {0, .04,
-- -.05}, lean .15, the elbow pole {.5, -1.3, -.25}; the sweep held them all (Test/README.md, round nineteen).
-- sit_steps is 30 accepted steps, half a second at the game's step. A hop stands the rider up too (the fixer's review):
-- the target is 1 on a step that charges a hop or pops one, and an air step holds it (the slow steps count on the
-- ground only). The faster launch spring starts with the actual pop. The regular spring
-- left a seated rider below the tuck threshold at the apex, and throughout a short flick.
RB.STANCE = freeze({
    up_speed = 2.0, down_speed = 1.2, sit_steps = 30,
    omega = 6, rate = 1.2, accel = 6, quantum = .001, rest = .001,
    launch = {omega = 16, rate = 4.5, accel = 45},
    standing = .85, hip = {0, .04, -.05}, lean = .15,
})
-- The cue's fields (ride_runtime.lua body_cue), which never appear in Ride's pose.
RB.CUE_FIELDS = freeze({"serial", "h", "charge", "popped", "airborne", "air_steps", "touch_steps", "vy_touch", "speed",
    "pedalling", "strength"})
-- The hop's body (R1-S2), in five phases from the cue, each a target for the hop's own crouch (metres down), hip
-- (metres up in the bike's frame) and lean (radians forward), which follow it on critically damped springs of the
-- phase's omega (rad/s, taken exactly, so a spring never overshoots its target):
-- * charge, on the ground while the hop charges (the cue's charge, Input's preload, 0 to 1): crouch and lean by the
--   charge. A full charge takes Input .12 s and holds while the flick waits; a quick flick shows a step or two of it.
-- * pop, on the step whose command pops the hop and the pop.steps - 1 after it: the crouch let go and the hips up by
--   hip times the hop's strength (the cue's strength, 1 for R3).
-- * tuck, in the air: the knees up, crouch plus per_strength of the strength, and the chest over the bars.
-- * reach, in the air once the adapter's steps to the touch are from or fewer (only where it has them: nil, no
--   path, no reach): from where the body is on the reach's first step to its own crouch, hip and lean, a straight
--   blend in equal steps, normally complete at two steps before the touch (trick_adapter.lua TOUCH_MARGIN_STEPS), and held
--   there. (It took a share of what was left each step, .17, .28, .28 of the move: 34 to 49 mm a step asked, held to
--   the cap on every flight; in equal steps a full tuck's 9.5 cm is 13.6 mm a step.)
-- * absorb, from the first grounded step after a flight of min_air air steps or more: down by d = per * (the speed
--   down at the touch less free), between least and most metres, with lean times d, at omega_down until within
--   settle of d (at most down_steps), held hold steps, then back at the rest omega. A pop cuts it (a landing hop:
--   the pop starts from where the absorb is). omega_down was the judge's 60, which asked 21 to 25 mm a step of a flat
--   landing (the cap bound it on every one) and up to 52 off a 2 m drop; at 35 a flat landing's 6 cm and the reach's
--   lift come down 16 mm a step at the most, and only the deepest landings (the 2 m drop's 10 cm) meet the cap.
-- * rest, otherwise: back to nothing at the rest omega, and at rest exactly 0 (rest_snap), so the memo maps again.
--   The judge's 9 is 10 since omega_down is 35: the slower absorb left a 3 m/s landing short of nothing a second
--   after the touch.
-- The judge's starting numbers, but for the reach's blend, omega_down and the rest's omega above; the hop's sweep
-- (Test/rider_body_tests.lua) held the rest on the stance (Test/README.md, round nineteen).
-- seat: the hop's crouch and lean are drawn by how far the rider is in the stance, none of them up to from and all of
-- them from 1: seated, a 2 cm crouch took a forearm into a thigh (steer .3) and any crouch took a let-go hand's
-- forearm further into the torso; at a weight of .5 a crouch of 3 cm, at .75 of 6 and on the stance the whole tuck
-- kept both clear by the fixer's probe, and the sweep (Test/rider_body_tests.lua) found a one-handed rider's forearm
-- 0.65 cm further into the torso at .375 with the hop's body drawn from .25, so it is drawn from .5. A hop stands the rider up (RB.STANCE), so a hop
-- from a stop gains its crouch as the stance comes.
RB.HOP = freeze({
    charge = {crouch = .07, lean = .12, omega = 30},
    pop = {hip = .03, steps = 4, omega = 40},
    tuck = {crouch = .06, per_strength = .02, lean = .08, omega = 14},
    reach = {from = 8, at = 2, crouch = 0, hip = .015, lean = -.04},
    absorb = {min_air = 6, per = .03, free = .8, least = .02, most = .10, lean = .6, omega_down = 35, settle = .001,
        down_steps = 12, hold = 3},
    rest = {omega = 10, snap = .0005, snap_rate = .01},
    seat = {from = .5},
    -- feet: a let-go foot fades the whole hop's body, all of it by the time the foot is `full` of the way off its
    -- pedal (Body:step's feet): faded with the release itself, a tailwhip's legs still met 6.4 mm nearer each other
    -- than with no hop's body at a release of .625, and with all of it faded by .5, 2.1 mm at .375; by .35 they are
    -- never nearer (the fixer's sweep, Test/rider_body_tests.lua).
    feet = {full = .35},
    -- Under a manual far forward the body's crouch fades out (Body:rider): from the manual's hips from metres
    -- forward, all of it span metres further on. The sweep found a full charge's .07 brings the knees to 8.26 cm of
    -- the bars at a .25 m hold all the way over (8.5 is the floor); faded from .14 m forward of the hips (a .12 m hold
    -- without the nose, .175 all the way over), every hold to .25 keeps 8.5 cm (Test/rider_body_tests.lua). And by
    -- Ride's rider_nose, all of it in a whole nose manual (the fixer's review): over the bars the rider's wrist is
    -- already turned past max_wrist_bend and a forearm is in the torso with no crouch (96.8 degrees and 3.3 cm all the
    -- way over), and a charge's crouch took them to 107.5 and 6.2.
    nose = {from = .14, span = .06},
})
-- The share of the Invert's lay-over drawn (mounted_pose.lua invert_of): the hop's air tuck and reach fade by it.
function RB.invert_share(roll)
    if type(roll) ~= "number" or roll ~= roll then return 0 end
    return clamp(math.abs(roll) / (math.pi / 2), 0, 1)
end
-- The "[BMX] Body: ..." line for one flight's record (Body:flight), printed by Core beside the flight line and the
-- landing line (bike_runtime_core.lua log_flight): what stills cannot show. charge, the deepest crouch while the hop
-- charged; tuck, the deepest in the air; reach, the air step the reach was all there on and the touch's (the first
-- grounded step, numbered on from the air steps); absorb, the depth taken at the touch ("cut" when a hop popped on
-- the touch step); hips, the largest step the body's own fields moved them, and on how many steps the cap held them
-- (the fixer's review: "20.0 mm" alone could not tell a motion at the cap from one under it); composes, the full
-- composes of the flight (the Poser's memo misses and composes outside the memo, from the charge or the take-off to
-- the touch).
local function centimetres(x) return type(x) == "number" and x == x and string.format("%.1f cm", x * 100) or "-" end
function RB.body_line(r)
    if type(r) ~= "table" then return nil end
    local reach = type(r.reach_step) == "number" and string.format("step %d", r.reach_step) or "-"
    local touch = type(r.touch_step) == "number" and string.format("%d", r.touch_step) or "?"
    local absorb = r.absorb_cut and "cut" or centimetres(r.absorb)
    return string.format("[BMX] Body: charge %s, tuck %s, reach %s of touch %s, absorb %s, hips %.1f mm a tick at most, capped on %d steps, %d full composes",
        centimetres(r.charge), centimetres(r.tuck), reach, touch, absorb, (type(r.hip_step) == "number" and r.hip_step or 0) * 1000,
        type(r.capped) == "number" and r.capped or 0, type(r.composes) == "number" and r.composes or 0)
end

-- The stance's own offsets at weight w, on today's seated rider (pure; the sweeps read it).
function RB.stance_offsets(w)
    local S = RB.STANCE
    return {hip = {S.hip[1] * w, S.hip[2] * w, S.hip[3] * w}, lean = S.lean * w, standing = S.standing * w, stance = w,
        crouch = 0}
end

local Body = {}
Body.__index = Body

-- How much of the hop's crouch and lean is drawn at a stance weight w (RB.HOP.seat); 1 with the stance left out.
function RB.seat_share(w, stance_on)
    if stance_on == false then return 1 end
    local from = RB.HOP.seat.from
    return clamp((w - from) / (1 - from), 0, 1)
end

-- options: {stance = false} leaves the stance out (the weight stays 0), for the tests' zero-cue identity and the hop's
-- own cases; the hop's body is then drawn whole, as on the stance (RB.seat_share).
function RB.new(options)
    if options ~= nil and type(options) ~= "table" then return nil, "the body's options are a table" end
    local stance = not (type(options) == "table" and options.stance == false)
    -- options.hop = false leaves the hop's body out (its offsets stay 0), for the tests' body-off runs.
    local hop = not (type(options) == "table" and options.hop == false)
    return setmetatable({stance_on = stance, serial = nil, steps = 0,
        w = 0, w_rate = 0, target = 0, slow_steps = 0, flips = 0,
        offsets = RB.stance_offsets(0), hip_step_max = 0, capped_steps = 0,
        -- The hop's body: its springs (crouch, hip, lean and their rates), its phase, the pop's steps left and the
        -- hop's strength, the absorb under way, and the flight's record for the Body line (open while a hop charges
        -- or flies; closed on the touch step into last_flight).
        hop_on = hop, hop = {crouch = 0, crouch_v = 0, hip = 0, hip_v = 0, lean = 0, lean_v = 0, phase = "rest",
            pop_left = 0, strength = 0, absorb = nil, air = false, reach = nil, fade = 0},
        -- The step's Invert share (air only) and largest foot release (Body:step), and what Body:rider added to the
        -- drawn hips and lean on the last step it drew and on this one ({x, y, z, lean}), for its cap.
        invert = 0, feet = 0, sent_last = nil, sent_now = nil, sent_serial = nil,
        record = nil, last_flight = nil, composes_seen = nil}, Body)
end

-- The spring the stance follows: a critically damped one, capped in speed and in acceleration, at rest once within
-- `rest` of its target and slow (as Ride's own follow, ride_runtime.lua).
local function follow(x, v, target, h, omega, rate, accel, rest)
    local a = clamp(omega * omega * (target - x) - 2 * omega * v, -accel, accel)
    v = clamp(v + a * h, -rate, rate)
    x += v * h
    if math.abs(target - x) <= rest and math.abs(v) <= 2 * omega * rest then return target, 0 end
    return x, v
end

-- A critically damped spring stepped exactly over h: from x at rate v toward target at omega, it never overshoots
-- from rest, and a target that moves keeps the rate it had (no step in the hips' speed at a phase change).
local function spring(x, v, target, h, omega)
    local d, e = x - target, math.exp(-omega * h)
    local c = v + omega * d
    return target + (d + c * h) * e, (v - omega * c * h) * e
end

-- The hop's phase at this step and its targets {crouch, hip, lean, omega}, from the cue (see RB.HOP), and in the
-- reach the steps left until it is all there (0 from `at` steps out on; nil out of the reach). Changes the hop's own
-- bookkeeping (pop, absorb, strength, the record).
local function hop_targets(self, cue)
    local H, hp = RB.HOP, self.hop
    local charge = type(cue.charge) == "number" and cue.charge == cue.charge and clamp(cue.charge, 0, 1) or 0
    local rec = self.record
    if cue.popped == true then
        -- A landing hop cuts the absorb: the pop starts from where it is.
        if hp.absorb then hp.absorb = nil end
    end
    if cue.airborne == true then
        hp.absorb = nil
    elseif hp.air and cue.popped ~= true and finite(cue.vy_touch) and (cue.air_steps or 0) >= H.absorb.min_air then
        -- The touch: the absorb's depth by how hard it is.
        local A = H.absorb
        hp.absorb = {d = clamp(A.per * (math.max(0, -cue.vy_touch) - A.free), A.least, A.most), down = 0, hold = nil}
        if rec then rec.absorb = hp.absorb.d end
    elseif hp.air and cue.popped == true and rec then
        rec.absorb_cut = true
    end
    if hp.pop_left > 0 then
        return "pop", 0, H.pop.hip * hp.strength, 0, H.pop.omega
    end
    if cue.airborne == true then
        local T = H.tuck
        local crouch, hip, lean = T.crouch + T.per_strength * hp.strength, 0, T.lean
        -- The steps to the touch in whole steps: the adapter's time left over the step reads 2.12 or 2.00 two steps
        -- before the walker's touches (the step's own sample is off the grid by a fraction).
        local ts = finite(cue.touch_steps) and math.floor(cue.touch_steps + .5) or nil
        local R = H.reach
        if ts and ts <= R.from then return "reach", crouch, hip, lean, T.omega, math.max(0, ts - R.at) end
        return "tuck", crouch, hip, lean, T.omega
    end
    local A = hp.absorb
    if A then
        local C = H.charge
        local crouch, lean = math.max(A.d, C.crouch * charge), math.max(H.absorb.lean * A.d, C.lean * charge)
        if A.hold == nil then
            A.down += 1
            if math.abs(hp.crouch - A.d) <= H.absorb.settle or A.down >= H.absorb.down_steps then A.hold = H.absorb.hold end
            return "absorb", crouch, 0, lean, H.absorb.omega_down
        elseif A.hold > 0 then
            A.hold -= 1
            return "absorb", crouch, 0, lean, H.absorb.omega_down
        end
        hp.absorb = nil
    end
    if charge > 0 then
        local C = H.charge
        return "charge", C.crouch * charge, 0, C.lean * charge, C.omega
    end
    return "rest", 0, 0, 0, H.rest.omega
end

-- One step of the hop's body: its springs toward the phase's targets, the reach blended in, the record kept.
local function hop_step(self, cue, h)
    local hp = self.hop
    if not self.hop_on then return end
    local was_air = hp.air
    local phase, crouch, hip, lean, omega, left = hop_targets(self, cue)
    hp.phase = phase
    -- The fade: an Invert's lay-over in the air (as the judge set it) and a let-go foot's release (the fixer's review:
    -- a tucked leg with no pedal under it folded across the other one, the free knee up to 6.6 cm over the bike's
    -- midline in a One Footer, both knees changing sides in a tailwhip). The targets are faded, so as a fade goes out
    -- the springs follow (an Invert rolling back before the touch no longer drops the hips 3 cm into the tuck and lifts
    -- them 4.5 into the reach); as one comes in it cuts the body by its share on that step, as the roll or the release
    -- comes in, inside the hips' cap.
    local fade = math.max(cue.airborne == true and self.invert or 0, clamp(self.feet / RB.HOP.feet.full, 0, 1))
    local keep = 1 - fade
    if fade > hp.fade and hp.fade < 1 then
        local cut = keep / (1 - hp.fade)
        hp.crouch, hp.crouch_v, hp.hip, hp.hip_v = hp.crouch * cut, hp.crouch_v * cut, hp.hip * cut, hp.hip_v * cut
        hp.lean, hp.lean_v = hp.lean * cut, hp.lean_v * cut
        local r = hp.reach
        if r then r.crouch, r.hip, r.lean = r.crouch * cut, r.hip * cut, r.lean * cut end
    end
    hp.fade = fade
    crouch, hip, lean = crouch * keep, hip * keep, lean * keep
    local c0, y0, l0 = hp.crouch, hp.hip, hp.lean
    -- The predicted landing moved away or disappeared. Resume the tuck
    -- here without carrying the reach's extension speed past the target.
    if hp.reach and phase == "tuck" then
        hp.crouch_v, hp.hip_v, hp.lean_v = 0, 0, 0
    end
    hp.crouch, hp.crouch_v = spring(hp.crouch, hp.crouch_v, crouch, h, omega)
    hp.hip, hp.hip_v = spring(hp.hip, hp.hip_v, hip, h, omega)
    hp.lean, hp.lean_v = spring(hp.lean, hp.lean_v, lean, h, omega)
    if left then
        -- The reach: a straight blend from where the body was on its first step to the reach's own fields, in equal
        -- steps, all of it `at` steps before the touch and held there; the springs are set to it (their rates the
        -- blend's), so the absorb starts from what was drawn. Steps to the touch that the adapter revises never take
        -- it back.
        local R, r = RB.HOP.reach, hp.reach
        if not r then
            r = {crouch = c0, hip = y0, lean = l0, n = left + 1, u = 0}
            hp.reach = r
        end
        -- The first usable path can show a lip only one tick away. Advancing
        -- a whole reach then would feed the springs the velocity of a 9 cm
        -- step even though the drawn hips can move only 2 cm. Advance the
        -- blend at the pace the rider can draw, and let a lost prediction
        -- or a sudden touch resume from that partial pose without a kick.
        local c, y, l = R.crouch * keep, R.hip * keep, R.lean * keep
        local want = math.max(r.u, clamp((r.n - left) / r.n, 0, 1))
        local travel = math.abs((y - c) - (r.hip - r.crouch))
        local bend = math.abs(l - r.lean)
        local step = 1 / math.max(1, travel / RB.HIP_STEP, bend / RB.LEAN_STEP)
        local limited = want - r.u > step
        r.u = limited and r.u + step or want
        if r.u < 1 then
            c, y, l = r.crouch + (c - r.crouch) * r.u, r.hip + (y - r.hip) * r.u, r.lean + (l - r.lean) * r.u
        end
        if limited then
            hp.crouch_v, hp.hip_v, hp.lean_v = 0, 0, 0
        else
            hp.crouch_v, hp.hip_v, hp.lean_v = (c - c0) / h, (y - y0) / h, (l - l0) / h
        end
        hp.crouch, hp.hip, hp.lean = c, y, l
    else
        hp.reach = nil
    end
    if phase == "rest" then
        -- At rest exactly nothing, so the memo maps the coast again (crouch is not in its key; hip and lean are).
        local S = RB.HOP.rest
        if math.abs(hp.crouch) <= S.snap and math.abs(hp.hip) <= S.snap and math.abs(hp.lean) <= S.snap
            and math.abs(hp.crouch_v) <= S.snap_rate and math.abs(hp.hip_v) <= S.snap_rate and math.abs(hp.lean_v) <= S.snap_rate then
            hp.crouch, hp.crouch_v, hp.hip, hp.hip_v, hp.lean, hp.lean_v = 0, 0, 0, 0, 0, 0
        end
    end
    -- The flight's record (the Body line): opened by a charge, a pop or a take-off, closed on the touch; a charge let
    -- go, or a pop that never left the ground, with no air step drops it.
    local air = cue.airborne == true
    hp.air = air
    local rec = self.record
    if was_air and not air and rec then
        -- hop_targets set the absorb (or its cut) on this step. Body:step adds this step's hip move and then closes it.
        rec.touch_step = (cue.air_steps or 0) + 1
        rec.closing = true
        return
    end
    local charging = not air and phase == "charge"
    if not rec and (charging or cue.popped == true or air) then
        rec = {hip_step = 0, composes = 0, capped = 0, flew = false}
        self.record = rec
    end
    if not rec then return end
    if charging then rec.charge = math.max(rec.charge or 0, hp.crouch) end
    if air then
        rec.flew = true
        rec.tuck = math.max(rec.tuck or 0, hp.crouch)
        if hp.reach and hp.reach.u >= 1 and rec.reach_step == nil then rec.reach_step = cue.air_steps end
    elseif not charging and phase ~= "pop" then
        self.record = nil
    end
end

-- The sum of every motion's offsets at this step (see TO ADD A MOTION above): the stance's, and the hop's on top, its
-- crouch and lean by the stance's weight (RB.seat_share). The hop's fades (an Invert's lay-over, a let-go foot) are in
-- its own springs (hop_step), so a laid-over rider is the Invert's body (mounted_pose.lua torso_extra_of), inside the
-- hips' cap.
function Body:offsets_of()
    local S = RB.STANCE
    local w = math.floor(self.w / S.quantum + .5) * S.quantum
    local out = RB.stance_offsets(w)
    local hp = self.hop
    if hp and (hp.crouch ~= 0 or hp.hip ~= 0 or hp.lean ~= 0) then
        local seat = RB.seat_share(w, self.stance_on)
        out.crouch = math.max(0, hp.crouch * seat)
        out.hip[2] += hp.hip
        out.lean += hp.lean * seat
    end
    return out
end

-- One accepted step: a cue already stepped (the same serial) or not a table changes nothing, so a tick that drew the
-- last accepted step again draws the same body. roll is the same step's pose.trick_roll (nil or 0 when none); feet
-- is its largest foot release (the pose's release_left_foot, release_right_foot and tailwhip_release, 0 to 1; nil
-- for none).
function Body:step(cue, roll, feet)
    if type(cue) ~= "table" then return false end
    if cue.serial ~= nil and cue.serial == self.serial then return false end
    self.serial = cue.serial
    self.invert = RB.invert_share(roll)
    self.feet = finite(feet) and clamp(feet, 0, 1) or 0
    self.steps += 1
    -- What Body:rider sent on the last step it drew is what its cap holds this step's to.
    if self.sent_now then self.sent_last, self.sent_now = self.sent_now, nil end
    local h = finite(cue.h) and cue.h > 0 and cue.h <= .1 and cue.h or RB.STEP
    local S = RB.STANCE
    local speed = finite(cue.speed) and math.abs(cue.speed) or 0
    local charging = finite(cue.charge) and cue.charge > 0
    local target = self.target
    if not self.stance_on then
        target = 0
    elseif cue.pedalling == true or speed >= S.up_speed or cue.popped == true or charging then
        target, self.slow_steps = 1, 0
    elseif cue.airborne == true then
        -- In the air the stance holds: a hop from a stop is not sat down in its own flight.
    elseif speed < S.down_speed then
        self.slow_steps += 1
        if self.slow_steps >= S.sit_steps then target = 0 end
    else
        self.slow_steps = 0
    end
    if target ~= self.target then self.flips += 1 end
    self.target = target
    -- The launch belongs to this hop alone. Keep its strength during the few
    -- steps between a pop and takeoff, then forget it on landing. A later
    -- roll off a ledge used to draw the previous hop's extra tuck.
    local hp = self.hop
    if cue.popped == true then
        hp.pop_left = RB.HOP.pop.steps
        hp.strength = finite(cue.strength) and clamp(cue.strength, 0, 1) or 1
    elseif cue.airborne ~= true and (hp.air or hp.pop_left == 0) then
        hp.pop_left, hp.strength = 0, 0
    end
    local rise = hp.strength > 0 and S.launch or S
    self.w, self.w_rate = follow(self.w, self.w_rate, target, h, rise.omega, rise.rate, rise.accel, S.rest)
    self.w = clamp(self.w, 0, 1)
    -- The hop's body (R1-S2), from the same cue.
    hop_step(self, cue, h)
    if hp.pop_left > 0 then hp.pop_left -= 1 end
    -- Every motion's offsets, then the hips' step capped: the hip offset less the crouch is where the body's own
    -- fields put the hips.
    local was, now = self.offsets, self:offsets_of()
    local dx, dy, dz = now.hip[1] - was.hip[1], (now.hip[2] - now.crouch) - (was.hip[2] - was.crouch), now.hip[3] - was.hip[3]
    local moved = math.sqrt(dx * dx + dy * dy + dz * dz)
    local capped = false
    if moved > RB.HIP_STEP then
        local k = RB.HIP_STEP / moved
        local crouch = now.crouch
        now.hip = {was.hip[1] + dx * k, was.hip[2] - was.crouch + dy * k + crouch, was.hip[3] + dz * k}
        moved = RB.HIP_STEP
        capped = true
    end
    -- And the lean (RB.LEAN_STEP).
    local dl = now.lean - was.lean
    if math.abs(dl) > RB.LEAN_STEP then
        now.lean = was.lean + (dl > 0 and RB.LEAN_STEP or -RB.LEAN_STEP)
        capped = true
    end
    if capped then self.capped_steps += 1 end
    self.hip_step_max = math.max(self.hip_step_max, moved)
    self.offsets = now
    local rec = self.record
    if rec then
        rec.hip_step = math.max(rec.hip_step, moved)
        if capped then rec.capped += 1 end
        if rec.closing then
            rec.closing = nil
            self.last_flight = table.freeze({charge = rec.charge, tuck = rec.tuck, reach_step = rec.reach_step,
                touch_step = rec.touch_step, absorb = rec.absorb, absorb_cut = rec.absorb_cut, hip_step = rec.hip_step,
                capped = rec.capped, composes = rec.composes, serial = cue.serial})
            self.record = nil
        end
    end
    return true
end

-- Core's count of the Poser's full composes so far (its memo misses and its composes outside the memo): the
-- difference since the last count goes to the flight's record while one is open.
function Body:count_composes(total)
    if not finite(total) then return end
    local seen = self.composes_seen
    self.composes_seen = total
    if seen ~= nil and self.record and total > seen then self.record.composes += total - seen end
end

-- The last flight's record (closed on its touch step), frozen, or nil: RB.body_line prints it.
function Body:flight()
    return self.last_flight
end

-- The rider to compose, from a manual's (MP.manual_rider's table, nil out of one) and Ride's rider_standing (how far
-- that manual has the rider up, 0 to 1): nil, today's seated rider, while the body has nothing to add; a manual's
-- table itself while it has the rider all the way up or the body has nothing; otherwise the manual's (or the seated)
-- fields with the body's on top, the body's faded out by the manual's standing, so a held manual is today's exactly.
-- nose is Ride's rider_nose (0 to 1, nil for none), which fades the body's crouch out (RB.HOP.nose). Clamped to
-- mounted_pose.lua rider_of's ranges.
--
-- What it adds to the manual's (or the seated) drawn hips and lean is held to HIP_STEP and LEAN_STEP from what it
-- added on the last step it drew (the fixer's review): the body's own cap is on its offsets, but under a manual the
-- stance's hips fade by the manual's standing while the crouch goes in whole, so a hop out of a held manual moved the
-- hips 27.4 mm in a tick and a 1 m drop landed in one 32.9. A manual's own fields move as they always did. Asked again
-- on the same step it answers the same.
local function cap_sent(want, last)
    if last == nil then return want, false end
    local dx, dy, dz = want[1] - last[1], want[2] - last[2], want[3] - last[3]
    local moved = math.sqrt(dx * dx + dy * dy + dz * dz)
    local got, capped = want, false
    -- A nanometre over is the body's own capped step read back through the sums, not a move to hold.
    if moved > RB.HIP_STEP + 1e-9 then
        local k = RB.HIP_STEP / moved
        got, capped = {last[1] + dx * k, last[2] + dy * k, last[3] + dz * k, want[4]}, true
    end
    local dl = want[4] - last[4]
    if math.abs(dl) > RB.LEAN_STEP + 1e-9 then
        got = {got[1], got[2], got[3], last[4] + (dl > 0 and RB.LEAN_STEP or -RB.LEAN_STEP)}
        capped = true
    end
    return got, capped
end
local NOTHING_SENT = table.freeze({0, 0, 0, 0})
function Body:rider(manual, manual_standing, nose)
    local off = self.offsets
    local k = 1
    if manual ~= nil then
        k = 1 - clamp(finite(manual_standing) and manual_standing or 1, 0, 1)
    end
    local h = off.hip
    local last = self.sent_last
    local first = self.sent_serial ~= self.serial
    self.sent_serial = self.serial
    local quiet = off.crouch == 0 and (k == 0 or (off.stance == 0 and off.lean == 0 and off.standing == 0
        and h[1] == 0 and h[2] == 0 and h[3] == 0))
    local settled = last == nil or (last[1] == 0 and last[2] == 0 and last[3] == 0 and last[4] == 0)
    if quiet and settled then
        self.sent_now = NOTHING_SENT
        return manual
    end
    local base_hip = manual and manual.hip_offset or {0, 0, 0}
    local base_lean = manual and manual.lean or MP.STANCE.lean
    local base_standing = manual and manual.standing or 0
    local base_crouch = manual and manual.crouch or 0
    -- The larger crouch over a manual's fields (a charge or a landing in a manual sinks the rider), the body's faded
    -- out where the manual has the hips far forward over the bars and by how far in a nose manual it is (RB.HOP.nose).
    local own = off.crouch
    if manual ~= nil and type(manual.hip_offset) == "table" and finite(manual.hip_offset[3]) then
        local N = RB.HOP.nose
        own *= 1 - clamp((manual.hip_offset[3] - N.from) / N.span, 0, 1)
    end
    if manual ~= nil and finite(nose) then own *= 1 - clamp(nose, 0, 1) end
    local crouch = math.max(base_crouch, own)
    if quiet then crouch = base_crouch end
    -- What the body adds to the drawn hips (the crouch's share in y) and the lean, and that held to the caps.
    local want = quiet and NOTHING_SENT or {k * h[1], k * h[2] - (crouch - base_crouch), k * h[3], k * off.lean}
    local got, capped = cap_sent(want, last)
    self.sent_now = got
    if capped and first then
        self.capped_steps += 1
        if self.record then self.record.capped += 1 end
    end
    local rider
    if got == want and not quiet then
        rider = {
            hip_offset = {clamp(base_hip[1] + k * h[1], -.5, .5), clamp(base_hip[2] + k * h[2], -.5, .5),
                clamp(base_hip[3] + k * h[3], -.5, .5)},
            lean = clamp(base_lean + k * off.lean, 0, 1.2),
        }
    else
        rider = {
            hip_offset = {clamp(base_hip[1] + got[1], -.5, .5), clamp(base_hip[2] + got[2] + (crouch - base_crouch), -.5, .5),
                clamp(base_hip[3] + got[3], -.5, .5)},
            lean = clamp(base_lean + got[4], 0, 1.2),
        }
    end
    rider.standing = clamp(base_standing + k * off.standing, 0, 1)
    if off.stance * k > 0 then rider.stance = clamp(off.stance * k, 0, 1) end
    if crouch > 0 then rider.crouch = clamp(crouch, 0, .3) end
    return rider
end

function Body:status()
    return {stance = self.w, target = self.target, flips = self.flips, steps = self.steps, hip_step_max = self.hip_step_max,
        capped_steps = self.capped_steps}
end

return table.freeze(RB)
