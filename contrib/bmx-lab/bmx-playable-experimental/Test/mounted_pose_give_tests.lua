-- The rider's give in mounted_pose.lua (MP.GIVE, MP.give_step, compose's input.give, the Poser): the body sinks and
-- folds as the bike lands, comes back up, and rises a little in the air, from the bike body's own vertical velocity.
-- Pure: no reskate API, no game. The replays feed bike motion recorded in the game; nothing here shows what the game
-- draws.
--
-- Needs mounted_pose_give_parent_fixture.lua beside it: plugin/mounted_pose.lua exactly as it was before the give
-- (commit 0b2a1d9e; sha256 87762D55820A583E5CE65CC564140F5987E2A093CC316E8A15A806BFAF2355FA, made with git show
-- 0b2a1d9e:<path>). Sends with no vertical motion are compared with what that file sends, field for field with ==.
local MP = require("./mounted_pose")
local PARENT = require("./mounted_pose_give_parent_fixture")
local Tests = {}

local PI = math.pi
local TORSO = {42, 43, 44, 45, 46, 275, 101, 102, 103}
local SKELETON_PARENT = {[42] = 7, [43] = 42, [44] = 43, [45] = 44, [46] = 45, [275] = 45, [101] = 45, [102] = 101, [103] = 102}

