-- The rider's mounted posture: each tick, the reskate.skater.pose table that sets the rider's own
-- joints (the joint places of ReSkate PR #365, upstream 8fe5d019) so that both hands hold the grips,
-- both feet stand on the pedals as the cranks turn, and the pelvis rides over the saddle, leaning
-- toward the bars and turning a little with them, the torso, shoulders, neck and head held on it in
-- one fixed shape. Pure maths and one call, skater.pose: nothing else of the reskate API is touched,
-- and nothing runs on require.
--
-- Coordinates: authored bike +Y up, +Z forward, +X rider-left (bike_geometry.lua, bike_visual.lua);
-- Hamilton quaternions {x, y, z, w}; metres and radians.
--
-- The joints' own axes are not guessed. They were measured from the r3 alignment capture
-- (build/bmx/alignment-actual-v3/storage-after-stop.json, observations.joints: 14 joints read with
-- skater.joint while the default skater stood still on MPR): every arm and leg joint points at its
-- child along its own +X, an elbow or knee bends about the +Z it shares with the joint above it
-- (positive angles fold it), and the hips have +X up the spine, +Y forward and +Z to the rider's
-- left. contrib/bmx-lab/bmx-plugin's mounted_pose_tests.lua checks each of these against those rows;
-- this mod's Test/mounted_pose_tests.lua checks the torso (MP.TORSO_RIG). A pose is a request: it
-- proves nothing about how the game draws it (DESIGN.md says what only the game can show).
--
-- skater.pose blends every joint's value in its parent's frame by the weight (pose_place.cpp
-- apply). A joint given a position is therefore pulled off the end of a parent that is itself only
-- part blended, so no hand, foot, elbow or knee is ever given a position here: each limb is a chain
-- of turns from a shoulder or hip socket, and at weight 1 the chain itself ends on the grip or pedal.
-- The one position below the hips, a pinned shoulder, is set in the hips' own frame, so during a
-- blend it moves only by the stance's difference from where the clavicle, itself still blending
-- from the animation's, ends (about 3 cm from the animation's in the r3 capture); at weight 1 the
-- posed clavicle ends on the pin.
-- The torso is held on the hips as well: the spine, both clavicles, the neck and the head are each
-- turned by a constant in its parent's frame (MP.TORSO_RIG), so the game's on-foot animation no
-- longer moves the chest under the pinned shoulders, and each pinned shoulder sits on the end of its
-- clavicle at the clavicle's rest length. They are given no position either: the game only ever turns
-- them (trial t49's capture), so their translations stay the skeleton's own.
--
-- MOUNTED_POSE_QUALIFIED stays false until the pose has been seen in the game. Until then a Poser
-- refuses and calls nothing; MP.compose (pure) works either way.
local MOUNTED_POSE_QUALIFIED = true
local G0 = require("./bike_geometry")
local Bones = require("./bones")

local MP = {}
MP.QUALIFIED = MOUNTED_POSE_QUALIFIED
MP.MAX_JOINTS = 128 -- plugin_api_world.cpp skater_pose since PR #365 (was 64)
MP.HOLD_SECONDS = .3 -- a pose holds 0.3 s, so it is sent again every tick
MP.SENT_JOINT_LIMIT = 4 -- upstream 3d706383: others are sent no joint further than 4 m from its parent
MP.POSITION_LIMIT = 1e5 -- position_of: a finite position within 100 km
MP.NOT_QUALIFIED = "the mounted pose is not qualified for the game (MOUNTED_POSE_QUALIFIED=false): nothing was sent"
-- A place without a position or a rotation: PR #365's skater.pose refuses it while reading the joints,
-- before it looks at the weight; an older skater.pose reads no place and refuses the weight of 2.
-- Either way nothing is posed. See MP.classify_probe.
MP.PROBE_JOINT = 49
MP.PROBE_WEIGHT = 2

local PI = math.pi
local EPS = 1e-9

------------------------------------------------------------------- maths
local function finite(x) return type(x) == "number" and x == x and math.abs(x) < math.huge end
-- {x, y, z} or a Luau vector, finite and within `bound` on each axis; a fresh array or nil.
local function vec3(v, bound)
    local x, y, z
    if type(v) == "vector" then
        x, y, z = v.x, v.y, v.z
    elseif type(v) == "table" then
        x, y, z = v[1], v[2], v[3]
    else
        return nil
    end
    bound = bound or 1e6
    if not (finite(x) and finite(y) and finite(z)) or math.abs(x) > bound or math.abs(y) > bound or math.abs(z) > bound then
        return nil
    end
    return {x, y, z}
end
local function add(a, b) return {a[1] + b[1], a[2] + b[2], a[3] + b[3]} end
local function sub(a, b) return {a[1] - b[1], a[2] - b[2], a[3] - b[3]} end
local function mul(a, k) return {a[1] * k, a[2] * k, a[3] * k} end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function cross(a, b) return {a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]} end
local function length(a) return math.sqrt(dot(a, a)) end
local function unit(a)
    local n = length(a)
    if not finite(n) or n < EPS then return nil end
    return mul(a, 1 / n)
end
local function lerp(a, b, t) return add(a, mul(sub(b, a), t)) end
local function clamp(x, low, high) return math.max(low, math.min(high, x)) end
local function smooth(t) return t * t * (3 - 2 * t) end
local function normalized(q)
    local n = math.sqrt(q[1] * q[1] + q[2] * q[2] + q[3] * q[3] + q[4] * q[4])
    return {q[1] / n, q[2] / n, q[3] / n, q[4] / n}
end
-- A unit quaternion within `tolerance` of length 1 (squared), normalized; nil otherwise.
local function quat(q, tolerance)
    if type(q) ~= "table" then return nil end
    local n = 0
    for i = 1, 4 do
        if not finite(q[i]) then return nil end
        n += q[i] * q[i]
    end
    if math.abs(n - 1) > (tolerance or .001) then return nil end
    return normalized(q)
end
local function multiply(a, b)
    return {a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2],
        a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
        a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4],
        a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3]}
end
local function conjugate(q) return {-q[1], -q[2], -q[3], q[4]} end
local function turn(q, p)
    local u = {q[1], q[2], q[3]}
    local t = mul(cross(u, p), 2)
    return add(p, add(mul(t, q[4]), cross(u, t)))
end
local function axis_angle(n, angle)
    local s = math.sin(angle * .5)
    return {n[1] * s, n[2] * s, n[3] * s, math.cos(angle * .5)}
end
-- The shorter way from a to b, t of it.
local function slerp(a, b, t)
    local c = a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]
    if c < 0 then b, c = {-b[1], -b[2], -b[3], -b[4]}, -c end
    if c > .9995 then
        return normalized({a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, a[4] + (b[4] - a[4]) * t})
    end
    local angle = math.acos(math.min(1, c))
    local s = math.sin(angle)
    local wa, wb = math.sin((1 - t) * angle) / s, math.sin(t * angle) / s
    return normalized({a[1] * wa + b[1] * wb, a[2] * wa + b[2] * wb, a[3] * wa + b[3] * wb, a[4] * wa + b[4] * wb})
end
-- The rotation whose own +X, +Y and +Z are x, y and z (orthonormal, right-handed).
local function from_axes(x, y, z)
    local t = x[1] + y[2] + z[3]
    local q
    if t > 0 then
        local s = math.sqrt(t + 1) * 2
        q = {(y[3] - z[2]) / s, (z[1] - x[3]) / s, (x[2] - y[1]) / s, .25 * s}
    elseif x[1] > y[2] and x[1] > z[3] then
        local s = math.sqrt(1 + x[1] - y[2] - z[3]) * 2
        q = {.25 * s, (x[2] + y[1]) / s, (x[3] + z[1]) / s, (y[3] - z[2]) / s}
    elseif y[2] > z[3] then
        local s = math.sqrt(1 + y[2] - x[1] - z[3]) * 2
        q = {(x[2] + y[1]) / s, .25 * s, (y[3] + z[2]) / s, (z[1] - x[3]) / s}
    else
        local s = math.sqrt(1 + z[3] - x[1] - y[2]) * 2
        q = {(x[3] + z[1]) / s, (y[3] + z[2]) / s, .25 * s, (x[2] - y[1]) / s}
    end
    return normalized(q)
end
local function wrap(angle) return angle - 2 * PI * math.floor((angle + PI) / (2 * PI)) end
local function degrees(radians) return radians * 180 / PI end
local function freeze(t)
    for _, v in t do if type(v) == "table" and not table.isfrozen(v) then freeze(v) end end
    return table.freeze(t)
end
MP.math = freeze({turn = turn, multiply = multiply, conjugate = conjugate, axis_angle = axis_angle,
    from_axes = from_axes, wrap = wrap, slerp = slerp})

------------------------------------------------------------------- joints
-- Names and ids from bones.lua (Extension/Skater/skater_skeleton.h and plugin_api_world.cpp), with
-- the parent each chain below needs. A bones.lua that disagrees refuses every pose.
local NEEDED = {
    hips = 1, right_arm = 46, right_fore_arm = "right_arm", right_hand = "right_fore_arm",
    left_arm = 275, left_fore_arm = "left_arm", left_hand = "left_fore_arm",
    right_up_leg = "hips", right_leg = "right_up_leg", right_foot = "right_leg",
    left_up_leg = "hips", left_leg = "left_up_leg", left_foot = "left_leg",
}
local function joint_map()
    if type(Bones) ~= "table" then return nil, "bones.lua did not return its rows" end
    local by = {}
    for _, row in ipairs(Bones) do
        if type(row) == "table" and type(row.name) == "string" then
            if by[row.name] then return nil, "bones.lua names " .. row.name .. " twice" end
            by[row.name] = row
        end
    end
    local ids = {}
    for name, parent in NEEDED do
        local row = by[name]
        if not row then return nil, "bones.lua has no " .. name end
        if type(row.id) ~= "number" or row.id ~= math.floor(row.id) or row.id < 2 or row.id > 394 then
            return nil, "bones.lua gives " .. name .. " an id that cannot be posed"
        end
        ids[name] = row.id
    end
    for name, parent in NEEDED do
        local want = type(parent) == "string" and ids[parent] or parent
        if by[name].parent ~= want then
            return nil, "bones.lua gives " .. name .. " parent " .. tostring(by[name].parent) .. ", not " .. tostring(want)
        end
    end
    -- Not in bones.lua: the head, one of skater.pose's own names (plugin_api_world.cpp joint_of).
    ids.head = 103
    return ids
end
local JOINTS, JOINT_ISSUE = joint_map()
MP.JOINTS = JOINTS and freeze(JOINTS) or freeze({})
MP.JOINT_ISSUE = JOINT_ISSUE
local KNOWN_IDS = {}
for name, id in MP.JOINTS do KNOWN_IDS[id] = name end

-- Leave the metacarpals' spread alone. The middle finger starts one
-- joint past left_middle (284) or right_middle (54) in skater_skeleton.h.
local FINGERS = freeze({{280, 285, 289, 293}, {59, 55, 63, 67}})
local THUMBS = freeze({296, 51})
for _, first in THUMBS do
    for id = first, first + 2 do KNOWN_IDS[id] = "finger" end
end
for _, hand in FINGERS do
    for _, first in hand do
        for id = first, first + 2 do KNOWN_IDS[id] = "finger" end
    end
end

-- side: +1 the rider's left (+X), -1 the right. The order is the order of every per-limb list below.
local LIMBS = freeze({
    {name = "left_arm", side = 1, arm = true, upper = "left_arm", middle = "left_fore_arm", tip = "left_hand"},
    {name = "right_arm", side = -1, arm = true, upper = "right_arm", middle = "right_fore_arm", tip = "right_hand"},
    {name = "left_leg", side = 1, arm = false, upper = "left_up_leg", middle = "left_leg", tip = "left_foot"},
    {name = "right_leg", side = -1, arm = false, upper = "right_up_leg", middle = "right_leg", tip = "right_foot"},
})
MP.LIMBS = LIMBS

