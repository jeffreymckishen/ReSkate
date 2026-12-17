-- Round nineteen: the rider's body on the bike (plugin/rider_body.lua), slices R1-S0 (the plumbing: the body cue Ride
-- makes beside its pose, trick_roll to the poser, a torso that can bend) and R2-S3 (the riding stance, which they
-- approved: "Yes, stand up"). Pure and constructed: Ride is the walker's (time_to_touch_walk_tests, the real Input,
-- Mapping, adapter and Ride on an integrated body) and Core is one_hander_integration_tests' fixture with the real
-- Core; nothing here is game evidence, and only pictures and their eye can say whether the stance reads as BMX.
--
-- The sweeps settle the stance's numbers (rider_body.lua RB.STANCE, mounted_pose.lua STANCE.stance_elbow_pole): every
-- crank phase in 72 steps, steer -0.6 to 0.6, the stance's weight 0 to 1, and the sit-to-stand and stand-to-sit
-- transitions. Each new motion has a mutant a named case here kills (Test/README.md, round nineteen).
local MP = require("./mounted_pose")
local RB = require("./rider_body")
local G = require("./bike_geometry")
local PARENT = require("./mounted_pose_parent_fixture")
local Walk = require("./time_to_touch_walk_tests")
local CoreFixture = require("./one_hander_integration_tests").core_fixture
-- For the two-hop ride through the real Ride (the review's case, moved here by the fixer).
local World = require("./sim_world")
local Forces = require("./forces")
local Adapter = require("./trick_adapter")
local Wiring = require("./ride_score_wiring_tests")
local Tests = {}

local PI = math.pi
local STEP = RB.STEP
local function sub(a, b) return {a[1] - b[1], a[2] - b[2], a[3] - b[3]} end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function len(a) return math.sqrt(dot(a, a)) end
local function arr(v) if type(v) == "vector" then return {v.x, v.y, v.z} end return v end
-- The least distance from segment p1-q1 to segment p2-q2 (ride_fall_tests' own).
local function segment(p1, q1, p2, q2)
    local d1, d2, r = sub(q1, p1), sub(q2, p2), sub(p1, p2)
    local a, e, f = dot(d1, d1), dot(d2, d2), dot(d2, r)
    local s, t
    if a <= 1e-12 then s = 0; t = math.clamp(f / e, 0, 1)
    else
        local c, b = dot(d1, r), dot(d1, d2)
        local den = a * e - b * b
        s = den ~= 0 and math.clamp((b * f - c * e) / den, 0, 1) or 0
        t = (b * s + f) / e
        if t < 0 then t = 0; s = math.clamp(-c / a, 0, 1) elseif t > 1 then t = 1; s = math.clamp((b - c) / a, 0, 1) end
    end
    return len(sub({p1[1] + d1[1] * s, p1[2] + d1[2] * s, p1[3] + d1[3] * s}, {p2[1] + d2[1] * t, p2[2] + d2[2] * t, p2[3] + d2[3] * t}))
end
-- Every field of a and b with ==, vectors by component (mounted_pose_tests' own).
local function same(a, b, path, diffs)
    if type(a) ~= type(b) then table.insert(diffs, path .. " type " .. type(a) .. "/" .. type(b)) return end
    if type(a) == "vector" then
        if a.x ~= b.x or a.y ~= b.y or a.z ~= b.z then table.insert(diffs, path .. " vector") end
        return
    end
    if type(a) ~= "table" then
        if a ~= b and not (a ~= a and b ~= b) then table.insert(diffs, path .. " " .. tostring(a) .. " vs " .. tostring(b)) end
        return
    end
    for k, v in a do same(v, b[k], path .. "." .. tostring(k), diffs) end
    for k in b do if a[k] == nil then table.insert(diffs, path .. "." .. tostring(k) .. " only in the second") end end
end
local BIKE = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}
-- The crank phase with both cranks level, left foot forward (ride_runtime.lua crank_level).
local LEVEL = math.atan2(G.pedals[1][2] - G.bottom_bracket[2], G.pedals[1][3] - G.bottom_bracket[3])
-- A cue as Ride makes one (ride_runtime.lua body_cue).
local function cue(serial, speed, pedalling)
    return {serial = tostring(serial), h = STEP, charge = 0, popped = false, airborne = false, air_steps = 0,
        speed = speed or 0, pedalling = pedalling == true}
end
-- A Body set straight to the stance at weight w, its other motions none.
local function body_at(w)
    local b = RB.new()
    b.offsets = RB.stance_offsets(w)
    return b
end
-- A skater.pose that answers the place probe as PR #365's does and records every other call (mounted_pose_tests').
local function recording_api()
    local sent = {}
    local api = {skater = {pose = function(p, w, o)
        if p == nil then return true end
        if p[MP.PROBE_JOINT] and next(p, nil) == MP.PROBE_JOINT and next(p, MP.PROBE_JOINT) == nil then
            error("a joint's place has a position, a rotation or both", 0)
        end
        table.insert(sent, {pose = p, weight = w, options = o})
        return true
    end}}
    return api, sent
end

-- The review's helpers (moved here by the fixer): the largest difference between two sent poses' places (positions in
-- metres, rotations as quaternion components), and a ride with two hops on the flat through the real Ride
-- (ride_score_wiring_tests' fixture, as the walker drives it): an R3 hop from a stop at tick 30, then a flick at tick
-- 160. It returns each tick's cue and the body's vertical speed.
local function pose_gap(a, b)
    local most = 0
    for id, e in a do
        local f = b[id]
        if f == nil then return math.huge end
        local p, q = e.place or e, f.place or f
        for _, key in {"position", "rotation"} do
            local x, y = p[key], q[key]
            if type(x) == "vector" then x = {x.x, x.y, x.z} end
            if type(y) == "vector" then y = {y.x, y.y, y.z} end
            if type(x) == "table" and type(y) == "table" then
                local s = 1
                if #x == 4 and x[1] * y[1] + x[2] * y[2] + x[3] * y[3] + x[4] * y[4] < 0 then s = -1 end
                for i = 1, #x do most = math.max(most, math.abs(x[i] - s * y[i])) end
            elseif (x == nil) ~= (y == nil) then return math.huge end
        end
    end
    return most
end
local function two_hops()
    local T = World.terrain.flat()
    local wiring = {integrated_body = true, terrain = T, speed = 0, accepted_barspin = Adapter.new()}
    wiring.cross = function(ray)
        local fy, fz, ty, tz = ray.from.y, ray.from.z, ray.to.y, ray.to.z
        local function g(t) return fy + (ty - fy) * t - T.height(fz + (tz - fz) * t) end
        if g(0) <= 0 then return 0 end
        for i = 1, 1024 do
            local t = i / 1024
            if g(t) <= 0 then
                local lo, hi = (i - 1) / 1024, t
                for _ = 1, 40 do local m = (lo + hi) * .5; if g(m) <= 0 then hi = m else lo = m end end
                return hi
            end
        end
        return -1
    end
    wiring.normal_at = function(ray, fraction)
        local z = ray.from.z + (ray.to.z - ray.from.z) * fraction
        local s = T.slope(z); local l = math.sqrt(1 + s * s)
        return vector.create(0, 1 / l, -s / l)
    end
    local function inc(v)
        local out, carry = {}, 1
        for i = #v, 1, -1 do local n = string.byte(v, i) - 48 + carry; out[i] = string.char(48 + n % 10); carry = n >= 10 and 1 or 0 end
        return (carry == 1 and "1" or "") .. table.concat(out)
    end
    local f = Wiring.fixture(wiring)
    local cues, vy = {}, {}
    for j = 0, 260 do
        f.frames += 1
        if f.started then
            local packet = f.integrating
            f.body_model = World.integrate(f.body_model, packet, Forces.tuning().gravity, Forces.native_seconds)
            if packet.impulse_id then
                f.integrated_impulses[#f.integrated_impulses + 1] = {id = packet.impulse_id,
                    requested = packet.requested, sequence = packet.sequence, successor = inc(f.serial)}
            end
            f.integrating = f.next_packet or {force = {0, 0, 0}, torque = {0, 0, 0}, hop_impulse = {0, 0, 0}}
            f.next_packet = nil
        end
        f.pad.buttons.right_stick = j >= 30 and j < 36
        if f.started then f.advance() end
        f.started = true; f.clear = true
        local deg = (j == 160 or j == 161) and 180 or j == 162 and 0 or nil
        f.pad.right_x = deg and math.sin(math.rad(deg)) or 0; f.pad.right_y = deg and math.cos(math.rad(deg)) or 0
        f.pad.buttons.lb, f.pad.buttons.rb = false, false
        f.pad.left_trigger, f.pad.right_trigger = 0, 0
        local row = f.observe()
        f.line:step(1000 / 60)
        f.drain_hud()
        assert(not row.stop_requested, "the two-hop ride runs: " .. tostring(row.issue))
        cues[j] = row.presentation_body
        vy[j] = f.body_model.linear_velocity[2]
    end
    f.ride:stop("review cleanup")
    return cues, vy
end

-- What one composed rider measures against the bike: the worst over every compose given to it.
local C, Q = MP.CONTACTS, MP.math
local BAR_RADIUS = .055 * G.scale
local function fresh()
    return {poses = 0, palm = 0, ankle = 0, clamped = 0, fit = 0, knee_raise = 0, knee_min = 999, knee_max = 0,
        bars = 9, tube = 9, shin_saddle = 9, arm_leg = 9, hip_above = 9}
end
local function measure(out, worst, label)
    local d = out.diagnostics
    worst.poses += 1
    for i, name in {"left_arm", "right_arm"} do
        local p = out.planned[name]
        local palm = Q.turn(p.tip_rotation, {C.palm_reach, 0, (i == 1 and 1 or -1) * (C.grip_radius + C.palm_gap)})
        worst.palm = math.max(worst.palm, len(sub({p.tip[1] + palm[1], p.tip[2] + palm[2], p.tip[3] + palm[3]}, out.targets.grips[i])))
        if d.limbs[name].clamped then worst.clamped += 1; worst.clamped_at = label end
    end
    local bars_a, bars_b = out.targets.grips[2], out.targets.grips[1]
    local tube, saddle = G.capsules[3], G.capsules[5]
    for i, name in {"left_leg", "right_leg"} do
        local p = out.planned[name]
        worst.ankle = math.max(worst.ankle, len(sub(p.tip, out.targets.ankles[i])))
        if d.limbs[name].clamped then worst.clamped += 1; worst.clamped_at = label end
        local k = d.limbs[name].interior_degrees
        if k < worst.knee_min then worst.knee_min, worst.knee_min_at = k, label end
        if k > worst.knee_max then worst.knee_max, worst.knee_max_at = k, label end
        local legs = math.min(segment(p.root, p.middle, bars_a, bars_b), segment(p.middle, p.tip, bars_a, bars_b)) - BAR_RADIUS
        if legs < worst.bars then worst.bars, worst.bars_at = legs, label end
        -- The frame's top tube and the saddle as the collision envelope has them (bike_geometry.lua capsules 3 and 5),
        -- the bike at the origin.
        local t = math.min(segment(p.root, p.middle, tube.a, tube.b), segment(p.middle, p.tip, tube.a, tube.b)) - tube.radius
        if t < worst.tube then worst.tube, worst.tube_at = t, label end
        worst.shin_saddle = math.min(worst.shin_saddle, segment(p.middle, p.tip, saddle.a, saddle.b) - saddle.radius)
        for _, arm in {"left_arm", "right_arm"} do
            local q = out.planned[arm]
            local g = math.min(segment(q.root, q.middle, p.root, p.middle), segment(q.middle, q.tip, p.root, p.middle),
                segment(q.middle, q.tip, p.middle, p.tip))
            if g < worst.arm_leg then worst.arm_leg, worst.arm_leg_at = g, label end
        end
    end
    worst.fit = math.max(worst.fit, d.fit)
    worst.knee_raise = math.max(worst.knee_raise, d.knee_raise)
    worst.hip_above = math.min(worst.hip_above, d.hip_above_seat)
end

local CASES_RUN = {}
local function test(name, fn) table.insert(CASES_RUN, {name = name, fn = fn}) end

function Tests.run()
    local assertions = 0
    local function check(v, why) assertions += 1; if not v then error(why, 2) end end

    ------------------------------------------------------------------- R1-S0, the plumbing
    test("a zero cue with the stance off composes the parent commit's pose, and today's, value for value", function()
        -- The cases of mounted_pose_tests that the parent file composes the same (no foot half let go), through the
        -- Body Core keeps: stance off, stepped with a zero cue, its rider given to compose, and trick_roll 0 sent.
        local cases = {{crank_phase = 0}, {crank_phase = 1, steer = .45}, {crank_phase = 2.5, steer = -.9},
            {crank_phase = .7, barspin = PI / 2, barspin_release = 1, release_left_hand = 1, release_right_hand = 1},
            {crank_phase = 2, movement_bike_lift = .12}, {crank_phase = 2, movement_bike_pitch = -.3},
            {crank_phase = 2, movement_bike_roll = .25, steer = -.2}, {crank_phase = .7, release_left_hand = 1}}
        local manuals = {nil, MP.manual_rider(.2, 1), MP.manual_rider(-.2, 1, 1, 1)}
        local bikes = {BIKE, {root = {12.5, -3.25, 200.75}, rotation = Q.axis_angle({.28, .95, -.14}, .4)}}
        local compared = 0
        for _, stance in {false, true} do
            local body = RB.new({stance = stance})
            check(body:step(cue(1, 0, false)) == true, "the Body steps on a new cue")
            for _, a in cases do
                for m = 1, 3 do
                    local manual = manuals[m]
                    local rider = body:rider(manual, manual and 1 or nil)
                    check(rider == manual, "a zero cue adds nothing: the rider is the manual's own table (or none)")
                    for _, bike in bikes do
                        local with = table.clone(a); with.trick_roll = 0
                        -- The .20 m nose manual now guides the elbows out and back. Give the parent that
                        -- same pole explicitly, so every joint in the comparison is still checked.
                        local poles = m == 3 and {elbow_pole = {.08 + .48, -1.70, -.20 - .45}} or nil
                        local old = assert(PARENT.compose({bike = bike, articulation = a, rider = manual}, poles))
                        local today = assert(MP.compose({bike = bike, articulation = a, rider = manual}))
                        local new = assert(MP.compose({bike = bike, articulation = with, rider = rider}))
                        if m == 2 and a.steer == -.9 then
                            -- The parent missed this grip by .91 mm after lifting the high knee.
                            -- Check the small correction, then give the parent that hip position
                            -- and compare every joint exactly as in the other poses.
                            local hip = new.diagnostics.hip_local
                            check(old.diagnostics.limbs.left_arm.clamped and len(sub(hip, old.diagnostics.hip_local)) < .002,
                                "the old miss needs less than two millimetres of hip movement")
                            for _, limb in {"left_arm", "right_arm", "left_leg", "right_leg"} do
                                check(new.diagnostics.limbs[limb].reaches, "both hands and feet still reach")
                            end
                            local fitted = table.clone(manual)
                            fitted.hip_offset = {hip[1], hip[2] - PARENT.STANCE.hip_height, hip[3] - PARENT.STANCE.hip_z}
                            old = assert(PARENT.compose({bike = bike, articulation = a, rider = fitted}, {max_fit = 0}))
                        end
                        local diffs = {}
                        for id, e in old.pose do same(e, new.pose[id], "joint " .. id, diffs) end
                        same(today.pose, new.pose, "pose", diffs)
                        same(today.targets, new.targets, "targets", diffs)
                        same(today.diagnostics, new.diagnostics, "diagnostics", diffs)
                        check(#diffs == 0, "zero cue: " .. table.concat(diffs, "; "))
                        compared += 1
                    end
                end
            end
        end
        check(compared == 2 * #cases * 3 * 2, "every case compared: " .. compared)
    end)

    test("the torso's frames rebuilt with no extra turn are the load-time constants, and a bent one moves the pins", function()
        local turns, frames, ends = MP.torso_frames({})
        for _, id in MP.TORSO_RIG.order do
            local a, b = frames[id], MP.TORSO_FRAMES[id]
            check(len(sub(a.p, b.p)) < 1e-9, "joint " .. id .. "'s place")
            local c = math.abs(a.q[1] * b.q[1] + a.q[2] * b.q[2] + a.q[3] * b.q[3] + a.q[4] * b.q[4])
            check(1 - c < 1e-12, "joint " .. id .. "'s turn")
            local t, u = turns[id], MP.TORSO_TURNS[id]
            check(math.abs(t[1] - u[1]) + math.abs(t[2] - u[2]) + math.abs(t[3] - u[3]) + math.abs(t[4] - u[4]) < 1e-12,
                "joint " .. id .. " sends its constant turn")
        end
        for name, e in ends do check(len(sub(e, MP.TORSO_ENDS[name])) < 1e-9, name .. "'s clavicle end") end
        -- The chest bent 10 degrees about its own +Z: both clavicle ends move by the chest's arm about it, the
        -- hips' frame and the spine below the chest stay.
        local _, bent, moved = MP.torso_frames({[45] = Q.axis_angle({0, 0, 1}, math.rad(10))})
        check(len(sub(bent[44].p, MP.TORSO_FRAMES[44].p)) < 1e-12, "the joints below the bent one stay")
        local d = len(sub(moved.left_arm, MP.TORSO_ENDS.left_arm))
        check(d > .01 and d < .05, string.format("a bent chest moves the shoulders: %.4f m", d))
        check(select(2, MP.torso_frames(5)) ~= nil, "a torso's extra turns that are not a table are refused")
    end)

    test("trick_roll reaches the poser through Core, is refused past half a turn, and keys the memo", function()
        local ok = MP.compose({bike = BIKE, articulation = {crank_phase = 0, trick_roll = PI / 2}})
        check(ok ~= nil, "a roll of pi/2 is an articulation the pose takes")
        local out, why = MP.compose({bike = BIKE, articulation = {crank_phase = 0, trick_roll = PI + .01}})
        check(out == nil and tostring(why):find("trick_roll", 1, true) ~= nil, "a roll past pi is refused: " .. tostring(why))
        -- Re-pinned on purpose (second coder, R1-S1): the first coder pinned that the roll alone changed no joint,
        -- since nothing read it yet. The Invert's body now bends by it (mounted_pose.lua invert_of), so a roll changes
        -- the torso and the limbs and a roll of 0 changes nothing.
        local plain = assert(MP.compose({bike = BIKE, articulation = {crank_phase = .4, steer = .2}}))
        local rolled = assert(MP.compose({bike = BIKE, articulation = {crank_phase = .4, steer = .2, trick_roll = 1}}))
        local zero = assert(MP.compose({bike = BIKE, articulation = {crank_phase = .4, steer = .2, trick_roll = 0}}))
        local diffs, none = {}, {}
        same(plain.pose, rolled.pose, "pose", diffs)
        same(plain.pose, zero.pose, "pose", none)
        check(#diffs > 0 and #none == 0, "a roll bends the body and a roll of 0 does not: " .. table.concat(none, "; "))
        -- The memo keys on it: a Poser held at one steer and crank composes in full every tick it is rolled.
        local api = recording_api()
        local poser = MP.new(api)
        check(poser:mount(0).ok == true, "the poser mounts")
        for t = 1, 10 do
            local a = {crank_phase = 1, steer = .1}
            if t > 5 then a.trick_roll = .3 * (t - 5) end
            check(poser:tick(t / 60, {bike = BIKE, articulation = a}).ok == true, "tick " .. t)
        end
        -- A rolled tick is not one the memo maps (MEMO_ZERO), so it composes in full outside it: one miss, four hits.
        check(poser.memo_misses == 1 and poser.memo_hits == 4,
            string.format("mapped while still, each rolled tick in full: %d misses, %d hits", poser.memo_misses or 0, poser.memo_hits or 0))
        -- Core copies Ride's trick_roll into the articulation it gives the Poser (bike_runtime_core.lua pose_step).
        local c = CoreFixture(true); c.start()
        c.presented_pose = {steer = .1, crank_phase = 1, trick_roll = .8}; c.pose_input = nil
        c.tick(17)
        check(c.pose_input ~= nil and c.pose_input.articulation.trick_roll == .8, "Core forwards the roll: "
            .. tostring(c.pose_input and c.pose_input.articulation.trick_roll))
        c.presented_pose = {steer = .1, crank_phase = 1}; c.pose_input = nil
        c.tick(17)
        check(c.pose_input.articulation.trick_roll == nil, "and none without one")
    end)

    test("Ride makes a body cue each accepted step, beside the pose and never in it", function()
        -- A flick hop at 4 m/s on the flat: the walker's real Ride. The TRACE pins of the same Ride are
        -- time_to_touch_walk_tests' (T7); this run is not traced.
        local out = Walk.walk({name = "body cue|flick at 4", speed = 4, hop = 30, flick = true, trace = false})
        check(out.stop == nil and out.touch ~= nil, "the hop flies and lands: " .. tostring(out.stop))
        check(out.cue_leaks == 0, "no cue field and no cue is ever in the pose: " .. out.cue_leaks)
        local serials, charged, popped, air, known, last_air = {}, 0, 0, 0, 0, 0
        local touched
        for j = 0, out.touch do
            local cu = out.cues[j]
            check(type(cu) == "table" and table.isfrozen(cu), "tick " .. j .. " has its accepted step's cue, frozen")
            for k in cu do check(table.find(RB.CUE_FIELDS, k) ~= nil, "the cue's field " .. tostring(k) .. " is a known one") end
            serials[cu.serial] = true
            if cu.charge > 0 then charged += 1 end
            if cu.popped then popped += 1 end
            check(cu.airborne == not out.grounded[j], "tick " .. j .. ": airborne is the measured rays'")
            if cu.airborne then
                air += 1
                check(cu.air_steps == air and cu.vy_touch == nil, "tick " .. j .. ": the air steps count, " .. cu.air_steps)
                if cu.touch_steps ~= nil then
                    known += 1
                    check(cu.touch_steps >= 0, "a known touch is ahead")
                end
                last_air = j
            elseif air > 0 and not touched then
                touched = cu
            end
            check(cu.speed > 3 and cu.speed < 5, string.format("tick %d: the speed along the bike, %.3f", j, cu.speed))
        end
        check(charged >= 1 and popped == 1, string.format("the flick charges (%d steps) and pops once (%d)", charged, popped))
        check(touched and touched.air_steps == air and touched.vy_touch < -.3,
            string.format("the touch step carries the flight's %d air steps and its last vertical speed %.3f", touched and touched.air_steps or -1,
                touched and touched.vy_touch or 0))
        check(known >= air - 2, string.format("the adapter's steps to the touch are known on %d of %d air steps", known, air))
        print(string.format("MEASURE body cue: flick at 4 m/s, %d air steps, touch_steps known on %d, charge on %d steps, vy at the touch %.3f m/s",
            air, known, charged, touched.vy_touch))
    end)

    ------------------------------------------------------------------- R2-S3, the riding stance
    test("the stance's spring: starts and ends at rest, no faster than its rate, settled exactly at 1 and back at 0", function()
        local S = RB.STANCE
        local b = RB.new()
        local was, rate_was, up_steps = 0, 0, nil
        for i = 1, 240 do
            b:step(cue(i, 3, false))
            local w = b.w
            check(w >= was - 1e-12, "standing up, the weight never goes back: step " .. i)
            check(w - was <= S.rate * STEP + 1e-12, string.format("step %d: %.5f, under the rate", i, w - was))
            check(math.abs((w - was) - rate_was) <= S.accel * STEP * STEP + 1e-12, "step " .. i .. ": under the acceleration")
            rate_was, was = w - was, w
            if w == 1 and not up_steps then up_steps = i end
        end
        check(up_steps ~= nil and up_steps >= 100 and up_steps <= 130, "settled up in about two seconds (the rate cap and the critical tail): " .. tostring(up_steps) .. " steps")
        check(b.w == 1 and b.w_rate == 0 and b:offsets_of().stance == 1, "settled exactly at 1")
        -- Stopping: it holds for sit_steps steps under down_speed, then sits.
        local down_from = nil
        for i = 241, 600 do
            b:step(cue(i, 0, false))
            if b.target == 0 and not down_from then down_from = i end
        end
        check(down_from == 240 + S.sit_steps, "the target sits on the " .. S.sit_steps .. "th slow step: " .. tostring(down_from))
        check(b.w == 0 and b:offsets_of().stance == 0, "settled exactly at 0")
        -- The same serial twice is one step.
        local before = b.steps
        check(b:step(cue(600, 3, false)) == false and b.steps == before, "a cue already stepped changes nothing")
        print(string.format("MEASURE stance spring: 0 to 1 in %d steps at the game's step", up_steps))
    end)

    test("the stance's hysteresis: a speed held at either threshold for five seconds changes it at most once", function()
        local S = RB.STANCE
        local function ride(speeds, from)
            local b = RB.new()
            local n = 0
            if from == 1 then for i = 1, 120 do n += 1; b:step(cue(n, 3, false)) end end
            local flips = b.flips
            for _, s in speeds do n += 1; b:step(cue(n, s, false)) end
            return b.flips - flips, b
        end
        local held = {}
        for i = 1, 300 do held[i] = S.up_speed end
        check(ride(held, 0) <= 1, "held at the stand-up speed from seated: at most one change")
        for i = 1, 300 do held[i] = S.down_speed end
        check(ride(held, 1) <= 1, "held at the sit-down speed from standing: at most one change")
        local dither, between = {}, {}
        for i = 1, 300 do
            dither[i] = S.down_speed + (i % 2 == 0 and .01 or -.01)
            between[i] = (S.up_speed + S.down_speed) / 2 + .3 * math.sin(i / 7)
        end
        local f1 = ride(dither, 1)
        check(f1 <= 1, "dithering about the sit-down speed: " .. f1)
        local f2, b2 = ride(between, 1)
        local f3, b3 = ride(between, 0)
        check(f2 == 0 and b2.target == 1 and f3 == 0 and b3.target == 0, "between the thresholds the target holds either way")
        -- Pedalling stands the rider at any speed; slow and not pedalling for one step less than sit_steps does not sit.
        local _, p = ride({.2, .2, .2}, 0)
        check(p.target == 0, "slow, not pedalling: seated")
        local b = RB.new()
        b:step({serial = "1", h = STEP, speed = .3, pedalling = true})
        check(b.target == 1, "pedalling from slow: the stance")
        local slow = {}
        for i = 1, S.sit_steps - 1 do slow[i] = 1 end
        local _, q = ride(slow, 1)
        check(q.target == 1, "under the sit-down speed one step short of " .. S.sit_steps .. ": still standing")
    end)

    test("the stance raises the hips 4 cm and takes them 5 cm back, leans the chest and takes the elbows out", function()
        local seated = assert(MP.compose({bike = BIKE, articulation = {crank_phase = LEVEL}}))
        local b = body_at(1)
        local r = b:rider(nil, nil)
        check(r ~= nil and r.stance == 1 and math.abs(r.standing - .85) < 1e-12 and math.abs(r.lean - (MP.STANCE.lean + .15)) < 1e-12,
            "the rider's fields at the stance")
        local up = assert(MP.compose({bike = BIKE, articulation = {crank_phase = LEVEL}, rider = r}))
        local h0, h1 = seated.targets.hips, up.targets.hips
        check(math.abs(h1[2] - h0[2] - .04) < 1e-9 and math.abs(h1[3] - h0[3] + .05) < 1e-9 and math.abs(h1[1] - h0[1]) < 1e-9,
            string.format("the hips go %.4f up and %.4f back", h1[2] - h0[2], h0[3] - h1[3]))
        local e0, e1 = seated.planned.left_arm.middle, up.planned.left_arm.middle
        local f0, f1 = seated.planned.right_arm.middle, up.planned.right_arm.middle
        check(e1[1] - e0[1] > .06 and f0[1] - f1[1] > .06, string.format("both elbows go out: %.3f and %.3f", e1[1] - e0[1], f0[1] - f1[1]))
        local s0, s1 = seated.planned.left_arm.root, up.planned.left_arm.root
        check(s1[3] > s0[3] + .005, string.format("the shoulders go forward over the bars: %.4f", s1[3] - s0[3]))
        check(up.diagnostics.fit == 0 and not up.diagnostics.seat_limited, "the stance needs no fit and the saddle does not hold it")
        -- The rider field stance is refused outside 0 to 1, and only blends the elbow pole: the same rider without it
        -- has the seated elbows.
        local bad = table.clone(r); bad.stance = 1.5
        check(MP.compose({bike = BIKE, articulation = {crank_phase = LEVEL}, rider = bad}) == nil, "a stance of 1.5 is refused")
        local no_pole = table.clone(r); no_pole.stance = nil
        local without = assert(MP.compose({bike = BIKE, articulation = {crank_phase = LEVEL}, rider = no_pole}))
        check(len(sub(without.targets.hips, up.targets.hips)) < 1e-12 and math.abs(without.planned.left_arm.middle[1] - e1[1]) > .03,
            "the stance field moves the elbows and nothing else")
    end)

    test("the stance sweep: every crank phase, steer -0.6 to 0.6, the weight 0 to 1", function()
        local seated = fresh()
        local all = {}
        for wi = 0, 4 do
            local w = wi / 4
            local worst = fresh()
            local rider = body_at(w):rider(nil, nil)
            for si = -6, 6 do
                for k = 0, 71 do
                    local label = string.format("weight %.2f steer %.1f crank %d/72", w, si / 10, k)
                    local out = assert(MP.compose({bike = BIKE, articulation = {crank_phase = k * 2 * PI / 72, steer = si / 10}, rider = rider}))
                    measure(out, worst, label)
                    if wi == 0 then measure(out, seated, label) end
                end
            end
            all[wi] = worst
            check(worst.poses == 13 * 72, "every pose composed")
            check(worst.knee_min >= 50 and worst.knee_max <= 165, string.format("weight %.2f: knees %.1f to %.1f degrees (%s; %s)", w,
                worst.knee_min, worst.knee_max, tostring(worst.knee_min_at), tostring(worst.knee_max_at)))
            check(worst.clamped == 0 and worst.fit == 0 and worst.knee_raise == 0,
                string.format("weight %.2f: no limb clamped (%s), no fit %.6f, no knee floor %.6f", w, tostring(worst.clamped_at), worst.fit, worst.knee_raise))
            check(worst.palm <= .001 and worst.ankle <= .001, string.format("weight %.2f: palms %.5f and ankles %.5f off", w, worst.palm, worst.ankle))
            -- Nothing passes through the bars, the top tube or the saddle, and the stance keeps at least the seated
            -- rider's room from each; the forearms stay off the legs at full lock.
            check(worst.bars >= seated.bars - 1e-9 and worst.bars > .04, string.format("weight %.2f: legs %.4f off the bars (%s)", w, worst.bars, tostring(worst.bars_at)))
            check(worst.tube >= seated.tube - 1e-9 and worst.tube > 0, string.format("weight %.2f: legs %.4f off the top tube (%s)", w, worst.tube, tostring(worst.tube_at)))
            check(worst.shin_saddle > 0, string.format("weight %.2f: shins %.4f off the saddle", w, worst.shin_saddle))
            check(worst.hip_above >= seated.hip_above - 1e-9, string.format("weight %.2f: the hips %.4f over the saddle's top", w, worst.hip_above))
            check(worst.arm_leg > .1, string.format("weight %.2f: arms %.4f off the legs (%s)", w, worst.arm_leg, tostring(worst.arm_leg_at)))
        end
        local up = all[4]
        print(string.format("MEASURE stance sweep: knees %.1f to %.1f seated, %.1f to %.1f standing; legs to bars %.3f / %.3f, to the top tube %.4f / %.4f, shins to the saddle %.4f / %.4f, arms to legs %.3f / %.3f",
            all[0].knee_min, all[0].knee_max, up.knee_min, up.knee_max, all[0].bars, up.bars, all[0].tube, up.tube, all[0].shin_saddle,
            up.shin_saddle, all[0].arm_leg, up.arm_leg))
    end)

    test("sit to stand and back: the hips move 20 mm a tick or less, knees in range, at every steer", function()
        local most, most_at, flips, transitions = 0, nil, 0, 0
        for _, pedal in {false, true} do
            for _, steer in {-.6, 0, .6} do
                local body = RB.new()
                local last, crank = nil, LEVEL
                local worst = fresh()
                local was_w = 0
                for i = 1, 480 do
                    local t = i * STEP
                    local speed = t < 2 and 1.5 * t or t < 4 and 3 or t < 6 and 3 - 1.5 * (t - 4) or 0
                    if pedal and t < 4 then crank += 6 * STEP end
                    body:step({serial = tostring(i), h = STEP, speed = speed, pedalling = pedal and t < 4})
                    if body.w ~= was_w and (was_w == 0 or was_w == 1) then transitions += 1 end
                    was_w = body.w
                    local label = string.format("pedal %s steer %.1f step %d", tostring(pedal), steer, i)
                    local out = assert(MP.compose({bike = BIKE, articulation = {crank_phase = crank, steer = steer}, rider = body:rider(nil, nil)}))
                    measure(out, worst, label)
                    local hp = out.targets.hips
                    if last then
                        local d = len(sub(hp, last))
                        if d > most then most, most_at = d, label end
                    end
                    last = hp
                end
                flips += body.flips
                check(body.w == 0 and body:status().hip_step_max <= RB.HIP_STEP, "back to seated, the body's own step within the cap")
                check(worst.knee_min >= 50 and worst.knee_max <= 165 and worst.clamped == 0 and worst.palm <= .001 and worst.ankle <= .001,
                    string.format("pedal %s steer %.1f: knees %.1f to %.1f, %d clamped", tostring(pedal), steer, worst.knee_min, worst.knee_max, worst.clamped))
            end
        end
        check(most <= .020, string.format("the hips move %.2f mm a tick at most (%s)", most * 1000, tostring(most_at)))
        check(flips == 12 and transitions == 12, "each ride stands once and sits once: " .. flips .. " target changes, " .. transitions .. " moves")
        print(string.format("MEASURE stance transitions: hips %.2f mm a tick at most (%s)", most * 1000, tostring(most_at)))
    end)

    test("the body's hips are capped at 20 mm a step", function()
        -- A motion that asks for a 9 cm jump in one step (as the hop's would, unshaped) is taken 20 mm a step.
        local b = RB.new()
        local jump = RB.stance_offsets(0)
        jump.hip = {0, .09, 0}
        b.offsets_of = function() return {hip = table.clone(jump.hip), lean = 0, standing = 0, stance = 0, crouch = 0} end
        local heights = {}
        for i = 1, 6 do
            b:step(cue(i, 0, false))
            heights[i] = b.offsets.hip[2]
        end
        check(math.abs(heights[1] - .02) < 1e-12 and math.abs(heights[4] - .08) < 1e-12 and math.abs(heights[5] - .09) < 1e-12 and heights[6] == .09,
            string.format("20 mm a step to the 9 cm: %.3f %.3f %.3f %.3f %.3f", heights[1], heights[2], heights[3], heights[4], heights[5]))
        check(b.capped_steps == 4 and b.hip_step_max <= RB.HIP_STEP + 1e-12, "four steps capped: " .. b.capped_steps)
        -- A crouch is a move of the hips down, and is capped with them.
        local c = RB.new()
        c.offsets_of = function() return {hip = {0, 0, 0}, lean = 0, standing = 0, stance = 0, crouch = .05} end
        c:step(cue(1, 0, false))
        check(math.abs(c.offsets.hip[2] - c.offsets.crouch + .02) < 1e-12, "a 5 cm crouch goes 20 mm in its first step")
        -- The fixer's review: and the lean, RB.LEAN_STEP a step (.1 radians asked at once is taken in four steps).
        local l = RB.new()
        l.offsets_of = function() return {hip = {0, 0, 0}, lean = .1, standing = 0, stance = 0, crouch = 0} end
        local leans = {}
        for i = 1, 5 do l:step(cue(i, 0, false)); leans[i] = l.offsets.lean end
        check(math.abs(leans[1] - RB.LEAN_STEP) < 1e-12 and math.abs(leans[3] - 3 * RB.LEAN_STEP) < 1e-12 and math.abs(leans[4] - .1) < 1e-12
            and leans[5] == .1 and l.capped_steps == 3, string.format("the lean %.3f %.3f %.3f %.3f, %d capped", leans[1], leans[2], leans[3], leans[4], l.capped_steps))
    end)

    test("a manual's fields take over as today: a held manual from the stance is today's manual value for value", function()
        local b = body_at(1)
        for _, m in {{.2, 1}, {.15, 1, 1, .5}, {-.2, 1, 1, 1}, {.05, 1}} do
            local manual = MP.manual_rider(m[1], m[2], m[3], m[4])
            check(b:rider(manual, 1) == manual, "all the way up, the manual's own table")
            local a = {crank_phase = LEVEL, steer = .2, movement_bike_pitch = -.2, movement_bike_shift = -.05}
            local today = assert(MP.compose({bike = BIKE, articulation = a, rider = manual}))
            local now = assert(MP.compose({bike = BIKE, articulation = a, rider = b:rider(manual, 1)}))
            local diffs = {}
            same(today.pose, now.pose, "pose", diffs)
            check(#diffs == 0, "a held manual is today's: " .. table.concat(diffs, "; "))
        end
        -- Part way up, the stance fades by the manual's standing: half up, half of it.
        local manual = MP.manual_rider(.1, .5)
        local r = b:rider(manual, .5)
        check(math.abs(r.hip_offset[2] - (manual.hip_offset[2] + .02)) < 1e-12 and math.abs(r.stance - .5) < 1e-12,
            "half up, half the stance")
    end)

    test("the nose manual's knees keep their room from the stance", function()
        -- Level cranks, holds of .04 to .30 forward, Ride's standing 0 to 1 and over 0 to 1, steer -0.3 to 0.3: the
        -- knees, thighs and shins to the bar line less its radius, with the stance at 0 (today) and at 1 (where it
        -- fades out by the standing as the manual comes in).
        local function legs(w, crank, steer, shift, s, over)
            local manual = MP.manual_rider(shift, s, 1, over)
            local out = assert(MP.compose({bike = BIKE, articulation = {crank_phase = crank, steer = steer}, rider = body_at(w):rider(manual, s)}))
            local a, b = out.targets.grips[2], out.targets.grips[1]
            local least = 9
            for _, name in {"left_leg", "right_leg"} do
                local p = out.planned[name]
                least = math.min(least, segment(p.root, p.middle, a, b) - BAR_RADIUS, segment(p.middle, p.tip, a, b) - BAR_RADIUS)
            end
            return least
        end
        local worse, worse_at, level_hold, points = 9, nil, 9, 0
        for _, crank in {LEVEL, LEVEL + PI} do
            for _, steer in {-.3, 0, .3} do
                for si = 4, 30, 2 do
                    for st = 0, 10, 2 do
                        for ov = 0, 10, 5 do
                            local shift, s, over = -si / 100, st / 10, ov / 10
                            local today, stance = legs(0, crank, steer, shift, s, over), legs(1, crank, steer, shift, s, over)
                            points += 1
                            if stance - today < worse then
                                worse, worse_at = stance - today, string.format("hold %.2f standing %.1f over %.1f steer %.1f", -shift, s, over, steer)
                            end
                            if steer == 0 and si <= 25 then level_hold = math.min(level_hold, stance) end
                        end
                    end
                end
            end
        end
        check(points == 2 * 3 * 14 * 6 * 3, "every point measured: " .. points)
        check(worse >= -1e-9, string.format("the stance never takes the knees nearer the bars than today: %.5f (%s)", worse, tostring(worse_at)))
        check(level_hold >= .085, string.format("straight bars, holds to .25: the knees %.4f off the bars from the stance", level_hold))
        print(string.format("MEASURE nose manual from the stance: knees %.4f off the bars at worst with straight bars and holds to .25; the stance's least gain on today %.5f",
            level_hold, worse))
    end)

    test("a settled coast in the stance is mapped by the memo; a sit-to-stand costs its full composes", function()
        local api, sent = recording_api()
        local poser = MP.new(api)
        check(poser:mount(0).ok == true, "the poser mounts")
        local body = RB.new()
        local misses_by = {}
        for i = 1, 200 do
            body:step(cue(i, 3, false))
            local r = poser:tick(i * STEP, {bike = BIKE, articulation = {crank_phase = LEVEL, steer = .05}, rider = body:rider(nil, nil)})
            check(r.ok == true and r.sent == true, "tick " .. i .. " sends")
            misses_by[i] = poser.memo_misses or 0
        end
        local settled = nil
        for i = 1, 200 do if body.w == 1 and settled == nil and misses_by[i] == misses_by[200] then settled = i end end
        check(misses_by[200] == misses_by[150], "settled, every tick is a memo hit: misses " .. misses_by[150] .. " then " .. misses_by[200])
        check(misses_by[200] <= 130, "the sit-to-stand composes in full only while the weight moves: " .. misses_by[200])
        check(#sent == 200, "every tick sent")
        print(string.format("MEASURE stance memo: %d full composes for the sit-to-stand, then mapped (from tick %s)", misses_by[200], tostring(settled)))
    end)

    test("Core steps the body once a new accepted step's cue and poses the rider it gives", function()
        local c = CoreFixture(true); c.start()
        local pose = {steer = 0, crank_phase = LEVEL}
        c.presented_pose = pose
        local stance = nil
        for i = 1, 120 do
            c.presented_body = cue(i, 3, false); c.pose_input = nil
            c.tick(17)
            check(c.pose_input ~= nil, "Core poses tick " .. i)
            stance = c.pose_input.rider and c.pose_input.rider.stance
        end
        check(stance == 1, "after two seconds at 3 m/s the rider is in the stance: " .. tostring(stance))
        local row = c.T.pose_status
        check(row and row.body and row.body.stance == 1 and row.body.steps == 120, "Core's pose status carries the body: "
            .. tostring(row and row.body and row.body.steps))
        -- The same cue again (no new accepted step) steps nothing.
        c.pose_input = nil; c.tick(17)
        check(c.T.pose_status.body.steps == 120, "a repeated cue is not stepped again")
        -- (A held manual through Core is not posed here: the fixture's poser is a stand-in without manual_rider; the
        -- held manual's value-for-value case above composes the real one.)
        -- No cue at all (before Ride's first accepted step): today's seated rider.
        local d = CoreFixture(true); d.start()
        d.presented_pose = pose; d.presented_body = nil; d.pose_input = nil
        d.tick(17)
        check(d.pose_input ~= nil and d.pose_input.rider == nil, "no cue: no rider, today's pose")
    end)

    ------------------------------------------------------------------- R1-S2, the hop's body
    local H = RB.HOP
    -- The absorb's depth for a touch at vy (the judge's formula, RB.HOP.absorb).
    local function depth(vy)
        local A = H.absorb
        return math.clamp(A.per * (math.max(0, -vy) - A.free), A.least, A.most)
    end
    -- A synthetic flight's cues: n0 grounded steps (charge by charge(i)), the pop on step pop with strength, air from
    -- the step after it for air steps with the steps to the touch ts(k) (k the air step) and a fastest fall vy, then
    -- rest steps on the ground. Returns the list and the index of the touch step.
    local function flight(o)
        local list, n = {}, 0
        local function add(c) n += 1; c.serial = tostring(n); c.h = STEP; c.speed = o.speed or 0; c.pedalling = false; list[n] = c end
        for i = 1, o.n0 or 10 do add({charge = o.charge and o.charge(i) or 0, popped = false, airborne = false, air_steps = 0}) end
        add({charge = 0, popped = true, airborne = false, air_steps = 0, strength = o.strength or 1})
        for k = 1, o.air or 30 do
            add({charge = 0, popped = false, airborne = true, air_steps = k, touch_steps = o.ts and o.ts(k) or nil})
        end
        add({charge = 0, popped = o.landing_pop == 0, airborne = false, air_steps = o.air or 30, vy_touch = o.vy or -3,
            strength = o.landing_pop == 0 and 1 or nil})
        local touch = n
        for i = 1, o.rest or 60 do
            add({charge = 0, popped = o.landing_pop == i, airborne = false, air_steps = 0, strength = o.landing_pop == i and 1 or nil})
        end
        return list, touch
    end
    -- The body's own hips (the offsets' hip less the crouch, what Body:rider puts on the seated rider), a step's move.
    local function own(b) return {b.offsets.hip[1], b.offsets.hip[2] - b.offsets.crouch, b.offsets.hip[3]} end

    test("the hop's body on the walker's real flights: the reach two steps out, the absorb by the landing, hips, knees and grips held at 72 crank phases", function()
        local DROP = {at = 3.2, h0 = 2, h1 = 0, len = .05}
        local runs = {
            {name = "flat R3 (seated)", speed = 0, hop = 30, seated = true},
            {name = "flat flick (seated)", speed = 0, hop = 30, flick = true, seated = true},
            {name = "flat4 R3", speed = 4, hop = 30},
            {name = "flat4 flick", speed = 4, hop = 30, flick = true},
            {name = "kerb .2 at 4", speed = 4, hop = 30, terrain = Walk.true_kerb(4.0, .2)},
            {name = "drop2 at 4", speed = 4, hop = 30, terrain = DROP},
        }
        local report = {}
        for _, r in runs do
            r.trace = false
            local out = Walk.walk(r)
            check(out.stop == nil and out.touch ~= nil, r.name .. ": flies and lands")
            local touch = out.touch
            -- The first air step whose steps to the touch round to RB.HOP.reach.at or fewer, and whether the adapter
            -- knew the touch reach.from or more steps ahead.
            local first_at, known_ahead = nil, false
            for j = 0, touch do
                local c = out.cues[j]
                if c.airborne and c.touch_steps ~= nil then
                    if math.floor(c.touch_steps + .5) >= H.reach.from then known_ahead = true end
                    if first_at == nil and math.floor(c.touch_steps + .5) <= H.reach.at then first_at = c.air_steps end
                end
            end
            check(known_ahead and first_at ~= nil, r.name .. ": the adapter knows the touch 8 or more steps ahead")
            local worst = fresh()
            worst.step, worst.own, worst.rev, worst.at = 0, 0, 0, ""
            worst.head, worst.chest, worst.head0 = 0, 0, 0
            local rec, peak
            for pass = 0, 72 do
                local body, plain = RB.new(), RB.new({hop = false})
                local last, last_own, last_r, last_plain_y
                peak = 0
                for j = 0, touch + 40 do
                    local cu, p = out.cues[j], out.poses[j] or {}
                    body:step(cu, p.trick_roll); plain:step(cu, p.trick_roll)
                    -- The absorb's own depth before the stance weight is applied.
                    if j >= touch then peak = math.max(peak, body.hop.crouch) end
                    local a = {crank_phase = pass > 0 and (pass - 1) * 2 * PI / 72 or (p.crank_phase or 0), steer = p.steer or 0,
                        movement_bike_pitch = p.movement_bike_pitch, movement_bike_lift = p.movement_bike_lift,
                        movement_bike_shift = p.movement_bike_shift}
                    local rd = body:rider(nil, nil)
                    if r.seated and pass == 0 and cu.airborne and cu.air_steps == math.floor(out.cues[touch].air_steps / 2) then
                        local drawn = rd and rd.crouch or 0
                        check(drawn > (r.flick and .02 or .055),
                            string.format("%s: the rider tucks at the apex, %.1f mm", r.name, drawn * 1000))
                    end
                    local o = assert(MP.compose({bike = BIKE, articulation = a, rider = rd}))
                    local o0 = assert(MP.compose({bike = BIKE, articulation = a, rider = plain:rider(nil, nil)}))
                    measure(o, worst, string.format("%s pass %d tick %d", r.name, pass, j))
                    local hip = sub(o.diagnostics.hip_local, o0.diagnostics.hip_local)
                    local mine = own(body)
                    local plain_y = plain.offsets.hip[2] - plain.offsets.crouch
                    -- The fixer's review: the head (103) and the chest (45), a tick's move against the same tick with
                    -- no hop's body (the bike is still, so with none they move only with the cranks and the bars).
                    local head, chest = o.planned.torso[103].position, o.planned.torso[45].position
                    local head0, chest0 = o0.planned.torso[103].position, o0.planned.torso[45].position
                    if last_r then
                        -- What the body adds to the move: the move less the same tick's with no hop's body (a kerb's
                        -- drawn lift moves the whole rider 64 mm a tick with none).
                        local hs = len(sub(sub(head, last_r[1]), sub(head0, last_r[3])))
                        local cs = len(sub(sub(chest, last_r[2]), sub(chest0, last_r[4])))
                        if hs > worst.head then worst.head, worst.head_at = hs, string.format("pass %d tick %d", pass, j) end
                        worst.chest = math.max(worst.chest, cs)
                        worst.head0 = math.max(worst.head0, len(sub(head0, last_r[3])), len(sub(chest0, last_r[4])))
                    end
                    last_r = {head, chest, head0, chest0}
                    if last then
                        local s = len(sub(hip, last))
                        if s > worst.step then worst.step, worst.at = s, string.format("pass %d tick %d", pass, j) end
                        worst.own = math.max(worst.own, len(sub(mine, last_own)))
                        -- A reversal: the composed hips moved over 1 mm against where the body's own fields took them
                        -- (the knee floor or the saddle pushing back: a bounce).
                        -- Both composed poses include the rider standing up.
                        -- Subtract that same motion from the requested offset
                        -- before comparing directions. The pop can relax by
                        -- 2 mm on a step where the stance rises by 3 mm.
                        local dy, dof = hip[2] - last[2], (mine[2] - last_own[2]) - (plain_y - last_plain_y)
                        if (dy > .001 and dof < 0) or (dy < -.001 and dof > 0) then worst.rev = math.max(worst.rev, math.abs(dy)) end
                    end
                    last, last_own, last_plain_y = hip, mine, plain_y
                end
                rec = rec or body:flight()
                if pass == 0 then check(rec ~= nil, r.name .. ": the flight's record closed on the touch") end
            end
            check(rec.touch_step == out.cues[touch].air_steps + 1, r.name .. ": the touch is the step after the last air step")
            check(rec.reach_step == first_at and rec.touch_step - rec.reach_step >= 1 and rec.touch_step - rec.reach_step <= 2,
                string.format("%s: the reach all there on air step %s, the first at %d steps out (%s), touch %d", r.name,
                    tostring(rec.reach_step), H.reach.at, tostring(first_at), rec.touch_step))
            local d = depth(out.cues[touch].vy_touch)
            check(math.abs(rec.absorb - d) <= .001 and math.abs(peak - d) <= .001,
                string.format("%s: the absorb %.4f, drawn to %.4f, by the formula %.4f (touch %.3f m/s)", r.name, rec.absorb, peak, d,
                    out.cues[touch].vy_touch))
            check(worst.own <= RB.HIP_STEP + 1e-9, string.format("%s: the body's own hips %.2f mm a tick", r.name, worst.own * 1000))
            -- Composed, the hips go where the body's fields take them within half a millimetre: the drawn landing
            -- (Ride's pitch and lift at the touch, standing with the seat frame) adds 0.08 mm at the most.
            check(worst.step <= RB.HIP_STEP + .0005, string.format("%s: the composed hips %.2f mm a tick (%s)", r.name, worst.step * 1000, worst.at))
            check(worst.rev <= .001, string.format("%s: no reversal against the body's own move, %.2f mm", r.name, worst.rev * 1000))
            -- The body moves the head and chest no faster than the hips' cap and the lean's at the chest's top (.6 m
            -- over the hips) together allow: 20 + 15 mm a tick. As the review found them, 44 to 48 at the reach.
            check(worst.head <= RB.HIP_STEP + .6 * RB.LEAN_STEP and worst.chest <= RB.HIP_STEP + .6 * RB.LEAN_STEP,
                string.format("%s: the body moves the head %.1f mm and the chest %.1f a tick (%s); with no hop's body they move %.1f", r.name, worst.head * 1000,
                    worst.chest * 1000, worst.head_at or "-", worst.head0 * 1000))
            check(worst.knee_min >= 50 - 1e-6 and worst.knee_max <= 176, string.format("%s: knees %.2f to %.2f (%s)", r.name,
                worst.knee_min, worst.knee_max, tostring(worst.knee_min_at)))
            check(worst.clamped == 0 and worst.fit <= 1e-9 and worst.palm <= .001 and worst.ankle <= .001,
                string.format("%s: no limb clamped (%d), no fit %.5f, palms %.5f and ankles %.5f off", r.name, worst.clamped, worst.fit, worst.palm, worst.ankle))
            if r.seated then
                check(out.cues[29].speed < RB.STANCE.down_speed, r.name .. ": a hop from a stop is seated")
            end
            report[#report + 1] = string.format("%s: %s", r.name, RB.body_line(rec))
            report[#report + 1] = string.format("  knees %.1f to %.1f, knee floor raise %.1f mm at most, composed hips %.2f mm a tick, head %.1f and chest %.1f mm a tick (%.1f with no hop's body)",
                worst.knee_min, worst.knee_max, worst.knee_raise * 1000, worst.step * 1000, worst.head * 1000, worst.chest * 1000, worst.head0 * 1000)
        end
        for _, line in report do print("MEASURE hop " .. line) end
    end)

    test("the hop's take-off speed and pitch are identical with the body drawn and without", function()
        for _, r in {{name = "flat4 flick", speed = 4, hop = 30, flick = true}, {name = "flat R3", speed = 0, hop = 30},
            {name = "flat4|invert held at 2", speed = 4, hop = 30, trick = "invert", at = 2, hold = true}} do
            local on = Walk.walk(table.clone(r))
            local off_r = table.clone(r); off_r.body = false
            local off = Walk.walk(off_r)
            check(on.body ~= nil and off.body == nil, r.name .. ": one walk draws the body and one does not")
            check(#on.lines == #off.lines, r.name .. ": the same lines")
            for i, line in on.lines do check(off.lines[i] == line, r.name .. ": line " .. i .. " the same: " .. line) end
            local a, b = on.takeoff, off.takeoff
            check(a and b, r.name .. ": both take off")
            for i = 1, 3 do check(a.v[i] == b.v[i], r.name .. ": the take-off velocity is the same, exactly") end
            for i = 1, 4 do check(a.q[i] == b.q[i], r.name .. ": the take-off pitch (the orientation) is the same, exactly") end
            if a.w then for i = 1, 3 do check(a.w[i] == b.w[i], r.name .. ": the take-off turn rate is the same") end end
            check(a.y == b.y and on.touch == off.touch, r.name .. ": the same height and the same touch")
        end
    end)

    test("the charge sinks the rider by how far it is charged, and the pop springs him up by the hop's strength", function()
        -- Input's preload rises over 7 steps (.12 s) and holds 25 more, as a flick waiting on the stick.
        local cues = flight({n0 = 40, charge = function(i) return i > 8 and math.min(1, (i - 8) / 7) or 0 end, strength = .8, air = 30,
            ts = function(k) return 31 - k end})
        local b = RB.new({stance = false})
        local before_pop, crouch_at_pop, pop_hips, early = nil, nil, {}, nil
        for i, c in cues do
            local was = own(b)
            b:step(c)
            check(len(sub(own(b), was)) <= RB.HIP_STEP + 1e-12, "step " .. i .. ": within the cap")
            if i == 11 then early = b.offsets.crouch end
            if i == 40 then before_pop = {crouch = b.offsets.crouch, lean = b.offsets.lean} end
            if i >= 41 and i <= 44 then pop_hips[#pop_hips + 1] = b.hop.hip end
            if i == 41 then crouch_at_pop = b.offsets.crouch end
        end
        check(early > 0 and early < .5 * H.charge.crouch, "part of a charge, part of the crouch: " .. early)
        check(math.abs(before_pop.crouch - H.charge.crouch) < .003 and math.abs(before_pop.lean - H.charge.lean) < .005,
            string.format("held at full charge: crouch %.4f, lean %.4f", before_pop.crouch, before_pop.lean))
        check(crouch_at_pop < before_pop.crouch, "the pop lets the crouch go at once")
        for k = 2, #pop_hips do check(pop_hips[k] > pop_hips[k - 1], "the hips rise through the pop") end
        check(pop_hips[#pop_hips] > .6 * H.pop.hip * .8 and pop_hips[#pop_hips] <= H.pop.hip * .8 + 1e-12,
            string.format("up by the strength: %.4f of %.4f", pop_hips[#pop_hips], H.pop.hip * .8))
        local rec = b:flight()
        check(rec and math.abs(rec.charge - before_pop.crouch) < 1e-9, "the record's charge is the deepest charge crouch")
        -- A charge let go with no hop: the rider sinks and comes back, and nothing flew, so there is no record.
        local c2 = RB.new({stance = false})
        for i = 1, 90 do
            c2:step({serial = tostring(i), h = STEP, charge = i <= 12 and 1 or 0, popped = false, airborne = false, air_steps = 0, speed = 0})
        end
        check(c2.offsets.crouch == 0 and c2.offsets.lean == 0 and c2.record == nil and c2:flight() == nil,
            "a charge let go settles back to exactly nothing and leaves no Body line")
    end)

    test("the tuck in the air, the reach to the touch, the absorb and the way back to nothing", function()
        local cues, touch = flight({air = 30, ts = function(k) return 31 - k end, vy = -3})
        local b = RB.new({stance = false})
        local tuck_peak, reach, after = 0, nil, {}
        for i, c in cues do
            b:step(c)
            if c.airborne and (c.touch_steps or 99) > H.reach.from then tuck_peak = math.max(tuck_peak, b.offsets.crouch) end
            if c.airborne and math.floor(c.touch_steps + .5) == H.reach.at then reach = {crouch = b.offsets.crouch, hip = b.hop.hip, lean = b.hop.lean} end
            if i >= touch then after[#after + 1] = b.offsets.crouch end
        end
        local want = H.tuck.crouch + H.tuck.per_strength
        check(tuck_peak > .9 * want and tuck_peak <= want + 1e-12, string.format("the tuck %.4f toward %.4f", tuck_peak, want))
        check(reach and math.abs(reach.crouch - H.reach.crouch) < 1e-9 and math.abs(reach.hip - H.reach.hip) < 1e-9
            and math.abs(reach.lean - H.reach.lean) < 1e-9, "the reach is all there two steps out")
        local d = depth(-3)
        local most = 0
        for _, x in after do most = math.max(most, x) end
        check(math.abs(most - d) <= .001, string.format("the absorb sinks %.4f, by the formula %.4f", most, d))
        check(after[#after] == 0 and b.offsets.lean == 0 and b.hop.hip == 0, "back to exactly nothing within a second")
        local back = nil
        for k, x in after do if x == 0 and back == nil then back = k end end
        local rec = b:flight()
        check(rec.absorb == d and rec.reach_step == 29 and rec.touch_step == 31 and rec.tuck >= tuck_peak,
            "the record: " .. tostring(RB.body_line(rec)))
        print(string.format("MEASURE hop synthetic: tuck %.4f, absorb %.4f for 3 m/s, back to nothing %d steps after the touch", tuck_peak, most, back or -1))
    end)

    test("with no steps to the touch there is no reach: the tuck holds to the touch and the absorb still lands", function()
        local cues, touch = flight({air = 30, vy = -3})
        local b = RB.new({stance = false})
        local at_touch = nil
        for i, c in cues do
            b:step(c)
            if i == touch - 1 then at_touch = b.offsets.crouch end
        end
        local rec = b:flight()
        check(rec.reach_step == nil and at_touch > H.tuck.crouch, "no reach: tucked at the last air step, " .. at_touch)
        check(math.abs(rec.absorb - depth(-3)) < 1e-12, "and the absorb on the real touch")
        check(RB.body_line(rec):find("reach - of touch 31", 1, true) ~= nil, RB.body_line(rec))
    end)

    test("a late or vanishing landing estimate cannot fling the rider out of a tuck", function()
        for _, path in {"touch", "lost", "revised", "moved"} do
            local cues = flight({n0 = 140, speed = 4, air = path == "touch" and 30 or 40, vy = -3,
                ts = function(k)
                    if path == "moved" then return k <= 30 and 32 - k or 41 - k end
                    if path == "revised" and k == 29 then return 8 end
                    if k == 30 then return 1 end
                end})
            local b = RB.new()
            local at, high
            for _, c in cues do
                b:step(c)
                local rider = b:rider()
                if c.air_steps >= 30 and c.air_steps <= 38 then
                    local out = assert(MP.compose({bike = BIKE, articulation = {crank_phase = LEVEL}, rider = rider}))
                    local y = out.diagnostics.hip_local[2]
                    at, high = at or y, math.max(high or y, y)
                    check(b.hop.crouch >= 0 and b.hop.lean >= H.reach.lean - 1e-9,
                        path .. ": springs stay within the landing pose")
                end
            end
            check(high <= at + .0005, string.format("%s: hips rose %.1f mm after the last prediction", path, (high - at) * 1000))
            if path == "touch" then
                check(b:flight().reach_step == nil and b:flight().absorb == depth(-3),
                    "partial reach blends directly into impact absorption")
            end
        end
    end)

    test("a landing hop cuts the absorb into the pop", function()
        for _, at in {0, 2} do
            local cues, touch = flight({air = 30, ts = function(k) return 31 - k end, vy = -4, landing_pop = at})
            local b = RB.new({stance = false})
            local phases, crouch = {}, {}
            for i, c in cues do
                local was = own(b)
                b:step(c)
                check(len(sub(own(b), was)) <= RB.HIP_STEP + 1e-12, "within the cap")
                phases[i], crouch[i] = b.hop.phase, b.offsets.crouch
            end
            local rec = b:flight()
            if at == 0 then
                check(rec.absorb_cut == true and rec.absorb == nil and phases[touch] == "pop", "a pop on the touch step: no absorb, the pop")
                check(RB.body_line(rec):find("absorb cut", 1, true) ~= nil, RB.body_line(rec))
            else
                check(rec.absorb == depth(-4) and phases[touch] == "absorb" and phases[touch + at] == "pop" and b.hop.absorb == nil,
                    "a pop two steps into the absorb cuts it: " .. tostring(phases[touch + at]))
                check(crouch[touch + at + 1] < crouch[touch + at], "and the crouch comes up from where the absorb had it")
                check(phases[touch + at + H.pop.steps] ~= "absorb", "and the absorb does not come back after the pop: "
                    .. tostring(phases[touch + at + H.pop.steps]))
            end
        end
    end)

    test("the tuck and the reach fade by the Invert's lay-over, inside the cap; on the ground nothing fades", function()
        local cues, touch = flight({air = 30, ts = function(k) return 31 - k end})
        local function run(roll)
            local b = RB.new({stance = false})
            local at, most = nil, 0
            for i, c in cues do
                local was = own(b)
                b:step(c, c.airborne and roll(c.air_steps) or nil)
                most = math.max(most, len(sub(own(b), was)))
                if i == 25 then at = b.offsets.crouch end
            end
            return at, most, b
        end
        local full = run(function() return 0 end)
        local laid = run(function() return PI / 2 end)
        local half = run(function() return -PI / 4 end)
        check(full > .05 and laid == 0 and math.abs(half - full / 2) < 1e-9, string.format("tuck %.4f, laid over 0: %.4f, half: %.4f", full, laid, half))
        -- An Invert entered and recovered over the air (as the adapter's .19 s and .14 s): the cap holds the hips.
        local _, most = run(function(k) return PI / 2 * (k < 4 and 0 or k < 15 and (k - 4) / 11 or k < 20 and 1 or k < 28 and 1 - (k - 20) / 8 or 0) end)
        check(most <= RB.HIP_STEP + 1e-12, string.format("through an Invert the body's hips move %.2f mm a tick at most", most * 1000))
        -- With no record of air, a roll changes nothing on the ground.
        local g = RB.new({stance = false})
        g.hop.crouch = .05
        g:step(cue(1, 0, false), PI / 2)
        check(g.offsets.crouch > 0, "on the ground a roll fades nothing")
    end)

    test("a released foot's knee floor is kept under the hop's crouch", function()
        local seated = fresh()
        local worst_raise = 0
        for k = 0, 71 do
            local b = body_at(0)
            b.offsets.crouch = H.tuck.crouch + H.tuck.per_strength
            local rider = b:rider(nil, nil)
            local out = assert(MP.compose({bike = BIKE, articulation = {crank_phase = k * 2 * PI / 72, release_right_foot = 1}, rider = rider}))
            local d = out.diagnostics
            check(d.limbs.left_leg.interior_degrees >= 50 - 1e-6, "the held foot's knee keeps its floor")
            check(d.fit <= 1e-9 and not d.limbs.left_leg.clamped, "the held foot stays on its pedal")
            worst_raise = math.max(worst_raise, d.knee_raise)
            measure(out, seated, "crank " .. k)
        end
        check(seated.ankle <= .001, "the held foot's ankle is on the pedal and the released one where it parks")
        print(string.format("MEASURE hop tuck with a foot let go: the knee floor raises the hips %.1f mm at most", worst_raise * 1000))
    end)

    test("the nose manual's knees keep 8.5 cm off the bars with a charge's crouch", function()
        -- A Body held at a full charge (from a stop and on the stance at 4 m/s), its rider over a nose manual's
        -- fields (nose 1: Ride holds the hips forward only in a nose manual, as the stance's own case above) at both
        -- level cranks, holds .04 to .25 m, Ride's standing 0 to 1, over 0 to 1. The
        -- charge's crouch fades out where the hips are far forward (RB.HOP.nose); without that fade the knees came to
        -- 8.26 cm at a .25 hold all the way over.
        local least, at, faded = 9, nil, 0
        -- (From a stop the charge stands the rider up, RB.STANCE, so the charge is held 200 steps for the stance to come.)
        for _, speed in {0, 4} do
            local b = RB.new()
            for i = 1, 400 do
                b:step({serial = tostring(i), h = STEP, charge = i > 200 and 1 or 0, popped = false, airborne = false, air_steps = 0, speed = speed, pedalling = false})
            end
            check(math.abs(b.offsets.crouch - H.charge.crouch) < 1e-9, "held at a full charge: " .. b.offsets.crouch)
            for _, crank in {LEVEL, LEVEL + PI} do
                for si = 4, 25 do
                    for st = 0, 10, 2 do
                        for ov = 0, 10, 5 do
                            for _, nose in {1} do
                                local manual = MP.manual_rider(-si / 100, st / 10, nose, ov / 10)
                                local rider = b:rider(manual, st / 10)
                                if (rider.crouch or 0) < H.charge.crouch then faded += 1 end
                                local out = assert(MP.compose({bike = BIKE, articulation = {crank_phase = crank}, rider = rider}))
                                local a, c = out.targets.grips[2], out.targets.grips[1]
                                for _, name in {"left_leg", "right_leg"} do
                                    local p = out.planned[name]
                                    local l = math.min(segment(p.root, p.middle, a, c) - BAR_RADIUS, segment(p.middle, p.tip, a, c) - BAR_RADIUS)
                                    if l < least then least, at = l, string.format("speed %d hold %.2f standing %.1f over %.1f nose %d", speed, si / 100, st / 10, ov / 10, nose) end
                                end
                            end
                        end
                    end
                end
            end
        end
        check(least >= .085, string.format("level cranks, holds to .25, a full charge's crouch: the knees %.4f off the bars (%s)", least, tostring(at)))
        check(faded > 0, "the far holds fade the crouch")
        -- Near holds keep the whole charge: a .10 m hold, no nose.
        local b = RB.new()
        b.offsets.crouch = H.charge.crouch
        check(b:rider(MP.manual_rider(-.10, .5), .5).crouch == H.charge.crouch, "a near hold keeps the charge's whole crouch")
        print(string.format("MEASURE nose manual with a charge's crouch: knees %.4f off the bars at worst (%s); %d of the points faded", least, tostring(at), faded))
    end)

    test("a coasting hop's cost: its full composes, then the memo maps the coast again", function()
        local out = Walk.walk({name = "cost|flat4 flick", speed = 4, hop = 30, flick = true, trace = false})
        local api = recording_api()
        local poser = MP.new(api)
        check(poser:mount(0).ok == true, "the poser mounts")
        local body = RB.new()
        body.w, body.target = 1, 1
        body.offsets = body:offsets_of()
        local full_at = {}
        local last = out.touch + 40
        for j = 0, last do
            local cu, p = out.cues[j], out.poses[j] or {}
            body:step(cu, p.trick_roll)
            local a = {crank_phase = LEVEL, steer = 0}
            check(poser:tick(j * STEP, {bike = BIKE, articulation = a, rider = body:rider(nil, nil)}).ok == true, "tick " .. j)
            full_at[j] = (poser.memo_misses or 0) + (poser.memo_skips or 0)
            body:count_composes(full_at[j])
        end
        -- Rest after the walk: the coast settles, and then every tick is a memo hit.
        local n = last
        local hits_before
        for i = 1, 60 do
            n += 1
            body:step(cue("rest" .. i, 4, false))
            poser:tick(n * STEP, {bike = BIKE, articulation = {crank_phase = LEVEL, steer = 0}, rider = body:rider(nil, nil)})
            if i == 40 then hits_before = {poser.memo_hits, (poser.memo_misses or 0) + (poser.memo_skips or 0)} end
        end
        local total = (poser.memo_misses or 0) + (poser.memo_skips or 0)
        check(total == hits_before[2] and poser.memo_hits == hits_before[1] + 20, "settled, the last 20 ticks are memo hits")
        local rec = body:flight()
        check(rec and rec.composes > 0 and rec.composes <= total, "the record counts the flight's full composes: " .. tostring(rec and rec.composes))
        print(string.format("MEASURE hop cost: a coasting flick hop composes %d times in full from the charge to rest (%d of them before the touch)", total - 1, rec.composes))
    end)

    test("Core prints the Body line beside the flight line and the landing line, once a flight, and their text is as it was", function()
        local function fly(with_body)
            local k = CoreFixture(true, {log = true}); k.start()
            k.presented_pose = {steer = 0, crank_phase = LEVEL}
            local cues, touch = flight({air = 30, ts = function(i) return 31 - i end, vy = -3})
            local record = table.freeze({number = 1, air = .5, rise = .3, up = 2.5, hop = "quick", tricks = table.freeze({}),
                landing_rays = table.freeze({fresh = 30}), landing_decided = table.freeze({flat = 30, first_path_step = 1})})
            for i, c in cues do
                if i > touch + 3 then break end
                k.presented_body = with_body and table.freeze(c) or nil
                if i == touch then k.air_tricks = table.freeze({last_flight = record}) end
                k.tick(17)
            end
            return k
        end
        local k, plain = fly(true), fly(false)
        check(#plain.logs == 2 and #k.logs == 3, "with a body cue a third line: " .. #k.logs .. " against " .. #plain.logs)
        check(k.logs[1] == plain.logs[1] and k.logs[2] == plain.logs[2], "the flight line and the landing line are as they were")
        check(k.logs[2]:sub(1, 20) == "[BMX] Landing rays: " and k.logs[3]:sub(1, 12) == "[BMX] Body: ", "in that order: " .. tostring(k.logs[3]))
        local b = RB.new()
        local cues, touch = flight({air = 30, ts = function(i) return 31 - i end, vy = -3})
        for i = 1, touch do b:step(table.freeze(cues[i])) end
        check(k.logs[3] == RB.body_line(b:flight()), "the line is the flight's record: " .. k.logs[3])
        check(k.logs[3]:find("reach step 29 of touch 31, absorb " .. string.format("%.1f", depth(-3) * 100) .. " cm", 1, true) ~= nil, k.logs[3])
        print("MEASURE Body line: " .. k.logs[3])
    end)

    ------------------------------------------------------------------- the fixer's review (round nineteen)
    -- The rider against himself, with the fit suite's radii (mounted_pose_fit_continuity_tests): a forearm .045, a thigh
    -- .075, a shin .05 and the torso .13, so a forearm meets the torso at .175, a thigh at .12 and a shin at .10, and the
    -- thighs each other at .14 and the shins at .10.
    local function bodies_of(out)
        local P = out.planned
        local hips, chest, neck = arr(out.targets.hips), P.torso[45].position, P.torso[101].position
        local arm_torso, arm_leg = 9, 9
        for _, arm in {"left_arm", "right_arm"} do
            local A = P[arm]
            arm_torso = math.min(arm_torso, segment(A.middle, A.tip, hips, chest) - .175, segment(A.middle, A.tip, chest, neck) - .175)
            for _, leg in {"left_leg", "right_leg"} do
                local L = P[leg]
                arm_leg = math.min(arm_leg, segment(A.middle, A.tip, L.root, L.middle) - .12, segment(A.middle, A.tip, L.middle, L.tip) - .10)
            end
        end
        local LL, RL = P.left_leg, P.right_leg
        local legs = math.min(segment(LL.root, LL.middle, RL.root, RL.middle) - .14, segment(LL.middle, LL.tip, RL.middle, RL.tip) - .10)
        return arm_torso, arm_leg, legs
    end
    test("a One Footer clears the planted leg through entry and recovery", function()
        local channels = Adapter.channels
        local foot, bar = channels.OneFoot, channels.Model.new(true)
        local legs, arms, peak, height = 9, 9, 0, 0
        local paused = true
        for _, side in {"left", "right"} do
            local index = side == "left" and 1 or 2
            for _, stance in {0, .5, 1} do
                local rider = body_at(stance):rider(nil, nil)
                for _, steer in {-.35, .35} do
                    for k = 0, 11 do
                        local state = foot.advance(foot.new(), STEP, false, true, false, true, true, side)
                        local last
                        for i = 0, 19 do
                            state = foot.advance(state, STEP, false, false, i == 0, i > 0, true, side)
                            if i == 10 or i == 11 then paused = paused and state.release == 1 end
                            local t = channels.Model.target(bar, nil, nil, state)
                            local a = {crank_phase = LEVEL + k * PI / 6, steer = steer,
                                release_left_foot = t.release_left_foot, release_right_foot = t.release_right_foot,
                                left_foot_target = t.left_foot_target, right_foot_target = t.right_foot_target}
                            local plan = assert(MP.compose({bike = BIKE, articulation = a, rider = rider}))
                            local _, arm, leg = bodies_of(plan)
                            arms, legs = math.min(arms, arm), math.min(legs, leg)
                            local ankle = arr(plan.targets.ankles[index])
                            if last then peak = math.max(peak, len(sub(ankle, last))) end
                            height = math.max(height, ankle[2] - G.bottom_bracket[2] - MP.CONTACTS.ankle_from_sole)
                            last = ankle
                        end
                    end
                end
            end
        end
        check(paused, "a tapped foot pauses at full extension before it comes back")
        check(legs > .02 and arms > 0, string.format("leg and forearm gaps %.4f %.4f", legs, arms))
        check(height > .29 and height < .31, string.format("free sole reaches %.3f m above the bottom bracket", height))
        check(peak < .11, string.format("ankle moves %.1f cm in one tick", peak * 100))
    end)

    test("tailwhip clears the saddle and legs as both feet leave and catch", function()
        local channels = Adapter.channels
        local model, seat = channels.Model, G.capsules[5]
        local out, back = {0, 0, 0}, {0, 0, 0}
        local knees, arms, sole = 9, 9, 9
        local slope = MP.DEFAULT_RIG.foot_slope
        local function run(w, steer, crank, direction, ticks)
            local rider = body_at(w):rider(nil, nil)
            local bar, last = model.new(true), nil
            local state = model.advance(model.new(true), STEP, false, "none", true, channels.tail_seconds, true)
            for i = 0, 21 + ticks do
                state = model.advance(state, STEP, false, i == 0 and direction or "none", true, channels.tail_seconds, true, ticks * .015)
                local t = model.target(bar, state)
                local a = {crank_phase = crank, steer = steer, tailwhip = t.tailwhip, tailwhip_release = t.tailwhip_release,
                    release_left_foot = t.release_left_foot, release_right_foot = t.release_right_foot}
                local plan = assert(MP.compose({bike = BIKE, articulation = a, rider = rider}))
                local _, arm, leg = bodies_of(plan)
                arms, knees = math.min(arms, arm), math.min(knees, leg)
                -- Rotate the seat capsule with the frame, lifting its top to the measured
                -- saddle height. Compare a level shoe sole from 6 cm behind to 15 cm ahead.
                local q = MP.math.axis_angle(G.steering_axis, t.tailwhip)
                local function cap(p)
                    local v = sub({p[1], MP.CONTACTS.seat_top - seat.radius, p[3]}, G.steering_pivot)
                    local d = MP.math.turn(q, v)
                    return {d[1] + G.steering_pivot[1], d[2] + G.steering_pivot[2], d[3] + G.steering_pivot[3]}
                end
                local A, B = cap(seat.a), cap(seat.b)
                local peak = i < 17 and out or back
                for _, side in {"left_leg", "right_leg"} do
                    local l = plan.planned[side]
                    local d = MP.math.turn(l.tip_rotation, {math.cos(slope), -math.sin(slope), 0})
                    local function shoe(x) return {l.tip[1] + x*d[1], l.tip[2] - .04 + x*d[2], l.tip[3] + x*d[3]} end
                    if t.tailwhip_release > 0 then
                        sole = math.min(sole, segment(shoe(-.06), shoe(.15), A, B) - seat.radius - .05)
                    end
                    if last then
                        peak[1] = math.max(peak[1], len(sub(l.tip, last.planned[side].tip)))
                        peak[2] = math.max(peak[2], len(sub(l.middle, last.planned[side].middle)))
                    end
                end
                if last then
                    for id, joint in pairs(plan.pose) do
                        local u, v = joint.place.rotation, last.pose[id].place.rotation
                        local cosine = math.abs(dot(u, v) + u[4]*v[4])
                        peak[3] = math.max(peak[3], 2 * math.deg(math.acos(math.min(1, cosine))))
                    end
                end
                last = plan
            end
        end
        for _, w in {0, .5, 1} do
            for _, side in {-1, 1} do
                for _, crank in {0, PI/12, LEVEL, PI} do
                    run(w, side * .35, crank, side < 0 and "left" or "right", 2)
                    run(w, -side * .35, crank, side < 0 and "left" or "right", 4)
                end
            end
        end
        check(knees > .015 and arms > 0 and sole > 0, string.format("leg, forearm and sole gaps %.4f %.4f %.4f", knees, arms, sole))
        check(out[1] < .26 and out[2] < .23 and out[3] < 65, string.format("entry ankle, knee and turn %.4f %.4f %.1f", unpack(out)))
        check(back[1] < .18 and back[2] < .16 and back[3] < 45, string.format("catch ankle, knee and turn %.4f %.4f %.1f", unpack(back)))
    end)

    -- What a step of Body:rider adds to the drawn hips over the manual's own (the crouch's share in y).
    local function added(rider, manual)
        local bh, bc = manual and manual.hip_offset or {0, 0, 0}, manual and manual.crouch or 0
        local rh, rc = rider and rider.hip_offset or bh, rider and rider.crouch or bc
        return {rh[1] - bh[1], rh[2] - bh[2] - (rc - bc), rh[3] - bh[3]}
    end

    test("a let-go foot fades the hop's body, so a tucked leg never folds across the other one", function()
        -- A One Footer and a tailwhip let go in the air of a 30-step hop on the stance at 4 m/s (released over 8 steps
        -- from air step 6, held, back over 8 steps from air step 19), composed at 24 crank phases and steer -0.3 to
        -- 0.3: the legs against each other, against the same air with no hop's body. As the review found it, the tuck
        -- took the One Footer's free knee 6.6 cm over the bike's midline (thighs 12.2 cm into each other against 2.7)
        -- and swapped a tailwhip's knees (14.0 against 12.2).
        local cues = flight({n0 = 140, speed = 4, air = 30, ts = function(k) return 31 - k end, vy = -3})
        local function release(k)
            if k < 6 then return 0 end
            if k < 14 then return (k - 5) / 8 end
            if k <= 18 then return 1 end
            return math.max(0, 1 - (k - 18) / 8)
        end
        local worse, at, tucked, whip_legs = 9, nil, 0, 9
        do
            local b = RB.new()
            for _, c in cues do b:step(c); if c.airborne then tucked = math.max(tucked, b.offsets.crouch) end end
        end
        for _, kind in {"one footer", "tailwhip"} do
            for _, steer in {-.3, 0, .3} do
                for ph = 0, 23 do
                    local body, plain = RB.new(), RB.new({hop = false})
                    for _, c in cues do
                        local r = c.airborne and release(c.air_steps) or 0
                        body:step(c, nil, r); plain:step(c, nil, r)
                        if c.airborne then
                            local a = {crank_phase = ph * PI / 12, steer = steer}
                            if kind == "one footer" then a.release_right_foot = r else a.tailwhip, a.tailwhip_release = PI * r, r end
                            local _, _, legs = bodies_of(assert(MP.compose({bike = BIKE, articulation = a, rider = body:rider(nil, nil)})))
                            local _, _, legs0 = bodies_of(assert(MP.compose({bike = BIKE, articulation = a, rider = plain:rider(nil, nil)})))
                            if kind == "tailwhip" and r == 1 then whip_legs = math.min(whip_legs, legs) end
                            if legs - legs0 < worse then worse, at = legs - legs0, string.format("%s steer %.1f phase %d air %d release %.3f", kind, steer, ph, c.air_steps, r) end
                        end
                    end
                end
            end
        end
        check(tucked > .05, string.format("with both feet on, the tuck is drawn: %.4f m", tucked))
        check(worse >= -.001, string.format("the legs are never nearer each other than with no hop's body: %.2f cm (%s)", worse * 100, tostring(at)))
        check(whip_legs > .015, string.format("both feet clear of the pedals, tailwhip legs %.1f cm apart", whip_legs * 100))
        -- All the way let go, none of the hop's body is drawn.
        local b = RB.new({stance = false})
        for i, c in cues do b:step(c, nil, c.airborne and 1 or 0); if c.airborne then check(b.offsets.crouch == 0 and b.hop.hip == 0, "let go: nothing") end end
        print(string.format("MEASURE hop's body with a foot let go: the legs %.2f cm against no hop's body at worst (%s)", worse * 100, tostring(at)))
    end)

    test("seated or part way up, the hop's crouch keeps the forearms off the thighs and out of the torso", function()
        -- The deepest the hop's body asks (the tuck's 8 cm and lean, and a 2 m drop's 10 cm absorb) at stance weights 0
        -- to 1 in eighths, both hands on and either let go (a One Hander), 72 crank phases, steer -0.3 to 0.3: a forearm
        -- against the thighs, shins and torso, against the same weight with no hop's body (or 0 if that is in already).
        -- As the review found it, a seated hop's knee came up into the forearm, 4.2 cm (clear by 1.1 with none).
        local worse_leg, worse_torso, at_leg, at_torso, composed = 9, 9, nil, nil, 0
        for wi = 0, 8 do
            local w = wi / 8
            for _, depth in {"tuck", "absorb"} do
                local b = RB.new()
                b.w, b.target = w, 1
                b.hop.crouch = depth == "tuck" and H.tuck.crouch + H.tuck.per_strength or H.absorb.most
                b.hop.lean = depth == "tuck" and H.tuck.lean or H.absorb.lean * H.absorb.most
                b.offsets = b:offsets_of()
                check(math.abs(b.offsets.crouch - b.hop.crouch * RB.seat_share(w)) < 1e-12, "the crouch by the stance's weight")
                local rider, rider0 = b:rider(nil, nil), body_at(w):rider(nil, nil)
                for _, hands in {{}, {release_right_hand = 1}, {release_left_hand = 1}} do
                    for _, steer in {-.3, 0, .3} do
                        for k = 0, 71 do
                            local a = table.clone(hands); a.crank_phase = k * 2 * PI / 72; a.steer = steer
                            local at, al = bodies_of(assert(MP.compose({bike = BIKE, articulation = a, rider = rider})))
                            local at0, al0 = bodies_of(assert(MP.compose({bike = BIKE, articulation = a, rider = rider0})))
                            composed += 1
                            local label = string.format("w %.3f %s hands %s steer %.1f crank %d", w, depth, next(hands) or "on", steer, k)
                            if al - math.min(0, al0) < worse_leg then worse_leg, at_leg = al - math.min(0, al0), label end
                            if at - math.min(0, at0) < worse_torso then worse_torso, at_torso = at - math.min(0, at0), label end
                        end
                    end
                end
            end
        end
        check(composed == 9 * 2 * 3 * 3 * 72, "every pose: " .. composed)
        check(worse_leg >= -.001, string.format("a forearm keeps off the thighs and shins: %.2f cm (%s)", worse_leg * 100, tostring(at_leg)))
        check(worse_torso >= -.001, string.format("and out of the torso: %.2f cm (%s)", worse_torso * 100, tostring(at_torso)))
        check(RB.seat_share(0) == 0 and RB.seat_share(1) == 1 and RB.seat_share(.5, false) == 1, "none seated, all of it standing")
        print(string.format("MEASURE hop's crouch by the stance: a forearm %.2f cm off the legs (%s) and %.2f cm off the torso (%s) at worst, against no hop's body",
            worse_leg * 100, tostring(at_leg), worse_torso * 100, tostring(at_torso)))
    end)

    test("a hop or its charge stands the rider up, and the stance holds in the air", function()
        local b = RB.new()
        for i = 1, 60 do b:step(cue(i, 0, false)) end
        check(b.target == 0 and b.w == 0, "stopped, seated")
        b:step({serial = "c", h = STEP, charge = .5, popped = false, airborne = false, air_steps = 0, speed = 0, pedalling = false})
        check(b.target == 1, "a charge stands him up")
        local p = RB.new()
        for i = 1, 60 do p:step(cue(i, 0, false)) end
        p:step({serial = "p", h = STEP, charge = 0, popped = true, airborne = false, air_steps = 0, speed = 0, pedalling = false, strength = 1})
        check(p.target == 1, "so does a pop")
        for k = 1, 40 do p:step({serial = "a" .. k, h = STEP, charge = 0, popped = false, airborne = true, air_steps = k, speed = .5, pedalling = false}) end
        check(p.target == 1 and p.slow_steps == 0, "forty slow air steps do not sit him down")
        for k = 1, RB.STANCE.sit_steps do p:step(cue("g" .. k, .5, false)) end
        check(p.target == 0, "thirty slow steps on the ground do")
    end)

    test("a roll off a ledge never borrows tuck from a previous hop", function()
        for _, strength in { .25, 1 } do
            local b = RB.new()
            local cues = flight({speed = 4, n0 = 140, air = 40, strength = strength, rest = 120})
            for _, c in cues do b:step(c) end
            local record = b:flight()
            check(math.abs(record.tuck - (H.tuck.crouch + H.tuck.per_strength * strength)) < .001,
                "the hop still draws its own strength")
            for k = 1, 40 do
                b:step({serial = "drop" .. k, h = STEP, airborne = true, speed = 4, air_steps = k})
            end
            local drawn = b:rider(nil, nil).crouch
            check(math.abs(drawn - H.tuck.crouch) < .001,
                string.format("drop after a %.2f hop: %.1f mm of tuck", strength, drawn * 1000))
        end
    end)

    test("with a manual under it, what the body adds moves the drawn hips 20 mm a tick at most", function()
        -- The review's synthetic rides: a hop out of a held manual, one in a manual easing out and a 1 m drop landed in
        -- a held manual, on the stance at 4 m/s; what Body:rider adds to the manual's hips each step, and the composed
        -- hips at 4 crank phases and steer -0.3 and 0.3. As the review found them, 27.4, 23.7 and 32.9 mm a tick.
        local rides = {
            {name = "a hop out of a held manual", shift = .12, standing = 1, vy = -2.8, air = 30},
            {name = "a hop in an easing manual", shift = .06, standing = .5, vy = -2.8, air = 30},
            {name = "a 1 m drop landed in a held manual", shift = .15, standing = 1, vy = -4.4, air = 34},
        }
        local report = {}
        for _, m in rides do
            local cues = flight({n0 = 140, speed = 4, air = m.air, ts = function(k) return m.air + 1 - k end, vy = m.vy,
                charge = function(i) return i > 132 and math.min(1, (i - 132) / 7) or 0 end})
            local manual = MP.manual_rider(m.shift, m.standing)
            local most, most_drawn = 0, 0
            for _, steer in {-.3, .3} do
                for ph = 0, 3 do
                    local b = RB.new()
                    local last, last_hip
                    for i, c in cues do
                        b:step(c)
                        local rider = b:rider(manual, m.standing)
                        local now = added(rider, manual)
                        if last and i > 100 then most = math.max(most, len(sub(now, last))) end
                        last = now
                        if i > 125 then
                            local o = assert(MP.compose({bike = BIKE, articulation = {crank_phase = ph * PI / 2, steer = steer}, rider = rider}))
                            if last_hip then most_drawn = math.max(most_drawn, len(sub(o.diagnostics.hip_local, last_hip))) end
                            last_hip = o.diagnostics.hip_local
                        end
                    end
                end
            end
            check(most <= RB.HIP_STEP + 1e-9, string.format("%s: the body adds %.2f mm a tick at most", m.name, most * 1000))
            report[#report + 1] = string.format("%s %.1f mm (composed %.1f)", m.name, most * 1000, most_drawn * 1000)
        end
        -- Asked twice on one step, the same rider.
        local b = body_at(1)
        b.hop.crouch = .08; b.offsets = b:offsets_of()
        b:step(cue(1, 4, false))
        local manual = MP.manual_rider(.12, 1)
        local r1, r2 = b:rider(manual, 1), b:rider(manual, 1)
        local d = {}
        same(r1, r2, "rider", d)
        check(#d == 0, "the same step's rider twice: " .. table.concat(d, "; "))
        print("MEASURE manual cap: " .. table.concat(report, "; "))
    end)

    test("coming forward over the bars keeps the elbows moving smoothly", function()
        -- A hop into a nose manual can drive the hips forward before the rider has finished
        -- standing up. Vary that delay, then let go at full standing with the cranks level.
        local b = body_at(1)
        for _, steer in {-.6, -.3, -.15, 0, .15, .3, .6} do
            local most, bend, torso, legs = 0, 0, 9, 9
            for _, over in {0, .5, 1} do
                for _, delay in {0, 3, 7, 12} do
                    local prev
                    for i = 0, 36 do
                        local shift = -math.min(.30, .025 * math.min(i, 36 - i))
                        local s = math.clamp((i - delay) / 15, 0, 1)
                        local rider = b:rider(MP.manual_rider(shift, s, 1, over), s, 1)
                        local o = assert(MP.compose({bike = BIKE, articulation = {crank_phase = LEVEL, steer = steer}, rider = rider}))
                        for _, arm in {"left_arm", "right_arm"} do
                            if prev then most = math.max(most, len(sub(o.planned[arm].middle, prev[arm].middle))) end
                            bend = math.max(bend, o.diagnostics.limbs[arm].swing_degrees)
                        end
                        local at, al = bodies_of(o)
                        torso, legs = math.min(torso, at), math.min(legs, al)
                        prev = o.planned
                    end
                end
            end
            check(most < .045, string.format("steer %.2f, elbow moved %.1f mm in one step", steer, most * 1000))
            check(bend < math.deg(MP.STANCE.max_wrist_bend) + .1, string.format("steer %.2f, wrist bent %.2f degrees", steer, bend))
            check(torso > 0 and legs > 0, string.format("steer %.2f, forearm clearance %.3f torso and %.3f legs", steer, torso, legs))
        end
    end)

    test("in a nose manual the body's crouch fades out by its share, so the wrist and forearm are as the manual has them", function()
        -- Over the bars (Ride's rider_nose 1, all the way over or up over), a full charge's crouch: as the review found
        -- it, the wrist went from 96.8 degrees (today's, past max_wrist_bend) to 107.5 and a forearm from 3.3 cm into
        -- the torso to 6.2.
        local b = RB.new()
        for i = 1, 400 do
            b:step({serial = tostring(i), h = STEP, charge = i > 200 and 1 or 0, popped = false, airborne = false, air_steps = 0, speed = 4, pedalling = false})
        end
        check(math.abs(b.offsets.crouch - H.charge.crouch) < 1e-9, "held at a full charge")
        local worse_wrist, worse_torso = 0, 9
        for _, over in {0, .5, 1} do
            for _, shift in {-.12, -.2} do
                local manual = MP.manual_rider(shift, 1, 1, over)
                local rider = b:rider(manual, 1, 1)
                check((rider.crouch or 0) == (manual.crouch or 0), "a whole nose manual: no crouch of the body's")
                for _, steer in {-.3, 0, .3} do
                    for k = 0, 23 do
                        local a = {crank_phase = k * PI / 12, steer = steer}
                        local o = assert(MP.compose({bike = BIKE, articulation = a, rider = rider}))
                        local o0 = assert(MP.compose({bike = BIKE, articulation = a, rider = manual}))
                        for _, arm in {"left_arm", "right_arm"} do
                            worse_wrist = math.max(worse_wrist, o.diagnostics.limbs[arm].swing_degrees - o0.diagnostics.limbs[arm].swing_degrees)
                        end
                        worse_torso = math.min(worse_torso, bodies_of(o) - bodies_of(o0))
                    end
                end
            end
        end
        check(worse_wrist <= 1e-6 and worse_torso >= -1e-6, string.format("the wrist %.3f degrees and the forearm %.4f m worse than the manual's own", worse_wrist, worse_torso))
        -- Half in, half the crouch (by the nose alone: a .10 m hold keeps the hips short of the forward fade).
        local half = b:rider(MP.manual_rider(-.04, 1, .5, 0), 1, .5)
        check(math.abs(half.crouch - H.charge.crouch / 2) < 1e-9, "half in a nose manual, half the crouch: " .. tostring(half.crouch))
    end)

    test("the cap only guards: no step of the walker's flat, flick and kerb flights is capped, and few of the 2 m drop's", function()
        -- As the review found it, every flight's reach asked 34 to 49 mm a step and its absorb 21 to 25 (52 off the
        -- drop), so the cap bound on 3 to 8 steps of every flight and every Body line read 20.0 mm.
        local DROP = {at = 3.2, h0 = 2, h1 = 0, len = .05}
        local runs = {
            {name = "flat4 R3", speed = 4, hop = 30, most = 0},
            {name = "flat4 flick", speed = 4, hop = 30, flick = true, most = 0},
            {name = "kerb .2 at 4", speed = 4, hop = 30, terrain = Walk.true_kerb(4.0, .2), most = 0},
            {name = "drop2 at 4", speed = 4, hop = 30, terrain = DROP, most = 4},
        }
        local report = {}
        for _, r in runs do
            r.trace = false
            local out = Walk.walk(r)
            local b = RB.new()
            for j = 0, out.touch + 60 do
                local cu = out.cues[j]
                if cu then b:step(cu, out.poses[j] and out.poses[j].trick_roll) end
            end
            local f = b:flight()
            -- (The record closes on the touch; an absorb's capped steps come after it.)
            check(f ~= nil and f.capped <= b.capped_steps, r.name .. ": the flight's record counts the capped steps to the touch")
            check(b.capped_steps <= r.most, string.format("%s: %d steps capped (at most %d)", r.name, b.capped_steps, r.most))
            check(RB.body_line(f):find(string.format("capped on %d steps", f.capped), 1, true) ~= nil, "the Body line says so: " .. RB.body_line(f))
            report[#report + 1] = string.format("%s %d (hips %.1f mm)", r.name, b.capped_steps, b.hip_step_max * 1000)
        end
        -- The reach is a straight blend: equal steps from its first to all of it.
        local cues = flight({air = 30, ts = function(k) return 31 - k end, vy = -3})
        local b = RB.new({stance = false})
        local reach = {}
        for _, c in cues do
            b:step(c)
            if b.hop.phase == "reach" then reach[#reach + 1] = b.hop.crouch end
        end
        local steps = {}
        for i = 2, #reach do steps[#steps + 1] = reach[i] - reach[i - 1] end
        check(#steps >= H.reach.from - H.reach.at and math.abs(steps[1] - steps[H.reach.from - H.reach.at]) < 1e-9 and steps[#steps] == 0,
            string.format("the reach's crouch in equal steps, then held: %s", table.concat((function() local t = {} for _, s in steps do t[#t + 1] = string.format("%.4f", s) end return t end)(), " ")))
        print("MEASURE capped steps on the walker's flights: " .. table.concat(report, "; "))
    end)

    ------------------------------------------------------------------- R1-S1, the Invert's body
    -- The Invert as Core poses it: the bike frame rolled by trick_roll about the hips' pivot, the rider composed in it.
    local function rolled_bike(roll) return {root = {0, 0, 0}, rotation = Q.axis_angle({0, 0, 1}, roll)} end
    local function invert_rider(w, tuck, p)
        local b = body_at(w)
        if tuck then
            -- By the stance's weight, as Body:offsets_of draws it (RB.seat_share, the fixer's review).
            local seat = RB.seat_share(w)
            b.offsets.crouch = (H.tuck.crouch + H.tuck.per_strength) * (1 - p) * seat
            b.offsets.lean += H.tuck.lean * (1 - p) * seat
        end
        return b:rider(nil, nil)
    end
    -- How far the low forearm is from the torso: the fit suite's measure (less the torso's .13 and the forearm's .045)
    -- and the bare line distance.
    local function forearm_torso(out, low)
        local P = out.planned
        local A, hips, chest, neck = P[low], out.targets.hips, P.torso[45].position, P.torso[101].position
        local bare = math.min(segment(A.middle, A.tip, hips, chest), segment(A.middle, A.tip, chest, neck))
        return bare - .13 - .045, bare
    end

    test("the Invert's sweep: the counter-roll C keeps every hand and foot on, and this sweep alone would hold it to 31 degrees", function()
        -- This sweep alone holds C to 31 degrees (32 needs a 1.9 mm fit, below); the fit suite's Invert, with the bars
        -- swept lock to lock through a tapped Invert, holds it to 16 (mounted_pose.lua STANCE.invert_counter).
        local C_ = MP.STANCE.invert_counter
        check(math.abs(C_ - math.rad(16)) < 1e-12, "C is 16 degrees")
        do
            local roll = -PI / 2
            local over = assert(MP.compose({bike = rolled_bike(roll), articulation = {crank_phase = 0, steer = -.3, trick_roll = roll},
                rider = invert_rider(0, false, 1)}, {invert_counter = math.rad(32)}))
            local at31 = assert(MP.compose({bike = rolled_bike(roll), articulation = {crank_phase = 0, steer = -.3, trick_roll = roll},
                rider = invert_rider(0, false, 1)}, {invert_counter = math.rad(31)}))
            check(over.diagnostics.fit > .001 and at31.diagnostics.fit == 0, string.format("32 degrees needs a fit (%.4f m) and 31 none", over.diagnostics.fit))
        end
        local worst = fresh()
        local wrist, low_least, low_drop = 0, 9, 9
        local arm_floor = {torso = 9, leg = 9}
        for _, sign in {1, -1} do
            for _, lay in {0, 45, 90} do
                for _, steer in {-.3, 0, .3} do
                    for _, w in {0, 1} do
                        for _, tuck in {false, true} do
                            for k = 0, 71 do
                                local roll, p = sign * math.rad(lay), lay / 90
                                local a = {crank_phase = k * 2 * PI / 72, steer = steer, trick_roll = roll}
                                local label = string.format("lay %d sign %d steer %.1f stance %d tuck %s crank %d", lay, sign, steer, w, tostring(tuck), k)
                                local out = assert(MP.compose({bike = rolled_bike(roll), articulation = a, rider = invert_rider(w, tuck, p)}))
                                measure(out, worst, label)
                                for _, name in {"left_arm", "right_arm"} do wrist = math.max(wrist, out.diagnostics.limbs[name].swing_degrees) end
                                local low = sign > 0 and "right_arm" or "left_arm"
                                local fit_measure, bare = forearm_torso(out, low)
                                low_least = math.min(low_least, bare)
                                -- The fixer's review: by the fit suite's radii, as its own Invert now holds them.
                                local at_, al_ = bodies_of(out)
                                if at_ < arm_floor.torso then arm_floor.torso, arm_floor.torso_at = at_, label end
                                if al_ < arm_floor.leg then arm_floor.leg, arm_floor.leg_at = al_, label end
                                if lay > 0 then
                                    a.trick_roll = 0
                                    local rest = assert(MP.compose({bike = BIKE, articulation = a, rider = invert_rider(w, tuck, 0)}))
                                    low_drop = math.min(low_drop, fit_measure - forearm_torso(rest, low))
                                end
                            end
                        end
                    end
                end
            end
        end
        check(worst.poses == 2 * 3 * 3 * 2 * 2 * 72, "every pose composed: " .. worst.poses)
        check(worst.clamped == 0 and worst.fit <= 1e-9, string.format("no limb clamped (%s) and no fit %.6f", tostring(worst.clamped_at), worst.fit))
        check(worst.palm <= .001 and worst.ankle <= .001, string.format("palms %.5f and ankles %.5f off", worst.palm, worst.ankle))
        check(wrist <= math.deg(MP.STANCE.max_wrist_bend + 1e-3), string.format("the wrist bends %.2f degrees at most", wrist))
        check(worst.knee_min >= 50 - 1e-6 and worst.knee_max <= 176, string.format("knees %.2f to %.2f", worst.knee_min, worst.knee_max))
        -- Re-pinned on purpose (the fixer's review): the bare line distance (.04) could not fail, the forearm and torso
        -- capsules meeting at .175; held now by the fit suite's radii, both forearms clear of the torso and the legs.
        check(arm_floor.torso > 0 and arm_floor.leg > 0, string.format("the forearms %.2f cm off the torso (%s) and %.2f off the legs (%s)",
            arm_floor.torso * 100, tostring(arm_floor.torso_at), arm_floor.leg * 100, tostring(arm_floor.leg_at)))
        print(string.format("MEASURE Invert sweep at C = 16 degrees: knees %.1f to %.1f, wrist %.2f degrees, the low forearm %.3f m off the torso's line, %.4f m from rest's by the fit suite's measure; the forearms %.2f cm off the torso and %.2f off the legs",
            worst.knee_min, worst.knee_max, wrist, low_least, low_drop, arm_floor.torso * 100, arm_floor.leg * 100))
    end)

    test("the Invert's body: the chest and head nearer upright, the head down toward the landing, the hips where they were, both hands on", function()
        local function chest_and_face(out)
            local P = out.planned
            local up = Q.turn(P.torso[45].rotation, {1, 0, 0})
            local face = Q.turn(P.torso[103].rotation, {0, 1, 0})
            return math.deg(math.acos(math.clamp(up[2] / len(up), -1, 1))), face[2] / len(face)
        end
        for _, sign in {1, -1} do
            local roll = sign * PI / 2
            local a = {crank_phase = LEVEL, steer = 0, trick_roll = roll}
            local bent = assert(MP.compose({bike = rolled_bike(roll), articulation = a, rider = body_at(1):rider(nil, nil)}))
            local stiff = assert(MP.compose({bike = rolled_bike(roll), articulation = a, rider = body_at(1):rider(nil, nil)},
                {invert_counter = 0}))
            local tilt, face = chest_and_face(bent)
            local tilt0 = chest_and_face(stiff)
            check(tilt < tilt0 - 5, string.format("sign %d: the chest %.1f degrees off upright against %.1f rolled rigid", sign, tilt, tilt0))
            local plain = assert(MP.compose({bike = rolled_bike(roll), articulation = {crank_phase = LEVEL, steer = 0}, rider = body_at(1):rider(nil, nil)}))
            local _, face0 = chest_and_face(plain)
            check(face < face0 - .1, string.format("sign %d: the face looks further down, %.3f against %.3f", sign, face, face0))
            -- The head's own pitch, against the chest (the yaw toward the low side turns about the spine and keeps it).
            local function nod(out)
                local P = out.planned
                local up, f = Q.turn(P.torso[45].rotation, {1, 0, 0}), Q.turn(P.torso[103].rotation, {0, 1, 0})
                return dot(up, f) / (len(up) * len(f))
            end
            check(nod(bent) < nod(plain) - .2, string.format("sign %d: the head nods down against the chest, %.3f against %.3f", sign, nod(bent), nod(plain)))
            -- The judge's knee tuck is not drawn (mounted_pose.lua STANCE.invert_counter's note): the hips stay.
            local h0, h1 = plain.diagnostics.hip_local, bent.diagnostics.hip_local
            check(len(sub(h1, h0)) == 0, string.format("sign %d: the hips stay where the plain pose has them: %.6f", sign, len(sub(h1, h0))))
            print(string.format("MEASURE Invert's body, roll %+d: the chest %.1f degrees off upright against %.1f rolled rigid; the face's forward %.3f down against %.3f",
                sign, tilt, tilt0, -face, -face0))
            check(bent.diagnostics.torso_bent == true and bent.diagnostics.fit == 0, "the torso is bent and the hands need no fit")
            -- The elbows' poles (STANCE.invert_body.pole): with no counter-roll the arms differ from the rigid roll's by
            -- them alone (the head's turns move no arm), the high elbow out and up, the low one down and out.
            local poles = assert(MP.compose({bike = rolled_bike(roll), articulation = a, rider = body_at(1):rider(nil, nil)}, {invert_counter = 0}))
            local unroll = Q.conjugate(rolled_bike(roll).rotation)
            local high = sign > 0 and "left_arm" or "right_arm"
            for _, arm in {"left_arm", "right_arm"} do
                local d = Q.turn(unroll, sub(poles.planned[arm].middle, plain.planned[arm].middle))
                local out_side = (arm == "left_arm" and 1 or -1) * d[1]
                if arm == high then
                    check(d[2] > .005 and out_side > .005, string.format("sign %d: the high elbow goes up %.3f and out %.3f", sign, d[2], out_side))
                else
                    -- Re-pinned on purpose (the fixer's review): the low elbow goes down and out, not in (in, its
                    -- forearm went into the torso and a leg by the fit suite's capsules).
                    -- The pole down and out takes the elbow out and a little up (its forearm on the low grip).
                    check(out_side > .005 and d[2] < .015, string.format("sign %d: the low elbow goes out %.3f (up %.3f)", sign, out_side, d[2]))
                end
            end
        end
    end)

    test("the Invert's body through the entry and the recovery: smooth, held on, and the plain pose on the step the roll clears", function()
        local function phases(hold)
            local s = {0, 0}
            local k, p = 0, 0
            repeat k += 1; p = math.min(1, k * STEP / .19); s[#s + 1] = p * p * (3 - 2 * p) until p >= 1
            for _ = 1, hold do s[#s + 1] = 1 end
            k, p = 0, 0
            repeat k += 1; p = math.min(1, k * STEP / .14); s[#s + 1] = 1 - p * p * (3 - 2 * p) until p >= 1
            for _ = 1, 3 do s[#s + 1] = 0 end
            return s
        end
        local function step_angle(a, b)
            local d = math.abs(a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4])
            return 2 * math.acos(math.min(1, d))
        end
        local W = {turn = 0, place = 0, wrist = 0, ankle = 0, held = 0, runs = 0, low = 0}
        for _, hold in {1, 21} do
            local s = phases(hold)
            for _, sign in {1, -1} do
                for k = 0, 7 do
                    for _, steer in {-.3, 0, .3} do
                        for _, w in {0, 1} do
                            local rows, worst = {}, fresh()
                            local crank = LEVEL + k * PI / 4
                            for i, x in s do
                                local roll = sign * PI / 2 * x
                                local a = {crank_phase = crank, steer = steer, trick_roll = roll ~= 0 and roll or nil}
                                local out = assert(MP.compose({bike = rolled_bike(roll), articulation = a, rider = invert_rider(w, false, x)}))
                                measure(out, worst, "phase " .. i)
                                -- The out-and-back is the body's own, in the bike's frame: the roll itself goes out and
                                -- back over the held step on the adapter's timing, which this slice does not change.
                                local unroll = Q.conjugate(rolled_bike(roll).rotation)
                                local joints = {}
                                for id, e in out.pose do
                                    local pl = e.place
                                    local q = pl.rotation
                                    if q and pl.relative_to == "world" then q = Q.multiply(unroll, q) end
                                    joints[id] = {q = q}
                                end
                                local P = out.planned
                                local world = {P.left_arm.middle, P.right_arm.middle, P.left_leg.middle, P.right_leg.middle, P.torso[45].position,
                                    P.torso[103].position, out.targets.wrists[1], out.targets.wrists[2], out.targets.ankles[1], out.targets.ankles[2]}
                                local pts = {}
                                for n, p in world do pts[n] = Q.turn(unroll, p) end
                                rows[i] = {joints = joints, pts = pts, world = world, out = out}
                                if x == 0 and i > 3 then
                                    -- The step the roll clears: the plain pose, value for value.
                                    local plain = assert(MP.compose({bike = BIKE, articulation = {crank_phase = crank, steer = steer}, rider = invert_rider(w, false, 0)}))
                                    local diffs = {}
                                    same(plain.pose, out.pose, "pose", diffs)
                                    check(#diffs == 0, "cleared: the plain pose: " .. table.concat(diffs, "; "))
                                end
                            end
                            check(worst.clamped == 0 and worst.fit <= 1e-9 and worst.palm <= .001 and worst.ankle <= .001,
                                string.format("hold %d sign %d crank %d steer %.1f stance %d: held on (%s)", hold, sign, k, steer, w, tostring(worst.clamped_at)))
                            check(worst.knee_min >= 50 - 1e-6 and worst.knee_max <= 176, "knees in range")
                            for i = 2, #rows do
                                local a, b = rows[i - 1], rows[i]
                                for n = 7, 10 do
                                    local d = len(sub(b.world[n], a.world[n]))
                                    if n <= 8 then W.wrist = math.max(W.wrist, d) else W.ankle = math.max(W.ankle, d) end
                                end
                                if i < #rows then
                                    local c = rows[i + 1]
                                    for id, e in b.joints do
                                        local ea, ec = a.joints[id], c.joints[id]
                                        if e.q and ea.q and ec.q then
                                            -- Out and back: how far the two steps' turns exceed the turn across both.
                                            local back = (step_angle(ea.q, e.q) + step_angle(e.q, ec.q) - step_angle(ea.q, ec.q)) / 2
                                            W.turn = math.max(W.turn, back)
                                        end
                                    end
                                    for n, p in b.pts do
                                        local d1, d2 = sub(p, a.pts[n]), sub(c.pts[n], p)
                                        local e = (len(d1) + len(d2) - len(sub(c.pts[n], a.pts[n]))) / 2
                                        if e > W.place then W.place, W.place_at = e, string.format("point %d phase %d hold %d sign %d crank %d steer %.1f stance %d", n, i, hold, sign, k, steer, w) end
                                    end
                                end
                            end
                            W.runs += 1
                        end
                    end
                end
            end
        end
        check(W.turn <= math.rad(2), string.format("no joint turns out and back more than 2 degrees on a tick: %.2f", math.deg(W.turn)))
        check(W.place <= .001, string.format("nothing goes out and back more than 1 mm on a tick: %.2f mm (%s)", W.place * 1000, tostring(W.place_at)))
        check(W.wrist <= .326 and W.ankle <= .326, string.format("wrists %.1f and ankles %.1f cm a tick", W.wrist * 100, W.ankle * 100))
        print(string.format("MEASURE Invert entry and recovery: %d runs, turn out and back %.2f degrees, places %.2f mm, wrists %.1f and ankles %.1f cm a tick",
            W.runs, math.deg(W.turn), W.place * 1000, W.wrist * 100, W.ankle * 100))
    end)

    test("an Invert rolled back before the touch: no joint of the body goes out and back on a tick", function()
        -- The walker's held Invert at 4 m/s (the hop's body on, the stance), its last 30 air steps and the touch,
        -- composed in the rolled frame at 6 crank offsets and steer -0.3 to 0.3: the hips, the spine's 42 and 45, the
        -- head and the knees and elbows in the bike's frame, how far a point goes out and back on one tick. As the
        -- review found it, the chest went out and back 8.1 mm on a tick (0.1 with no body) as the roll cleared, the
        -- tuck fading back in under the reach.
        local out = Walk.walk({name = "invert held", speed = 4, hop = 30, trick = "invert", at = 4, hold = true, trace = false})
        check(out.stop == nil and out.touch ~= nil, "the held Invert flies and lands")
        local function back(a, b, c)
            local d1, d2 = sub(b, a), sub(c, b)
            return (len(d1) + len(d2) - len(sub(c, a))) / 2
        end
        local worst, worst0, at = 0, 0, nil
        for cr = 0, 5 do
            for _, st in {-.3, 0, .3} do
                local body, plain = RB.new(), RB.new({hop = false})
                local rows, rows0 = {}, {}
                for j = 0, out.touch + 6 do
                    local cu, p = out.cues[j], out.poses[j] or {}
                    if cu then
                        body:step(cu, p.trick_roll); plain:step(cu, p.trick_roll)
                        if j >= out.touch - 30 then
                            local roll = p.trick_roll or 0
                            local a = {crank_phase = (p.crank_phase or 0) + cr * PI / 3, steer = math.clamp((p.steer or 0) + st, -.9, .9),
                                trick_roll = roll ~= 0 and roll or nil}
                            local function points(rider)
                                local bike = rolled_bike(roll)
                                local o = assert(MP.compose({bike = bike, articulation = a, rider = rider}))
                                local un, P = Q.conjugate(bike.rotation), o.planned
                                local t = {}
                                for n, x in {arr(o.targets.hips), P.torso[42].position, P.torso[45].position, P.torso[103].position,
                                    P.left_leg.middle, P.right_leg.middle, P.left_arm.middle, P.right_arm.middle} do t[n] = Q.turn(un, x) end
                                return t
                            end
                            rows[#rows + 1], rows0[#rows0 + 1] = points(body:rider(nil, nil)), points(plain:rider(nil, nil))
                        end
                    end
                end
                for i = 2, #rows - 1 do
                    for n = 1, #rows[i] do
                        local e = back(rows[i - 1][n], rows[i][n], rows[i + 1][n])
                        if e > worst then worst, at = e, string.format("crank %d steer %.1f row %d point %d", cr, st, i, n) end
                        worst0 = math.max(worst0, back(rows0[i - 1][n], rows0[i][n], rows0[i + 1][n]))
                    end
                end
            end
        end
        check(worst <= .001, string.format("no point goes out and back more than 1 mm on a tick: %.2f mm (%s); %.2f with no hop's body", worst * 1000, tostring(at), worst0 * 1000))
        print(string.format("MEASURE Invert held with the hop's body: points out and back %.2f mm on a tick at most (%s), %.2f with none", worst * 1000, tostring(at), worst0 * 1000))
    end)

    -- The review's cases (round nineteen, tests lens), moved here by the fixer: each names the mutant it kills.
    -- R23 (the Invert's body held a step after the roll clears) is killed by the entry and recovery case above; this is
    -- the same at the Poser, where Core meets it: the tick the roll is gone sends the plain pose. The plain Poser runs
    -- before the rolled one.
    test("the tick after a lay-over, the Poser sends the plain pose", function()
        -- A crouch keeps every tick out of the memo (crouch is not in its key), as the hop's absorb does after a
        -- lay-over that ends on the touch, so the tick after the roll is a full compose.
        local rider = body_at(1):rider(nil, nil)
        rider.crouch = .02
        local a = {crank_phase = LEVEL, steer = .1}
        local api2, sent2 = recording_api()
        local fresh_poser = MP.new(api2)
        check(fresh_poser:mount(0).ok == true, "a fresh poser mounts")
        for i = 1, 3 do fresh_poser:tick(i * STEP, {bike = BIKE, articulation = a, rider = rider}) end
        local api, sent = recording_api()
        local poser = MP.new(api)
        check(poser:mount(0).ok == true, "the poser mounts")
        poser:tick(STEP, {bike = BIKE, articulation = a, rider = rider})
        local rolled = table.clone(a); rolled.trick_roll = PI / 2
        poser:tick(2 * STEP, {bike = BIKE, articulation = rolled, rider = rider})
        poser:tick(3 * STEP, {bike = BIKE, articulation = a, rider = rider})
        local gap = pose_gap(sent[#sent].pose, sent2[#sent2].pose)
        check(gap < 1e-9, string.format("the step after the roll is the plain pose (%.2e apart)", gap))
    end)

    -- Kills R29 (the memo's key made without the stance): a memo hit draws what a full compose of the same input draws.
    test("a memo-mapped coast in the stance draws what a full compose draws", function()
        for _, w in {0, .5, 1} do
            local api, sent = recording_api()
            local poser = MP.new(api)
            check(poser:mount(0).ok == true, "the poser mounts")
            local rider = body_at(w):rider(nil, nil)
            -- On the memo's grid (it rounds the steer and the crank), so a hit and a compose read the same articulation.
            local input = {bike = BIKE, articulation = {crank_phase = 0, steer = 0}, rider = rider}
            for i = 1, 8 do check(poser:tick(i * STEP, input).ok == true, "tick " .. i) end
            check((poser.memo_hits or 0) >= 6, string.format("weight %.1f: the coast is mapped (%d hits)", w, poser.memo_hits or 0))
            -- The same input to a fresh Poser whose memo cannot hit: a roll of 1e-12 composes in full (MEMO_ZERO).
            local api2, sent2 = recording_api()
            local full = MP.new(api2)
            check(full:mount(0).ok == true, "the second poser mounts")
            local a2 = table.clone(input.articulation)
            a2.trick_roll = 1e-12
            for i = 1, 8 do check(full:tick(i * STEP, {bike = BIKE, articulation = a2, rider = rider}).ok == true, "full tick " .. i) end
            local gap = pose_gap(sent[#sent].pose, sent2[#sent2].pose)
            check(gap < 1e-6, string.format("weight %.1f: a memo hit draws the full compose's pose (%.2e apart)", w, gap))
        end
    end)

    -- Kills R18 (the fastest fall kept from the last flight): a second, smaller hop's touch reads its own flight.
    test("each flight's touch reads its own fastest fall, not the ride's", function()
        local cues, vy = two_hops()
        local touches, least, flying = {}, math.huge, false
        for j = 0, 260 do
            local c = cues[j]
            if c and c.airborne then
                flying = true
                least = math.min(least, vy[j])
            elseif c and flying and c.vy_touch ~= nil then
                touches[#touches + 1] = {vy = c.vy_touch, least = least}
                flying, least = false, math.huge
            end
        end
        check(#touches == 2, "two flights touch down: " .. #touches)
        check(touches[2].vy > touches[1].vy + .3, string.format("the flick's touch %.3f m/s is its own, not the R3 hop's %.3f",
            touches[2].vy, touches[1].vy))
        for i, t in touches do
            check(math.abs(t.vy - t.least) < .5, string.format("flight %d: the touch's %.3f m/s is near the flight's fastest %.3f", i, t.vy, t.least))
        end
    end)

    -- Kills R22 (Core steps the body without the step's roll), and the fixer's Core mutant that drops the feet: through
    -- Core, a laid-over rider's air tuck fades out, and so does a let-go foot's. On the stance (4 m/s, 140 steps first),
    -- where the tuck is drawn whole.
    test("through Core, a full lay-over or a let-go foot fades the hop's air tuck", function()
        local function tucked(pose_of)
            local c = CoreFixture(true); c.start()
            local n = 0
            local function feed(cu, extra)
                n += 1; cu.serial = tostring(n); cu.h = STEP; cu.speed = 4; cu.pedalling = false
                c.presented_body = cu
                local p = {steer = 0, crank_phase = LEVEL}
                for k, v in extra or {} do p[k] = v end
                c.presented_pose = p
                c.pose_input = nil
                c.tick(17)
            end
            for _ = 1, 140 do feed({charge = 0, popped = false, airborne = false, air_steps = 0}) end
            feed({charge = 0, popped = true, airborne = false, air_steps = 0, strength = 1})
            for k = 1, 20 do feed({charge = 0, popped = false, airborne = true, air_steps = k}, pose_of()) end
            local rider = c.pose_input and c.pose_input.rider
            return rider and rider.crouch or 0
        end
        local plain = tucked(function() return nil end)
        local laid = tucked(function() return {trick_roll = PI / 2} end)
        local foot = tucked(function() return {release_left_foot = 1} end)
        local tail = tucked(function() return {tailwhip_release = 1} end)
        check(plain > .05, string.format("unrolled, the air tuck is drawn through Core: %.4f m", plain))
        check(laid < .005, string.format("laid over, Core's body fades it: %.4f m", laid))
        check(foot < .005 and tail < .005, string.format("a foot let go, Core's body fades it: %.4f and %.4f m", foot, tail))
    end)

    -- Kills R26 (the head yawed toward the high side): the yaw is toward the low side, the side the bike lays to. The
    -- counter-roll turns about the forward axis and the pitch about the head's own +Z, so only the yaw moves the face
    -- sideways in the bike's frame. Positive trick_roll lays the bike to the rider's right (bike -X).
    test("in the Invert the head turns toward the low side", function()
        for _, sign in {1, -1} do
            local roll = sign * PI / 2
            local q = Q.axis_angle({0, 0, 1}, roll)
            local out = assert(MP.compose({bike = {root = {0, 0, 0}, rotation = q}, articulation = {crank_phase = LEVEL, steer = 0,
                trick_roll = roll}, rider = body_at(1):rider(nil, nil)}))
            local plain = assert(MP.compose({bike = {root = {0, 0, 0}, rotation = q}, articulation = {crank_phase = LEVEL, steer = 0},
                rider = body_at(1):rider(nil, nil)}))
            local unroll = Q.conjugate(q)
            local face = Q.turn(unroll, Q.turn(out.planned.torso[103].rotation, {0, 1, 0}))
            local face0 = Q.turn(unroll, Q.turn(plain.planned.torso[103].rotation, {0, 1, 0}))
            local low = sign > 0 and -1 or 1
            check(low * (face[1] - face0[1]) > .02, string.format("roll %+d: the face turns %.3f toward the low side", sign, low * (face[1] - face0[1])))
        end
    end)

    -- Kills R10 (the pop ignores the hop's strength): a half-strength pop lifts the hips half as far.
    test("the pop lifts the hips by the hop's strength", function()
        local function peak(strength)
            local b = RB.new({stance = false})
            local n, most = 0, 0
            local function feed(c) n += 1; c.serial = tostring(n); c.h = STEP; c.speed = 0; c.pedalling = false; b:step(c) end
            for _ = 1, 5 do feed({charge = 0, popped = false, airborne = false, air_steps = 0}) end
            feed({charge = 0, popped = true, airborne = false, air_steps = 0, strength = strength})
            most = math.max(most, b.offsets.hip[2])
            for _ = 1, 3 do feed({charge = 0, popped = false, airborne = false, air_steps = 0}); most = math.max(most, b.offsets.hip[2]) end
            return most
        end
        local full, half = peak(1), peak(.5)
        check(full > .01, string.format("a full pop lifts the hips %.4f m", full))
        check(math.abs(half / full - .5) < .05, string.format("half the strength, half the lift: %.4f against %.4f", half, full))
    end)

    -- Kills R32 (the stance's elbow pole at full whenever the stance is above 0): half in, the elbows go part way out.
    test("half in the stance, the elbows go part of the way out", function()
        local function elbow(w)
            local out = assert(MP.compose({bike = BIKE, articulation = {crank_phase = LEVEL}, rider = w > 0 and body_at(w):rider(nil, nil) or nil}))
            return out.planned.left_arm.middle[1]
        end
        local e0, eh, e1 = elbow(0), elbow(.5), elbow(1)
        check(e1 - e0 > .06, string.format("all the way in, the left elbow goes out %.3f", e1 - e0))
        check(eh - e0 > .2 * (e1 - e0) and eh - e0 < .8 * (e1 - e0), string.format("half in, %.3f of %.3f", eh - e0, e1 - e0))
    end)

    local failed = {}
    for _, t in CASES_RUN do
        local ok, why = pcall(t.fn)
        if not ok then table.insert(failed, t.name .. ": " .. tostring(why)) end
    end
    if #failed > 0 then error(#failed .. " of " .. #CASES_RUN .. " cases failed | " .. table.concat(failed, " | "), 0) end
    return {cases = #CASES_RUN, assertions = assertions}
end
return table.freeze(Tests)