------------------------------------------------------------------- recorded bike motion
-- TRIAL_FOLLOW rows: {ms since the row before, the bike body's world velocity x, y, z (m/s), its centre of mass's
-- height (m)}, copied from the logs named, one row a tick, every n in the range logged.
-- t52 (BmxBeta_20261115_t52 collect-151550 ReSkate.log), n=1352..1392, lines 2293..2343: a hop in place (0.15 m/s
-- along), from the climb (its pop and first 18 ticks were not logged) to rest.
local LANDING_IN_PLACE = {
    {0, -0.11, 1.26, -0.10, 201.936}, {16, -0.11, 1.10, -0.10, 201.955}, {16, -0.11, 0.93, -0.10, 201.970}, {17, -0.11, 0.77, -0.10, 201.983}, {17, -0.11, 0.61, -0.10, 201.993}, {16, -0.11, 0.44, -0.10, 202.000},
    {16, -0.11, 0.28, -0.10, 202.005}, {18, -0.11, 0.12, -0.10, 202.007}, {17, -0.11, -0.05, -0.10, 202.006}, {17, -0.11, -0.21, -0.10, 202.003}, {15, -0.11, -0.37, -0.10, 201.997}, {17, -0.11, -0.54, -0.10, 201.988},
    {17, -0.11, -0.70, -0.10, 201.976}, {18, -0.11, -0.86, -0.10, 201.961}, {16, -0.11, -1.03, -0.10, 201.944}, {17, -0.11, -1.19, -0.10, 201.924}, {15, -0.11, -1.35, -0.10, 201.902}, {17, -0.11, -1.52, -0.10, 201.877},
    {17, -0.11, -1.68, -0.10, 201.849}, {17, -0.11, -1.84, -0.10, 201.818}, {17, -0.11, -2.01, -0.10, 201.784}, {17, -0.11, -2.17, -0.10, 201.748}, {16, -0.11, -2.33, -0.10, 201.709}, {16, -0.11, -2.50, -0.10, 201.668},
    {16, -0.11, -2.66, -0.10, 201.624}, {19, -0.11, -2.82, -0.10, 201.576}, {15, -0.09, -2.62, -0.13, 201.533}, {18, -0.29, -2.09, 0.14, 201.498}, {15, -0.27, -1.84, 0.10, 201.467}, {17, -0.24, -1.48, 0.04, 201.443},
    {17, -0.22, -1.12, -0.02, 201.424}, {17, -0.20, -0.79, -0.07, 201.411}, {16, -0.18, -0.54, -0.12, 201.402}, {17, -0.14, -0.30, -0.13, 201.397}, {17, -0.13, -0.11, -0.14, 201.395}, {17, -0.12, -0.05, -0.13, 201.394},
    {16, -0.11, -0.03, -0.12, 201.394}, {19, -0.10, -0.03, -0.10, 201.393}, {15, -0.09, -0.02, -0.09, 201.393}, {18, -0.08, -0.02, -0.08, 201.392}, {14, -0.08, -0.02, -0.06, 201.392},
}
local IN_PLACE_TOUCH = 27 -- the first row whose vertical speed rises again (-2.82 to -2.62)
-- t52, n=990..1028, lines 1987..2039: a hop at speed (3.7 m/s along), from the climb to the ride on up a slope.
local LANDING_AT_SPEED = {
    {0, -1.37, 1.91, 3.49, 201.184}, {17, -1.37, 1.75, 3.49, 201.213}, {18, -1.37, 1.58, 3.49, 201.239}, {15, -1.37, 1.42, 3.48, 201.263}, {16, -1.37, 1.26, 3.48, 201.284}, {18, -1.37, 1.09, 3.48, 201.302},
    {16, -1.37, 0.93, 3.48, 201.317}, {17, -1.36, 0.77, 3.48, 201.330}, {17, -1.36, 0.60, 3.48, 201.340}, {17, -1.36, 0.44, 3.48, 201.348}, {16, -1.36, 0.28, 3.48, 201.352}, {16, -1.36, 0.11, 3.48, 201.354},
    {16, -1.36, -0.05, 3.48, 201.353}, {18, -1.36, -0.21, 3.48, 201.350}, {16, -1.36, -0.38, 3.48, 201.343}, {17, -1.36, -0.54, 3.48, 201.334}, {17, -1.36, -0.70, 3.48, 201.323}, {16, -1.36, -0.87, 3.48, 201.308},
    {17, -1.36, -1.03, 3.48, 201.291}, {17, -1.36, -1.19, 3.47, 201.271}, {16, -1.36, -1.36, 3.47, 201.248}, {17, -1.36, -1.52, 3.47, 201.223}, {17, -1.36, -1.68, 3.47, 201.195}, {16, -1.36, -1.85, 3.47, 201.164},
    {17, -1.36, -2.01, 3.47, 201.131}, {16, -1.36, -2.17, 3.47, 201.095}, {18, -1.36, -2.33, 3.47, 201.056}, {17, -1.36, -2.45, 3.46, 201.015}, {16, -1.34, -2.07, 3.41, 200.980}, {16, -1.31, -1.69, 3.36, 200.952},
    {17, -1.29, -1.32, 3.32, 200.930}, {19, -1.27, -0.96, 3.27, 200.914}, {14, -1.25, -0.61, 3.22, 200.904}, {17, -1.23, -0.30, 3.18, 200.899}, {17, -1.22, -0.09, 3.14, 200.897}, {16, -1.21, 0.18, 3.12, 200.900},
    {17, -1.20, 0.27, 3.09, 200.905}, {17, -1.19, 0.30, 3.08, 200.910}, {16, -1.19, 0.32, 3.06, 200.915},
}
local AT_SPEED_TOUCH = 29 -- -2.45 to -2.07
-- t60 (BmxBeta_20261115_t60 collect-191310 ReSkate.log), n=443..489, lines 1444..1501: a hop from a standstill, the pop
-- to the landing's eighth tick (the log's next row is a second later). Its first row is standing: n=442 was not
-- logged; n=420 (line 1437) reads bv 0.00 at 199.839 m and n=443 is 5.6 cm higher, one tick at 3.39 m/s.
local POP_IN_PLACE = {
    {0, 0, 0, 0, 199.839},
    {17, -0.00, 3.39, 0.00, 199.895}, {18, -0.00, 3.22, 0.00, 199.949}, {16, -0.00, 3.06, 0.00, 200.000}, {16, -0.00, 2.89, 0.00, 200.048}, {16, -0.00, 2.73, 0.00, 200.094}, {18, -0.00, 2.57, 0.00, 200.136},
    {17, -0.00, 2.40, 0.00, 200.176}, {16, -0.00, 2.24, 0.00, 200.214}, {17, -0.00, 2.08, 0.00, 200.248}, {17, -0.00, 1.91, 0.00, 200.280}, {16, -0.00, 1.75, 0.00, 200.309}, {16, -0.00, 1.59, 0.00, 200.336},
    {17, -0.00, 1.42, 0.00, 200.360}, {16, -0.00, 1.26, 0.00, 200.381}, {18, -0.00, 1.10, 0.00, 200.399}, {16, -0.00, 0.93, 0.00, 200.414}, {16, -0.00, 0.77, 0.00, 200.427}, {18, -0.00, 0.61, 0.00, 200.437},
    {17, -0.00, 0.44, 0.00, 200.445}, {16, -0.00, 0.28, 0.00, 200.449}, {17, -0.00, 0.12, 0.00, 200.451}, {15, -0.00, -0.05, 0.00, 200.450}, {17, -0.00, -0.21, 0.00, 200.447}, {17, -0.00, -0.37, 0.00, 200.441},
    {17, -0.00, -0.54, 0.00, 200.432}, {17, -0.00, -0.70, 0.00, 200.420}, {18, -0.00, -0.86, 0.00, 200.406}, {16, -0.00, -1.03, 0.00, 200.389}, {18, -0.00, -1.19, 0.00, 200.369}, {15, -0.00, -1.35, 0.00, 200.346},
    {17, -0.00, -1.52, 0.00, 200.321}, {16, -0.00, -1.68, 0.00, 200.293}, {17, -0.00, -1.84, 0.00, 200.262}, {17, -0.00, -2.01, 0.00, 200.229}, {16, -0.00, -2.17, 0.00, 200.192}, {17, -0.00, -2.33, 0.00, 200.154},
    {17, -0.00, -2.50, 0.00, 200.112}, {15, -0.00, -2.66, 0.00, 200.068}, {17, -0.00, -2.82, 0.00, 200.021}, {17, -0.00, -2.58, 0.00, 199.978}, {17, -0.00, -2.20, 0.00, 199.941}, {16, -0.00, -1.82, 0.00, 199.910},
    {18, -0.00, -1.45, 0.00, 199.886}, {16, -0.00, -1.10, 0.00, 199.868}, {17, -0.00, -0.76, 0.00, 199.855}, {16, -0.00, -0.52, 0.00, 199.847}, {17, 0.00, -0.26, -0.01, 199.842},
}
-- t52, n=2018..2058, lines 2855..2903: riding at 1.3 to 1.6 m/s, every tick under 3 m/s^2 up or down.
local STEADY_RIDING = {
    {0, -0.50, 0.18, 1.31, 201.706}, {16, -0.51, 0.19, 1.33, 201.709}, {15, -0.52, 0.19, 1.35, 201.712}, {18, -0.53, 0.19, 1.37, 201.715}, {15, -0.54, 0.19, 1.39, 201.718}, {18, -0.54, 0.20, 1.40, 201.722},
    {17, -0.55, 0.20, 1.42, 201.725}, {17, -0.56, 0.20, 1.44, 201.728}, {16, -0.57, 0.20, 1.46, 201.732}, {16, -0.57, 0.21, 1.48, 201.735}, {17, -0.58, 0.21, 1.50, 201.739}, {17, -0.58, 0.21, 1.48, 201.742},
    {17, -0.57, 0.21, 1.46, 201.746}, {16, -0.56, 0.20, 1.44, 201.749}, {17, -0.55, 0.20, 1.42, 201.752}, {16, -0.55, 0.20, 1.40, 201.756}, {17, -0.54, 0.19, 1.38, 201.759}, {17, -0.53, 0.19, 1.36, 201.762},
    {16, -0.52, 0.19, 1.34, 201.765}, {18, -0.51, 0.19, 1.32, 201.768}, {15, -0.51, 0.18, 1.30, 201.771}, {18, -0.50, 0.18, 1.28, 201.774}, {16, -0.49, 0.18, 1.26, 201.777}, {17, -0.48, 0.17, 1.24, 201.780},
    {16, -0.48, 0.17, 1.22, 201.783}, {17, -0.47, 0.17, 1.20, 201.786}, {16, -0.46, 0.17, 1.18, 201.789}, {17, -0.45, 0.16, 1.16, 201.791}, {16, -0.45, 0.16, 1.14, 201.794}, {18, -0.44, 0.16, 1.12, 201.797},
    {16, -0.43, 0.15, 1.10, 201.799}, {19, -0.42, 0.15, 1.08, 201.802}, {14, -0.42, 0.15, 1.06, 201.804}, {18, -0.41, 0.15, 1.04, 201.807}, {15, -0.40, 0.14, 1.02, 201.809}, {18, -0.39, 0.14, 1.00, 201.811},
    {17, -0.39, 0.14, 0.98, 201.814}, {17, -0.38, 0.14, 0.96, 201.816}, {16, -0.37, 0.13, 0.94, 201.818}, {16, -0.36, 0.13, 0.93, 201.820}, {16, -0.35, 0.13, 0.91, 201.822},
}
-- t57 (BmxBeta_20261115_t57 collect-170323 ReSkate.log), n=563..596, lines 1370..1409: rolling off a 10 cm kerb at
-- 0.43 m/s, to standing.
local KERB = {
    {0, -0.16, -0.07, 0.40, 199.837}, {16, -0.16, -0.13, 0.40, 199.835}, {16, -0.16, -0.18, 0.40, 199.832}, {18, -0.16, -0.23, 0.40, 199.829}, {17, -0.16, -0.27, 0.40, 199.824}, {16, -0.16, -0.30, 0.40, 199.819},
    {18, -0.16, -0.33, 0.40, 199.814}, {15, -0.16, -0.35, 0.40, 199.808}, {17, -0.16, -0.37, 0.40, 199.802}, {16, -0.16, -0.38, 0.40, 199.795}, {17, -0.16, -0.40, 0.40, 199.789}, {16, -0.16, -0.40, 0.40, 199.782},
    {18, -0.16, -0.41, 0.41, 199.775}, {16, -0.16, -0.42, 0.41, 199.768}, {17, -0.16, -0.42, 0.41, 199.761}, {15, -0.16, -0.42, 0.41, 199.754}, {19, -0.16, -0.42, 0.41, 199.747}, {15, -0.16, -0.38, 0.40, 199.741},
    {17, -0.16, -0.25, 0.40, 199.737}, {17, -0.16, -0.10, 0.40, 199.735}, {17, -0.15, -0.03, 0.39, 199.735}, {16, -0.15, -0.00, 0.39, 199.735}, {17, -0.15, 0.00, 0.38, 199.735}, {17, -0.15, 0.00, 0.38, 199.735},
    {17, -0.15, 0.00, 0.38, 199.735}, {15, -0.15, 0.00, 0.38, 199.735}, {17, -0.15, 0.00, 0.38, 199.735}, {17, -0.15, 0.00, 0.38, 199.735}, {18, -0.15, 0.00, 0.38, 199.735}, {15, -0.15, 0.00, 0.37, 199.735},
    {18, -0.15, 0.00, 0.37, 199.735}, {16, -0.15, 0.00, 0.37, 199.735}, {16, -0.15, 0.00, 0.37, 199.735}, {17, -0.15, 0.00, 0.37, 199.735},
}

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
local function yaw(angle) return {0, math.sin(angle / 2), 0, math.cos(angle / 2)} end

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

