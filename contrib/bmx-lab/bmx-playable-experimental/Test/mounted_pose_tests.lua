-- The rider's torso in mounted_pose.lua: the spine (42 to 45), the clavicles (46 right, 275 left) and the neck and
-- head (101, 102, 103), which the pose holds on the hips so the game's on-foot animation cannot move the chest
-- under the pinned shoulders. Pure: no reskate API, no game; a pass says what is sent, not what the game draws.
--
-- The forward kinematics here are the tests' own: each torso joint's place is its parent's place times its rest
-- translation (MP.TORSO_RIG.rest, measured from trial t49's capture) and the rotation the plan sends, as
-- pose_place.cpp apply does for a rotation-only place in the parent's frame at weight 1.
--
-- Needs mounted_pose_parent_fixture.lua beside it: plugin/mounted_pose.lua exactly as it was before the torso was
-- posed (commit 3b7843df, the same file since 23196dc6; sha256 A210C69BB859B5EEB89F7BE5E671797C0737AA7E414DCB2CB6FFB6D14C3E9BFB,
-- made with git show 3b7843df:<path>). The thirteen joints that file posed are compared with what this one sends,
-- field for field with ==, so a test of the new file against itself cannot pass for it. A later change that means
-- to move the hips or a limb replaces that fixture with its own parent's file.
local MP = require("./mounted_pose")
local PARENT = require("./mounted_pose_parent_fixture")
local Tests = {}

local PI = math.pi
local TORSO = {42, 43, 44, 45, 46, 275, 101, 102, 103}
local SPINE_AND_NECK = {42, 43, 44, 45, 101, 102, 103}
-- The parents of these joints in the skater's skeleton (Extension/Multiplayer/Net/skater_bone_parents.h).
local SKELETON_PARENT = {[42] = 7, [43] = 42, [44] = 43, [45] = 44, [46] = 45, [275] = 45, [101] = 45, [102] = 101, [103] = 102}

------------------------------------------------------------------- the tests' own maths
local function add(a, b) return {a[1] + b[1], a[2] + b[2], a[3] + b[3]} end
local function sub(a, b) return {a[1] - b[1], a[2] - b[2], a[3] - b[3]} end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function cross(a, b) return {a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]} end
local function len(a) return math.sqrt(dot(a, a)) end
local function arr(v) if type(v) == "vector" then return {v.x, v.y, v.z} end return v end
local function qmul(a, b)
    return {a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2], a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
        a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4], a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3]}
end
local function conj(q) return {-q[1], -q[2], -q[3], q[4]} end
local function turn(q, p)
    local u = {q[1], q[2], q[3]}
    local t = cross(u, p)
    t = {2 * t[1], 2 * t[2], 2 * t[3]}
    local c = cross(u, t)
    return {p[1] + q[4] * t[1] + c[1], p[2] + q[4] * t[2] + c[2], p[3] + q[4] * t[3] + c[3]}
end
local function qnorm(q)
    local n = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2)
    return {q[1] / n, q[2] / n, q[3] / n, q[4] / n}
end
local function qangle(a, b)
    return math.deg(2 * math.acos(math.min(1, math.abs(a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]))))
end
local function about_z(degrees)
    local h = degrees * PI / 180 * .5
    return {0, 0, math.sin(h), math.cos(h)}
end

-- Each torso joint's place under a hips place {p, q}, from the rig's rest translations and the sent rotations.
local function torso_frames(pose, hips)
    local rest = MP.TORSO_RIG.rest
    local frames = {[7] = hips}
    for _, id in TORSO do
        local up = frames[SKELETON_PARENT[id]]
        local r = pose[id].place.rotation
        frames[id] = {p = add(up.p, turn(up.q, rest[id])), q = qnorm(qmul(up.q, r))}
    end
    return frames
end
local function hips_of(pose)
    local h = pose[MP.JOINTS.hips].place
    return {p = arr(h.position), q = h.rotation}
end
local function clavicle_end(frames, id) return add(frames[id].p, turn(frames[id].q, {MP.TORSO_RIG.upper_arm_rest, 0, 0})) end

-- Every field of a and b with ==, vectors by component; NaN equals NaN. Differences go into `diffs`.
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

------------------------------------------------------------------- inputs
local function yaw(angle) return {0, math.sin(angle / 2), 0, math.cos(angle / 2)} end
local TILTED
do
    local q = {.0871557, .3, -.05, 1}
    TILTED = qnorm(q)
end
local BIKES = {
    {name = "origin", bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}},
    {name = "moved", bike = {root = {12.5, -3.25, 200.75}, rotation = TILTED}},
}
-- A spread of what Ride sends: seated, cranks round, steer both ways, manual, nose manual, each trick release, the
-- bars and frame spun, the bike drawn lifted, shifted, pitched and rolled, a rider's own fields, and the options.
local CASES = {}
local function case(name, articulation, rider, options, skater_root)
    table.insert(CASES, {name = name, articulation = articulation, rider = rider, options = options, skater_root = skater_root})
end
case("seated", {crank_phase = 0})
for i = 0, 7 do case("cranks " .. i, {crank_phase = i * PI / 4}) end
for _, s in {-.9, -.45, .45, .9} do case("steer " .. s, {crank_phase = 1, steer = s}) end
case("manual", {crank_phase = .3, movement_bike_pitch = -.35, movement_bike_shift = -.08, movement_bike_lift = .05}, MP.manual_rider(.2, 1))
case("manual steered", {crank_phase = .3, steer = .3, movement_bike_pitch = -.35, movement_bike_shift = -.08}, MP.manual_rider(.2, 1))
case("nose manual", {crank_phase = .3, movement_bike_pitch = .43, movement_bike_shift = .06}, MP.manual_rider(-.2, 1, 1, 1))
for _, k in {"barspin_release", "tailwhip_release", "release_left_hand", "release_right_hand", "release_left_foot", "release_right_foot"} do
    for _, v in {.5, 1} do case(k .. " " .. v, {crank_phase = .7, [k] = v}) end