------------------------------------------------------------------- measured rig
-- From the r3 capture rows (see the header). Lengths are the distance from each joint to its child,
-- which lies on the joint's own +X. Roots are where a limb starts in the hips' own frame. The
-- shoulders are the mean of the two sides, mirrored: the standing capture leaned a little, which is
-- not a riding stance. The foot slope is the mean of both feet (29.1 and 30.0 degrees): with the sole
-- flat, the foot's +X (ankle toward the ball) points that far below level.
MP.DEFAULT_RIG = freeze({
    source = "alignment-actual-v3 storage-after-stop.json observations.joints (MPR, state 504, standing still)",
    lengths = {left_arm = .295098, left_fore_arm = .273530, right_arm = .295377, right_fore_arm = .273984,
        left_up_leg = .408563, left_leg = .438445, right_up_leg = .408592, right_leg = .438451},
    roots = {left_up_leg = {-.000026, -.001967, .086468}, right_up_leg = {-.000071, -.001354, -.088229},
        left_arm = {.521470, .018800, .172796}, right_arm = {.521470, .018800, -.172796}},
    foot_slope = .515999,
})
-- The torso the pose holds: the spine (42 to 45), both clavicles (46 right, 275 left), the neck (101,
-- 102) and the head (103). While these were the game's own on-foot animation, the clavicle to pinned
-- upper arm link (16.8 cm at rest) read 0.79 to 1.19 of its rest length over trial t48's ride and with
-- the bike standing in t49, and 1.39 to 1.61 for about half a second at each of t49's three hops, the
-- chest turning up to 21 degrees against the hips at up to 2.7 degrees a tick (TRIAL_BODY): the arms
-- and body stretched.
--
-- What was measured: trial t49's capture (BmxBeta_20261115_t49 collect-134725, TRIAL_JOINTS, 337
-- samples of the joints' world places at 2 Hz, on foot standing and walking, then on the bike standing,
-- hopping, rolling, braking and turning). In every sample each of these nine joints keeps its local
-- translation under its parent to within 0.19 mm, what the log's rounding of places to 0.1 mm gives,
-- while the game turns it: the game only ever turns them. So only turns are posed, and `rest` (the mean
-- translations) is for the checks below and the tests. Read as Hamilton {x, y, z, w}, as this module
-- reads every joint, the pinned upper arms land within 0.17 mm of DEFAULT_RIG.roots in the hips' frame;
-- read the other way they land 30 cm or more off, so the convention is the module's. The axes, from
-- the same samples: each spine and neck joint points at its child along its own +X, and its +Z lies
-- along the hips' +Z, the rider's left (the walking velocity crossed with it points up in all 39
-- walking samples): on the bike the spine's +Z stays within 9 degrees of the hips'. So +Y is forward,
-- and the game bends these joints mostly about +Z, positive folding forward. The head's +Y is the face:
-- walking, its level part lies along the velocity (mean cosine .99). A clavicle's +X runs to its upper arm,
-- which sits 168.45 mm along it on both sides, and the two sides are near mirrors across the hips'
-- midplane: as a quaternion the mirror is {-x, -y, z, w}, and the standing clavicles agree with it to
-- 5.7 degrees. These rest lengths are one rider body in one outfit.
--
-- Why each turn is what it is (degrees about the joint's own +Z, from the standing means on foot):
-- * The spine is the standing curve made symmetric, with no twist and no side bend. 42, 43 and 44 (21,
--   -18, -8; standing 19.1, -17.4, -7.0) are the best on a half-degree grid over the ranges the capture
--   showed, by each bend's distance from its standing mean as a share of its range; 45 (23.9323;
--   standing 28.7) is then solved, to four places, so that the right clavicle's end lands on its pin at
--   the rest length. That leaves the lower back 1.9 degrees further forward and the chest 4.8
--   straighter than standing, and the chest 18.9 degrees forward of the hips (16.0 to 46.3 in the
--   capture).
-- * The clavicles are the standing ones, the right averaged with the mirrored left, then swung 2.0
--   degrees by the least turn that aims the clavicle's +X at the pin. The left is the right mirrored.
--   Both ends sit 0.003 mm from their pins (DEFAULT_RIG.roots).
-- * The neck holds the head level at the seated lean (.55 rad): its +Y, the face, horizontal and along
--   the bike's forward. 101, 102 and 103 (-2.924, -30.772, -16.749; standing 15.8, -18.2, -0.2) each go
--   the same share, .954, of the way from their standing angles to the most extended the capture shows.
--   Each is inside its own captured range, but the neck as a whole bends 50.4 degrees back against the
--   chest, more than the 37 the capture ever showed: the idle head looks about 16 degrees down and the
--   seated hips lean 31.5 degrees forward, so a level head needs it.
--
-- What the game showed (trial t50, the same numbers, TRIAL_BODY): over 345 logged rows at full weight,
-- one every sixth tick, about 2,070 ticks (standing, three hops, rolling, a brake, a full-lock turn, a
-- brake; the per-tick 5 s summaries agree) the clavicle links read 0.998 to
-- 1.000 on the left and 1.000 to 1.002 on the right, the chest stayed at one angle to the hips (7.3
-- degrees from its first reads, 0.00 a tick), the hands stayed within 0.1 cm of their grips (0.7 at full
-- lock, as before) and the feet within 0.1 cm of the pedals. While the mount blends in (0.25 s) the links
-- still stray: 0.978 to 1.021 in the lines logged.
MP.TORSO_RIG = freeze({
    source = "BmxBeta_20261115_t49 collect-134725 TRIAL_JOINTS (state 504 on foot, then the BMX pose)",
    order = {42, 43, 44, 45, 46, 275, 101, 102, 103},
    parents = {[42] = 7, [43] = 42, [44] = 43, [45] = 44, [46] = 45, [275] = 45, [101] = 45, [102] = 101, [103] = 102},
    rest = {[42] = {.091166, -.023884, 0}, [43] = {.069736, 0, 0}, [44] = {.093536, 0, 0}, [45] = {.187548, 0, 0},
        [46] = {.128878, .072658, -.025930}, [275] = {.128878, .072658, .025930},
        [101] = {.139631, 0, 0}, [102] = {.078083, 0, 0}, [103] = {.063738, 0, 0}},
    -- About each joint's own +Z, in degrees.
    bend_degrees = {[42] = 21, [43] = -18, [44] = -8, [45] = 23.9323, [101] = -2.924, [102] = -30.772, [103] = -16.749},
    -- In the chest's (45's) frame; the left is its mirror across the hips' midplane, {-x, -y, z, w}
    -- (the capture's two standing clavicles are mirrored so to within 5.7 degrees).
    right_clavicle = {-.113137, .755160, -.213723, .609307},
    -- The upper arm's place under its clavicle, along the clavicle's +X (168.45 mm both sides).
    upper_arm_rest = .168449,
    -- What the same 337 samples showed, for the tests: each spine and neck bend's range, 2 atan2(z, w) of
    -- its local rotation; each clavicle's mean local rotation standing on foot (the 194 samples before the
    -- mount with the root under 0.3 m/s) and the furthest any sample turned from it; the head's +X
    -- against the chest's and the chest's against the hips', signed about their +Z.
    captured = {
        bend_degrees = {[42] = {15.0, 38.4}, [43] = {-22.1, -8.7}, [44] = {-11.1, -.3}, [45] = {17.1, 33.7},
            [101] = {-3.8, 30.0}, [102] = {-31.5, -9.9}, [103] = {-17.7, 10.4}},
        clavicle_standing = {[46] = {-.0831, .7568, -.1883, .6204}, [275] = {-.1174, .7583, .2190, -.6027}},
        clavicle_departure_degrees = {[46] = 12.3, [275] = 40.5},
        head_against_chest_degrees = {-37.0, 19.3},
        chest_against_hips_degrees = {16.0, 46.3},
    },
})
local TORSO_TURNS = {}
for id, deg in MP.TORSO_RIG.bend_degrees do TORSO_TURNS[id] = axis_angle({0, 0, 1}, deg * PI / 180) end
do
    local c = normalized(MP.TORSO_RIG.right_clavicle)
    TORSO_TURNS[46], TORSO_TURNS[275] = c, {-c[1], -c[2], c[3], c[4]}
end
-- Each torso joint's place in the hips' own frame, and where each clavicle puts its upper arm.
local TORSO_FRAMES = {[7] = {p = {0, 0, 0}, q = {0, 0, 0, 1}}}
for _, id in MP.TORSO_RIG.order do
    local up = TORSO_FRAMES[MP.TORSO_RIG.parents[id]]
    TORSO_FRAMES[id] = {p = add(up.p, turn(up.q, MP.TORSO_RIG.rest[id])), q = normalized(multiply(up.q, TORSO_TURNS[id]))}
end
local function clavicle_end(id) return add(TORSO_FRAMES[id].p, turn(TORSO_FRAMES[id].q, {MP.TORSO_RIG.upper_arm_rest, 0, 0})) end
local TORSO_ENDS = {left_arm = clavicle_end(275), right_arm = clavicle_end(46)}
MP.TORSO_TURNS = freeze(table.clone(TORSO_TURNS))
MP.TORSO_ENDS = freeze(table.clone(TORSO_ENDS))
do
    local frames = {}
    for id, f in TORSO_FRAMES do frames[id] = {p = table.clone(f.p), q = table.clone(f.q)} end
    MP.TORSO_FRAMES = freeze(frames)
end
-- Round nineteen (R1-S0): the torso bent for one compose. extra[id], for the spine (42 to 45) and the neck (101 to
-- 103), is a turn in that joint's own frame after its constant one, nil for none; the clavicles ride on 45 as they
-- are. Returns each joint's turn as sent, its frame in the hips' frame, and where each clavicle now ends (the pinned
-- shoulders follow it). compose calls this only when some extra turn is not nil, so a default compose sends the
-- load-time constants above; with no extra turn it rebuilds those constants (the tests compare them to 1e-9).
local TORSO_BENDABLE = {[42] = true, [43] = true, [44] = true, [45] = true, [101] = true, [102] = true, [103] = true}
local function torso_bent(extra)
    local turns, frames = {}, {[7] = {p = {0, 0, 0}, q = {0, 0, 0, 1}}}
    for _, id in MP.TORSO_RIG.order do
        local t = TORSO_TURNS[id]
        local e = TORSO_BENDABLE[id] and extra[id] or nil
        if e then t = normalized(multiply(t, e)) end
        turns[id] = t
        local up = frames[MP.TORSO_RIG.parents[id]]
        frames[id] = {p = add(up.p, turn(up.q, MP.TORSO_RIG.rest[id])), q = normalized(multiply(up.q, t))}
    end
    local function ends(id) return add(frames[id].p, turn(frames[id].q, {MP.TORSO_RIG.upper_arm_rest, 0, 0})) end
    return turns, frames, {left_arm = ends(275), right_arm = ends(46)}
end
function MP.torso_frames(extra)
    if extra ~= nil and type(extra) ~= "table" then return nil, "the torso's extra turns are a table by joint" end
    return torso_bent(extra or {})
end
for _, id in MP.TORSO_RIG.order do KNOWN_IDS[id] = "torso" end
-- The hips' rest frame in bike space: their +X up, +Y forward, +Z left (bmx_rider_pose.h uses the
-- same {.5, .5, .5, .5}; the capture's hips are within 7 degrees of it).
local HIPS_REST = {.5, .5, .5, .5}
MP.HIPS_REST = freeze(table.clone(HIPS_REST))