-- Each torso joint's place under the sent hips, from the rig's rest translations and the sent rotations; the gap from
-- each clavicle's end to its pinned upper arm.
local function clavicle_gaps(pose)
    local h = pose[MP.JOINTS.hips].place
    local hips = {p = arr(h.position), q = h.rotation}
    local frames = {[7] = hips}
    for _, id in TORSO do
        local up = frames[SKELETON_PARENT[id]]
        frames[id] = {p = add(up.p, turn(up.q, MP.TORSO_RIG.rest[id])), q = qnorm(qmul(up.q, pose[id].place.rotation))}
    end
    local worst = 0
    for id, joint in {[46] = MP.JOINTS.right_arm, [275] = MP.JOINTS.left_arm} do
        local e = add(frames[id].p, turn(frames[id].q, {MP.TORSO_RIG.upper_arm_rest, 0, 0}))
        local pinned = add(hips.p, turn(hips.q, arr(pose[joint].place.position)))
        worst = math.max(worst, len(sub(e, pinned)))
    end
    return worst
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

-- Rows into ticks {t (s), velocity, position}: time from each row's ms, the position integrated from the velocity
-- along the ground and the logged height up it, then `rest` more ticks of 1/60 s holding the last row's velocity.
local function ticks_of(rows, rest)
    local out, t, x, z = {}, 1, 0, 0
    for i, r in rows do
        local dt = r[1] / 1000
        t += dt; x += r[2] * dt; z += r[4] * dt
        out[i] = {t = t, velocity = {r[2], r[3], r[4]}, position = {x, r[5], z}}
    end
    local last = out[#out]
    for k = 1, rest or 0 do
        local dt = 1 / 60
        t += dt; x += last.velocity[1] * dt; z += last.velocity[3] * dt
        out[#out + 1] = {t = t, velocity = last.velocity, position = {x, last.position[2] + last.velocity[2] * dt * k, z}}
    end
    return out
end

-- A Poser mounted at the first tick's time less half a second (so the blend is done), driven through `ticks` with a
-- level bike (or `rotation`), each tick's articulation from `articulation(i)` and rider from `rider(i)`. Returns
-- each tick's result, the give shown and the plan.
local function replay(M, ticks, o)
    o = o or {}
    local api, sent = recording_api(M)
    local poser = M.new(api)
    local start = ticks[1].t - .5
    poser:mount(start)
    poser:tick(start + .25, {bike = {center_of_mass = ticks[1].position, rotation = o.rotation or {0, 0, 0, 1}},
        articulation = {crank_phase = .4}})
    local rows = {}
    for i, k in ticks do
        local input = {bike = {center_of_mass = k.position, rotation = o.rotation or {0, 0, 0, 1}},
            articulation = o.articulation and o.articulation(i) or {crank_phase = .4, steer = .05},
            rider = o.rider and o.rider(i) or nil}
        if not o.no_velocity then input.velocity = vector.create(k.velocity[1], k.velocity[2], k.velocity[3]) end
        local r = poser:tick(k.t, input)
        rows[i] = {result = r, shown = poser.give and poser.give.shown or 0, x = poser.give and poser.give.x or 0,
            plan = r.plan, t = k.t, input = input}
    end
    return rows, poser, sent
end

------------------------------------------------------------------- the cases
local CASES_RUN = {}
local function test(name, fn) table.insert(CASES_RUN, {name = name, fn = fn}) end

function Tests.run()
    local assertions = 0
    local function check(v, why) assertions += 1; if not v then error(why, 2) end end
    -- Without the give (the parent's module) every case below fails on its own.
    local G = MP.GIVE or {}
    test("the module has the give: MP.GIVE, MP.give_step and MP.give_shape", function()
        check(type(MP.GIVE) == "table" and type(MP.give_step) == "function" and type(MP.give_shape) == "function", "the module has the give")
    end)

    -- The checks every tick of a replay makes: the shown give inside its limits and its per-tick step, every limb
    -- reaching, the torso on its pins, the hips moved only by the give.
    local function tick_limits(name, rows)
        local last, worst_step, worst_gap, worst_hips = 0, 0, 0, 0
        for i, row in rows do
            local r = row.result
            check(r.ok and r.sent, name .. " tick " .. i .. " sends: " .. tostring(r.reason))
            local s = row.shown
            check(s <= G.sink and s >= -G.rise, string.format("%s tick %d: the give %.5f is inside -%g to %g", name, i, s, G.rise, G.sink))
            if i > 1 then
                local dt = row.t - rows[i - 1].t
                local step = math.abs(s - last)
                worst_step = math.max(worst_step, step)
                check(step <= G.slew * math.min(dt, G.slew_dt) + 1e-12,
                    string.format("%s tick %d: the give moved %.5f m in %.4f s, over the slew", name, i, step, dt))
            end
            last = s
            for limb, d in r.plan.diagnostics.limbs do
                check(d.reaches, string.format("%s tick %d: the %s reaches (asks %.5f of %.5f)", name, i, limb, d.requested, d.limit))
            end
            local gap = clavicle_gaps(r.plan.pose)
            worst_gap = math.max(worst_gap, gap)
            check(gap < 1e-4, string.format("%s tick %d: a clavicle ends %.4f mm from its pin", name, i, gap * 1000))
            local gd = r.plan.diagnostics.give
            if s ~= 0 then
                check(gd ~= nil and gd.given == s, name .. " tick " .. i .. ": the plan was composed with the shown give")
                check(math.abs(gd.fold - G.fold * gd.sink) < 1e-12, name .. " tick " .. i .. ": the chest folds fold times the sink")
                worst_hips = math.max(worst_hips, gd.hips_moved)
                check(gd.hips_moved <= math.abs(s) + 1e-4, string.format("%s tick %d: the hips moved %.5f for a give of %.5f", name, i, gd.hips_moved, s))
            else
                check(gd == nil, name .. " tick " .. i .. ": with no give shown the plan has none")
            end
        end
        return worst_step, worst_gap, worst_hips
    end
    local function extremes(rows, from, to)
        local low, high, at_high = 0, 0, nil
        for i = from or 1, to or #rows do
            local s = rows[i].shown
            if s < low then low = s end
            if s > high then high, at_high = s, i end
        end
        return low, high, at_high
    end

    test("steady riding, a steady turn, a held manual and a grind show no give: every send is the parent's, bit for bit", function()
        local runs = {}
        -- t52's riding rows, the cranks turning and the bars moving.
        runs[#runs + 1] = {name = "t52 riding", ticks = ticks_of(STEADY_RIDING),
            articulation = function(i) return {crank_phase = i * .13, steer = math.sin(i * .2) * .3} end}
        -- A turn at 5 m/s, a quarter turn a second, level: the velocity swings round, its vertical part 0.
        local turn_ticks = {}
        for i = 1, 60 do
            local h = i * PI / 2 / 60
            turn_ticks[i] = {t = 2 + i / 60, velocity = {5 * math.sin(h), 0, 5 * math.cos(h)}, position = {10 * (1 - math.cos(h)), 0, 10 * math.sin(h)}}
        end
        runs[#runs + 1] = {name = "steady turn", ticks = turn_ticks, articulation = function() return {crank_phase = 1.1, steer = .3} end}
        -- A manual held level: Ride's held shift and standing, the bike drawn pitched, rolling at 3 m/s.
        local manual_ticks = {}
        for i = 1, 40 do manual_ticks[i] = {t = 3 + i / 60, velocity = {0, 0, 3}, position = {0, 0, 3 * i / 60}} end
        runs[#runs + 1] = {name = "held manual", ticks = manual_ticks,
            articulation = function() return {crank_phase = .3, movement_bike_pitch = -.2, movement_bike_shift = -.05} end,
            rider = function() return MP.manual_rider(.15, 1) end}
        -- A grind down a rail: 4 m/s along, 0.8 down, steady.
        local grind_ticks = {}
        for i = 1, 40 do grind_ticks[i] = {t = 4 + i / 60, velocity = {0, -.8, 4}, position = {0, -.8 * i / 60, 4 * i / 60}} end
        runs[#runs + 1] = {name = "grind", ticks = grind_ticks, articulation = function() return {crank_phase = 0} end}
        local worst_x = 0
        for _, run in runs do
            local o = {articulation = run.articulation, rider = run.rider}
            local new_rows = replay(MP, run.ticks, o)
            local old_rows = replay(PARENT, run.ticks, {articulation = run.articulation, rider = run.rider, no_velocity = true})
            for i, row in new_rows do
                check(row.result.ok and row.result.sent, run.name .. " tick " .. i .. " sends: " .. tostring(row.result.reason))
                check(row.shown == 0, string.format("%s tick %d: no give is shown (%.6f)", run.name, i, row.shown))
                worst_x = math.max(worst_x, math.abs(row.x))
                local diffs = {}
                same(old_rows[i].result.plan.pose, row.result.plan.pose, "pose", diffs)
                check(old_rows[i].result.weight == row.result.weight, run.name .. " tick " .. i .. ": the same weight")
                check(#diffs == 0, run.name .. " tick " .. i .. ": the send is the parent's: " .. table.concat(diffs, "; "))
            end
        end
        check(worst_x < G.dead / 2, string.format("the dead band (%.1f mm) is over twice the largest spring x riding reached (%.3f mm)", G.dead * 1000, worst_x * 1000))
        print(string.format("MEASURE steady riding, turn, manual, grind: spring x at most %.3f mm against a dead band of %.1f mm", worst_x * 1000, G.dead * 1000))
    end)

    test("no vertical motion is bit for bit what the parent composes: no give, a give of 0, a constant velocity", function()
        local cases = {
            {crank_phase = 0}, {crank_phase = 2.2, steer = -.9}, {crank_phase = .7, release_left_foot = .5},
            {crank_phase = .7, tailwhip = PI * .8, tailwhip_release = 1, release_left_foot = 1, release_right_foot = 1},
            {crank_phase = .3, movement_bike_pitch = -.35, movement_bike_shift = -.08, movement_bike_lift = .05},
        }
        local bikes = {{root = {0, 0, 0}, rotation = {0, 0, 0, 1}}, {root = {12.5, -3.25, 200.75}, rotation = qnorm({.0871557, .3, -.05, 1})}}
        local n = 0
        for _, b in bikes do
            for _, a in cases do
                local rider = a.movement_bike_pitch and MP.manual_rider(.2, 1) or nil
                local old = assert(PARENT.compose({bike = b, articulation = a, rider = rider}))
                for _, give in {false, 0} do
                    local input = {bike = b, articulation = a, rider = rider}
                    if give then input.give = give end
                    local new, why = MP.compose(input)
                    check(new ~= nil, "a give of " .. tostring(give) .. " composes: " .. tostring(why))
                    local diffs = {}
                    same(old.pose, new.pose, "pose", diffs)
                    same(old.targets, new.targets, "targets", diffs)
                    same(old.planned, new.planned, "planned", diffs)
                    same(old.diagnostics, new.diagnostics, "diagnostics", diffs)
                    check(#diffs == 0, "give " .. tostring(give) .. ": " .. table.concat(diffs, "; "))
                    n += 1
                end
            end
        end
        check(n == 20, "twenty composes compared")
        -- A Poser fed a constant velocity: the parent's sends, the memo mapping them as before.
        local still = {}
        for i = 1, 30 do still[i] = {t = 1 + i / 60, velocity = {0, 0, 0}, position = {0, 1, 0}} end
        local new_rows, poser = replay(MP, still)
        local old_rows, old_poser = replay(PARENT, still, {no_velocity = true})
        for i, row in new_rows do
            local diffs = {}
            same(old_rows[i].result.plan.pose, row.result.plan.pose, "pose", diffs)
            check(#diffs == 0, "standing tick " .. i .. ": " .. table.concat(diffs, "; "))
        end
        check(poser.memo_hits == old_poser.memo_hits and poser.memo_misses == old_poser.memo_misses and poser.memo_hits >= 28,
            "the memo maps standing as before: " .. tostring(poser.memo_hits) .. " hits")
    end)

    local function landing_case(name, rows, touch, rest)
        local ticks = ticks_of(rows, rest)
        local replayed = replay(MP, ticks)
        local step, gap, hips = tick_limits(name, replayed)
        local rise = extremes(replayed, 1, touch - 1)
        local _, sink, at = extremes(replayed, touch, #replayed)
        return replayed, rise, sink, at, step, gap, hips
    end

    test("a landing in place, replayed from t52, sinks and folds the rider and brings them back up; the air lifts them", function()
        local rows, rise, sink, at, step, gap, hips = landing_case("t52 in place", LANDING_IN_PLACE, IN_PLACE_TOUCH, 60)
        -- The design's numbers (the report and MP.GIVE's comments give them): 1.3 to 1.5 cm up, 2.7 to 3.2 down.
        check(rise <= -.013 and rise >= -.015, string.format("in the air the hips rise %.2f cm", -rise * 100))
        check(sink >= .027 and sink <= .032, string.format("the landing sinks them %.2f cm", sink * 100))
        check(at - IN_PLACE_TOUCH <= 12, "the deepest is within 12 ticks of the touch: " .. (at - IN_PLACE_TOUCH))
        -- Rising all the way before the touch, sinking after it.
        for i = 8, IN_PLACE_TOUCH - 1 do check(rows[i].shown < 0, "falling, tick " .. i .. " is lifted") end
        -- Back up: from the deepest down to nothing, never sinking again on the way and never past rest by a millimetre.
        local back = nil
        for i = at + 1, #rows do
            check(rows[i].shown <= rows[i - 1].shown + 1e-12, "coming back up, tick " .. i .. " does not sink again")
            check(rows[i].shown > -.001, "coming back up, tick " .. i .. " does not bounce past rest")
            if not back and rows[i].shown == 0 then back = i end
        end
        check(back ~= nil and back - at <= 45, "the give is back to exactly nothing within 45 ticks of the deepest: " .. tostring(back and back - at))
        -- The chest folds: the lean at the deepest is the stance's plus fold times the sink.
        local gd = rows[at].result.plan.diagnostics.give
        check(math.abs(gd.lean - (MP.STANCE.lean + G.fold * sink)) < 1e-12 and gd.share == 1, "at the deepest the hips lean forward by the fold")
        check(math.deg(gd.fold) >= 2.2 and math.deg(gd.fold) <= 2.8, string.format("the chest folds %.2f degrees at the deepest", math.deg(gd.fold)))
        print(string.format("MEASURE t52 in place: air %.2f cm up, landing %.2f cm down %d ticks after the touch, back %d ticks later; fold %.2f deg; largest step %.3f cm; clavicles %.4f mm; hips moved %.2f cm",
            -rise * 100, sink * 100, at - IN_PLACE_TOUCH, back - at, math.deg(gd.fold), step * 100, gap * 1000, hips * 100))
    end)

    test("a landing at speed, replayed from t52, gives as one in place does", function()
        local _, rise, sink, at, step = landing_case("t52 at speed", LANDING_AT_SPEED, AT_SPEED_TOUCH, 60)
        check(rise <= -.013 and rise >= -.015, string.format("in the air the hips rise %.2f cm", -rise * 100))
        check(sink >= .027 and sink <= .032, string.format("the landing sinks them %.2f cm", sink * 100))
        print(string.format("MEASURE t52 at speed: air %.2f cm up, landing %.2f cm down %d ticks after the touch; largest step %.3f cm",
            -rise * 100, sink * 100, at - AT_SPEED_TOUCH, step * 100))
    end)

    test("a hop's pop from standing, replayed from t60: a small dip at the pop, then lifted through the air", function()
        local ticks = ticks_of(POP_IN_PLACE)
        local rows = replay(MP, ticks)
        tick_limits("t60 pop", rows)
        check(rows[1].shown == 0, "standing shows nothing")
        local dip = 0
        for i = 2, 8 do dip = math.max(dip, rows[i].shown) end
        check(dip > 0 and dip < .008, string.format("the pop's 3.39 m/s in a tick dips the hips %.2f cm", dip * 100))
        local low = extremes(rows, 2, 40)
        check(low < -.008, string.format("then the air lifts them %.2f cm", -low * 100))
        local _, sink = extremes(rows, 41, #rows)
        check(sink > .015, string.format("the landing's first eight ticks sink them %.2f cm", sink * 100))
        print(string.format("MEASURE t60 pop: dip %.2f cm, air %.2f cm up, %.2f cm down by the log's last row", dip * 100, -low * 100, sink * 100))
    end)

    test("a 10 cm kerb rolled off at 0.43 m/s, replayed from t57, gives under a centimetre and settles", function()
        local rows = replay(MP, ticks_of(KERB, 40))
        tick_limits("t57 kerb", rows)
        local low, high = extremes(rows)
        check(high >= .003 and high <= .006 and low > -.003, string.format("the kerb gives %.2f cm down, %.2f up", high * 100, -low * 100))
        check(rows[#rows].shown == 0, "and it settles to nothing standing")
        print(string.format("MEASURE t57 kerb: %.2f cm down, %.2f cm up", high * 100, -low * 100))
    end)

    -- A hop's motion as a function of time: standing, a pop to 3.39 m/s, free fall back to the ground, a landing at 22
    -- m/s^2 to rest, then standing.
    local function hop_velocity(t)
        local pop, flight = .2, 2 * 3.39 / 9.81
        if t < pop then return 0 end
        if t < pop + flight then return 3.39 - 9.81 * (t - pop) end
        local land = t - pop - flight
        local v = -3.39 + 22 * land
        return v < 0 and v or 0
    end
    local function sampled(times)
        local out, x = {}, 0
        for i, t in times do out[i] = {t = 1 + t, velocity = {0, hop_velocity(t), 0}, position = {0, 0, 0}} end
        return out
    end
    local function timeline(step, total)
        local times, t = {}, 0
        while t < total do times[#times + 1] = t; t += step end
        return times
    end

    test("the same hop at 60 and at 144 a second and with uneven ticks gives the same give; a 100 ms frame moves it at most 1.5 cm", function()
        local total = 1.8
        local jitter, t, k = {}, 0, 0
        local pattern = {.014, .021, .016, .018, .015, .017, .019}
        while t < total do jitter[#jitter + 1] = t; k += 1; t += pattern[(k - 1) % #pattern + 1] end
        local runs = {r60 = timeline(1 / 60, total), r144 = timeline(1 / 144, total), uneven = jitter, r25 = timeline(.04, total),
            r10 = timeline(.1, total)}
        local peaks = {}
        for name, times in runs do
            local rows = replay(MP, sampled(times))
            local worst = tick_limits(name, rows)
            local low, high = extremes(rows)
            -- The pop's dip: the most it sinks in the tenth of a second after the pop at 0.2 s.
            local dip = 0
            for _, row in rows do if row.t > 1.2 and row.t <= 1.3 then dip = math.max(dip, row.shown) end end
            peaks[name] = {low = low, high = high, step = worst, dip = dip}
        end
        local a, b, c, d = peaks.r60, peaks.r144, peaks.uneven, peaks.r25
        check(math.abs(a.high - b.high) < .002 and math.abs(a.low - b.low) < .001,
            string.format("60 and 144 Hz: %.2f/%.2f cm down, %.2f/%.2f up", a.high * 100, b.high * 100, -a.low * 100, -b.low * 100))
        check(math.abs(a.dip - b.dip) < .001 and a.dip > .002,
            string.format("the pop dips them %.2f cm at 60 Hz and %.2f at 144", a.dip * 100, b.dip * 100))
        check(math.abs(a.high - c.high) < .002 and math.abs(a.low - c.low) < .001,
            string.format("even and uneven ticks: %.2f/%.2f cm down, %.2f/%.2f up", a.high * 100, c.high * 100, -a.low * 100, -c.low * 100))
        check(math.abs(a.high - d.high) < .003 and math.abs(a.low - d.low) < .001,
            string.format("60 and 25 Hz: %.2f/%.2f cm down, %.2f/%.2f up", a.high * 100, d.high * 100, -a.low * 100, -d.low * 100))
        -- The design's limits, as numbers: 0.75 cm a tick at 60 Hz, 0.3125 at 144, 1.5 cm after any longer frame.
        check(a.step <= .0075 + 1e-9 and b.step <= .003125 + 1e-9, string.format("a tick moves the give %.3f cm at 60 Hz and %.3f at 144", a.step * 100, b.step * 100))
        check(peaks.r10.step <= .015 + 1e-9 and peaks.r10.step > .0075,
            string.format("100 ms frames move it %.2f cm a frame at most", peaks.r10.step * 100))
        print(string.format("MEASURE hop: 60 Hz %.2f down %.2f up dip %.2f step %.3f; 144 Hz %.2f down %.2f up dip %.2f step %.3f; uneven %.2f down %.2f up; 25 Hz %.2f down %.2f up; 100 ms frames %.2f down %.2f up step %.3f (cm)",
            a.high * 100, -a.low * 100, a.dip * 100, a.step * 100, b.high * 100, -b.low * 100, b.dip * 100, b.step * 100, c.high * 100, -c.low * 100,
            d.high * 100, -d.low * 100, peaks.r10.high * 100, -peaks.r10.low * 100, peaks.r10.step * 100))
    end)

    test("the first tick, a remount, a stop, a refusal, a gap over the hold and a teleport start from rest", function()
        local s, shown = MP.give_step(nil, {0, -2.5, 0}, {0, 5, 0}, 1 / 60)
        check(shown == 0 and s.x == 0 and s.u == 0 and s.shown == 0, "a first tick starts at rest whatever the bike is doing")
        check(MP.give_step(nil, nil, nil, 1 / 60) == nil, "no velocity and no state: still nothing")
        -- Into a landing.
        local v = -2.6
        for _ = 1, 10 do s = MP.give_step(s, {0, v, 0}, {0, 5, 0}, 1 / 60); v = math.min(0, v + .37) end
        check(s.shown > .01, "ten ticks into a landing it has sunk: " .. s.shown)
        local held = s
        local again, same_shown = MP.give_step(held, {0, 0, 0}, {0, 5, 0}, 0)
        check(again == held and same_shown == held.shown, "a tick of no time changes nothing")
        local relaxed = MP.give_step(held, nil, {0, 5, 0}, 1 / 60)
        check(relaxed.shown > 0 and relaxed.velocity == held.velocity, "a tick with no velocity keeps the vertical speed and relaxes")
        -- Over the hold, and the bike now going down at 2.5 m/s (where that speed takes it, so not a teleport): from
        -- rest, so that change is not taken as a tick's.
        local after, after_gap = MP.give_step(held, {0, -2.5, 0}, {0, 5 - 1.25 * .31, 0}, .31)
        check(after_gap == 0 and after.x == 0 and after.u == 0, "a tick over the hold from the last starts from rest")
        local _, long = MP.give_step(held, {0, 0, 0}, {0, 5, 0}, .1)
        check(long ~= 0 and math.abs(long - held.shown) <= G.slew * G.slew_dt + 1e-12, "a 100 ms tick under the hold does not reset, and moves within the slew")
        local _, teleported = MP.give_step(held, {0, 0, 0}, {0, 5, 3}, 1 / 60)
        check(teleported == 0, "a bike put 3 m away starts from rest")
        local _, moved = MP.give_step(held, {0, 0, 0}, {0, 5, .5}, 1 / 60)
        check(moved ~= 0, "half a metre is not a teleport")
        -- A Poser through a landing, then each way of ending: the next ride starts from rest.
        local function landed()
            local rows, poser = replay(MP, ticks_of(LANDING_IN_PLACE))
            check(poser.give and poser.give.shown > .01, "the ride ends sunk")
            return poser, rows[#rows].t
        end
        local function first_shown(poser, t)
            local r = poser:tick(t + 1 / 60, {bike = {center_of_mass = {0, 1, 0}, rotation = {0, 0, 0, 1}}, articulation = {crank_phase = .4},
                velocity = vector.create(0, -2.5, 0)})
            return r, poser.give and poser.give.shown
        end
        do
            local poser, t = landed()
            poser:dismount(t)
            for k = 1, 30 do poser:tick(t + k / 60, {bike = {center_of_mass = {0, 1, 0}, rotation = {0, 0, 0, 1}}, articulation = {crank_phase = .4}}) end
            check(poser.state == "off" and poser.give == nil, "blended out, the give is gone")
            poser:mount(t + 1)
            check(poser.give == nil, "a remount starts the give from rest")
            local _, s1 = first_shown(poser, t + 1)
            check(s1 == 0, "and its first tick shows nothing")
        end
        do
            local poser, t = landed()
            poser:mount(t)
            check(poser.give == nil, "a mount while still mounted starts the give from rest")
        end
        do
            local poser, t = landed()
            poser:stop()
            check(poser.give == nil, "a stop drops the give")
        end
        do
            local poser, t = landed()
            poser:tick(t - 1, {bike = {center_of_mass = {0, 1, 0}, rotation = {0, 0, 0, 1}}, articulation = {crank_phase = .4}})
            check(poser.state == "refused" and poser.give == nil, "a refusal drops the give")
        end
        do
            local poser, t = landed()
            poser:dismount(t)
            for k = 1, 30 do poser:tick(t + k / 60, {bike = {center_of_mass = {0, 1, 0}, rotation = {0, 0, 0, 1}}, articulation = {crank_phase = .4}}) end
            poser:tick(t + 1, {bike = {center_of_mass = {0, 1, 0}, rotation = {0, 0, 0, 1}}, articulation = {crank_phase = .4}, velocity = vector.create(0, -2, 0)})
            check(poser.give == nil, "an off poser's tick keeps no give")
        end
    end)

    -- Arms and legs across the bike's articulations at gives across the range.
    local SWEEP = {}
    for i = 0, 11 do SWEEP[#SWEEP + 1] = {name = "crank " .. i, a = {crank_phase = i * PI / 6}} end
    for _, st in {-.9, -.6, .6, .9} do SWEEP[#SWEEP + 1] = {name = "steer " .. st, a = {crank_phase = 1, steer = st}} end
    for _, k in {"barspin_release", "tailwhip_release", "release_left_hand", "release_right_hand", "release_left_foot", "release_right_foot"} do
        for _, v in {.5, 1} do SWEEP[#SWEEP + 1] = {name = k .. " " .. v, a = {crank_phase = .7, [k] = v}} end
    end
    SWEEP[#SWEEP + 1] = {name = "barspin", a = {crank_phase = .7, barspin = PI / 2, barspin_release = 1, release_left_hand = 1, release_right_hand = 1}}
    SWEEP[#SWEEP + 1] = {name = "tailwhip", a = {crank_phase = .7, tailwhip = PI * .8, tailwhip_release = 1, release_left_foot = 1, release_right_foot = 1}}
    SWEEP[#SWEEP + 1] = {name = "lift", a = {crank_phase = 2, movement_bike_lift = .12}}
    SWEEP[#SWEEP + 1] = {name = "pitch up", a = {crank_phase = 2, movement_bike_pitch = -.3}}
    SWEEP[#SWEEP + 1] = {name = "pitch down", a = {crank_phase = 2, movement_bike_pitch = .3}}
    SWEEP[#SWEEP + 1] = {name = "nose manual half up", a = {crank_phase = .3, movement_bike_pitch = .43, movement_bike_shift = .06}, rider = MP.manual_rider(-.2, .5, 1, 1)}
    for k = 0, 7 do SWEEP[#SWEEP + 1] = {name = "crouched, crank " .. k, a = {crank_phase = k * PI / 4}, rider = {crouch = .3}} end
    SWEEP[#SWEEP + 1] = {name = "leaning far", a = {crank_phase = 1.5}, rider = {lean = 1.2}}
    SWEEP[#SWEEP + 1] = {name = "upright", a = {crank_phase = 1.5}, rider = {lean = 0}}
    -- Crouched, the legs have room to rise, so a rise leans the hips back to their least.
    SWEEP[#SWEEP + 1] = {name = "upright, crouched", a = {crank_phase = 1.5}, rider = {lean = 0, crouch = .2}}
    SWEEP[#SWEEP + 1] = {name = "nearly upright, crouched", a = {crank_phase = 1.5}, rider = {lean = .01, crouch = .2}}
    test("every limb keeps its reach and every target, at gives across the range, in every articulation", function()
        local GIVES = {-G.rise * .999, -.008, .004, .01, .03, G.sink * .999}
        local composes, shortened, limited = 0, 0, 0
        for _, c in SWEEP do
            local base = assert(MP.compose({bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}, articulation = c.a, rider = c.rider}))
            for _, give in GIVES do
                local out, why = MP.compose({bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}, articulation = c.a, rider = c.rider, give = give})
                check(out ~= nil, c.name .. " give " .. give .. " composes: " .. tostring(why))
                composes += 1
                local gd = out.diagnostics.give
                check(gd ~= nil and gd.share >= 0 and gd.share <= 1, c.name .. ": the give is reported")
                if gd.share < 1 then shortened += 1 end
                if base.diagnostics.fit == 0 then
                    check(out.diagnostics.fit == 0, string.format("%s give %.3f: the fit has nothing to do with the give either (%.6f)", c.name, give, out.diagnostics.fit))
                end
                for name, d in out.diagnostics.limbs do
                    local before = base.diagnostics.limbs[name]
                    if before.reaches then
                        check(d.reaches, string.format("%s give %.3f: the %s reached without it and does with it (%.5f of %.5f)", c.name, give, name, d.requested, d.limit))
                        -- The give keeps a millimetre short of straight (limit is the length less 0.1 mm), or no
                        -- further than the limb already was.
                        local room = math.max(d.limit + 1e-4 - .001, before.requested)
                        check(d.requested <= room + 1e-7, string.format("%s give %.3f: the %s stays a millimetre short of straight (%.6f of %.6f)", c.name, give, name, d.requested, room))
                    else
                        limited += 1
                        check(d.requested <= before.requested + 1e-7, string.format("%s give %.3f: the %s, out of reach without it, is no further (%.7f of %.7f)", c.name, give, name, d.requested, before.requested))
                    end
                end
                -- Hands and feet keep their targets: nothing of the bike's contacts moves with the give.
                local diffs = {}
                same(base.targets.palms, out.targets.palms, "palms", diffs)
                same(base.targets.ankles, out.targets.ankles, "ankles", diffs)
                same(base.targets.hands, out.targets.hands, "hands", diffs)
                same(base.targets.feet, out.targets.feet, "feet", diffs)
                same(base.targets.free_palms, out.targets.free_palms, "free palms", diffs)
                same(base.targets.free_ankles, out.targets.free_ankles, "free ankles", diffs)
                check(#diffs == 0, c.name .. " give " .. give .. ": " .. table.concat(diffs, "; "))
                for i, limb in {"left_leg", "right_leg"} do
                    if out.diagnostics.limbs[limb].reaches then
                        check(len(sub(out.planned[limb].tip, out.targets.ankles[i])) < 1e-9, c.name .. ": the " .. limb .. " ends on its ankle target")
                    end
                end
                -- The floors hold: the hips over the saddle stay above its floor, a held knee no tighter than its least.
                if base.diagnostics.hip_seat[2] >= base.diagnostics.seat_floor - 1e-9 then
                    check(out.diagnostics.hip_seat[2] >= out.diagnostics.seat_floor - 1e-9,
                        string.format("%s give %.3f: the hips stay above the saddle's floor (%.4f, floor %.4f)", c.name, give, out.diagnostics.hip_seat[2], out.diagnostics.seat_floor))
                end
                for _, limb in {"left_leg", "right_leg"} do
                    local d = out.diagnostics.limbs[limb]
                    if d.release == 0 and base.diagnostics.limbs[limb].interior_degrees >= 50 - 1e-6 then
                        check(d.interior_degrees >= 50 - 1e-6, string.format("%s give %.3f: the held %s's knee folds to %.2f degrees", c.name, give, limb, d.interior_degrees))
                    end
                end
                check(gd.lean >= 0 and gd.lean <= 1.2, c.name .. ": the lean stays inside 0 to 1.2")
                check(clavicle_gaps(out.pose) < 1e-4, c.name .. " give " .. give .. ": the clavicles end on the pins")
                for _, id in TORSO do
                    local want, got = MP.TORSO_TURNS[id], out.pose[id].place.rotation
                    for k = 1, 4 do check(got[k] == want[k], c.name .. ": torso joint " .. id .. " keeps the rig's fixed turn") end
                end
            end
        end
        print(string.format("MEASURE reach sweep: %d composes, %d gives shortened to keep reach, %d limbs already out of reach without it", composes, shortened, limited))
    end)

    test("a rise leans the hips back no further than upright: an upright rider's rise keeps the lean at 0", function()
        -- Arms long enough that every limb reaches, so nothing but the lean's own floor holds the lean at 0.
        local bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}
        local found = 0
        for _, lean in {0, .01} do
            for step = 0, 10 do
                local l = .30 + step * .02
                local options = {rig = {lengths = {left_arm = l, left_fore_arm = l, right_arm = l, right_fore_arm = l}}}
                local input = {bike = bike, articulation = {crank_phase = 1.5}, rider = {lean = lean, crouch = .2}}
                local base = MP.compose(input, options)
                local all = base ~= nil
                if all then for _, d in base.diagnostics.limbs do all = all and d.reaches end end
                if all then
                    input.give = -G.rise * .999
                    local out = assert(MP.compose(input, options))
                    local gd = out.diagnostics.give
                    if gd.share == 1 then
                        found += 1
                        check(gd.lean == 0 and gd.fold == -lean, string.format("lean %.2f, arms %.2f: the rise leans back to upright and no further (%.4f)", lean, l, gd.lean))
                        for name, d in out.diagnostics.limbs do check(d.reaches, string.format("lean %.2f, arms %.2f: the %s reaches", lean, l, name)) end
                    end
                end
            end
        end
        check(found >= 4, "an upright rider with room for the whole rise is found: " .. found)
    end)

    test("a give that would take a limb out of reach is shortened to the share that keeps it, and it is continuous", function()
        -- The rider's own hips raised until a leg is nearly straight: then the rise has to stop short. The first raise
        -- (in half centimetres) at which the largest rise is cut to part of itself, at the crank phase that does it.
        local bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}
        local found = nil
        for h = 0, 40 do
            for k = 0, 7 do
                local rider = {hip_offset = {0, h * .005, 0}}
                local a = {crank_phase = k * PI / 4}
                local base = assert(MP.compose({bike = bike, articulation = a, rider = rider}))
                local all = true
                for _, d in base.diagnostics.limbs do all = all and d.reaches end
                local out = assert(MP.compose({bike = bike, articulation = a, rider = rider, give = -G.rise * .999}))
                local share = out.diagnostics.give.share
                if base.diagnostics.fit == 0 then
                    check(out.diagnostics.fit == 0, string.format("hips raised %.1f cm, crank %d: the fit has nothing to do with the rise (%.6f)", h * .5, k, out.diagnostics.fit))
                end
                for name, d in out.diagnostics.limbs do
                    local before = base.diagnostics.limbs[name]
                    local room = math.max(d.limit + 1e-4 - .001, before.requested)
                    check(not before.reaches or d.requested <= room + 1e-7, string.format("hips raised %.1f cm, crank %d: the %s stays a millimetre short of straight (%.6f of %.6f)", h * .5, k, name, d.requested, room))
                end
                if all and share > 0 and share < 1 and not found then found = {rider = rider, a = a, share = share, base = base} end
            end
            if found then break end
        end
        check(found ~= nil, "some raise of the hips leaves the largest rise only part of its room")
        local last_hip, last_share = nil, 1
        for k = 0, 80 do
            local give = -G.rise * .999 * k / 80
            local out = assert(MP.compose({bike = bike, articulation = found.a, rider = found.rider, give = give ~= 0 and give or nil}))
            for name, d in out.diagnostics.limbs do
                check(d.reaches, "near straight, give " .. give .. ": the " .. name .. " reaches")
                local room = math.max(d.limit + 1e-4 - .001, found.base.diagnostics.limbs[name].requested)
                check(d.requested <= room + 1e-7, string.format("near straight, give %.5f: the %s stays a millimetre short of straight (%.6f of %.6f)", give, name, d.requested, room))
            end
            local hip = out.diagnostics.hip_local
            if last_hip then check(len(sub(hip, last_hip)) < .0005, "the hips move under half a millimetre for each eightieth of the rise") end
            last_hip = hip
            if out.diagnostics.give then last_share = out.diagnostics.give.share end
        end
        check(last_share == found.share, "the sweep ends at the shortened share")
        print(string.format("MEASURE hips raised %.1f cm, crank %.2f: the largest rise is cut to %.3f of itself", found.rider.hip_offset[2] * 100, found.a.crank_phase, found.share))
    end)

    test("where a floor takes a sink back, the lean alone keeps the reach too: hip sockets set behind the hips", function()
        -- The give is checked at the sunk place and at the unsunk place with its lean. With the sockets 15 cm behind
        -- the hips, the forward lean lifts them off the pedals while the sink lowers them; crouched onto the saddle's
        -- floor, the floor takes the sink back and leaves the lean, so only the second check keeps the legs reaching.
        local bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}
        local tried, shortened = 0, 0
        for step = 0, 30 do
            local l = .36 + step * .005
            local options = {rig = {lengths = {left_up_leg = l, left_leg = l, right_up_leg = l, right_leg = l},
                roots = {left_up_leg = {0, -.15, .0865}, right_up_leg = {0, -.15, -.0865}}}}
            for k = 0, 7 do
                local input = {bike = bike, articulation = {crank_phase = k * PI / 4}, rider = {crouch = .3}}
                local base = MP.compose(input, options)
                if base and base.diagnostics.fit == 0 then
                    local all = true
                    for _, d in base.diagnostics.limbs do all = all and d.reaches end
                    if all then
                        tried += 1
                        input.give = G.sink * .999
                        local out = assert(MP.compose(input, options))
                        if out.diagnostics.give.share < 1 then shortened += 1 end
                        check(out.diagnostics.fit == 0, string.format("legs %.3f, crank %d: the fit has nothing to do with the give (%.6f)", l, k, out.diagnostics.fit))
                        for name, d in out.diagnostics.limbs do check(d.reaches, string.format("legs %.3f, crank %d: the %s reaches", l, k, name)) end
                    end
                end
            end
        end
        check(tried > 20 and shortened > 0, "some of these gives are shortened: " .. shortened .. " of " .. tried)
        print(string.format("MEASURE sockets behind, crouched: %d of %d largest sinks shortened to keep the reach", shortened, tried))
    end)

    test("a standing manual does not give; half standing gives half; tricks give inside the limits", function()
        local bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}
        local a = {crank_phase = .3, movement_bike_pitch = -.35, movement_bike_shift = -.08, movement_bike_lift = .05}
        local stood = MP.manual_rider(.2, 1)
        local none = assert(MP.compose({bike = bike, articulation = a, rider = stood}))
        local given = assert(MP.compose({bike = bike, articulation = a, rider = stood, give = .03}))
        local diffs = {}
        same(none.pose, given.pose, "pose", diffs)
        check(#diffs == 0 and given.diagnostics.give == nil, "standing all the way up, the manual's hips are Ride's: no give")
        local half = assert(MP.compose({bike = bike, articulation = {crank_phase = 1}, rider = {standing = .5}, give = .03}))
        check(math.abs(half.diagnostics.give.sink - .015) < 1e-12, "half standing, half the give")
        for _, c in SWEEP do
            if c.a.barspin or c.a.tailwhip or c.a.release_left_foot or c.a.barspin_release then
                local out = assert(MP.compose({bike = bike, articulation = c.a, give = G.sink * .999}))
                check(out.diagnostics.give.hips_moved <= G.sink + 1e-4, c.name .. ": the hips move no more than the give")
            end
        end
    end)

    test("the give's bounds: compose refuses one outside them, and the step never shows more whatever the velocity does", function()
        local bike = {root = {0, 0, 0}, rotation = {0, 0, 0, 1}}
        for _, bad in {G.sink + 1e-9, -G.rise - 1e-9, 0 / 0, math.huge, "1"} do
            check(MP.compose({bike = bike, articulation = {crank_phase = 0}, give = bad}) == nil, "a give of " .. tostring(bad) .. " is refused")
        end
        check(MP.compose({bike = bike, articulation = {crank_phase = 0}, give = G.sink}) ~= nil and
            MP.compose({bike = bike, articulation = {crank_phase = 0}, give = -G.rise}) ~= nil, "the limits themselves compose")
        -- A deterministic storm: the vertical speed jumping up to 40 m/s either way, ticks of 2 to 250 ms.
        local seed = 12345
        local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
        local s = MP.give_step(nil, {0, 0, 0}, {0, 0, 0}, 0)
        local high, low = 0, 0
        local y, vy = 0, 0
        for _ = 1, 4000 do
            local dt = .002 + rnd() * .248
            local before = s.shown
            local shown
            local v = (rnd() - .5) * 80
            y += (vy + v) * .5 * dt; vy = v -- where that velocity takes it, so no tick reads as a teleport
            s, shown = MP.give_step(s, {0, v, 0}, {0, y, 0}, dt)
            check(shown <= G.sink and shown >= -G.rise, "the storm stays inside the limits: " .. shown)
            check(math.abs(shown - before) <= G.slew * math.min(dt, G.slew_dt) + 1e-12, "the storm moves it within the slew")
            high, low = math.max(high, shown), math.min(low, shown)
        end
        check(high > .04 and low < -.012, string.format("the storm reaches near both limits: %.2f down, %.2f up", high * 100, -low * 100))
        check(high <= .05 and low >= -.015, "the design's limits, as numbers: never more than 5 cm down or 1.5 cm up")
    end)

    test("the shown give is shaped: nothing in the dead band, smooth past it, under its limits", function()
        local f = MP.give_shape
        local d = G.dead
        check(f(0) == 0 and f(d) == 0 and f(-d) == 0, "nothing within the dead band")
        check(f(d * 1.0001) > 0 and f(-d * 1.0001) < 0, "something just past it, either way")
        local y = (.5 * d) ^ 2 / (2 * d)
        check(math.abs(f(1.5 * d) - G.sink * math.tanh(y / G.sink)) < 1e-15, "past it, the square start")
        local a, b = f(2 * d - 1e-9), f(2 * d + 1e-9)
        check(math.abs(a - b) < 1e-8, "continuous where the square start meets the straight")
        local slope_in = (f(2 * d) - f(2 * d - 1e-7)) / 1e-7
        local slope_out = (f(2 * d + 1e-7) - f(2 * d)) / 1e-7
        check(math.abs(slope_in - slope_out) < 1e-3, "and smooth there")
        check(f(.2) < G.sink and f(.2) > G.sink * .99 and f(-.05) > -G.rise and f(-.05) < -G.rise * .99, "far out it approaches its limit each way")
        check(f(10) <= G.sink and f(-10) >= -G.rise, "and never passes it")
        check(math.abs(f(.01) - G.sink * math.tanh((.01 - 1.5 * d) / G.sink)) < 1e-15, "a sink's shape uses the sink's limit")
        check(math.abs(f(-.01) + G.rise * math.tanh((.01 - 1.5 * d) / G.rise)) < 1e-15, "a rise's uses the rise's")
        local last = -1
        for k = -200, 200 do
            local v = f(k * .0005)
            check(v >= last, "it never goes back")
            last = v
        end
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