end
case("barspin", {crank_phase = .7, barspin = PI / 2, barspin_release = 1, release_left_hand = 1, release_right_hand = 1})
case("barspin nearly round", {crank_phase = .7, barspin = 2 * PI - .2, barspin_release = .3})
case("tailwhip", {crank_phase = .7, tailwhip = PI * .8, tailwhip_release = 1, release_left_foot = 1, release_right_foot = 1})
case("lift", {crank_phase = 2, movement_bike_lift = .12})
case("shift", {crank_phase = 2, movement_bike_shift = .1})
case("pitch up", {crank_phase = 2, movement_bike_pitch = -.3})
case("pitch down", {crank_phase = 2, movement_bike_pitch = .3})
case("roll", {crank_phase = 2, movement_bike_roll = .25, steer = -.2})
case("rider", {crank_phase = 1.5}, {crouch = .1, lean = .8, hip_offset = {.02, -.03, .04}})
case("lean 0", {crank_phase = 1.5}, {lean = 0})
case("head option", {crank_phase = .2, steer = .5}, nil, {head = {rotation = {0, 0, 0, 1}, follow = .5}})
case("shoulders not pinned", {crank_phase = .2, steer = .5}, nil, {pin_shoulders = false})
case("skater root", {crank_phase = .2}, nil, nil, true)

local function input_of(b, c)
    local input = {bike = b.bike, articulation = c.articulation, rider = c.rider}
    if c.skater_root then input.skater_root = {b.bike.root[1], b.bike.root[2], b.bike.root[3]} end
    return input
end

-- A skater.pose that answers the place probe as PR #365's does and records every other call.
local function recording_api(M)
    local sent = {}
    local api = {skater = {pose = function(p, w, o)
        if p == nil then return true end
        if p[M.PROBE_JOINT] and next(p, nil) == M.PROBE_JOINT and next(p, M.PROBE_JOINT) == nil then
            error("a joint's place has a position, a rotation or both", 0)
        end
        table.insert(sent, {pose = p, weight = w, options = o})
        return true
    end}}
    return api, sent
end
-- 40 ticks at 30 a second from a mount at 0: the first seven blend in (blend_in 0.25 s); ticks 11 to 20 hold
-- one steer and crank phase, so the memo maps one plan; from tick 31 the bike is drawn pitched in a manual,
-- which composes in full each tick; then one refresh.
local function ride(M)
    local api, sent = recording_api(M)
    local poser = M.new(api)
    local mounted = poser:mount(0)
    local results = {}
    for t = 1, 40 do
        local held = t >= 11 and t <= 20
        local a = {crank_phase = held and 1 or t * .21, steer = held and .25 or math.sin(t * .3) * .6}
        if t > 30 then a.movement_bike_pitch = -.2; a.movement_bike_shift = -.05 end
        local r = poser:tick(t / 30, {bike = {root = {t * .1, 0, 3}, rotation = TILTED}, articulation = a,
            rider = t > 30 and M.manual_rider(.15, 1) or nil})
        table.insert(results, r)
    end
    table.insert(results, poser:refresh(40 / 30 + .01))
    return {sent = sent, results = results, poser = poser, mounted = mounted}
end

------------------------------------------------------------------- the cases
local CASES_RUN = {}
local function test(name, fn) table.insert(CASES_RUN, {name = name, fn = fn}) end