------------------------------------------------------------------- authored stance and contacts
-- Stance: Extension/BMX/bmx_rider_pose.h small_bike_stance (authored, not recovered BMX values),
-- with the lean and the bars-follow share this module adds. Contacts: Engine/Game/BMX/bmx_geometry.h,
-- the same fitted anchors and 0.7737670588235294 scale as bike_geometry.lua, which does not carry
-- the grip axes, the pedal faces, the ankle height or the seat top.
local S = G0.scale
MP.STANCE = freeze({
    hip_height = .9578988338, hip_z = -.2877711058,
    lean = .55, follow_bars = .35, crouch = 0,
    -- Elbows down and slightly back leave the near wrist more room to follow the grip in a tight turn.
    elbow_pole = {.08, -1.70, -.20}, -- left arm; mirrored for the right
    -- Round nineteen's riding stance (rider_body.lua): the elbows bent out to the sides, the elbow pole blended toward
    -- this by the rider's stance field (0 seated, as above, to 1 standing on the pedals). Settled by the stance sweep
    -- (Test/rider_body_tests.lua). A shift up and over the bars adds its own adjustment below.
    stance_elbow_pole = {.50, -1.30, -.25},
    knee_pole = {0, 0, 1}, wrist_slope = .30, forearm_twist_share = .5,
    seat_clearance = .03, max_fit = .15, foot_fore_aft = 0,
    -- bmx_rider_pose.h rejects a knee at or under 50 degrees (and from 176 straight).
    min_knee = 50 * PI / 180,
    -- rider_alignment.lua's maximum_tip_rotation: no hand turns further than this off its forearm.
    max_wrist_bend = .8,
    -- A hand holds a spinning bar, and a foot a whipping pedal, only this far from where they were;
    -- over the next hold_ramp it lets go (see contacts).
    barspin_hold = .3, tailwhip_hold = .1, hold_ramp = .3,
    -- Round nineteen (R1-S1): the Invert's body inside the lay-over, by p = |trick_roll| / (pi/2), 0 to 1, the share of
    -- the lay-over drawn (bike_visual.lua rolls the whole drawn bike and rider by trick_roll about the hips). Followed
    -- directly, with no spring, so the body is the plain pose again on the step the roll clears. invert_counter is the
    -- counter-roll C of the torso against the lay-over, radians at p = 1, about the bike's forward axis and shared over
    -- the spine 42 to 45 by invert_body.spine; the neck rolls a further neck_roll of C (on 101), pitches the head down
    -- by head_pitch shared over 101 to 103 by neck, and yaws it head_yaw toward the low side (on 103), all three by
    -- smoothstep(p); the high arm's elbow pole goes pole out and up and the low arm's pole down and out by p. Ours, from
    -- how a rider holds a lay-out: chest and head nearer upright than the bike, eyes on the landing, both hands on.
    -- The judge's starting numbers (C 20 degrees, up to 35); C is the sweeps': the largest up to 35 degrees that keeps
    -- every hand and foot on its grip or pedal with no fit, no limb clamped and the wrist within max_wrist_bend at
    -- lay-overs 0, 45 and 90 degrees, steer -0.3, 0 and 0.3, 72 crank phases, seated and in the riding stance
    -- (Test/rider_body_tests.lua, 31 degrees), and that keeps the fit suite's Invert (the drawn steer to 0.56, the
    -- bars swept lock to lock through a tapped Invert) within 1 mm out and back a tick and its hips on the pivot: 16
    -- degrees (0.95 mm; 17 gave 1.00, 20 gave 1.16, 25 gave 1.4 and 31 a fit of 1.5 mm at steer 0.56). The judge's
    -- knee tuck (the hips down .05 and forward .02 by p) is not drawn: any of it, down to 1 cm, took the thighs and
    -- shins nearer the bars, the saddle or the frame than at rest by more than the fit suite's 1 mm (1 cm down and
    -- forward: the knees 1.04 cm nearer the bars), so the sweep holds it at none.
    invert_counter = 16 * PI / 180,
    invert_body = {spine = {[42] = .15, [43] = .25, [44] = .30, [45] = .30}, neck_roll = .3,
        head_pitch = 20 * PI / 180, neck = {[101] = .3, [102] = .3, [103] = .4}, head_yaw = 15 * PI / 180, pole = .4},
})
MP.CONTACTS = freeze({
    grip_outward = {left = {.9426919343452176, .11310901153299041, -.31390805728828},
        right = {-.9426919147801553, .11310899923644252, -.31390812047453476}},
    grip_radius = .0164 * S,
    -- From the wrist joint to the palm on the tube: toward the knuckles, and the tube radius plus
    -- 4 mm to the palm's side (+Z for the left hand, -Z for the right).
    palm_reach = .055, palm_gap = .004,
    -- The broad upper face of each pedal, which moves with its spindle and stays level.
    pedal_face = {left = {.139242193856 * S, .220121163795 * S, .011273203601 * S},
        right = {-.139242212706 * S, .599275463263 * S, -.284814700726 * S}},
    pedal_spindle = {left = {.084980725506 * S, .211285091841 * S, .011246842761 * S},
        right = {-.084980725506 * S, .590551321670 * S, -.284787818885 * S}},
    ankle_from_sole = .09, -- a native-rig ankle proxy, not a shoe measurement
    seat_top = .702625573, -- measured from the supplied seat mesh (bmx_rider_pose.h)
    -- Where a released hand or foot goes, bmx_rider_pose.h palm_target and foot_target (the same
    -- numbers rider_alignment.lua uses): a hand 8 cm out, 12 cm up and 8 cm back from its grip with
    -- the bars unspun; a foot parked off the pedals, its knee folded toward the rider.
    hand_free = {.08, .12, -.08},
    foot_free = {x = .2792422, above_bottom_bracket = .43, behind_bottom_bracket = .08},
})
-- Where a released hand or foot goes instead of hand_free or foot_free when a trick names a target: the
-- articulation's left_hand_target, right_hand_target, left_foot_target and right_foot_target are nil or a
-- name here, never a point, and that limb's release blends it in as it blends hand_free and foot_free:
-- 0 the grip or pedal, 1 the target (a hand target eased by the release, see contacts). Our own numbers,
-- from the round seventeen design prototype (codex-reports round17-20261128 design-b,
-- mounted_pose_proto.lua and pose_proto_out.txt), in the bike's own frame, x for the left limb and
-- mirrored for the right.
-- hover, the Crankflip's feet, counted as foot_free is (the sole's height): the ankle 0.24 m out, 0.29
-- above (the sole 0.20) and 0.02 behind the bottom bracket, so the cranks turn between the feet; the
-- 0.24 m out is what keeps sole and pedal apart (7.3 cm at the least once a foot is off, 2.7 from half
-- off). The design had the ankle at 0.25: there, with the cranks started 60 degrees off level, a knee
-- turned 2.2 degrees back on one tick as the foot came off a pedal turning back under it (the suite's
-- limit is 2); 0.29 gave 1.41 at the most over 72 start phases and re-grips of 2 to 4 steps (coder-m's
-- probe, round seventeen).
-- behind, the Suicide No Hander's hands: the palm goes from the grip out round the side through
-- waypoint to the point, a quadratic curve in the release, so it never passes through the rider; in the
-- prototype, straight there, the forearm went 8.5 cm into the torso and the elbow flipped 168 degrees
-- (without the pole and the turn below, at the design's point). The elbow pole goes
-- by the release to elbow_pole, out and back, and the hand turns to knuckles_down with its palm toward
-- the midline (+Z across the rider to the right, for both hands): without the pole and the turn the
-- elbow flipped 165 degrees in a tick as the hand went behind the shoulder. Behind the hips (0.62 m from
-- the shoulder) is past the arm's 0.57, and so was the design's point (0.14, 1.00, -0.50), by 1.4 cm:
-- the fit moved the hips up to 1.2 cm a tick as the hands went. 2 cm higher and 4 cm further forward,
-- at the small of the back and still 4 cm behind it, the arms reach with the hips still (fit 0, the
-- forearms 4.6 cm off the torso line against 2.5; coder-m's probe, round seventeen).
MP.POSE_TARGETS = freeze({
    -- The One Footer lifts one sole 30 cm above the bottom bracket. At the
    -- 43 cm whip height its knee folded across the planted leg on high cranks.
    foot = {hover = {x = .24, above_bottom_bracket = .20, behind_bottom_bracket = .02},
        one_footer = {x = .2792422, above_bottom_bracket = .30, behind_bottom_bracket = .08}},
    hand = {behind = {waypoint = {.50, 1.12, -.10}, point = {.14, 1.02, -.46}, elbow_pole = {.7, -.2, -.7},
        knuckles_down = {0, -.7, -.7}, palm_across = {-1, 0, 0}}},
})
-- Each hand target's turn of the hand in the bike's frame, made once from its two authored axes.
local HAND_TARGET_TURNS = {}
for name, t in MP.POSE_TARGETS.hand do
    local x = unit(t.knuckles_down)
    HAND_TARGET_TURNS[name] = from_axes(x, cross(t.palm_across, x), t.palm_across)
end

------------------------------------------------------------------- inputs
local function geometry_of(g)
    g = g == nil and G0 or g
    if type(g) ~= "table" then return nil, "the geometry is not a table" end
    local out = {}
    for _, k in {"com", "left_grip", "right_grip", "steering_pivot", "bottom_bracket"} do
        out[k] = vec3(g[k], 3)
        if not out[k] then return nil, "the geometry's " .. k .. " is not a finite point" end
    end
    out.steering_axis = vec3(g.steering_axis, 2)
    out.steering_axis = out.steering_axis and unit(out.steering_axis)
    if not out.steering_axis then return nil, "the geometry's steering_axis is not a direction" end
    if type(g.pedals) ~= "table" then return nil, "the geometry has no pedals" end
    out.pedals = {vec3(g.pedals[1], 3), vec3(g.pedals[2], 3)}
    if not out.pedals[1] or not out.pedals[2] then return nil, "the geometry's pedal spindles are not finite points" end
    -- The saddle: capsule 5 of the collision envelope (wheels, frame, bars, saddle, then the seated
    -- rider), for its midline and fore-aft span; its top is the measured seat mesh's.
    local saddle = g.saddle
    if saddle == nil then
        local c = type(g.capsules) == "table" and g.capsules[5]
        local a, b = c and vec3(c.a, 3), c and vec3(c.b, 3)
        if not a or not b or not finite(c.radius) or c.radius <= 0 or a[1] ~= 0 or b[1] ~= 0 then
            return nil, "the geometry has no saddle capsule"
        end
        saddle = {top = MP.CONTACTS.seat_top, rear = math.min(a[3], b[3]) - c.radius,
            front = math.max(a[3], b[3]) + c.radius, half_width = c.radius}
    elseif type(saddle) ~= "table" or not finite(saddle.top) or not finite(saddle.rear) or not finite(saddle.front) or
        not finite(saddle.half_width) or saddle.rear >= saddle.front or saddle.half_width < 0 or saddle.half_width > .3 then
        return nil, "the geometry's saddle is {top, rear, front, half_width}"
    end
    out.saddle = {top = saddle.top, rear = saddle.rear, front = saddle.front, half_width = saddle.half_width}
    -- The pedal faces sit on the contacts' spindles; follow this geometry's spindles with the same offsets.
    local C = MP.CONTACTS
    out.pedal_offset = {sub(C.pedal_face.left, C.pedal_spindle.left), sub(C.pedal_face.right, C.pedal_spindle.right)}
    out.grip_outward = {unit(C.grip_outward.left), unit(C.grip_outward.right)}
    return out
end

local RIG_ROOTS = {left_arm = true, right_arm = true, left_up_leg = true, right_up_leg = true}
local function rig_of(o)
    local base = MP.DEFAULT_RIG
    local rig = {lengths = table.clone(base.lengths), roots = {}, foot_slope = base.foot_slope}
    for name, v in base.roots do rig.roots[name] = table.clone(v) end
    if o == nil then return rig end
    if type(o) ~= "table" then return nil, "the rig is not a table" end
    for k in o do
        if k ~= "lengths" and k ~= "roots" and k ~= "foot_slope" then return nil, "unknown rig field " .. tostring(k) end
    end
    if o.lengths ~= nil then
        if type(o.lengths) ~= "table" then return nil, "the rig's lengths is not a table" end
        for name, value in o.lengths do
            if rig.lengths[name] == nil then return nil, "unknown joint " .. tostring(name) .. " in the rig's lengths" end
            if not finite(value) or value < .04 or value > 1 then return nil, "the rig's " .. name .. " length is 0.04 to 1 m" end
            rig.lengths[name] = value
        end
    end
    if o.roots ~= nil then
        if type(o.roots) ~= "table" then return nil, "the rig's roots is not a table" end
        for name, value in o.roots do
            if not RIG_ROOTS[name] then return nil, "unknown joint " .. tostring(name) .. " in the rig's roots" end
            local v = vec3(value, .8)
            if not v then return nil, "the rig's " .. name .. " root is a finite point within 0.8 m of the hips" end
            rig.roots[name] = v
        end
    end
    if o.foot_slope ~= nil then
        if not finite(o.foot_slope) or o.foot_slope < 0 or o.foot_slope > 1.2 then return nil, "the rig's foot_slope is 0 to 1.2 radians" end
        rig.foot_slope = o.foot_slope
    end
    return rig
end

local OPTION_FIELDS = {lean = true, crouch = true, follow_bars = true, forearm_twist_share = true, wrist_slope = true,
    foot_fore_aft = true, pin_shoulders = true, elbow_pole = true, stance_elbow_pole = true, knee_pole = true, seat_clearance = true,
    max_fit = true, min_knee = true, max_wrist_bend = true, barspin_hold = true, tailwhip_hold = true, hold_ramp = true,
    rig = true, geometry = true, head = true, shown = true, blend_in = true, blend_out = true, invert_counter = true}
local NUMBER_OPTIONS = {lean = {0, 1.2}, crouch = {0, .3}, follow_bars = {0, 1}, forearm_twist_share = {0, 1},
    wrist_slope = {0, .8}, foot_fore_aft = {-.15, .15}, seat_clearance = {0, .2}, max_fit = {0, .3},
    min_knee = {.35, 1.6}, max_wrist_bend = {.2, PI}, barspin_hold = {0, PI}, tailwhip_hold = {0, PI},
    hold_ramp = {.05, 1}, blend_in = {.01, 5}, blend_out = {.01, 5}, invert_counter = {0, PI / 4}}
local SHOWN = {everyone = true, others = true, me = true}
-- The tables MP.options made. They are frozen, so a validated table cannot change after its checks
-- and passes through again as it is; anything else is checked.
local VALIDATED = setmetatable({}, {__mode = "k"})
-- Validated options with their defaults, or nil and why.
function MP.options(o)
    if VALIDATED[o] and table.isfrozen(o) then return o end
    o = o == nil and {} or o
    if type(o) ~= "table" then return nil, "the options are not a table" end
    for k in o do if not OPTION_FIELDS[k] then return nil, "unknown option " .. tostring(k) end end
    local out = {}
    local St = MP.STANCE
    for k, range in NUMBER_OPTIONS do
        local x = o[k]
        if x == nil then x = St[k] end
        if x == nil then x = k == "blend_in" and .25 or .2 end -- blend_in, blend_out
        if not finite(x) or x < range[1] or x > range[2] then
            return nil, "option " .. k .. " is " .. range[1] .. " to " .. range[2]
        end
        out[k] = x
    end
    if o.pin_shoulders ~= nil and type(o.pin_shoulders) ~= "boolean" then return nil, "option pin_shoulders is true or false" end
    out.pin_shoulders = o.pin_shoulders ~= false
    out.elbow_pole = o.elbow_pole == nil and table.clone(St.elbow_pole) or vec3(o.elbow_pole, 10)
    out.knee_pole = o.knee_pole == nil and table.clone(St.knee_pole) or vec3(o.knee_pole, 10)
    out.stance_elbow_pole = o.stance_elbow_pole == nil and table.clone(St.stance_elbow_pole) or vec3(o.stance_elbow_pole, 10)
    if not out.elbow_pole or not unit(out.elbow_pole) then return nil, "option elbow_pole is a direction" end
    if not out.stance_elbow_pole or not unit(out.stance_elbow_pole) then return nil, "option stance_elbow_pole is a direction" end
    if not out.knee_pole or not unit(out.knee_pole) then return nil, "option knee_pole is a direction" end
    local why
    out.rig, why = rig_of(o.rig)
    if not out.rig then return nil, why end
    out.geometry, why = geometry_of(o.geometry)
    if not out.geometry then return nil, why end
    out.shown = o.shown == nil and "everyone" or o.shown
    if not SHOWN[out.shown] then return nil, "option shown is \"everyone\", \"others\" or \"me\"" end
    if o.head ~= nil then
        local h = o.head
        if type(h) ~= "table" then return nil, "option head is {rotation, follow}" end
        for k in h do if k ~= "rotation" and k ~= "follow" then return nil, "unknown head field " .. tostring(k) end end
        -- The head's own axes were not in the r3 capture, so only a rotation calibrated in the rider's
        -- frame (MP.rider_rotation from a standing read) can aim it.
        local q = quat(h.rotation)
        if not q then return nil, "the head needs its calibrated rotation in the rider's frame {x, y, z, w}" end
        local follow = h.follow == nil and .5 or h.follow
        if not finite(follow) or follow < 0 or follow > 1 then return nil, "the head's follow is 0 to 1" end
        out.head = {rotation = q, follow = follow}
    end
    freeze(out)
    VALIDATED[out] = true
    return out
end

-- crankflip is a Crankflip's turn of the drawn cranks on top of crank_phase (trick_adapter's crank channel,
-- -pi to pi); the physics crank_phase never carries it. Its bound is the spins' own.
-- trick_roll is the Invert's drawn roll (Ride's pose.trick_roll, 0 to pi/2): Core already poses the rider on the frame
-- bike_visual turns by it; round nineteen passes it here as well, so the rider's own body can bend inside the lay-over
-- (R1-S1: STANCE.invert_counter and invert_body, read in compose through invert_of); a pose with a roll composes in
-- full (MEMO_ZERO below). Its bound is half a turn.
local ARTICULATION = {steer = .9, crank_phase = 1e6, barspin = 8 * PI, tailwhip = 8 * PI,
    movement_bike_pitch = 4 * PI, movement_bike_roll = 4 * PI, crankflip = 8 * PI, trick_roll = PI}
-- The limb target fields and the MP.POSE_TARGETS kind each names.
local TARGET_FIELDS = {left_hand_target = "hand", right_hand_target = "hand", left_foot_target = "foot",
    right_foot_target = "foot"}
-- How far the whole bike is drawn lifted along its own up and shifted along its own forward, in
-- metres, as bike_visual.lua's movement_bike_lift and movement_bike_shift: Ride lifts it while a
-- wheel's ray reads it down in the ground, and shifts it so the other wheel stays where it is.
local LIFT_LIMIT, SHIFT_LIMIT = .5, .25
-- How far each hand or foot is let go, 0 to 1: trick_runtime.lua's visual_targets give the four
-- per-limb releases, and bmx_rider_pose.h's frame adds one for each spin channel.
local RELEASES = {"barspin_release", "tailwhip_release", "release_left_hand", "release_right_hand",
    "release_left_foot", "release_right_foot"}
local function articulation_of(a)
    if type(a) ~= "table" then return nil, "no articulation: crank_phase is needed" end
    local known = {movement_bike_lift = true, movement_bike_shift = true}
    for _, k in RELEASES do known[k] = true end
    for k in TARGET_FIELDS do known[k] = true end
    for k in a do if ARTICULATION[k] == nil and not known[k] then return nil, "unknown articulation field " .. tostring(k) end end
    if a.crank_phase == nil then return nil, "the articulation has no crank_phase" end
    local out = {}
    for k, cap in ARTICULATION do
        local x = a[k]
        if x == nil then x = 0 end
        if not finite(x) or math.abs(x) > cap then return nil, "articulation " .. k .. " is not a finite angle within " .. cap end
        out[k] = x
    end
    local lift = a.movement_bike_lift
    if lift == nil then lift = 0 end
    if not finite(lift) or math.abs(lift) > LIFT_LIMIT then
        return nil, "articulation movement_bike_lift is not a finite lift within " .. LIFT_LIMIT .. " m"
    end
    out.movement_bike_lift = lift
    local shift = a.movement_bike_shift
    if shift == nil then shift = 0 end
    if not finite(shift) or math.abs(shift) > SHIFT_LIMIT then
        return nil, "articulation movement_bike_shift is not a finite shift within " .. SHIFT_LIMIT .. " m"
    end
    out.movement_bike_shift = shift
    for _, k in RELEASES do
        local x = a[k]
        if x == nil then x = 0 end
        if not finite(x) or x < 0 or x > 1 then return nil, "articulation " .. k .. " is 0 to 1" end
        out[k] = x
    end
    for k, kind in TARGET_FIELDS do
        local name = a[k]
        if name ~= nil and (type(name) ~= "string" or MP.POSE_TARGETS[kind][name] == nil) then
            return nil, "articulation " .. k .. " is nil or a " .. kind .. " target's name"
        end
        out[k] = name
    end
    return out
end

-- standing, 0 to 1, is how far the rider is up off the saddle: standing, the hips may go as far as
-- STANDING_REACH behind its back edge, as a rider's do with arms straight in a manual.
local STANDING_REACH = .40
-- stance, 0 to 1 (round nineteen, rider_body.lua), is how far the rider is in the riding stance: only the elbow pole
-- reads it, blended from elbow_pole toward stance_elbow_pole; the hips, lean and standing come in the other fields.
local RIDER_FIELDS = {crouch = true, lean = true, hip_offset = true, standing = true, stance = true, manual_pitch = true}
local function rider_of(r, o)
    if r == nil then r = {} end
    if type(r) ~= "table" then return nil, "rider is not a table" end
    for k in r do
        if not RIDER_FIELDS[k] then return nil, "unknown rider field " .. tostring(k) end
    end
    local crouch = r.crouch == nil and o.crouch or r.crouch
    if not finite(crouch) or crouch < 0 or crouch > .3 then return nil, "the rider's crouch is 0 to 0.3 m" end
    local lean = r.lean == nil and o.lean or r.lean
    if not finite(lean) or lean < 0 or lean > 1.2 then return nil, "the rider's lean is 0 to 1.2 radians" end
    local hip = r.hip_offset == nil and {0, 0, 0} or vec3(r.hip_offset, .5)
    if not hip then return nil, "the rider's hip_offset is a finite offset within 0.5 m on each axis" end
    local standing = r.standing == nil and 0 or r.standing
    if not finite(standing) or standing < 0 or standing > 1 then return nil, "the rider's standing is 0 to 1" end
    local stance = r.stance == nil and 0 or r.stance
    if not finite(stance) or stance < 0 or stance > 1 then return nil, "the rider's stance is 0 to 1" end
    local pitch = r.manual_pitch == nil and 0 or r.manual_pitch
    if not finite(pitch) or pitch < 0 or pitch > PI / 6 then return nil, "manual pitch must be between 0 and 30 degrees" end
    return {crouch = crouch, lean = lean, hip_offset = hip, standing = standing, stance = stance, manual_pitch = pitch}
end