function Tests.run()
    local assertions = 0
    local function check(v, why) assertions += 1; if not v then error(why, 2) end end
    local function compose(c, b, M)
        local out, why = (M or MP).compose(input_of(b or BIKES[1], c), c.options)
        check(out ~= nil, c.name .. " composes: " .. tostring(why))
        return out
    end

    test("the plan carries the nine torso joints, each a rotation in its parent's frame with no position", function()
        check(type(MP.TORSO_RIG) == "table", "the module has a torso rig")
        for _, b in BIKES do
            for _, c in CASES do
                local out = compose(c, b)
                for _, id in TORSO do
                    local e = out.pose[id]
                    check(e ~= nil, c.name .. ": the plan carries joint " .. id)
                    check(e.place.position == nil, c.name .. ": joint " .. id .. " is given no position")
                    local frame_ok = e.place.relative_to == nil or (id == 103 and c.options and c.options.head ~= nil)
                    check(frame_ok, c.name .. ": joint " .. id .. " is placed in its parent's frame")
                    check(type(e.place.rotation) == "table", c.name .. ": joint " .. id .. " has a rotation")
                    check(e.keep_children == false, c.name .. ": joint " .. id .. " takes its children with it, as every joint does")
                end
                -- Thirteen before, nine more; the head option's 103 replaces the torso's, so it is 22 with it too.
                check(out.count == 52, c.name .. ": 22 body joints and 30 finger joints")
            end
        end
    end)

    test("the torso sends the numbers trial t50 ran", function()
        -- The prototype trialled in t50 (scratchpad rider/proto/mounted_pose.lua, sha256 302B9AD6...): bends about each
        -- joint's own +Z in degrees, and the right clavicle in the chest's frame with the left its mirror.
        local bends = {[42] = 21, [43] = -18, [44] = -8, [45] = 23.9323, [101] = -2.924, [102] = -30.772, [103] = -16.749}
        local c = qnorm({-.113137, .755160, -.213723, .609307})
        local want = {[46] = c, [275] = {-c[1], -c[2], c[3], c[4]}}
        for id, d in bends do want[id] = about_z(d) end
        local out = compose(CASES[1])
        for _, id in TORSO do
            local r = out.pose[id].place.rotation
            for i = 1, 4 do check(math.abs(r[i] - want[id][i]) < 1e-15, "joint " .. id .. " sends what t50 ran") end
        end
    end)

    test("every tick sends the torso, through the blend-in, the memo, a full compose and a refresh", function()
        local run = ride(MP)
        check(run.mounted.ok, "the poser mounts: " .. tostring(run.mounted.reason))
        check(#run.sent == 41, "one skater.pose call each tick and the refresh: " .. #run.sent)
        local first = compose(CASES[1])
        local blended, memo, full = 0, 0, 0
        for i, s in run.sent do
            local r = run.results[i]
            check(r.ok and r.sent, "send " .. i .. " went")
            if s.weight < 1 then blended += 1 end
            if r.plan.memoized then memo += 1 else full += 1 end
            for _, id in TORSO do
                local e = s.pose[id]
                check(e ~= nil, "send " .. i .. " carries joint " .. id)
                check(e.place.position == nil and e.place.relative_to == nil, "send " .. i .. ": joint " .. id .. " is a rotation in its parent's frame")
                local want = first.pose[id].place.rotation
                for k = 1, 4 do check(e.place.rotation[k] == want[k], "send " .. i .. ": joint " .. id .. " is the rig's fixed turn") end
            end
            check(MP.validate_pose(s.pose), "send " .. i .. " passes the module's own validation")
        end
        check(blended >= 6, "the blend-in sends the torso too: " .. blended)
        check(memo >= 25 and (run.poser.memo_hits or 0) >= 9, "memoized ticks send it: " .. memo .. ", hits " .. tostring(run.poser.memo_hits))
        check(full >= 10, "fully composed ticks send it: " .. full)
    end)

    test("each clavicle's end sits on its pinned upper arm, within a tenth of a millimetre", function()
        local worst = 0
        for _, b in BIKES do
            for _, c in CASES do
                if not (c.options and c.options.pin_shoulders == false) then
                    local out = compose(c, b)
                    local hips = hips_of(out.pose)
                    local frames = torso_frames(out.pose, hips)
                    for id, joint in {[46] = MP.JOINTS.right_arm, [275] = MP.JOINTS.left_arm} do
                        local pin = out.pose[joint].place
                        check(pin.relative_to == MP.JOINTS.hips and pin.position ~= nil, c.name .. ": the upper arm is pinned in the hips' frame")
                        local pinned = add(hips.p, turn(hips.q, arr(pin.position)))
                        local gap = len(sub(clavicle_end(frames, id), pinned))
                        worst = math.max(worst, gap)
                        check(gap < 1e-4, string.format("%s %s: clavicle %d ends %.4f mm from its pin", b.name, c.name, id, gap * 1000))
                    end
                end
            end
        end
        print(string.format("MEASURE clavicle ends at most %.4f mm from the pinned upper arms", worst * 1000))
    end)

    test("the torso is left-right symmetric", function()
        -- In the hips' own frame (+X up the spine, +Y forward, +Z the rider's left): every spine and neck joint lies on
        -- the midplane z = 0 with its +X and +Y in that plane (no twist and no side bend), and the left clavicle is
        -- the right one mirrored across it: its place (x, y, -z), its +X and +Y mirrored and its +Z mirrored and
        -- reversed, which keeps the frame right-handed. Both to a nanometre.
        local out = compose(CASES[1])
        local f = torso_frames(out.pose, {p = {0, 0, 0}, q = {0, 0, 0, 1}})
        local function axis(id, k) local v = {0, 0, 0}; v[k] = 1; return turn(f[id].q, v) end
        for _, id in SPINE_AND_NECK do
            check(math.abs(f[id].p[3]) < 1e-9, "joint " .. id .. " lies on the midplane")
            check(math.abs(axis(id, 1)[3]) < 1e-9 and math.abs(axis(id, 2)[3]) < 1e-9, "joint " .. id .. " neither twists nor bends sideways")
        end
        local r, l = f[46], f[275]
        check(math.abs(r.p[1] - l.p[1]) < 1e-9 and math.abs(r.p[2] - l.p[2]) < 1e-9 and math.abs(r.p[3] + l.p[3]) < 1e-9,
            "the clavicles start at mirrored places")
        for k = 1, 3 do
            local a, b = axis(46, k), axis(275, k)
            local s = k == 3 and -1 or 1
            check(math.abs(a[1] - s * b[1]) < 1e-9 and math.abs(a[2] - s * b[2]) < 1e-9 and math.abs(a[3] + s * b[3]) < 1e-9,
                "the left clavicle's axis " .. k .. " is the right one's mirror")
        end
        local er, el = clavicle_end(f, 46), clavicle_end(f, 275)
        check(math.abs(er[1] - el[1]) < 1e-9 and math.abs(er[2] - el[2]) < 1e-9 and math.abs(er[3] + el[3]) < 1e-9, "the clavicle ends mirror each other")
    end)

    test("the head is level at the seated lean and tilts with the hips in a manual", function()
        -- Head 103's +Y is the face and +Z the rider's left (t49's capture). On a level bike, bike space +Y is up.
        local function face(c, b)
            local out = compose(c, b)
            local f = torso_frames(out.pose, hips_of(out.pose))
            local q = b.bike.rotation
            local y = turn(conj(q), turn(f[103].q, {0, 1, 0}))
            local z = turn(conj(q), turn(f[103].q, {0, 0, 1}))
            return math.deg(math.asin(y[2])), math.deg(math.asin(z[2])), math.deg(math.atan2(y[1], y[3]))
        end
        for _, b in {BIKES[1], {name = "turned", bike = {root = {3, 1, -2}, rotation = yaw(1.1)}}} do
            local pitch, roll, heading = face(CASES[1], b)
            check(math.abs(pitch) < 1 and math.abs(roll) < 1 and math.abs(heading) < 1,
                string.format("%s: seated, the face is level and ahead: pitch %.3f roll %.3f heading %.3f", b.name, pitch, roll, heading))
        end
        local _, _, steered = face({name = "full lock", articulation = {crank_phase = 0, steer = .9}}, BIKES[1])
        local manual = face(CASES[14], BIKES[1])
        local nose = face(CASES[16], BIKES[1])
        check(CASES[14].name == "manual" and CASES[16].name == "nose manual", "the manual cases are where this test reads them")
        check(manual > 20 and manual < 35, string.format("in a manual the head looks up with the hips: %.1f", manual))
        check(nose < -25 and nose > -40, string.format("in a nose manual it looks down with them: %.1f", nose))
        print(string.format("MEASURE face: seated level; full lock turned %.2f degrees; manual pitch %.2f; nose manual %.2f", steered, manual, nose))
    end)

    test("a rear manual keeps looking along the road without moving the hands", function()
        -- Pitch the whole bike above a turned, banked road. Head 103's +Y is the face.
        local road = qmul(yaw(1.1), about_z(14))
        local up = turn(road, {0, 1, 0})
        local function gaze(plan)
            local head = torso_frames(plan.pose, hips_of(plan.pose))[103]
            return math.deg(math.asin(dot(up, turn(head.q, {0, 1, 0}))))
        end
        for _, steer in {-.3, .3} do
            local api = recording_api(MP)
            local poser = MP.new(api)
            check(poser:mount(0).ok, "the poser mounts")
            local a = {crank_phase = .3, steer = steer}
            -- Only manual_pitch changes in the memo key. Hold it on tick four, then lower the wheel.
            for tick, degrees in {0, 15, 30, 30, 10, 0} do
                local pitch = math.rad(degrees)
                local bike = {root = {3, 1, -2}, rotation = qmul(road, {-math.sin(pitch / 2), 0, 0, math.cos(pitch / 2)})}
                local input = {bike = bike, articulation = a, rider = MP.manual_rider(.15, 1)}
                local plain = assert(MP.compose(input))
                input.rider.manual_pitch = pitch
                local full = assert(MP.compose(input))
                local mapped = poser:tick(1 + tick / 60, input).plan
                check(mapped.memoized and (poser.memo_hits or 0) == (tick >= 4 and 1 or 0), "only the held pitch reuses the plan")
                -- Shifting back .15 m reduces the hips' lean by .09 rad (5.16 degrees).
                local angle, sent = gaze(full), gaze(mapped)
                check(math.abs(angle) < 6 and math.abs(angle - sent) < 1e-6,
                    string.format("at %d degrees the face is %.2f above the road, mapped %.2f", degrees, angle, sent))
                if tick == 4 and steer > 0 then
                    print(string.format("MEASURE face above road at %d degrees of lift: %.2f uncued, %.2f held", degrees, gaze(plain), sent))
                end
                local diffs = {}
                for id, entry in plain.pose do
                    if id == 101 or id == 102 or id == 103 then
                        local q = full.pose[id].place.rotation
                        local d = math.deg(2 * math.atan2(q[3], q[4]))
                        local range = MP.TORSO_RIG.captured.bend_degrees[id]
                        check(d >= range[1] and d <= range[2], "the bend at " .. id .. " stays in range")
                    else
                        same(entry, full.pose[id], tostring(id), diffs)
                    end
                end
                check(#diffs == 0, "only the neck and head turn: " .. table.concat(diffs, ", "))
                for _, target in {"palms", "wrists"} do
                    for i = 1, 2 do
                        check(len(sub(plain.targets[target][i], mapped.targets[target][i])) < 1e-9, target .. " stay on target")
                    end
                end
            end
        end
    end)

    test("an invalid manual pitch cannot reuse the previous pose", function()
        for _, pitch in {false, 0 / 0, -.001, math.rad(30.01)} do
            local api, sent = recording_api(MP)
            local poser = MP.new(api)
            local input = {bike = BIKES[2].bike, articulation = {crank_phase = .3}, rider = MP.manual_rider(.15, 1)}
            check(poser:mount(0).ok and poser:tick(1, input).plan.memoized, "the uncued pose fills the memo")
            local before = #sent
            input.rider.manual_pitch = pitch
            local plan, why = MP.compose(input)
            check(plan == nil and why == "manual pitch must be between 0 and 30 degrees", "bad pitch refused in full")
            local tick = poser:tick(1.02, input)
            check(not tick.ok and tick.reason == why and #sent == before, "bad pitch refused at the memo without another pose")
        end
    end)

    test("each bend is inside what the capture showed for that joint", function()
        local cap = MP.TORSO_RIG.captured
        -- Scoped on purpose (round nineteen, R1-S1) to a zero lay-over: an Invert's body turns the spine and the neck
        -- about the bike's forward axis (mounted_pose.lua torso_extra_of), outside the capture's bends about +Z, by
        -- design; rider_body_tests holds that body (the Invert's sweep and its entry and recovery).
        check(CASES[1].articulation == nil or CASES[1].articulation.trick_roll == nil or CASES[1].articulation.trick_roll == 0,
            "the capture's ranges are judged with no lay-over")
        local out = compose(CASES[1])
        for _, id in SPINE_AND_NECK do
            local q = out.pose[id].place.rotation
            if q[4] < 0 then q = {-q[1], -q[2], -q[3], -q[4]} end
            check(math.abs(q[1]) < 1e-12 and math.abs(q[2]) < 1e-12, "joint " .. id .. " bends only about its own +Z")
            local d = math.deg(2 * math.atan2(q[3], q[4]))
            local range = cap.bend_degrees[id]
            check(d >= range[1] and d <= range[2], string.format("joint %d bends %.3f, the capture %.1f to %.1f", id, d, range[1], range[2]))
        end
        for _, id in {46, 275} do
            local away = qangle(out.pose[id].place.rotation, qnorm(cap.clavicle_standing[id]))
            check(away <= cap.clavicle_departure_degrees[id], string.format("clavicle %d is %.2f degrees from its standing mean", id, away))
        end
        -- The neck as a whole is not inside it: to hold the head level it bends back further than the capture's
        -- head ever was against its chest (README says so). This pins the number README gives.
        local f = torso_frames(out.pose, {p = {0, 0, 0}, q = {0, 0, 0, 1}})
        local function signed_x(a, b)
            local x = turn(conj(f[a].q), turn(f[b].q, {1, 0, 0}))
            return math.deg(math.atan2(x[2], x[1]))
        end
        local neck, chest = signed_x(45, 103), signed_x(7, 45)
        check(neck < cap.head_against_chest_degrees[1] and neck > -51, string.format("the neck bends %.2f against the chest", neck))
        check(chest >= cap.chest_against_hips_degrees[1] and chest <= cap.chest_against_hips_degrees[2], string.format("the chest is %.2f forward of the hips", chest))
        print(string.format("MEASURE chest %.2f degrees forward of the hips; head %.2f against the chest (capture %.1f to %.1f)",
            chest, neck, cap.head_against_chest_degrees[1], cap.head_against_chest_degrees[2]))
    end)

    test("the reference pose outside the manual elbows, knee floor and whip tuck", function()
        local old_joints, cases, popped, popped_names = 0, 0, 0, {}
        for _, b in BIKES do
            for _, c in CASES do
                local baseline = c
                if c.name == "nose manual" then
                    -- At .20 m forward the elbows are guided fully out and back. Use the same pole
                    -- in the reference solver so the entire plan is still compared joint by joint.
                    baseline = table.clone(c)
                    baseline.options = {elbow_pole = {.08 + .48, -1.70, -.20 - .45}}
                end
                local old = compose(baseline, b, PARENT)
                local new = compose(c, b, MP)
                cases += 1
                local a = c.articulation
                local partly = false
                for _, k in {"tailwhip_release", "release_left_foot", "release_right_foot"} do
                    if (a[k] or 0) > 0 and (a[k] or 0) < 1 then partly = true end
                end
                local raised = partly and old.diagnostics.knee_raise > 0
                local whip = a.tailwhip_release or 0
                if raised or whip > 0 then
                    -- Keep the hips at the held height. On a whip only, the
                    -- ankle now tucks back and swings out on its way there.
                    if raised then popped += 1; popped_names[#popped_names + 1] = b.name .. " " .. c.name end
                    local held = compose({name = c.name .. " held", articulation = {crank_phase = a.crank_phase}}, b, MP)
                    check(new.diagnostics.knee_raise == 0 and (not raised or old.diagnostics.knee_raise > .01),
                        b.name .. " " .. c.name .. ": the parent's raise of " .. old.diagnostics.knee_raise .. " is gone")
                    local diffs = {}
                    same(held.targets.hips, new.targets.hips, "hips", diffs)
                    if whip > 0 then
                        for i, side in {1, -1} do
                            local d = turn(b.bike.rotation, {side * .15 * (1 - whip) * whip, 0, -.20 * whip})
                            check(len(sub(new.targets.ankles[i], add(old.targets.ankles[i], d))) < 1e-8,
                                c.name .. " ankle follows the whip tuck in the bike frame")
                        end
                    else
                        same(old.targets.ankles, new.targets.ankles, "ankles", diffs)
                    end
                    same(old.targets.wrists, new.targets.wrists, "wrists", diffs)
                    same(old.targets.hands, new.targets.hands, "hands", diffs)
                    check(#diffs == 0, b.name .. " " .. c.name .. ": " .. table.concat(diffs, "; "))
                    for _ in old.pose do old_joints += 1 end
                else
                    local diffs = {}
                    for id, e in old.pose do old_joints += 1; same(e, new.pose[id], "joint " .. id, diffs) end
                    same(old.targets, new.targets, "targets", diffs)
                    local planned = table.clone(new.planned); planned.torso = nil
                    same(old.planned, planned, "planned", diffs)
                    local diagnostics = table.clone(new.diagnostics); diagnostics.torso_gap = nil
                    same(old.diagnostics, diagnostics, "diagnostics", diffs)
                    check(#diffs == 0, b.name .. " " .. c.name .. ": " .. table.concat(diffs, "; "))
                end
                local extra = 0
                for id in new.pose do if old.pose[id] == nil then extra += 1 end end
                local want = 30 + (c.options and c.options.head and 8 or 9)
                check(extra == want and new.count == old.count + want, c.name .. ": only torso and finger joints are added")
            end
        end
        check(cases == 82 and old_joints == 1068, "82 composes and 1068 joint places compared: " .. cases .. ", " .. old_joints)
        check(popped == 4, "the parent's raise for a foot half let go is gone in four composes: " .. table.concat(popped_names, ", "))
        local o, n = ride(PARENT), ride(MP)
        check(#o.sent == #n.sent and #o.sent == 41, "the same sends")
        for i = 1, #o.sent do
            check(o.sent[i].weight == n.sent[i].weight, "send " .. i .. " has the same weight")
            local diffs = {}
            for id, e in o.sent[i].pose do same(e, n.sent[i].pose[id], "joint " .. id, diffs) end
            same(o.sent[i].options, n.sent[i].options, "options", diffs)
            check(#diffs == 0, "send " .. i .. ": " .. table.concat(diffs, "; "))
        end
    end)

    test("the rider grips with both hands and opens only the hand leaving the bars", function()
        local ids = {{280, 285, 289, 293}, {59, 55, 63, 67}}
        local function bend(pose, hand, id)
            local joint = pose[id]
            local p = joint.place
            local q = p.rotation
            check(p.position == nil and p.relative_to == nil and not joint.keep_children and q[1] == 0 and q[3] == 0,
                "bend the finger around its local hinge, leaving the length alone")
            return (hand == 1 and -1 or 1) * math.deg(2 * math.atan2(q[2], q[4]))
        end
        local held = compose({name = "bars", articulation = {steer = .25, crank_phase = 1}})
        local sent = ride(MP).sent[15].pose
        for hand, chain in ids do
            check(table.isfrozen(sent[chain[1]].place.rotation), "reused finger turns cannot be changed by a caller")
            for _, first in chain do
                local total = 0
                for id = first, first + 2 do
                    local angle = bend(held.pose, hand, id)
                    check(angle >= 40 and angle <= 100 and angle == bend(sent, hand, id),
                        "the same flex follows the hand in a reused pose")
                    total += angle
                end
                check(total > 205 and total < 245, "the fingertip wraps under the grip")
            end
            -- A middle finger with three representative link lengths, in the
            -- hand frame. Its tip crosses the tube on the far side of the palm.
            local side = hand == 1 and 1 or -1
            local tip, rotation = {.083, 0, -.004 * side}, {0, 0, 0, 1}
            for link, span in {.055, .031, .018} do
                rotation = qmul(rotation, held.pose[chain[2] + link - 1].place.rotation)
                local ray = turn(rotation, {span, 0, 0})
                local delta = sub(tip, {.055, 0, .0167 * side})
                local t = math.clamp(-dot(delta, ray) / dot(ray, ray), 0, 1)
                check(len(add(delta, {ray[1] * t, 0, ray[3] * t})) > .013,
                    "the bent finger stays outside the tube")
                tip = add(tip, ray)
            end
            check(tip[1] < .055 and tip[3] * side > .03, "the finger closes under the bar")
            -- Approximate the other side of the grip with three thumb links.
            local thumb = hand == 1 and 296 or 51
            tip, rotation = {.018, .015, .004 * side}, {0, 0, 0, 1}
            for i, span in {.036, .029, .019} do
                local joint = held.pose[thumb + i - 1].place
                check(joint.position == nil and joint.relative_to == nil, "thumb turns on its parent")
                rotation = qmul(rotation, joint.rotation)
                tip = add(tip, turn(rotation, {span, 0, 0}))
            end
            check(tip[1] > .055 and tip[3] * side > .032, "the thumb wraps underneath from the other side")
        end
        for chosen = 1, 2 do
            local previous = 300
            for i = 0, 8 do
                local a = {steer = -.2, crank_phase = 2}
                a[chosen == 1 and "release_left_hand" or "release_right_hand"] = i / 8
                local out = compose({name = "one hand", articulation = a})
                local angle = bend(out.pose, chosen, ids[chosen][2])
                check(angle < previous and (i < 8 or angle < 15), "the releasing hand opens progressively")
                previous = angle
                local other = 3 - chosen
                check(bend(out.pose, other, ids[other][2]) > 80, "the other hand stays closed")
                local thumb = chosen == 1 and 297 or 52
                local hook = out.pose[thumb].place.rotation
                local degrees = -math.deg(2 * math.atan2(hook[3], hook[4]))
                check(i == 0 and degrees > 55 or i > 0 and degrees < 35, "the thumb unhooks early")
            end
        end
        for _, turn in {PI, -PI, PI * 2, -PI * 2} do
            local out = compose({name = "barspin", articulation = {crank_phase = 0, barspin = turn}})
            for hand, chain in ids do
                local angle = bend(out.pose, hand, chain[1])
                check(math.abs(turn) == PI and angle < 15 or math.abs(turn) > PI and angle > 80,
                    "both hands open during the barspin and close on the catch")
            end
        end
        local moved = table.clone(held.pose)
        moved[55] = {place = {position = vector.create(0, 0, 0)}}
        check(not MP.validate_pose(moved), "a finger cannot be pulled away from its knuckle")
    end)

    test("the high pedal in a tight rear manual keeps the far hand on its grip", function()
        -- A tap of A just before lifting leaves the near crank high. At
        -- the knee floor the opposite arm used to miss by 3 to 4 mm.
        for _, s in {{.1971, .888, .2806, .05435}, {.1948, .815, .2791, .02741}} do
            for _, side in {1, -1} do
                for _, b in BIKES do
                    local a = {steer = s[3] * side, crank_phase = s[4] - (side < 0 and PI or 0)}
                    local out = compose({name = "pedal tap", rider = MP.manual_rider(s[1], s[2]), articulation = a}, b)
                    local d = out.diagnostics
                    check(d.knee_limited and d.fit <= .15 and not d.fit_limited, "the hip correction stays in range")
                    for _, leg in {"left_leg", "right_leg"} do
                        check(d.limbs[leg].interior_degrees >= 50 - 1e-6 and not d.limbs[leg].clamped,
                            "the high knee clears without taking a foot off")
                    end
                    for i, arm in {"left_arm", "right_arm"} do
                        check(not d.limbs[arm].clamped and len(sub(out.planned[arm].tip, out.targets.wrists[i])) < 1e-6,
                            "both wrists reach the grips")
                    end
                end
            end
        end
    end)

    test("the limits: the joint count, the module's own validation, a joint posed twice", function()
        for _, c in CASES do
            local out = compose(c)
            local n = 0
            for _ in out.pose do n += 1 end
            check(n == out.count and n <= MP.MAX_JOINTS, c.name .. ": " .. n .. " joints, within " .. MP.MAX_JOINTS)
            local ok, why = MP.validate_pose(out.pose)
            check(ok, c.name .. " passes validate_pose: " .. tostring(why))
            if c.options and c.options.head then
                check(out.pose[103].place.relative_to == "world", "the head option still places the head itself, over the torso's")
            end
        end
        -- skater.pose refuses a joint posed twice (plugin_api_world.cpp, by number and by name); in a Luau table a
        -- number can only be there once, so the twice that can be sent is 103 and "head", which validate refuses.
        local out = compose(CASES[1])
        local twice = table.clone(out.pose)
        twice[103] = {place = {rotation = {0, 0, 0, 1}}, keep_children = false}
        twice.head = twice[103]
        check(not MP.validate_pose(twice), "a head posed by number and by name is refused")
        local unknown = table.clone(out.pose)
        unknown[104] = {place = {rotation = {0, 0, 0, 1}}, keep_children = false}
        check(not MP.validate_pose(unknown), "a joint the module does not pose is still refused")
        local moved = table.clone(out.pose)
        moved[45] = {place = {rotation = {0, 0, 0, 1}, relative_to = 44}, keep_children = false}
        check(not MP.validate_pose(moved), "a torso joint placed relative to another joint than the hips is refused")
    end)

    -- Round seventeen: the Crankflip's crankflip and the four limb target names ('hover' for a foot, 'behind' for a
    -- hand). The plan's every number, with ==, so a field that should change nothing cannot move a bit.
    local function differences(a, b, path, out)
        if type(a) == "vector" then a = {a.x, a.y, a.z} end
        if type(b) == "vector" then b = {b.x, b.y, b.z} end
        if type(a) ~= type(b) then table.insert(out, path); return out end
        if type(a) == "table" then
            for k, v in a do differences(v, b[k], path .. "." .. tostring(k), out) end
            for k in b do if a[k] == nil then table.insert(out, path .. "." .. tostring(k)) end end
        elseif a ~= b then
            table.insert(out, path)
        end
        return out
    end
    local function with(a, extra)
        local out = table.clone(a)
        for k, v in extra do out[k] = v end
        return out
    end
    test("a crankflip of 0 or of whole turns, and no target name, send the numbers they sent before", function()
        -- Every case is also the parent's file's joints (above); here each new field set to nothing is that case.
        for _, b in BIKES do
            for _, c in CASES do
                local plain = compose(c, b)
                for _, flip in {0, 2 * PI, -2 * PI, 4 * PI, -6 * PI} do
                    local d = differences(compose(with(c, {articulation = with(c.articulation, {crankflip = flip})}), b), plain, "plan", {})
                    check(#d == 0, c.name .. ", crankflip " .. flip .. " draws as none: " .. table.concat(d, " ", 1, math.min(#d, 4)))
                end
            end
        end
        -- And through the poser, its memo included: crankflip 0 is still mapped.
        local api = recording_api(MP)
        local poser = MP.new(api)
        check(poser:mount(0).ok == true, "the poser mounts")
        check(poser:tick(1, {bike = BIKES[2].bike, articulation = {crank_phase = 1}}).plan.memoized == true, "plain riding is mapped")
        check(poser:tick(1.02, {bike = BIKES[2].bike, articulation = {crank_phase = 1, crankflip = 0}}).plan.memoized == true,
            "and so is a crankflip of 0")
    end)
    test("a target name or a crankflip alone composes afresh, never the plain riding's memo", function()
        local bike = BIKES[2].bike
        for _, extra in {{crankflip = 1.3}, {crankflip = -.2}, {left_foot_target = "hover"}, {right_hand_target = "behind"}} do
            local api = recording_api(MP)
            local poser = MP.new(api)
            check(poser:mount(0).ok == true, "the poser mounts")
            local plain = poser:tick(1, {bike = bike, articulation = {crank_phase = .4}}).plan
            check(plain.memoized == true, "the plain pose fills the memo")
            local a = with({crank_phase = .4}, extra)
            local sent = poser:tick(1.02, {bike = bike, articulation = a}).plan
            local full = compose({name = "fresh", articulation = a}, BIKES[2])
            check(sent.memoized ~= true, "a pose with " .. next(extra) .. " set is composed in full")
            for i = 1, 2 do
                check(len(sub(arr(sent.targets.ankles[i]), arr(full.targets.ankles[i]))) < 1e-12
                    and len(sub(arr(sent.targets.wrists[i]), arr(full.targets.wrists[i]))) < 1e-12, "and sent as composed")
            end
            if extra.crankflip then
                -- Mapped from the memo, the feet would stay on the unturned pedals.
                check(len(sub(arr(sent.targets.ankles[1]), arr(plain.targets.ankles[1]))) > .02, "the feet go round with the turned cranks")
            end
        end
    end)
    test("a crankflip turns the pedals on from crank_phase; 'hover' and 'behind' are the authored points at a release of 1", function()
        local G = require("./bike_geometry")
        local bike = BIKES[2].bike
        local q = bike.rotation
        local function world(p) return add(bike.root, turn(q, p)) end
        for _, flip in {-2.5, -1, .3, 2} do
            local turned = compose({name = "turned", articulation = {crank_phase = .6, crankflip = flip}}, BIKES[2])
            local same = compose({name = "same", articulation = {crank_phase = .6 + flip}}, BIKES[2])
            for i = 1, 2 do
                check(len(sub(arr(turned.targets.spindles[i]), arr(same.targets.spindles[i]))) < 1e-9
                    and len(sub(arr(turned.targets.ankles[i]), arr(same.targets.ankles[i]))) < 1e-9,
                    "a crankflip draws the pedals and the held feet where crank_phase plus it would")
            end
        end
        local T = MP.POSE_TARGETS
        check(table.isfrozen(T) and T.foot.hover and T.hand.behind and T.foot.behind == nil and T.hand.hover == nil,
            "the targets are one frozen table, a foot's and a hand's apart")
        for _, r in {0, .4, 1} do
            local a = {crank_phase = .6, release_left_foot = r, release_right_foot = r, left_foot_target = "hover", right_foot_target = "hover",
                release_left_hand = r, release_right_hand = r, left_hand_target = "behind", right_hand_target = "behind"}
            local named = compose({name = "named", articulation = a}, BIKES[2])
            local held = compose({name = "held", articulation = {crank_phase = .6}}, BIKES[2])
            for i, side in {1, -1} do
                local bb, H, B = G.bottom_bracket, T.foot.hover, T.hand.behind
                local hover = world({side * H.x, bb[2] + MP.CONTACTS.ankle_from_sole + H.above_bottom_bracket, bb[3] - H.behind_bottom_bracket})
                local behind = world({side * B.point[1], B.point[2], B.point[3]})
                if r == 0 then
                    check(len(sub(arr(named.targets.ankles[i]), arr(held.targets.ankles[i]))) < 1e-12
                        and len(sub(arr(named.targets.palms[i]), arr(held.targets.palms[i]))) < 1e-12, "a release of 0 is the pedal and the grip")
                elseif r == 1 then
                    check(len(sub(arr(named.targets.ankles[i]), hover)) < 1e-12, "a release of 1 puts the ankle on 'hover'")
                    check(len(sub(arr(named.targets.palms[i]), behind)) < 1e-12, "and the palm on 'behind'")
                    local x = turn(named.targets.hands[i], {1, 0, 0})
                    local down = turn(q, {0, -math.sqrt(.5), -math.sqrt(.5)})
                    check(dot(x, down) > 1 - 1e-9 and dot(turn(named.targets.hands[i], {0, 0, 1}), turn(q, {-1, 0, 0})) > 1 - 1e-9,
                        "the hand behind turned knuckles down and back, its +Z across the rider to the right")
                else
                    check(len(sub(arr(named.targets.ankles[i]), hover)) > .01 and len(sub(arr(named.targets.palms[i]), behind)) > .01,
                        "part way, part way there")
                end
            end
        end
        -- Part way, the palm is on the authored curve: from the grip out through the waypoint to the point, eased out
        -- by the release (r(2 - r)), and the ankle r of the way from its pedal to 'hover', as foot_free's is.
        local B = T.hand.behind
        for _, r in {.1, 1 - math.sqrt(.5), .5, .8} do
            local a = {crank_phase = .6, release_left_hand = r, release_right_hand = r, left_hand_target = "behind", right_hand_target = "behind",
                release_left_foot = r, left_foot_target = "hover"}
            local named = compose({name = "part way", articulation = a}, BIKES[2])
            local held = compose({name = "held", articulation = {crank_phase = .6}}, BIKES[2])
            local u = r * (2 - r)
            for i, side in {1, -1} do
                local grip = side > 0 and G.left_grip or G.right_grip
                local w, p = {side * B.waypoint[1], B.waypoint[2], B.waypoint[3]}, {side * B.point[1], B.point[2], B.point[3]}
                local curve = {}
                for j = 1, 3 do curve[j] = grip[j] * (1 - u) ^ 2 + w[j] * 2 * u * (1 - u) + p[j] * u * u end
                local want = table.clone(arr(held.targets.grips[i]))
                local there = world(curve)
                for j = 1, 3 do want[j] += (there[j] - want[j]) * u end
                check(len(sub(arr(named.targets.palms[i]), want)) < 1e-9, string.format("the palm is on the curve at release %.3f", r))
                if math.abs(u - .5) < 1e-9 then
                    -- Half way round, the hand is out past the grip's side of the rider, not through the chest.
                    local out = turn(conj(q), sub(arr(named.targets.palms[i]), bike.root))
                    check(out[1] * side > grip[1] * side + .02, string.format("half way, the hand is out beyond its grip: %.3f against %.3f", out[1] * side, grip[1] * side))
                end
            end
            local H = T.foot.hover
            local bb = G.bottom_bracket
            local hover = world({H.x, bb[2] + MP.CONTACTS.ankle_from_sole + H.above_bottom_bracket, bb[3] - H.behind_bottom_bracket})
            local want = table.clone(arr(held.targets.ankles[1]))
            for j = 1, 3 do want[j] += (hover[j] - want[j]) * r end
            check(len(sub(arr(named.targets.ankles[1]), want)) < 1e-9, "the ankle is r of the way to 'hover'")
        end
    end)
    test("an unknown target name, a name of the other limb's kind, and a bad crankflip are refused", function()
        local bike = BIKES[1].bike
        local function refused(a, why)
            local out, reason = MP.compose({bike = bike, articulation = a})
            check(out == nil and type(reason) == "string" and reason:find(why, 1, true) ~= nil, "refused: " .. tostring(reason))
        end
        refused({crank_phase = 0, left_hand_target = "stem"}, "articulation left_hand_target is nil or a hand target's name")
        refused({crank_phase = 0, right_hand_target = "hover"}, "articulation right_hand_target is nil or a hand target's name")
        refused({crank_phase = 0, left_foot_target = "behind"}, "articulation left_foot_target is nil or a foot target's name")
        refused({crank_phase = 0, right_foot_target = 1}, "articulation right_foot_target is nil or a foot target's name")
        refused({crank_phase = 0, right_foot_target = {0, 0, 0}}, "articulation right_foot_target is nil or a foot target's name")
        refused({crank_phase = 0, crankflip = 0 / 0}, "articulation crankflip is not a finite angle")
        refused({crank_phase = 0, crankflip = 9 * PI}, "articulation crankflip is not a finite angle")
        refused({crank_phase = 0, left_hand_point = {0, 1, 0}}, "unknown articulation field left_hand_point")
        -- The poser refuses it the same way, sending nothing.
        local api, sent = recording_api(MP)
        local poser = MP.new(api)
        check(poser:mount(0).ok == true, "the poser mounts")
        local before = #sent
        local r = poser:tick(1, {bike = bike, articulation = {crank_phase = 0, left_foot_target = "stem"}})
        check(r.ok ~= true and #sent == before, "a tick with an unknown name sends nothing: " .. tostring(r.reason))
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