-- How far the resting hips stand in front of the default saddle's back edge, along the bike: the most a
-- back shift moves them before a rider has to be up off the saddle for them to go on back.
local REST_BEFORE_SADDLE = MP.STANCE.hip_z - assert(geometry_of(nil)).saddle.rear
-- The rider in a manual, from Ride's rider_shift: how far the physics moves the centre of mass, back
-- positive, in metres (the pitch couple over the weight). Back, the hips go behind the saddle and
-- down, arms straight and the chest up; forward, the hips come toward the bars and the chest down
-- over them. Standing, so the saddle does not hold the hips: as far as standing says, 0 to 1, which
-- Ride eases in and out with the manual (rider_standing), and all the way without one; and never less
-- than the back shift needs to clear the saddle's back edge by a centimetre (compose stops the hips
-- STANDING_REACH times standing behind it). With Ride's standing alone, a rider sitting down out of a
-- manual faster than the shift came back was pulled forward onto the saddle in one step: 43 to 67 mm.
-- The shift is taken to the millimetre: Ride holds a steady manual's shift still, so it composes once
-- and is then mapped (compose_memo), and a moving one moves the hips in steps of a millimetre or so
-- rather than the centimetre's 12 mm stairs.
-- nose, 0 to 1 (Ride's rider_nose, nil for 0), is how far the rider is in a nose manual, and over, 0
-- to 1 (Ride's rider_over, nil for 0), how far forward over the bars rather than up over them. All the
-- way over, the hips go forward .8 and up .6 of the shift on the bike, so on a bike pitched 20 to 36
-- degrees on its front wheel they travel along the ground within 1.2 cm of the shift the physics
-- holds it with (forces.lua nose_low, nose_high), rising 1.6 cm at 30 degrees and 6.7 at 21 as the
-- weight goes over, and the chest goes down. Up over them (over 0), the hips go up .4 of the shift and
-- not forward. With level cranks the knees, thighs and shins keep 8.5 cm or more off the bars all the
-- way over at every hold from .04 to .25 m, 7.9 at .30; with a pedal high in front they met them,
-- where up over the bars every crank phase kept them 10 cm off. So Ride takes the hips over only as
-- the cranks come level. A back shift takes no part of either.
function MP.manual_rider(shift, standing, nose, over)
    if not finite(shift) then return nil, "the rider's shift is not a finite distance" end
    if standing == nil then standing = 1 end
    if not finite(standing) or standing < 0 or standing > 1 then return nil, "the rider's standing is 0 to 1" end
    if nose == nil then nose = 0 end
    if not finite(nose) or nose < 0 or nose > 1 then return nil, "the rider's nose is 0 to 1" end
    if over == nil then over = 0 end
    if not finite(over) or over < 0 or over > 1 then return nil, "the rider's over is 0 to 1" end
    local s = math.floor(clamp(shift, -.3, .3) * 1000 + .5) / 1000
    local back, forward = math.max(s, 0), math.max(-s, 0)
    standing = math.max(standing, clamp((1.2 * back - REST_BEFORE_SADDLE + .01) / STANDING_REACH, 0, 1))
    local n = math.floor(nose * 1000 + .5) / 1000
    local lean = MP.STANCE.lean - .6 * back + .8 * forward
    if n == 0 then
        return {hip_offset = {0, -.5 * back, -1.2 * s}, lean = lean, standing = standing}
    end
    local o = math.floor(over * 1000 + .5) / 1000
    return {hip_offset = {0, -.5 * back + forward * n * (.4 + .2 * o), -1.2 * back + forward * (1.2 * (1 - n) + .8 * n * o)},
        lean = lean, standing = standing}
end

local function bike_of(bike, g)
    if type(bike) ~= "table" then return nil, "no bike transform" end
    for k in bike do
        if k ~= "root" and k ~= "center_of_mass" and k ~= "rotation" then return nil, "unknown bike field " .. tostring(k) end
    end
    local q = quat(bike.rotation)
    if not q then return nil, "the bike's rotation is not a finite unit quaternion {x, y, z, w}" end
    if (bike.root == nil) == (bike.center_of_mass == nil) then
        return nil, "the bike transform needs exactly one of root and center_of_mass"
    end
    local p = vec3(bike.root ~= nil and bike.root or bike.center_of_mass, 99000)
    if not p then return nil, "the bike's position is not finite or is beyond 99 km" end
    -- bike_visual.from_sample: the body's position is its centre of mass, geometry.com from the root.
    return {root = bike.root ~= nil and p or sub(p, turn(q, g.com)), rotation = q}
end

------------------------------------------------------------------- the bike's contacts
-- How far a hand or foot lets go of a part that spins away from it: none up to `hold` from where the
-- part started (the wrapped angle, so a whole turn is back home), then smoothly all of it over `ramp`.
-- The trick model releases the hands and feet itself within a tenth of a spin, but trick_runtime's
-- visual_targets do not pass that release on; this keeps a caller that sends only the angles from
-- crossing the arms over a spun bar or chasing a whipped pedal with straight legs.
local function hold_release(angle, hold, ramp)
    local x = math.abs(wrap(angle))
    if x <= hold then return 0 end
    return smooth(math.min(1, (x - hold) / ramp))
end
MP.hold_release = hold_release

-- As bike_visual.lua moves its parts: the bars turn about the steering axis by steer plus barspin,
-- the cranks about +X through the bottom bracket, the pedals translate with their spindles and turn
-- only with a tailwhip, and then the whole bike pitches and rolls about the steering pivot, lifts
-- along its own up and shifts along its own forward. Each hand and foot then goes `release` of the
-- way from its part to where bmx_rider_pose.h puts a released one (MP.CONTACTS hand_free and
-- foot_free), or to the target the articulation names (MP.POSE_TARGETS), in place and in turn.
local function contacts(frame, a, g, o)
    local q, root = frame.rotation, frame.root
    local whole = multiply(axis_angle({0, 0, 1}, a.movement_bike_roll), axis_angle({1, 0, 0}, a.movement_bike_pitch))
    local steered = axis_angle(g.steering_axis, a.steer)
    local bars = axis_angle(g.steering_axis, a.steer + a.barspin)
    local tail = axis_angle(g.steering_axis, a.tailwhip)
    -- A Crankflip turns the drawn cranks on, as bike_visual draws them: taken in whole turns from 0, so a
    -- whole turn draws exactly as none and 0 leaves crank_phase's own numbers.
    local crank = a.crank_phase
    if a.crankflip ~= 0 then crank += a.crankflip % (2 * PI) end
    local cranks = axis_angle({1, 0, 0}, crank)
    local carried = {0, a.movement_bike_lift, a.movement_bike_shift}
    local function about(r, p, pivot) return add(pivot, turn(r, sub(p, pivot))) end
    -- A point of the bike where bike_visual draws it once the whole bike has moved.
    local function moved(p) return add(about(whole, p, g.steering_pivot), carried) end
    local function world(p) return add(root, turn(q, p)) end
    local out = {grips = {}, palms = {}, hands = {}, wrists = {}, spindles = {}, ankles = {}, feet = {},
        platforms = {}, grips_neutral = {}, local_grips = {}, releases = {}, holds = {}, free_palms = {},
        free_hands = {}, free_ankles = {}, free_feet = {}, held_hands = {}, held_feet = {}, held_ankles = {}, palm_offsets = {}, whole = whole,
        toward = {}}
    local C = MP.CONTACTS
    local bar_hold = hold_release(a.barspin, o.barspin_hold, o.hold_ramp)
    local tail_hold = hold_release(a.tailwhip, o.tailwhip_hold, o.hold_ramp)
    for i, side in {1, -1} do
        -- Grip and hand, bmx_rider_pose.h grip_hand_rotation: the hand's +X from the wrist toward the
        -- knuckles, forward and wrist_slope below level; +Y across the palm, along the tube inward;
        -- the palm (+Z left, -Z right) closes over the top of the grip.
        local grip = side > 0 and g.left_grip or g.right_grip
        local turned = about(bars, grip, g.steering_pivot)
        out.grips_neutral[i] = turned
        out.local_grips[i] = moved(turned)
        out.grips[i] = world(out.local_grips[i])
        local outward = g.grip_outward[i]
        local f = unit(sub({0, 0, 1}, mul(outward, dot(outward, {0, 0, 1}))))
        local up = mul(unit(cross(f, outward)), side)
        local distal = sub(mul(f, math.cos(o.wrist_slope)), mul(up, math.sin(o.wrist_slope)))
        local across = mul(outward, -1)
        local hand_local = from_axes(distal, across, cross(distal, across))
        local held_hand = normalized(multiply(multiply(multiply(q, whole), bars), hand_local))
        -- Released (bmx_rider_pose.h palm_target, hand_rotation): beside the grip with the bars
        -- unspun but the bike still pitched, rolled, lifted and shifted, turned with the steer alone.
        local free_palm = add(world(moved(about(steered, grip, g.steering_pivot))),
            turn(q, {side * C.hand_free[1], C.hand_free[2], C.hand_free[3]}))
        local free_hand = normalized(multiply(multiply(q, steered), hand_local))
        local given = math.max(a.barspin_release, side > 0 and a.release_left_hand or a.release_right_hand)
        local r = math.max(given, bar_hold)
        -- How far the hand goes to its free place: the release itself, or eased by it for a named target.
        local toward = r
        local hand_target = side > 0 and a.left_hand_target or a.right_hand_target
        if hand_target then
            -- The named target's curve: from the grip at 0, near the waypoint half way, at the point at 1, and
            -- the hand taken that far along it, turned and its elbow pole moved (compose) as far. Eased out by
            -- the release (r(2 - r): no speed left at 1), so the hand comes to rest at the point however the
            -- release arrives: a tapped pose reaches 1 on its entry's last step and starts back on the next.
            -- With the release taken as it is (as hand_free is) a forearm turned 18 degrees back on that tick
            -- (the suite's limit is 2); eased out, 1.2 degrees, the wrist going at most 18 cm a tick (a
            -- smoothstep ease, flat at both ends, gave 3.4 degrees and 22 cm; coder-m's probe, the release the
            -- smoothstep of the entry's and the recovery's time).
            toward = r * (2 - r)
            local T = MP.POSE_TARGETS.hand[hand_target]
            local w, p = T.waypoint, T.point
            free_palm = world(add(add(mul(grip, (1 - toward) * (1 - toward)), mul({side * w[1], w[2], w[3]},
                2 * toward * (1 - toward))), mul({side * p[1], p[2], p[3]}, toward * toward)))
            free_hand = normalized(multiply(q, HAND_TARGET_TURNS[hand_target]))
        end
        out.releases[i], out.holds[i], out.toward[i] = r, bar_hold, toward
        out.held_hands[i], out.free_palms[i], out.free_hands[i] = held_hand, free_palm, free_hand
        out.palms[i] = lerp(out.grips[i], free_palm, toward)
        out.hands[i] = slerp(held_hand, free_hand, toward)
        out.palm_offsets[i] = {C.palm_reach, 0, side * (C.grip_radius + C.palm_gap)}
        out.wrists[i] = sub(out.palms[i], turn(out.hands[i], out.palm_offsets[i]))
        -- Pedal and foot: the spindle turns with the cranks; the ankle stands ankle_from_sole above
        -- the level pedal face; the sole lies flat on it, the foot's +Z to the rider's left.
        local spindle = about(cranks, g.pedals[i], g.bottom_bracket)
        spindle = moved(about(tail, spindle, g.steering_pivot))
        out.spindles[i] = world(spindle)
        local platform = normalized(multiply(multiply(q, whole), tail))
        local offset = add(g.pedal_offset[i], {0, C.ankle_from_sole, o.foot_fore_aft})
        local held_ankle = add(out.spindles[i], turn(platform, offset))
        local slope = o.rig.foot_slope
        local x = {0, -math.sin(slope), math.cos(slope)}
        local z = {1, 0, 0}
        local foot_local = from_axes(x, cross(z, x), z)
        local held_foot = normalized(multiply(platform, foot_local))
        -- Released (bmx_rider_pose.h foot_target, foot_rotation): parked in the bike's own frame,
        -- not cycling with the cranks or chasing the frame through a whip, the sole level with the bike.
        local bb = g.bottom_bracket
        local Fr = C.foot_free
        local foot_target = a[side > 0 and "left_foot_target" or "right_foot_target"]
        if foot_target then Fr = MP.POSE_TARGETS.foot[foot_target] end
        -- Tuck the heels behind the passing saddle even when the rider is still
        -- rising out of the seat. The ankle lerp below scales the outward arc by
        -- release again, so it peaks at 3.75 cm and vanishes at both ends.
        local whip = a.tailwhip_release > 0
        local arc = whip and .15 * (1 - a.tailwhip_release) or 0
        local free_ankle = world({side * (Fr.x + arc), bb[2] + C.ankle_from_sole + Fr.above_bottom_bracket,
            bb[3] - Fr.behind_bottom_bracket - (whip and .20 or 0)})
        local free_foot = normalized(multiply(q, foot_local))
        local given_foot = math.max(a.tailwhip_release, side > 0 and a.release_left_foot or a.release_right_foot)
        local rf = math.max(given_foot, tail_hold)
        out.releases[i + 2], out.holds[i + 2] = rf, tail_hold
        out.held_feet[i], out.free_ankles[i], out.free_feet[i] = held_foot, free_ankle, free_foot
        out.held_ankles[i] = held_ankle
        out.ankles[i] = lerp(held_ankle, free_ankle, rf)
        out.feet[i] = slerp(held_foot, free_foot, rf)
        out.platforms[i] = platform
    end
    return out
end

------------------------------------------------------------------- limbs
-- Two segments from root toward target, bent toward the pole (a direction). The reach is clamped
-- inside the limb's length, never stretched.
local function two_bone(root, target, pole, a, b)
    local delta = sub(target, root)
    local requested = length(delta)
    local direction = unit(delta) or {0, -1, 0}
    local margin = math.min(.0001, math.min(a, b) * .01)
    local reach = clamp(requested, math.abs(a - b) + margin, a + b - margin)
    local along = (a * a - b * b + reach * reach) / (2 * reach)
    local height = math.sqrt(math.max(0, a * a - along * along))
    local side = unit(sub(pole, mul(direction, dot(pole, direction))))
        or unit(cross(direction, math.abs(direction[2]) < .9 and {0, 1, 0} or {1, 0, 0}))
    return {root = root, middle = add(root, add(mul(direction, along), mul(side, height))),
        tip = add(root, mul(direction, reach)), direction = direction, side = side,
        requested = requested, reach = reach, limit = a + b - margin, clamped = math.abs(requested - reach) > 1e-7}
end
-- The measured joint frames along a limb: +X toward the child, +Z the hinge both segments share
-- (cross(side, direction): the side the elbow or knee points out to, then the limb's line), so the
-- lower segment is the upper one turned about +Z by a positive flex.
local function limb_frames(ik)
    local z = unit(cross(ik.side, ik.direction))
    local xu = unit(sub(ik.middle, ik.root))
    local xl = unit(sub(ik.tip, ik.middle))
    local upper = from_axes(xu, cross(z, xu), z)
    local lower = from_axes(xl, cross(z, xl), z)
    local flex = math.atan2(dot(cross(xu, xl), z), dot(xu, xl))
    return upper, lower, flex
end
-- The turn of `q` about its own +X (swing-twist), -pi to pi.
local function twist_about_x(q)
    if q[4] < 0 then q = {-q[1], -q[2], -q[3], -q[4]} end
    return wrap(2 * math.atan2(q[1], q[4]))
end
local function angle_between(a, b) return math.acos(clamp(dot(unit(a), unit(b)), -1, 1)) end
-- `q` with its own +X brought to within `cap` of `direction` by the least turn: the bend at a wrist.
local function limit_swing(q, direction, cap)
    local x = turn(q, {1, 0, 0})
    local bend = angle_between(x, direction)
    if bend <= cap then return q, false end
    local axis = unit(cross(x, direction)) or unit(cross(x, math.abs(x[2]) < .9 and {0, 1, 0} or {1, 0, 0}))
    return normalized(multiply(axis_angle(axis, bend - cap), q)), true
end

------------------------------------------------------------------- compose
local function to_vector(p) return vector.create(p[1], p[2], p[3]) end
local function place(pose, id, position, rotation, relative_to)
    local p = {}
    if position then p.position = to_vector(position) end
    if rotation then p.rotation = {rotation[1], rotation[2], rotation[3], rotation[4]} end
    p.relative_to = relative_to
    -- keep_children is false on every joint: each placed joint's children must ride with it (the
    -- spine and head with the hips, knuckles with a hand, toes with a foot).
    pose[id] = {place = p, keep_children = false}
end

-- Local Y runs across the palm. Curl toward the palm on opposite sides
-- of that axis. The longer middle finger bends farther round the tube.
-- Follow the same release as the palm, including the automatic release
-- when the bars turn, so a catch closes each hand independently.
local CLOSED = freeze({82, 90, 50})
local MIDDLE = freeze({88, 95, 55})
local OPEN = freeze({12, 15, 8})
local function curl(pose, hand, release)
    local sign = hand == 1 and -1 or 1
    -- Unhook the tip before the hand rises. Opening the base first
    -- took the thumb through the grip in the hand model.
    local thumb = THUMBS[hand]
    local early = 1 - (1 - release) ^ 7
    local late = smooth(math.max(0, (release - .25) / .75))
    local opposition = multiply(axis_angle({0, 1, 0}, sign * math.rad(96 - 58 * late)),
        multiply(axis_angle({0, 0, 1}, math.rad(48 - 14 * late)), axis_angle({1, 0, 0}, -sign * math.rad(75))))
    place(pose, thumb, nil, opposition, nil)
    place(pose, thumb + 1, nil, axis_angle({0, 0, 1}, math.rad(-60 + 44 * early)), nil)
    place(pose, thumb + 2, nil, axis_angle({0, 0, 1}, math.rad(-32 + 20 * early)), nil)
    for index, first in FINGERS[hand] do
        local bends = index == 2 and MIDDLE or CLOSED
        for link, held in bends do
            local angle = math.rad(held + release * (OPEN[link] - held)) * sign * .5
            local q = {0, math.sin(angle), 0, math.cos(angle)}
            pose[first + link - 1] = {place = {rotation = q}, keep_children = false}
        end
    end
end

-- Both ends of the motion are fixed in each finger's parent frame.
-- Reuse these immutable places even when the wrists move in the world.
local function hand_shape(hand, release)
    local out = {}
    curl(out, hand, release)
    return freeze(out)
end
local HELD = {hand_shape(1, 0), hand_shape(2, 0)}
local RELAXED = {hand_shape(1, 1), hand_shape(2, 1)}
local function fingers(pose, hand, release)
    local shape = release == 0 and HELD[hand] or release == 1 and RELAXED[hand]
    if shape then
        for id, joint in shape do pose[id] = joint end
    else
        curl(pose, hand, release)
    end
end

-- input = {bike = {root | center_of_mass, rotation}, articulation = {crank_phase, steer, barspin,
-- tailwhip, movement_bike_pitch, movement_bike_roll, movement_bike_lift, movement_bike_shift, the
-- releases, crankflip and the four limb target names}, rider = {crouch, lean, hip_offset}, skater_root =
-- point?}. Returns the plan {pose, count, planned, targets, diagnostics} or nil and why. Pure.
--
-- The torso's extra turns for one compose (round nineteen, R1-S0): nil, the one fixed shape, or a table of turns by
-- joint for torso_bent (the spine 42 to 45 and the neck 101 to 103, each in its own frame after its constant turn).
-- A motion that bends it returns its table here only while it is not zero, so every other compose keeps the
-- constants; whatever it reads must be in the memo's key or in MEMO_ZERO.
--
-- The Invert's body (R1-S1): the share p of the lay-over drawn, 0 to 1, and the side the bike lays to (1 when
-- trick_roll is positive: the bike's +Y toward its -X, the rider's right, so his left side is up). 0 and 1 with no
-- roll, so nothing below runs.
local function invert_of(a)
    local roll = a.trick_roll
    if roll == 0 then return 0, 1 end
    return clamp(math.abs(roll) / (PI / 2), 0, 1), roll > 0 and 1 or -1
end
-- The Invert's torso: the spine turned back against the lay-over about the bike's forward axis by o.invert_counter
-- times p, shared over 42 to 45; the neck a further neck_roll of it on 101; the head pitched down over 101 to 103 and
-- yawed toward the low side on 103 by smoothstep(p). Each turn is in its joint's own frame after its constant one
-- (torso_bent): the bike's forward axis there is the one in the unbent frames, since a turn about that axis leaves it
-- where it was for every joint above, and only 42 to 45 and 101 turn about it, before any pitch.
local function torso_extra_of(a, rider, o, hips_local)
    local p, side = invert_of(a)
    local B = MP.STANCE.invert_body
    -- Follow the road as the front wheel rises. Only the neck bends, so the
    -- shoulders and wrists still follow the bars. An invert takes over as it rolls in.
    if p == 0 then
        if rider.manual_pitch == 0 then return nil end
        local neck = {}
        for id, share in B.neck do neck[id] = axis_angle({0, 0, 1}, rider.manual_pitch * share) end
        return neck
    end
    local counter = -side * o.invert_counter * p
    local eased = smooth(p)
    -- The bike's forward in the hips' own frame.
    local forward = turn(conjugate(hips_local), {0, 0, 1})
    local extra = {}
    local function about_forward(id, angle)
        return axis_angle(turn(conjugate(TORSO_FRAMES[id].q), forward), angle)
    end
    for id, share in B.spine do extra[id] = about_forward(id, counter * share) end
    for id, share in B.neck do
        local pitch = axis_angle({0, 0, 1}, B.head_pitch * share * eased + rider.manual_pitch * share * (1 - eased))
        if id == 101 then pitch = multiply(about_forward(101, counter * B.neck_roll * eased / p), pitch) end
        if id == 103 then pitch = multiply(pitch, axis_angle({1, 0, 0}, -side * B.head_yaw * eased)) end
        extra[id] = pitch
    end
    return extra
end
-- The Invert's elbow poles: the high arm's out and up, the low arm's down and out, by p (side is the limb's). The
-- low arm's went down and in, which took its forearm 1.71 cm into the torso and 1.81 into a leg by the fit suite's
-- capsules (clear by 5.17 and 0.70 at rest; the fixer's review): down and out it keeps 5.18 and 0.31, with the
-- counter-roll and the pole's size unchanged (in their sweep C 12 and 16 with the pole at .2 or .4, in or none, all
-- left a forearm in a leg).
local function invert_pole(a, side, pole_local)
    local p, high = invert_of(a)
    if p == 0 then return pole_local end
    local k = MP.STANCE.invert_body.pole * p * math.sqrt(.5)
    local up = side == high and 1 or -1
    return add(pole_local, {side * k, up * k, 0})
end
function MP.compose(input, options)
    if JOINT_ISSUE then return nil, JOINT_ISSUE end
    local o, why = MP.options(options)
    if not o then return nil, why end
    if type(input) ~= "table" then return nil, "no input" end
    for k in input do
        if k ~= "bike" and k ~= "articulation" and k ~= "rider" and k ~= "skater_root" then return nil, "unknown input field " .. tostring(k) end
    end
    local g, rig = o.geometry, o.rig
    local frame
    frame, why = bike_of(input.bike, g)
    if not frame then return nil, why end
    local a
    a, why = articulation_of(input.articulation)
    if not a then return nil, why end
    local rider
    rider, why = rider_of(input.rider, o)
    if not rider then return nil, why end
    local skater_root = nil
    if input.skater_root ~= nil then
        skater_root = vec3(input.skater_root, 1e5)
        if not skater_root then return nil, "the skater's root is not a finite point" end
    end
    local q, root = frame.rotation, frame.root
    local function world(p) return add(root, turn(q, p)) end
    local function bike_local(p) return turn(conjugate(q), sub(p, root)) end
    local c = contacts(frame, a, g, o)
    local releases = c.releases
    local hands_held = 1 - math.max(releases[1], releases[2])

    -- The saddle, where bike_visual draws it: the frame pitches and rolls about the steering pivot
    -- with the rest of the bike, and the seat clamp works in that frame. Only a rider holding the
    -- bars rides the saddle round; letting go, the seat frame turns back to the bike's own and the
    -- bike turns under the rider (the hips are no longer carried either). A tailwhip swings the
    -- saddle out from under the hips, so the clamp keeps the unwhipped saddle. The lift and shift go
    -- with the pitch: as far as the rider holds on.
    local drawn = a.movement_bike_pitch ~= 0 or a.movement_bike_roll ~= 0 or a.movement_bike_lift ~= 0
        or a.movement_bike_shift ~= 0
    local pivot = g.steering_pivot
    local seat_q = slerp({0, 0, 0, 1}, c.whole, hands_held)
    local seat_lift = {0, a.movement_bike_lift * hands_held, a.movement_bike_shift * hands_held}
    local function to_seat(p) return add(pivot, turn(conjugate(seat_q), sub(sub(p, seat_lift), pivot))) end
    local function from_seat(p) return add(add(pivot, turn(seat_q, sub(p, pivot))), seat_lift) end

    -- The hips turn with the bike, then toward the bars by follow_bars of the steer about the bike's
    -- up, after leaning forward about its left: the chest comes with them. A standing rider (a
    -- manual's) is up on the pedals with straight arms, held to the bike at both ends, so the bike
    -- drawn pitched, lifted and shifted carries the whole rider: the hips turn with the seat frame,
    -- and the elbow and knee poles with them.
    local hips_local = normalized(multiply(multiply(axis_angle({0, 1, 0}, o.follow_bars * a.steer),
        axis_angle({1, 0, 0}, rider.lean)), HIPS_REST))
    local standing_turn = nil
    if drawn and rider.standing > 0 then
        standing_turn = slerp({0, 0, 0, 1}, seat_q, rider.standing)
        hips_local = normalized(multiply(standing_turn, hips_local))
    end
    local hips_rotation = normalized(multiply(q, hips_local))
    -- The torso bent for this compose (torso_extra_of, nil for the one fixed shape): its turns, frames and clavicle
    -- ends, and the shoulder pins moved with those ends. Unbent, these are the load-time constants themselves.
    local torso_extra = torso_extra_of(a, rider, o, hips_local)
    local torso_turns, torso_frames, torso_ends, roots = TORSO_TURNS, TORSO_FRAMES, TORSO_ENDS, rig.roots
    if torso_extra then
        torso_turns, torso_frames, torso_ends = torso_bent(torso_extra)
        roots = table.clone(rig.roots)
        for _, name in {"left_arm", "right_arm"} do roots[name] = add(rig.roots[name], sub(torso_ends[name], TORSO_ENDS[name])) end
    end

    -- The pelvis: over the saddle's midline, the authored standing height less the crouch, then the
    -- rider's offset. Hands kept on the bars through a whole-bike pitch, roll or lift carry the
    -- pelvis 0.75 of the grips' displacement instead of stretching the arms, all of it with both feet
    -- off (bmx_rider_pose.h). The shift is not a move the rider takes up: it puts the pitched bike
    -- back so its lower wheel stays where the physics has it, and carries the forward part of a lift
    -- along a ground's normal that is tilted from the bike's up, as a manual's is. So the pelvis goes
    -- all of it with the bars and the saddle. Carrying only .75 of it left the hips 3 cm behind a
    -- bike drawn 12 cm forward, and with the bars at the kernel's full steer, the arm whose grip they
    -- carry forward 1.5 cm short of it.
    -- Letting go of the bars, the pelvis stops following them.
    -- Standing, the pelvis goes where the seat frame carries it, all of the drawn turn, lift and
    -- shift: a manual's straight arms cannot take up the quarter the seated rider leaves, and with
    -- the bike drawn on a kerb its hands were 1 to 5 cm off the grips.
    local hip = {rider.hip_offset[1], MP.STANCE.hip_height - rider.crouch + rider.hip_offset[2],
        MP.STANCE.hip_z + rider.hip_offset[3]}
    if drawn then
        local rest = hip
        local shifted = {0, 0, a.movement_bike_shift}
        local moved = sub(mul(add(sub(c.local_grips[1], c.grips_neutral[1]), sub(c.local_grips[2], c.grips_neutral[2])), .5),
            shifted)
        local floating = .75 + .25 * math.min(releases[3], releases[4])
        hip = add(hip, mul(add(mul(moved, floating), shifted), hands_held))
        if rider.standing > 0 then hip = lerp(hip, from_seat(rest), rider.standing) end
    end
    local saddle = g.saddle
    local seat_up = turn(seat_q, {0, 1, 0})
    local half_pelvis = .5 * length(sub(rig.roots.left_up_leg, rig.roots.right_up_leg))
    local floor = saddle.top + half_pelvis + o.seat_clearance
    local rear = saddle.rear - rider.standing * STANDING_REACH
    -- Over the saddle the hips stay floor above its top. Behind it, where only a standing rider's go,
    -- there is no saddle under them: the pelvis clears the saddle's back edge by the same margin and
    -- may then go lower the further back it is. That floor applied behind the saddle pushed a manual's
    -- hips up off a bike drawn nose down, and their straight arms off the grips. The floor follows the
    -- margin's arc about the back edge down to where the arc falls at 45 degrees, then goes on down the
    -- arc's tangent there, so it never falls faster than the hips move back and every hip on or above
    -- it clears the edge. Dropping to nothing where the arc reached the saddle's top, it moved hips
    -- under that top 16 cm for 1 mm of travel.
    local margin = floor - saddle.top
    local bend = margin * math.sqrt(.5)
    local function seated(p)
        local s = to_seat(p)
        local z = clamp(s[3], rear, saddle.front)
        local least = floor
        if z < saddle.rear then
            local behind = saddle.rear - z
            least = behind < bend and saddle.top + math.sqrt(margin * margin - behind * behind)
                or saddle.top + 2 * bend - behind
        end
        local out = {clamp(s[1], -saddle.half_width, saddle.half_width), math.max(s[2], least), z}
        return from_seat(out), out[2] ~= s[2], out[1] ~= s[1] or out[3] ~= s[3]
    end
    -- The knee floor (bmx_rider_pose.h proposed_hip_band): a held foot's knee folds no tighter than
    -- min_knee, so the pelvis rises along the seat's up until each hip socket is at least that far
    -- from its ankle. A released foot may tuck (its share of the rise goes with its release).
    -- The held share is measured at the pedal, where that share of the foot is. Measured at the ankle on its
    -- way to the tuck, the further the ankle went the more its knee folded while less of it was held: the
    -- raise rose from nothing at release .5 to 3.9 cm near .55 and fell back to nothing at 1 (crank .38, right
    -- foot), and a trick's release ramp landed one tick on it. In t52 the hips went 2.1 cm up for one tick as a
    -- tailwhip was caught and 3.0 cm as a One Footer started; offline, the tailwhip's catch tick (release .722)
    -- rose 2.08 cm. At the pedals, with the bike drawn level and not lifted, the 50 degree floor never binds
    -- seated (every crank phase, steer -.6 to .6). With the bike drawn pitched it still binds there and the hips
    -- move with a release, with no one-tick reversal in a review sweep; not lifted and with no rider pose they
    -- rose by up to 1.58 cm at a drawn pitch of .10 rad, 4.41 at .15, 7.27 at .20 and 10.16 at .30, lifted .05
    -- by up to 2.87, 5.70, 8.57 and 10.26, and at most .18 cm in one release step at those pitches, except seated
    -- back at .30 (1.82 cm). In t57 (level ground, all eight air
    -- tricks) the hips held 95.8 cm on every logged row at full weight; a pitched bike is untried in the game.
    local ankles_local = {bike_local(c.held_ankles[1]), bike_local(c.held_ankles[2])}
    local function knee_floor(p)
        local raise = 0
        for i = 3, 4 do
            local limb, held = LIMBS[i], 1 - releases[i]
            if held > 0 then
                local la, lb = rig.lengths[limb.upper], rig.lengths[limb.middle]
                local near = math.sqrt(la * la + lb * lb - 2 * la * lb * math.cos(o.min_knee))
                local v = sub(add(p, turn(hips_local, rig.roots[limb.upper])), ankles_local[i - 2])
                local d2 = dot(v, v)
                if d2 < near * near then
                    local vu = dot(v, seat_up)
                    raise = math.max(raise, held * (math.sqrt(math.max(0, vu * vu - d2 + near * near)) - vu))
                end
            end
        end
        if raise > 0 then return add(p, mul(seat_up, raise)), raise end
        return p, 0
    end
    local wanted_hip = hip
    local seat_limited, saddle_limited, knee_raise
    hip, seat_limited, saddle_limited = seated(hip)
    hip, knee_raise = knee_floor(hip)
    local targets = {c.wrists[1], c.wrists[2], c.ankles[1], c.ankles[2]}

    -- Out of reach, the pelvis moves into every limb's reach (at most max_fit), then back over the
    -- saddle and above the knee floor; what is still out of reach is bent straight toward its
    -- target, never stretched.
    local hip_world = world(hip)
    local function within_reach(p, last, margin)
        for i = 1, last do
            local limb = LIMBS[i]
            local reach = rig.lengths[limb.upper] + rig.lengths[limb.middle] - margin
            local center = sub(targets[i], turn(hips_rotation, roots[limb.upper]))
            local d = sub(p, center)
            local n = length(d)
            if n > reach then p = add(center, mul(d, reach / n)) end
        end
        return p
    end
    local fitted = hip_world
    for _ = 1, 24 do
        local next_fit = within_reach(fitted, 4, .001)
        if next_fit == fitted then break end -- No limb moved the hips.
        fitted = next_fit
    end
    local fit = length(sub(fitted, hip_world))
    local fit_limited = fit > o.max_fit
    if fit > 1e-9 and o.max_fit > 0 then
        -- Keep the fit continuous at its budget: discarding an over-budget
        -- correction snaps the hips back by the whole allowed displacement.
        if fit_limited then fitted = add(hip_world, mul(sub(fitted, hip_world), o.max_fit / fit)) end
        local seat2, saddle2, raise2
        hip, seat2, saddle2 = seated(bike_local(fitted))
        hip, raise2 = knee_floor(hip)
        -- When the high pedal raises a rider pulling back through a turn,
        -- the far shoulder can end up beyond the grip again. Alternate the
        -- arm and knee constraints, respecting the same fit budget.
        if raise2 > 0 and rider.standing > 0 and rider.hip_offset[3] < 0 and hands_held == 1 and not fit_limited then
            for _ = 1, 8 do
                local before = world(hip)
                local next_fit = within_reach(before, 2, .0005)
                if next_fit == before then break end
                local step = length(sub(next_fit, before))
                local room = o.max_fit - fit
                if room <= 0 or step < 1e-9 then break end
                if step > room then next_fit = lerp(before, next_fit, room / step) end
                local candidate, seat3, saddle3 = seated(bike_local(next_fit))
                candidate = knee_floor(candidate)
                local distance = length(sub(world(candidate), hip_world))
                if distance > o.max_fit then break end
                hip, fit = candidate, math.max(fit, distance)
                seat2, saddle2 = seat2 or seat3, saddle2 or saddle3
            end
        end
        seat_limited, saddle_limited, knee_raise = seat_limited or seat2, saddle_limited or saddle2, math.max(knee_raise, raise2)
        hip_world = world(hip)
    end

    local J = MP.JOINTS
    local pose = {}
    -- The hips in the world: the bike's transform is a world transform, and the skater's own
    -- placement (joint 1, the hips' parent and the "skater" frame) is not tied to the bike.
    place(pose, J.hips, hip_world, hips_rotation, "world")
    local hip_seat = to_seat(hip)
    local diagnostics = {limbs = {}, seat_limited = seat_limited, saddle_limited = saddle_limited, fit = fit,
        fit_limited = fit_limited, hip_local = hip, hip_wanted = wanted_hip, hip_seat = hip_seat, seat_floor = floor,
        seat_rotation = seat_q, hip_above_seat = hip_seat[2] - saddle.top, knee_limited = knee_raise > 0,
        knee_raise = knee_raise, hands_held = hands_held}
    local planned = {hips = {position = hip_world, rotation = hips_rotation}}
    -- The spine, clavicles, neck and head, each turned in its parent's frame (relative_to nil). The SDK
    -- rules this leans on, in Extension/Skater/pose_place.cpp (unchanged since PR #365, 8fe5d019):
    -- skater.pose applies each joint after every posed joint it hangs from (order, :56 and :58; ties go
    -- to the lowest id, :61-68), on one live skeleton; a parent-frame place replaces the joint's local
    -- turn and keeps its local translation (apply, :86-88); and a place in another frame, such as a
    -- pinned upper arm's in the hips' frame, is solved under its parent's place as already posed (:90 and
    -- :95-98). So at weight 1 the torso is this one shape on the placed hips, and each pinned upper arm,
    -- which hangs from its clavicle, is posed after it with its pin on the clavicle's end. The weight is
    -- every joint's: it is the same call, and below 1 each turn blends from the animation's (:101-104).
    -- A head option (below) places 103 itself, in the world, over this one.
    for _, id in MP.TORSO_RIG.order do place(pose, id, nil, torso_turns[id], nil) end
    planned.torso = {}
    for _, id in MP.TORSO_RIG.order do
        local f = torso_frames[id]
        planned.torso[id] = {position = add(hip_world, turn(hips_rotation, f.p)), rotation = normalized(multiply(hips_rotation, f.q))}
    end
    -- How far each clavicle's end is from the shoulder this rig pins there (0.003 mm with the default rig).
    diagnostics.torso_gap = {left_arm = length(sub(torso_ends.left_arm, roots.left_arm)),
        right_arm = length(sub(torso_ends.right_arm, roots.right_arm))}
    -- Only when bent, so an unbent compose's diagnostics are the fields they were.
    if torso_extra then diagnostics.torso_bent = true end
    for i, limb in LIMBS do
        local side = limb.side
        local root_point = add(hip_world, turn(hips_rotation, roots[limb.upper]))
        local pole_local = limb.arm and {side * o.elbow_pole[1], o.elbow_pole[2], o.elbow_pole[3]} or o.knee_pole
        if limb.arm and rider.stance > 0 then
            -- The riding stance's elbows, out to the sides, as far as the rider is in it (rider_body.lua).
            local e = o.stance_elbow_pole
            pole_local = lerp(pole_local, {side * e[1], e[2], e[3]}, rider.stance)
        end
        -- Keep the tucked knees inside the forearms as the bars steer across them.
        if not limb.arm and a.tailwhip_release > 0 then
            pole_local = add(pole_local, {-side * .15 * a.tailwhip_release, 0, 0})
        end
        -- Over the bars the hands can pass directly under the shoulders. The usual downward pole
        -- then lines up with the reach and the elbow can flip across the chest in one step. Guide
        -- both elbows out and back as the hips rise and advance, fully at a .20 m nose shift.
        if limb.arm and rider.hip_offset[2] > 0 and rider.hip_offset[3] > 0 then
            local over = smooth(math.min(rider.hip_offset[2] / .12, rider.hip_offset[3] / .16, 1))
            pole_local[1] += side * .48 * over
            pole_local[3] -= .45 * over
        end
        -- The Invert's arms: the high one pulls out and up, the low one pushes down, its elbow out (invert_pole).
        if limb.arm then pole_local = invert_pole(a, side, pole_local) end
        local hand_target = limb.arm and a[side > 0 and "left_hand_target" or "right_hand_target"]
        if hand_target then
            -- A named hand target's elbow pole, moved as far as its palm is.
            local e = MP.POSE_TARGETS.hand[hand_target].elbow_pole
            pole_local = lerp(pole_local, {side * e[1], e[2], e[3]}, c.toward[i])
        end
        local pole = turn(standing_turn and multiply(q, standing_turn) or q, pole_local)
        local la, lb = rig.lengths[limb.upper], rig.lengths[limb.middle]
        local ik = two_bone(root_point, targets[i], pole, la, lb)
        local tip_rotation = limb.arm and c.hands[i] or c.feet[i - 2]
        local wrist_limited = false
        if limb.arm then
            -- No hand turns further than max_wrist_bend off its forearm. A capped hand turns less than
            -- the grip asks, and the wrist moves so the palm stays on its point: a few rounds, since
            -- the forearm's line moves with the wrist (by under a fifth of the change each round).
            local wanted = c.hands[i]
            for _ = 1, 8 do
                local capped, limited = limit_swing(wanted, sub(ik.tip, ik.middle), o.max_wrist_bend)
                if not limited and not wrist_limited then break end
                wrist_limited = wrist_limited or limited
                local step = math.abs(capped[1] * tip_rotation[1] + capped[2] * tip_rotation[2] +
                    capped[3] * tip_rotation[3] + capped[4] * tip_rotation[4])
                tip_rotation = capped
                ik = two_bone(root_point, sub(c.palms[i], turn(capped, c.palm_offsets[i])), pole, la, lb)
                if step > 1 - 1e-14 then break end
            end
        end
        local upper, lower, flex = limb_frames(ik)
        local twist = twist_about_x(multiply(conjugate(lower), tip_rotation))
        -- Pronation: a palm-down grip turns the hand about the forearm's +X; share of it is the
        -- forearm's own turn, the rest the wrist's (the elbow stays a hinge with a share of 0).
        local share = limb.arm and o.forearm_twist_share or 0
        local lower_world = normalized(multiply(lower, axis_angle({1, 0, 0}, share * twist)))
        local lower_local = normalized(multiply(conjugate(upper), lower_world))
        if limb.arm then
            -- The upper arm in the hips' own frame. A pinned shoulder (the stance's) is set there, so
            -- part way through a blend it is off its clavicle's end only by the stance's difference
            -- from it, never by how far the hips themselves still have to go; at weight 1 the torso's
            -- clavicle ends on it (MP.TORSO_RIG).
            local pin = o.pin_shoulders and roots[limb.upper] or nil
            place(pose, J[limb.upper], pin, normalized(multiply(conjugate(hips_rotation), upper)), J.hips)
        else
            -- A thigh turned in the world from its hip socket, the skeleton's own under the placed hips.
            place(pose, J[limb.upper], nil, upper, "world")
        end
        -- Elbows and knees in their parent's frame: a turn about the shared hinge, so the joint stays a
        -- hinge at any weight, whatever the segment above reached.
        place(pose, J[limb.middle], nil, lower_local, nil)
        -- Hands and feet are turned, never placed: each stays on the end of its forearm or shin at
        -- every weight, and at weight 1 that end is the grip or pedal point.
        place(pose, J[limb.tip], nil, tip_rotation, "world")
        local d = {requested = ik.requested, reach = ik.reach, limit = ik.limit, clamped = ik.clamped,
            reaches = not ik.clamped, flex = flex, interior_degrees = 180 - degrees(flex), release = releases[i],
            hold_release = c.holds[i]}
        if limb.arm then
            -- Follow the eased palm on a tapped No Hander. The raw release
            -- reverses the middle knuckle by 2.75 degrees on its last step.
            fingers(pose, i, c.toward[i])
            d.twist, d.tip_twist, d.wrist_limited = twist, (1 - share) * twist, wrist_limited
            d.swing_degrees = degrees(angle_between(sub(ik.tip, ik.middle), turn(tip_rotation, {1, 0, 0})))
        end
        diagnostics.limbs[limb.name] = d
        planned[limb.name] = {root = root_point, middle = ik.middle, tip = ik.tip, upper = upper, lower = lower_world,
            lower_local = lower_local, tip_rotation = tip_rotation}
    end
    if o.head then
        -- The head turns follow of the steer toward the bars, from its calibrated rider-frame rotation.
        local head = normalized(multiply(multiply(q, axis_angle({0, 1, 0}, o.head.follow * a.steer)), o.head.rotation))
        place(pose, J.head, nil, head, "world")
        planned.head = {rotation = head}
    end
    if skater_root then
        local d = length(sub(hip_world, skater_root))
        diagnostics.skater_root_distance = d
        if d > MP.SENT_JOINT_LIMIT then
            return nil, string.format("the skater's placement is %.2f m from the hips: others are sent no joint further than 4 m from its parent", d)
        end
    end
    local count = 0
    for _ in pose do count += 1 end
    if count > MP.MAX_JOINTS then return nil, "the pose has more than 128 joints" end
    return {pose = pose, count = count, planned = planned, diagnostics = diagnostics,
        targets = {hips = hip_world, palms = c.palms, grips = c.grips, wrists = c.wrists, spindles = c.spindles,
            ankles = c.ankles, hands = c.hands, feet = c.feet, platforms = c.platforms, releases = releases,
            held_hands = c.held_hands, held_feet = c.held_feet, free_palms = c.free_palms, free_hands = c.free_hands,
            free_ankles = c.free_ankles, free_feet = c.free_feet, bike_root = root, bike_rotation = q}}
end

------------------------------------------------------------------- what is sent
-- The pose as skater.pose will read it, checked here first so a mistake is refused with a reason
-- instead of raised: only this module's joints, by number; each a place of a position within 100 km
-- or a 4-number rotation, relative to the world, its parent or the hips; keep_children true or false.
function MP.validate_pose(pose)
    if type(pose) ~= "table" then return false, "the pose is not a table" end
    local count = 0
    for _ in pose do count += 1 end
    if count > MP.MAX_JOINTS then return false, "the pose has more than 128 joints" end
    for id, entry in pose do
        if type(id) ~= "number" or id ~= math.floor(id) or id < 2 or id > 394 then
            return false, "the pose names a joint that is not a number 2 to 394: " .. tostring(id)
        end
        if not KNOWN_IDS[id] then return false, "unknown joint " .. id .. " in the pose" end
        if type(entry) ~= "table" or type(entry.place) ~= "table" then return false, "joint " .. id .. " has no place" end
        for k in entry do if k ~= "place" and k ~= "keep_children" then return false, "joint " .. id .. " has field " .. tostring(k) end end
        if entry.keep_children ~= nil and type(entry.keep_children) ~= "boolean" then return false, "joint " .. id .. "'s keep_children is not a boolean" end
        local p = entry.place
        if KNOWN_IDS[id] == "finger" and (p.position ~= nil or p.relative_to ~= nil or entry.keep_children) then
            return false, "finger joint " .. id .. " needs only a rotation in its parent's frame"
        end
        for k in p do
            if k ~= "position" and k ~= "rotation" and k ~= "relative_to" then return false, "joint " .. id .. "'s place has field " .. tostring(k) end
        end
        if p.position == nil and p.rotation == nil then return false, "joint " .. id .. "'s place has no position or rotation" end
        if p.position ~= nil and (type(p.position) ~= "vector" or not vec3(p.position, MP.POSITION_LIMIT)) then
            return false, "joint " .. id .. "'s position is not a finite vector within 100 km"
        end
        if p.rotation ~= nil and not quat(p.rotation, .01) then return false, "joint " .. id .. "'s rotation is not a unit {x, y, z, w}" end
        -- The hips are every limb's ancestor and are posed first, so a place in their frame is
        -- never relative to the joint itself or to one hanging from it.
        if p.relative_to ~= nil and p.relative_to ~= "world" and not (p.relative_to == MP.JOINTS.hips and id ~= MP.JOINTS.hips) then
            return false, "joint " .. id .. " is placed relative to " .. tostring(p.relative_to)
        end
    end
    return true
end

-- What the place probe's pcall says about the skater.pose it reached.
function MP.classify_probe(ok, message)
    if ok then return nil, "skater.pose accepted a weight of 2: it is not the skater.pose this module knows" end
    message = tostring(message)
    if string.find(message, "place has a position, a rotation or both", 1, true) then return "place" end
    if string.find(message, "weight is 0 to 1", 1, true) then
        return nil, "skater.pose cannot set a joint's place: this ReSkate is older than PR #365"
    end
    if string.find(message, "permission", 1, true) then return nil, message end
    return nil, "skater.pose refused the place probe: " .. message
end

-- A joint's rotation in the rider's frame (bike space), from a standing read of the skater's
-- placement joint 1 and that joint (skater.joint, world rotations). Joint 1's own +X is the
-- skater's forward, +Y up and +Z the right (the r3 capture), so the rider's frame is it turned a
-- quarter about +Y. For calibrating option head.
function MP.rider_rotation(root_rotation, joint_rotation)
    local r, j = quat(root_rotation, .01), quat(joint_rotation, .01)
    if not r or not j then return nil, "both rotations are unit {x, y, z, w}" end
    local rider = multiply(r, axis_angle({0, 1, 0}, PI / 2))
    return normalized(multiply(conjugate(rider), j))
end

------------------------------------------------------------------- S2: the composition memoized
-- S2 declared change (trial copy only). The runner gate (SPEC, Cost; skeptic fix 5): compose took
-- 271 us in the runner with the ride's rows held, over its 220. The pose is one rigid map of the bike's
-- frame for every bike transform: compose works in that frame (contacts, poles, the saddle, the knee
-- floor all turn with the bike), and of what it sends only the hips' world place and the world turns of
-- the thighs, hands and feet depend on the transform. So a Poser composes once in the bike's own frame
-- for each (steer, crank phase), with every other articulation 0, no skater_root and no rider but a
-- manual's (MP.manual_rider, whose fields join the key), and maps that plan to the world each tick;
-- any other input composes in full, as before. A rider composed in full each tick took 211 us a tick
-- against 30 mapped, in the runner; the shift's centimetre steps keep a steady manual mapped. Ride's steer moves a
-- little every step with the speed, so the key is the steer to MEMO_STEER (1 mrad) and the crank phase
-- to MEMO_CRANK (10 mrad), and the pose is composed at those values: a wrist then sits at most about
-- 0.15 mm and an ankle 1 mm from where the exact angles put it (the trial's fixture: 0.12 and 0.93 mm).
-- Otherwise the result is MP.compose's at those angles up to rounding (a quaternion may come out
-- negated: the same turn).
local MEMO_STEER, MEMO_CRANK = .001, .01
local MEMO_ZERO = {"barspin", "tailwhip", "movement_bike_pitch", "movement_bike_roll", "movement_bike_lift",
    "movement_bike_shift", "barspin_release", "tailwhip_release", "release_left_hand", "release_right_hand",
    "release_left_foot", "release_right_foot",
    -- The memo's key holds neither a Crankflip's turn nor a limb's target name, so a pose with either composes
    -- in full (a name is not 0): mapped, a crankflip alone drew the cranks unturned under the feet.
    "crankflip", "left_hand_target", "right_hand_target", "left_foot_target", "right_foot_target",
    -- The Invert's roll: the rider's body bends by it (R1-S1), which the key does not hold.
    "trick_roll"}
local MEMO_ORIGIN = table.freeze({root = table.freeze({0, 0, 0}), rotation = table.freeze({0, 0, 0, 1})})
local function memo_world(lp, root, q)
    local function at(p) return add(root, turn(q, p)) end
    local pose = {}
    for id, entry in lp.pose do
        if KNOWN_IDS[id] == "finger" then
            -- Any release bypasses the memo. Only frozen grips reach here.
            pose[id] = entry
            continue
        end
        local p = entry.place
        local out = {relative_to = p.relative_to}
        if p.relative_to == "world" then
            if id == MP.JOINTS.hips then out.position = to_vector(at(lp.planned.hips.position))
            elseif p.position then out.position = to_vector(at({p.position.x, p.position.y, p.position.z})) end
            if p.rotation then out.rotation = normalized(multiply(q, p.rotation)) end
        else
            out.position = p.position
            if p.rotation then out.rotation = {p.rotation[1], p.rotation[2], p.rotation[3], p.rotation[4]} end
        end
        pose[id] = {place = out, keep_children = entry.keep_children}
    end
    local t = lp.targets
    return {pose = pose, count = lp.count, diagnostics = lp.diagnostics, memoized = true,
        targets = {hips = at(t.hips), wrists = {at(t.wrists[1]), at(t.wrists[2])}, ankles = {at(t.ankles[1]), at(t.ankles[2])},
            palms = {at(t.palms[1]), at(t.palms[2])}, grips = {at(t.grips[1]), at(t.grips[2])}, bike_root = root, bike_rotation = q}}
end
-- A rider of only these fields (MP.manual_rider's) is part of the memo's key, field for field: it is
-- the same rigid map of the bike's frame, so a steady manual is composed once like ordinary riding.
-- Round nineteen: and the riding stance's (rider_body.lua), which rider_body holds still to the thousandth once it has
-- settled, so a steady coast in the stance is mapped too.
local MEMO_RIDER = {lean = true, hip_offset = true, standing = true, stance = true, manual_pitch = true}
local function memo_rider(r)
    if r == nil then return true end
    if type(r) ~= "table" then return false end
    for k in r do if not MEMO_RIDER[k] then return false end end
    local hip = r.hip_offset
    return hip == nil or type(hip) == "table" and #hip == 3
end
local function same_rider(a, b)
    if a == nil or b == nil then return a == b end
    if a.lean ~= b.lean or a.standing ~= b.standing or a.stance ~= b.stance or a.manual_pitch ~= b.manual_pitch
        or (a.hip_offset == nil) ~= (b.hip_offset == nil) then
        return false
    end
    if a.hip_offset then for i = 1, 3 do if a.hip_offset[i] ~= b.hip_offset[i] then return false end end end
    return true
end
-- Round nineteen: memo_skips counts the composes made in full outside the memo (a crouch, a roll, a release), so
-- memo_misses plus memo_skips are every full compose (rider_body.lua's Body line counts them per flight).
local function outside_memo(poser, input, o)
    poser.memo_skips = (poser.memo_skips or 0) + 1
    return MP.compose(input, o)
end
local function compose_memo(poser, input, o)
    if type(input) ~= "table" then return outside_memo(poser, input, o) end
    for k in input do if k ~= "bike" and k ~= "articulation" and k ~= "rider" then return outside_memo(poser, input, o) end end
    if not memo_rider(input.rider) then return outside_memo(poser, input, o) end
    local a = input.articulation
    if type(a) ~= "table" then return outside_memo(poser, input, o) end
    for _, k in MEMO_ZERO do if a[k] ~= nil and a[k] ~= 0 then return outside_memo(poser, input, o) end end
    local frame, why = bike_of(input.bike, o.geometry)
    if not frame then return nil, why end
    local valid
    valid, why = articulation_of(a)
    if not valid then return nil, why end
    local steer = math.floor(valid.steer / MEMO_STEER + .5) * MEMO_STEER
    local crank = math.floor(valid.crank_phase / MEMO_CRANK + .5) * MEMO_CRANK
    local rider = input.rider
    local m = poser.memo
    if m and m.options == o and m.steer == steer and m.crank == crank and same_rider(m.rider, rider) then
        poser.memo_hits = (poser.memo_hits or 0) + 1
    else
        valid.steer, valid.crank_phase = steer, crank
        local key = rider and {lean = rider.lean, standing = rider.standing, stance = rider.stance, manual_pitch = rider.manual_pitch,
            hip_offset = rider.hip_offset and {rider.hip_offset[1], rider.hip_offset[2], rider.hip_offset[3]}} or nil
        local lp, issue = MP.compose({bike = MEMO_ORIGIN, articulation = valid, rider = key}, o)
        if not lp then return nil, issue end
        m = {options = o, steer = steer, crank = crank, rider = key, plan = lp}
        poser.memo = m
        poser.memo_misses = (poser.memo_misses or 0) + 1
    end
    return memo_world(m.plan, frame.root, frame.rotation)
end

------------------------------------------------------------------- the poser
local Poser = {}
Poser.__index = Poser

-- api is the reskate table (or any table with skater.pose); options as MP.options. Constructing one
-- calls nothing.
function MP.new(api, options)
    local o, why = MP.options(options)
    return setmetatable({api = api, options = o, state = o and "off" or "refused", reason = why, blend = 0,
        last_now = nil, last_sent = nil, last_plan = nil, last_weight = 0, capability = nil,
        capability_issue = nil, sends = 0, ends = 0}, Poser)
end

MP.weight_of = smooth

local function pose_function(api)
    if type(api) ~= "table" then return nil, "no reskate API was given" end
    local skater = api.skater
    if type(skater) ~= "table" then return nil, "reskate.skater is missing" end
    local pose = skater.pose
    if type(pose) ~= "function" then return nil, "reskate.skater.pose is missing: this ReSkate has no skater.pose" end
    return pose
end

function Poser:_result(fields)
    fields.state = self.state
    if fields.weight == nil then fields.weight = smooth(self.blend) end
    return fields
end
-- Ends what this poser holds, once: skater.pose(nil).
function Poser:_end_pose()
    if self.last_sent == nil then return false end
    self.last_sent = nil
    local pose = pose_function(self.api)
    if not pose then return false end
    local ok, accepted = pcall(pose, nil)
    self.ends += 1
    return ok and accepted == true
end
function Poser:_refuse(reason, end_held)
    local ended = end_held and self:_end_pose() or false
    self.state, self.reason, self.blend, self.last_plan = "refused", reason, 0, nil
    return self:_result({ok = false, sent = false, ended = ended, reason = reason, weight = 0})
end
function Poser:_time(now)
    if not finite(now) or now < 0 then return "now is not a finite time" end
    if self.last_now and now < self.last_now then return "time went backwards" end
    return nil
end
-- The options again, every time they are used: a validated table is frozen and passes at once, and
-- anything put in its place is checked as if it were new.
function Poser:_options()
    local o, why = MP.options(self.options)
    if not o then return nil, "the poser's options: " .. tostring(why) end
    self.options = o
    return o
end

-- Starts blending in (or back in, from where a dismount had got to). The first mount probes
-- skater.pose for places, once.
function Poser:mount(now)
    if not MOUNTED_POSE_QUALIFIED then return {ok = false, sent = false, reason = MP.NOT_QUALIFIED, state = self.state, weight = 0} end
    if not self.options then return self:_result({ok = false, sent = false, reason = self.reason}) end
    local bad = self:_time(now)
    if bad then return self:_refuse(bad, true) end
    local _, unusable = self:_options()
    if unusable then return self:_refuse(unusable, true) end
    local pose, why = pose_function(self.api)
    if not pose then return self:_refuse(why, false) end
    if self.capability == nil then
        local ok, message = pcall(pose, {[MP.PROBE_JOINT] = {place = {}}}, MP.PROBE_WEIGHT)
        local capability, issue = MP.classify_probe(ok, message)
        if ok then pcall(pose, nil) end
        self.capability, self.capability_issue = capability == "place", issue
    end
    if not self.capability then return self:_refuse(self.capability_issue, false) end
    if self.state == "refused" or self.state == "off" then self.blend = 0 end
    self.state = self.blend >= 1 and "mounted" or "mounting"
    self.reason, self.last_now = nil, now
    return self:_result({ok = true, sent = false})
end

-- Starts blending out; at weight 0 the pose is ended with skater.pose(nil).
function Poser:dismount(now)
    if not MOUNTED_POSE_QUALIFIED then return {ok = false, sent = false, reason = MP.NOT_QUALIFIED, state = self.state, weight = 0} end
    local bad = self:_time(now)
    if bad then return self:_refuse(bad, true) end
    if self.state == "mounting" or self.state == "mounted" then
        self.state, self.last_now = "dismounting", now
    end
    return self:_result({ok = true, sent = false})
end

-- One tick: advances the blend, composes the pose for this bike transform and sends it. Every
-- tick sends (a pose holds 0.3 s); a gap longer than that is reported as lapsed.
function Poser:tick(now, input)
    if not MOUNTED_POSE_QUALIFIED then return {ok = false, sent = false, reason = MP.NOT_QUALIFIED, state = self.state, weight = 0} end
    local bad = self:_time(now)
    if bad then return self:_refuse(bad, true) end
    if self.state == "off" or self.state == "refused" then
        self.last_now = now
        return self:_result({ok = self.state == "off", sent = false, reason = self.reason, weight = 0})
    end
    local pose, why = pose_function(self.api)
    if not pose then return self:_refuse(why, true) end
    local o, unusable = self:_options()
    if not o then return self:_refuse(unusable, true) end
    local dt = now - (self.last_now or now)
    self.last_now = now
    if self.state == "mounting" then
        self.blend = math.min(1, self.blend + dt / o.blend_in)
        if self.blend >= 1 then self.state = "mounted" end
    elseif self.state == "dismounting" then
        self.blend = math.max(0, self.blend - dt / o.blend_out)
        if self.blend <= 0 then
            local ended = self:_end_pose()
            self.state, self.last_plan = "off", nil
            return self:_result({ok = true, sent = false, ended = ended, weight = 0})
        end
    end
    -- S2 declared change: composed once a (steer, crank phase) in the bike's frame (compose_memo).
    local composed, plan, issue = pcall(compose_memo, self, input, o)
    if not composed then return self:_refuse("the pose could not be composed: " .. tostring(plan), true) end
    if not plan then return self:_refuse(issue, true) end
    return self:_send(now, plan, smooth(self.blend))
end
-- Every send, a tick's or a refresh's, checks the pose first: the plan a tick returns is the
-- caller's to read, and a refresh sends that same table again.
function Poser:_send(now, plan, weight)
    local o, unusable = self:_options()
    if not o then return self:_refuse(unusable, true) end
    local valid, invalid = MP.validate_pose(plan.pose)
    if not valid then return self:_refuse(invalid, true) end
    if not finite(weight) or weight < 0 or weight > 1 then return self:_refuse("the weight is not 0 to 1", true) end
    local pose = pose_function(self.api)
    local ok, accepted, reason = pcall(pose, plan.pose, weight, {shown = o.shown})
    if not ok then return self:_refuse("skater.pose raised: " .. tostring(accepted), true) end
    if accepted ~= true then return self:_refuse("skater.pose refused: " .. tostring(reason or "no reason given"), true) end
    local gap = self.last_sent and now - self.last_sent or nil
    self.last_sent, self.last_plan, self.last_plan_time, self.last_weight = now, plan, now, weight
    self.sends += 1
    return self:_result({ok = true, sent = true, weight = weight, plan = plan, gap = gap,
        lapsed = gap ~= nil and gap > MP.HOLD_SECONDS})
end

-- Sends the last plan again, as it was, while it is younger than the hold: for a tick without a
-- fresh bike transform. The blend does not move.
function Poser:refresh(now)
    if not MOUNTED_POSE_QUALIFIED then return {ok = false, sent = false, reason = MP.NOT_QUALIFIED, state = self.state, weight = 0} end
    local bad = self:_time(now)
    if bad then return self:_refuse(bad, true) end
    if self.state ~= "mounting" and self.state ~= "mounted" and self.state ~= "dismounting" then
        return self:_result({ok = false, sent = false, reason = "nothing is mounted"})
    end
    if not self.last_plan or now - self.last_plan_time > MP.HOLD_SECONDS then
        return self:_refuse("the last pose is older than the 0.3 s hold: tick with a fresh bike transform", true)
    end
    local pose, why = pose_function(self.api)
    if not pose then return self:_refuse(why, true) end
    self.last_now = now
    local plan_time = self.last_plan_time
    local out = self:_send(now, self.last_plan, self.last_weight)
    self.last_plan_time = plan_time
    return out
end

-- Ends the pose at once (unload, menu, owner lost).
function Poser:stop()
    if not MOUNTED_POSE_QUALIFIED then return {ok = true, sent = false, ended = false, reason = MP.NOT_QUALIFIED, state = self.state, weight = 0} end
    local ended = self:_end_pose()
    self.state, self.blend, self.last_plan = "off", 0, nil
    return self:_result({ok = true, sent = false, ended = ended, weight = 0})
end

function Poser:status()
    return {state = self.state, blend = self.blend, weight = smooth(self.blend), reason = self.reason,
        capability = self.capability, sends = self.sends, ends = self.ends, last_sent = self.last_sent,
        qualified = MOUNTED_POSE_QUALIFIED}
end

return table.freeze(MP)
