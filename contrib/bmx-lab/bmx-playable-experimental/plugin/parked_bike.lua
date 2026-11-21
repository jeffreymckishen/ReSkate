-- The parked model owns no body, Follow, input or score. Its separate IDs let
-- the riding owner finish its normal cleanup without taking the bike away.
local M=require("./force_math")
local G=require("./bike_geometry")
local Visual=require("./bike_visual")
local Survey=require("./ride_r1_record")
local P={}
local RETRY_MS=500
local CLEARANCE_M=.015
-- How far any ray's hit of a place may be from the plane fitted to them, for a side and for in place. It was 0.003 m,
-- far tighter than a lying bike needs: its lowest box corner is put CLEARANCE_M over the plane, so ground this far off
-- it leaves the boxes within a centimetre or two of the ground. In trial t395 (2026-11-19, the plugin at 9883be2a,
-- "Ride ended: hit something at 4.2 m/s", ReSkate.log line 632) the first side's seven rays met ground 0.878 to 0.891 m
-- under the ride's end on a plane of residual 0.0038, and in place's five one of 0.0055 (lines 645, 647); both were
-- refused, as at all 171 attempts to the log's end, and every screenshot to the trial's end shows the bike drawn on
-- end, as the ride left it, at the rider. Chosen from every place trials t359 to t398 logged ("settle ... rays"
-- lines, night 13's table): t395's side and in place were the only ones refused between 0.003 and 0.010 m but one, an
-- in place 0.995 m over the ride's end (t394 line 664, refused above it too); the lowest residuals refused over 0.010
-- m were 0.0132 (t394 line 747, rays at 1.000 m), 0.0208 (t386 line 653, rays 0.21 to 0.58 m up) and 0.0230 (t395 line
-- 643, the other side, its rays 0.091 m apart); a raised top under part of a footprint gave 0.0770 (t363 line 710) and
-- 0.11 to 0.15 (the t373 spot).
local PLANE_RESIDUAL_M=.010
local MAX_SLOPE=math.tan(math.rad(35))
-- How far the lying bike's nearest mesh box corner is put beyond the rider, across: measured from where the rider is
-- when the bike is laid (skater.get), not from the ride's end. After a Return from an upright stop the game stands the
-- rider on the skateboard at the ride's end (trials t205 and t208, 2026-11-19: the Return's look 0.000 m across), but
-- after a crash the rider is elsewhere: in trial t207 the Return's look found them 0.869 m to the first side and
-- 0.248 m ahead of the ride's end (ReSkate.log line 643), inside the footprint of the bike laid in place, and the
-- screenshots show the bike drawn through their shoe and ankle. The Return's own look takes a rider on a board as
-- about 0.5 m wide (bmx_playable_entry.lua, round 6: 0.56 m across), 0.25 m either side, so the boxes stay clear of
-- that; the boxes are larger than the mesh, so the mesh is at least this far. It was 0.30 m, that much alone. But the
-- game moves the rider after the bike is laid: in all eight upright stops with the trial copy's log (trials t359,
-- t360, t363 and t364, 2026-11-19, the plugin at 2442bdf1, TRIAL_PARK "rider later" lines) the rider was where the
-- settle read them 60 ticks after the lay and 0.110 to 0.122 m to the second side's side 180 ticks after it (t359
-- line 746; t360 lines 662, 732, 796; t363 lines 656, 728; t364 lines 648, 723); what moved them is not in the log.
-- When the bike lay on that side (t363's second ride: the first side refused by its plane, lines 710 and 711, the
-- second taken, its origin 0.311 m across, lines 712 to 714), the move left the rider 0.118 m toward it (line 728),
-- 0.18 m from its nearest box corner. So the move's 0.12 m is added: 0.42 m. The same on both sides, as whether a
-- rider of the other stance is moved the other way is not known. The move does not last: at the five upright stops of
-- trials t367 and t368 (the plugin at 5d05c995, TRIAL_PARK "watch read" lines) the rider was on the line at the watch's
-- reads 1 to 3, 0.111 to 0.125 m to the second side's side at reads 4 to 8 (t367) or 4 to 9 (t368), and within 0.006 m
-- of the line again from read 9 or 10 to read 16 (t367 lines 648 to 678, 734 to 763, 808 to 837; t368 lines 652 to
-- 682, 738 to 767), so for two to three seconds.
local LAY_CLEAR_M=.42
-- Along the heading, a rider further than this beyond either end of the lying bike's boxes needs no shift: half the
-- 0.84 m the Return's look covers along the board under a rider on it (bmx_playable_entry.lua, round 6: board_along
-- rays over 0.84 m, "a board about 0.8 m long"). The look's own figure, not a measurement of the game's board.
local ALONG_CLEAR_M=.42
-- A rider this near the upright plane through the ride's end along the heading is taken to be on it, so an upright
-- stop gives the place it gave before the rider was read. It was 0.10 m while the read on the tick a ride ends was not
-- known; trials t359 to t361 (2026-11-19, the plugin at 2442bdf1, the trial copy's TRIAL_PARK lines in ReSkate.log)
-- logged it. On that tick skater.get's position is a point about 0.95 m up the riding bike's own up axis from its
-- root, so it follows the bike's lean at the ride's end; it does not say where the rider will come to rest. At the
-- four upright stops (t360 lines 643, 714, 778; t359 line 728) it read 0.000 m across, 0.037 to 0.083 m behind and
-- 0.954 to 0.956 m over the ride's end, the bike's up axis upright (t360 lines 641, 712, 776; t359 line 726), and the
-- Return's look about 0.2 s later found the rider there within 0.001 m (t360 lines 648, 719, 783; t359 line 733).
-- After a knock-down (t361, "rider was knocked down", line 635; the bike's up axis y 0.978, line 643) it read 0.062 m
-- to the first side (line 645), inside the old band, so the bike was laid to that side (lines 646 to 649); 60 and 180
-- ticks later the rider was 1.013 and 1.017 m to that side and 0.055 and 0.048 m over the ride's end (lines 651, 654),
-- inside the lying bike's boxes' footprint, 0.300 to 1.335 m to that side. After a crash (t359, "hit something at
-- 4.6 m/s", line 635) it read 0.080 m to the first side (line 646). Outside this band the rule takes the raw read:
-- 0.062 m to the first side asks 0.492 m of that side and 0.369 m of the other, so the other is tried first, the side
-- away from where the rider then lay; 0.080 m gives the other side too, at 0.351 m. The rider ended on the side the
-- read points to in three rides of four: t207 (round two: 0.869 m to the first side at the Return's look, ReSkate.log
-- line 643), t361, and t369 (the plugin at 5d05c995: read 0.351 m to the second side, line 648, and carried about
-- 10.6 m that way, lines 655 to 675). In t370 it read 0.209 m to the second side (line 643), the bike was laid to the
-- first, and the rider came to rest 0.640 m to the first side, inside its footprint (lines 663, 664); the one more lay
-- moved it to the second (lines 665 to 672). Inside this band the nearest box corner can be as near the rider as
-- LAY_CLEAR_M - RIDER_AT_END_M, 0.40 m.
local RIDER_AT_END_M=.02
-- The other side is tried first only when its shift is smaller than the first side's by more than this, so a rider
-- on the line, or within a few centimetres of it, keeps the side the bike has always been laid on.
local SIDE_PREFER_M=.05
-- How far a side place's ground, its fitted plane carried back to the ride's end, may be above or below the ground
-- under the ride's end: a kerb's height. A side place further down or up is over a ledge, stairs or a roof edge, or on
-- a raised top beside the ride's end, and is refused (in place is refused only over the ride's end, not under it: it
-- is then the ground under a ride that ended in the air). The ride's end is not always on the ground. After upright
-- stops it was: in trials t176 and t178 (2026-11-19, TRIAL_PARK "settle rays" lines) the in-place ray there met the
-- ground 0.001 to 0.005 m above it at every settle attempt. After a crash it was not: in trial t207 (2026-11-19,
-- "Ride ended: hit something at 5.9 m/s", ReSkate.log line 634) the leave's root was 0.598 m over level ground (line
-- 642), every one of the nineteen rays met that ground, the one at the root's own x,z among them, on a plane of
-- residual 0.0000 (lines 645, 648, 651), and comparing with the root refused both sides (lines 646, 649), so the
-- bike was laid in place (lines 652, 653), where the rider was.
-- So the plane is first compared with the root's height, as before: a side that passes that test costs no further ray
-- for it (the floor's test, step, may cast the same ray, once an attempt). Only when it fails is one ray cast straight
-- down at the root's own x,z (at_end in step), and the side passes when its plane is within this of the ground found
-- there; so a side refused beside a ride that ended on its ground (over a ledge, for one) now costs that one ray more
-- than before, at most once an attempt. Because the first test is kept, a ride that ends in the air within this of the
-- height of a raised top beside it (a bench, a wall's or a ledge's top) has its bike laid on that top, not on the
-- ground under the ride's end, as before; a top more than this over the lowest ground read under the ride's end (the
-- floor, step) is refused only at an attempt whose own reading there has come up more than this over that ground, or
-- gives none. Over the ride's end the ray there passes only a side whose ground it finds at that side's level, a ride's
-- end left under the ground (SINK_M); a place more than SINK_M over the ride's end, in place too, is refused with no
-- more rays, as it is not ground the bike rode on but something standing or passing over where the ride ended. In trial
-- t374 (2026-11-19, the plugin at 5d05c995, "rider was knocked down", line 634; a white box truck in front of the rider
-- in screenshot chop-fall-05-020s) the second attempt's other side met 1.000 m, the height the rays start at, on all
-- seven rays and on the ray at the ride's end, so it passed on the ground under the ride's end and the bike was laid
-- with its origin 1.147 m over the ride's end (lines 656 to 659); in t369 (a knock-down, line 638; the rider under a
-- bus's front in chop-fall-05-019s) five of the first side's rays met 1.000 m (line 650). While every place is refused
-- the bike stays drawn as the ride left it, until an attempt finds a place or GIVE_UP_ATTEMPTS removes it.
local SIDE_STEP_M=.20
-- How far under the ground the riding body's solids can leave the ride's end. A side whose plane, carried back to the
-- ride's end, is more than SIDE_STEP_M but at most this over it casts the ray at the ride's end and passes when the
-- ground found there is within SIDE_STEP_M of its own, as the ground a ride ended under is at the side's level; beside
-- a ride that ended on its ground that ray finds the ground there and the side is refused. In place is refused only
-- beyond this (and over the floor when the reading there has come up, step). In trial t398 (2026-11-19, the plugin at
-- 9883be2a, "rider was knocked down", ReSkate.log line 629) the leave's root was 198.545 m up (line 637) and the other
-- side's seven rays met a level plane 0.198 m over it (line 643), where the road reads 198.744 in the Return looks of
-- t376, t384, t392 and t396: the ride ended 0.198 m under the road, and the bike was laid on it, 2 mm inside
-- SIDE_STEP_M (lines 644, 645). The body Spawn creates keeps only the frame's and the rider's solids, no wheel
-- (bike_visual.lua definition: bike_geometry.lua G.capsules 3 to 8); resting on them its root is 0.255 m under the
-- surface upright, 0.243 and 0.209 m rolled 15 and 30 degrees, 0.290 m pitched 20 degrees nose down and at most 0.306 m
-- pitched 17 degrees (night 13's sums over rolls to 90 and pitches to 45 degrees), so this is 0.306 m and a margin. The
-- rays cannot tell a flat top 0.20 to 0.32 m over the ride's end that covers a side place and the ride's end (or in
-- place's five) from such a road: the bike is laid on it. Found by review in constructed worlds (night 13), not in the
-- game; t386's car body was refused for its residual (0.0208, line 653).
local SINK_M=.32
-- In place lies over the ride's end, on the first side's footprint, where the rider can be (t207, LAY_CLEAR_M), and the
-- watch's one more attempt cannot move it there (step's lay). So on ground more than this off its plane, up to
-- PLANE_RESIDUAL_M, or more than SIDE_STEP_M over the ride's end, up to SINK_M, it is taken only when the rider read is
-- further than KEEP_CLEAR_M from its footprint (too_near), else it is no place: the limits it had at 9883be2a, which
-- this leaves as they were. Found by review (night 13) replaying t395's attempts 2 and 5 as a first attempt (lines 653
-- to 656, 676 to 679: both sides refused, in place at residual 0.0055 as line 647), not in the game: in place was laid
-- over the rider's read, for good. Within these limits it was taken wherever the rider was, and in the game it was laid
-- with the rider read within 0.17 m of its footprint or inside it (t443, t450, t451, t458 and t467); t443's screenshot
-- 12-036s shows the lying bike drawn at the rider's board in the picture. Now a first attempt with the rider read that
-- near keeps it and tries the places behind first (step, the place kept).
local IN_PLACE_NEAR_RESIDUAL_M=.003
-- Rounds for one ride's end that find no place before the bike is no longer drawn: about 2.5 s, their first attempts
-- RETRY_MS apart. A miss is a round: a first attempt with no place, then its moved-back attempts (BEHIND) on the next
-- ticks with none either, so the bike is removed on the tick of the last round's last attempt, two ticks later than
-- when a miss was one first attempt (52f04a8e). A round whose first attempt kept in place at the rider's feet (step)
-- is no miss: its last attempt lays that place when nothing behind passes.
-- Then its parts are removed and nothing more is tried or read for that ride's end; the next ride's end leaves and
-- lays its bike as before. A bike drawn as the ride left it, for as long as the player stays, is worse than none: no
-- parked bike was drawn before trials t176 to t178 (held, above), and the next Mount makes the bike wherever the rider
-- is. Where the ride ended upright with rays meeting something 0.34 to 0.52 m over it behind the bike on both sides
-- (trials t373, t383, t387, t391 and t397, 2026-11-19, the plugin at 5d05c995 and 9883be2a; t391 lines 667, 669 and
-- 671) every attempt to each log's end refused all three places, and the last screenshots of t373, t383 and t387 show
-- the upright bike's front wheel and bars drawn over the rider's lower leg and board in the picture; in t395
-- (PLANE_RESIDUAL_M) it was drawn on end at the rider for the 87 s to the log's end. It also ends a bike laid after a
-- long wait, as in t394 (136 attempts of 19 rays refused, the 137th laying it 69.5 s after the first, lines 646 and
-- 1147 to 1151) and t386 (laid 7.2 s after the ride's end, lines 628 and 723), and the cost of an attempt every half
-- second for as long as nothing passes. Attempts that end because the candidate went, or that
-- retry a pending publication, are not counted and do not move a round on; the count, and which attempt of its round
-- is next, stay with the ride's end through a Mount's suspend and a refused Mount's resume; the watch's one more
-- attempt is not a first attempt and never counts. With no publication pending the resume's publication clears the
-- retry time, as at 52f04a8e, so after a resume between a round's ticks the next round's first attempt comes on the
-- next tick that reaches it rather than RETRY_MS after the last first attempt; a publication pending through the
-- resume (a lay, moved-back or of the kept place, that failed part-way) keeps its retry time and is retried at it,
-- RETRY_MS after the round's first attempt; still one attempt a tick.
local GIVE_UP_ATTEMPTS=6
-- How far a moved-back attempt moves the whole place back against the heading, as shares of the lying bike's extent
-- along the heading (a1 - a0 of the side's frame, 1.458 m with the shipped boxes), in the order tried, one attempt a
-- tick after a first attempt that finds no place. In trial t438 (2026-11-20, the plugin at 52f04a8e with the trial
-- copy's log lines, ReSkate.log) the bike was ridden slowly up to a concrete block and stopped upright against it, the
-- ride ended by the Return (line 637): both sides' two rays 0.73 m ahead met the block's top 0.713 m up and the sides
-- were refused by their planes (lines 645, 647), and in place on the paving was refused with the rider too near (lines
-- 649, 650), at all six attempts, and the bike was removed (lines 652 to 682). The same line ridden faster into the
-- block ended "hit something" and the bike was laid at the first attempt (t432, t433, t436 and t437: line 643, 650,
-- 648 and 650 of each log), so of t432 to t438 only the slow stop left none (no later screenshot of t424, the plain
-- play copy, "hit something" on this square, shows a bike either, for a cause not known). Back, not elsewhere, because
-- the bike rode over that ground a moment before. Offline, not in the game: 52f04a8e's place tests replayed on trial
-- t431's survey of that square (97 by 97 rays straight down, 0.25 m apart), on ride ends with the 2.2 m behind them
-- within 0.12 m of the ground under them, as upright stops with the rider on the line, left 4567 of 61731 with no
-- place; half a length back gave one for 3212 of them and a whole length back 817 more (3256 and 854 more with a
-- crash's root 0.66 m up and the rider 0.88 m ahead); tried alone, half and a whole length ahead gave 1443 and 1780,
-- and the sides 0.5 and 1.0 m further out 1658 and 2375 (sim7.py and sweep7.py beside t431's survey). A moved-back
-- place is on the line the bike came along only when its heading at the ride's end is the way it travelled; and the
-- rays see tops only, so a thin thing between them (a rail) is not seen there, as for the places at the ride's end.
-- Its plane is compared with the root's height first, as any side's: after a ride that ended in the air, a top behind
-- within SIDE_STEP_M of the root's height, as a ledge the bike came off, took the bike a whole length back on it
-- (constructed worlds, night 14's review, not the game), and still does: the floor (step) refuses a top more than
-- SIDE_STEP_M over the ground read under the ride's end only when the reading there has come up. A ride that rolls off
-- a top more than SIDE_STEP_M high and ends in the air beyond its edge, the places at the ride's end and half a length
-- back lying across the edge, has its bike laid a whole length back on the top on the third tick, as at 9ec90eef, on
-- one ray more, the one at the ride's end (constructed worlds, tests only); a first build of the floor, refusing such a
-- top whatever that reading, removed the bike at GIVE_UP_ATTEMPTS there. That is so while the reading at the ride's
-- end's own x,z does not come up: one that has (something read over that point alone) refuses the top too, though the
-- top's own rays read it as before, so the bike stays as the ride left it while that reading lasts and is removed at
-- GIVE_UP_ATTEMPTS when it lasts six rounds, where 9ec90eef laid it on the top (constructed worlds, tests only). Ground
-- behind more than 1 m over the ride's end, where the rays start, is no ground, so on ground rising behind by more than
-- about 0.46 (25 degrees) the whole length back is never laid.
local BEHIND={.5,1}
-- Once the bike is laid the rider is watched for a while, as the read made then follows the riding bike, not where the
-- rider comes to rest (RIDER_AT_END_M): in trial t361 the rider lay inside the lying bike's boxes a second after it was
-- laid. One read every this many ticks of step, which runs once a tick, so no clock is read: about half a second, as
-- the game ran 60 ticks in the last second of each ride ("Ride ended" lines, t359 and t361 line 635).
local WATCH_TICKS=30
-- A rider who moved no more than this, horizontally, from the place read before, at a watch read and at the read
-- before it, is at rest: still for two reads running, about a second. In trial t359 (2026-11-19) the rider moved 0.24
-- m after the crash in the two seconds between the reads 60 and 180 ticks after the lay (ReSkate.log lines 658, 664),
-- about 0.06 m a half second, which must count as rest; in t361 the knocked-down rider moved 0.98 m (0.95 m of it
-- across) in the first second after the lay and 0.025 m in the next two (lines 645, 651, 654). One still read is not
-- enough: a rider knocked down may hang near the bike for a moment before they fall.
local REST_M=.10
-- The watch's reads in all, about eight seconds after the lay; then it ends whatever the rider is doing, so the bike
-- does not keep dodging the player for as long as it lies there. Riders were moved between 1 and 5 s after the ride's
-- end: at the upright stops of t359 and t360 the rider was where the settle read them 60 ticks after the lay and 0.11
-- to 0.12 m to the other side and 0.13 to 0.23 m ahead 180 ticks after it (t359 line 746; t360 lines 662, 732, 796); in
-- t362 (the plain copy) the Return's looks 1.63 and 4.45 s after the first ride's end were round places 0.87 m apart
-- along the heading (lines 640, 653, 655); and t362's second Return took 7.85 s (lines 752, 776).
local WATCH_READS=16
-- How near a rider at rest may be to where the bike lies before it is laid again, about half the 0.5 m a rider on a
-- board is taken to be wide (LAY_CLEAR_M), so the boxes are then inside the rider's own outline. Less than LAY_CLEAR_M
-- on purpose: after the game's own move of the rider 0.12 m toward a bike laid 0.42 m clear (trial t363's second ride,
-- line 728) the rider is 0.30 m from it, which must not move the bike. The one more attempt's place is held to the same
-- test (step's lay).
local KEEP_CLEAR_M=.25
-- side 1 reclines the bike as it always has; side -1 is its mirror image, the recline the other way about the heading.
local function resting_rotation(normal,forward,side)
    local basis=M.basis(normal,forward)
    if not basis then return nil end
    -- Keep the stopped heading on the bank. Undo the up-to-normal tilt to
    -- find its yaw, then recline around that heading instead of world up.
    local tilt=M.normalized({normal[3],0,-normal[1],1+normal[2]})
    local heading=M.turn({-tilt[1],-tilt[2],-tilt[3],tilt[4]},basis.forward)
    local yaw=math.atan2(heading[1],heading[3])
    local sy,cy=math.sin(yaw/2),math.cos(yaw/2)
    local q={tilt[1]*cy-tilt[3]*sy,tilt[4]*sy,tilt[1]*sy+tilt[3]*cy,tilt[4]*cy}
    local sr,cr=(side or 1)*math.sin(math.rad(75)/2),math.cos(math.rad(75)/2)
    return M.normalized({q[1]*cr+q[2]*sr,q[2]*cr-q[1]*sr,q[3]*cr+q[4]*sr,q[4]*cr-q[3]*sr})
end
function P.new(R)
    local bounds,requested,accepted={},{},{}
    local current,closed,level=nil,false,nil
    -- A complete set of the eight parts' boxes, each checked by one Spawn's whole check of the bike's model. Spawn asks
    -- for it (held_box) so that a later Mount reads all eight boxes in one tick and compares them exactly with these,
    -- instead of checking a part a tick. The whole check's verdict on a part depends only on the part's index, its two
    -- box corners and constants (bike_spawn.lua Runtime:_assets), so eight boxes equal to eight that passed would pass
    -- again; the set does not need this object to be open. It is forgotten by level_unloading (main.lua's handler for
    -- the SDK's event of that name), by unload (the plugin's unload), by a change of the level's name read while open
    -- (by bounds_checked, held_box, leave or step), and by forget_bounds, Spawn's call on any sign the model may have
    -- changed. Trial t161 (2026-11-18, TRIAL_HELD log lines) found why the set is held whether or not this object is
    -- open: the SDK fires level_unloading for the Splash level about 3 s after the plugin loads and over a minute
    -- before the first Mount, and main.lua then called unload, which closed this object for the whole launch; while a
    -- set was held only by an open object, no Mount of trials t158 to t161 took the one-tick check. The same closing
    -- is why the parked model was not drawn in the trials on record before the fix. A level's unloading now leaves
    -- this object open (level_unloading below); only the plugin's unload closes it. It was first drawn in trials t176
    -- to t178 (2026-11-19, the plugin at bd622e22): after each Return, lying on its side where the ride ended.
    local held=false
    local generation,calling,removing=0,false,false
    -- Level unloadings seen, and how many had been seen at the last suspend. Spawn suspends this object before it
    -- creates a riding bike, so a ride whose Mount suspended before an unloading may have measured its bike in the
    -- old world; its leave is refused even when the next level has the same name (see leave).
    local unloadings,unloadings_at_suspend=0,0
    -- When step may next retry removals still owed while no candidate is shown (see retry_owed).
    local cleanup_at=nil
    local object={}
    -- Callback cancellation changes the generation. Reentrant callbacks may clean up,
    -- but cannot start a second publication while an API call is still returning.
    local function invoke(fn,...)
        local outer=calling;calling=true
        local result=table.pack(pcall(fn,...))
        calling=outer
        return table.unpack(result,1,result.n)
    end
    local function live(candidate,version)
        return not closed and current==candidate and generation==version and not candidate.suspended
    end
    function object:set_bounds(part,low,high)
        bounds[part]={{low.x,low.y,low.z},{high.x,high.y,high.z}}
    end
    function object:forget_bounds() held=false end
    local function remove()
        if removing then return next(requested)==nil end
        removing=true
        for id in pairs(requested) do
            local ok=invoke(type(R.entities)=="table" and R.entities.remove,id)
            -- remove has no result; this confirms only the Lua cleanup request.
            if ok then requested[id]=nil;accepted[id]=nil end
        end
        removing=false
        return next(requested)==nil
    end
    function object:clear()
        generation+=1;current=nil
        return remove()
    end
    local function observe_level()
        local version=generation
        local ok,where=invoke(type(R.level)=="table" and R.level.current)
        if closed or generation~=version then return nil end
        local name=ok and type(where)=="table" and getmetatable(where)==nil and where.name or nil
        -- An unavailable name is not evidence of travel. Wait without touching entities or ground.
        if type(name)~="string" or #name==0 then return nil end
        if name~=level then
            -- Another level's model may differ: its parts are checked again. But the first name read since the load or
            -- the last unloading (level nil) is not evidence of another level: a set held now was checked since then,
            -- as the unloading forgot any older set, and the SDK changes a non-empty name only through an unloading
            -- (plugin_host.cpp set_level). So a set held under no name is kept, as it was at bd622e22, whose step had
            -- read the name on the idle ticks before.
            if level~=nil then held=false end
            object:clear()
            if closed or generation~=version+1 then return nil end
            level=name
        end
        return name
    end
    -- Spawn's whole check passed all eight parts from part 1, each one's box given to set_bounds just now. Held whether
    -- or not this object is open, until level_unloading, unload, a change of the level's name read here, by held_box,
    -- leave or step, or forget_bounds. The name is read here, before the set is held, so the set is held under the
    -- level it was checked in: step reads no level while nothing is parked. A name that cannot be read now is not
    -- evidence of travel, so the set is held under the last name read, as it was when step read the level every tick;
    -- when no name has been read since the last unloading, it is held under none, and the first name read later keeps
    -- it (observe_level). Closed, or inside one of this object's own SDK calls, it reads nothing, as before.
    -- One difference from bd622e22 remains, by design: a name that goes A, B, A with no level event while nothing is
    -- parked is read only at the ends, so the set is kept where bd622e22 forgot it. The SDK fires level_unloading
    -- whenever a non-empty name changes (plugin_host.cpp set_level), which forgets the set on both, and Spawn's
    -- one-tick check still compares all eight boxes exactly.
    function object:bounds_checked()
        for part=1,#G.blueprints do if not bounds[part] then return false end end
        if not closed and not calling then
            local seen=unloadings
            observe_level()
            -- An unloading inside the read forgot the set and the name; this check was made in the old world.
            if unloadings~=seen then return false end
        end
        held=true
        return true
    end
    -- The held box of one part, as {{low},{high}}, while a checked set is held; nil otherwise. Spawn's one-tick check
    -- asks for part 1 first, as its gate, and then for parts 1 to 8 (bike_spawn.lua Runtime:_assets), so a Mount with
    -- a set held reads the level twice in its arm tick and not again; without a set held, part 1 reads nothing. The
    -- name is read for part 1 so that a set checked under one level's name is forgotten before it is used under
    -- another, with or without a level event. A name that cannot be read is not evidence of travel: the set is used.
    function object:held_box(part)
        if not held then return nil end
        if part==1 and not closed and not calling then
            observe_level()
            if not held then return nil end
        end
        return bounds[part]
    end
    local function clock(candidate,version)
        local called,now=invoke(type(R.time)=="table" and R.time.now)
        if not live(candidate,version) or not called or not M.finite(now) or now<0
            or now>9007199254740991-RETRY_MS or candidate.clock_at and now<candidate.clock_at then return nil end
        candidate.clock_at=now
        return now
    end
    -- One skater.get: true when the candidate went during it; else the rider from the ride's end's root, (x,z), when the
    -- read is a plain table with a finite vector position, and nothing more when it is not. A settle attempt and the
    -- watch take a read by this test alone.
    local function rider(candidate,version)
        local read,got=invoke(type(R.skater)=="table" and R.skater.get)
        if not live(candidate,version) then return true end
        local position=read and type(got)=="table" and getmetatable(got)==nil and got.position
        if typeof(position)=="vector" and M.finite(position.x) and M.finite(position.y) and M.finite(position.z) then
            return false,position.x-candidate.root[1],position.z-candidate.root[3]
        end
        return false
    end
    -- Whether a rider (x,z) from the ride's end is within KEEP_CLEAR_M of the boxes' footprint of a bike lying to a side
    -- (frame, from step's side_frame) moved shift along its way: r_s along that way and r_a along the heading, the raw
    -- read with no band.
    local function too_near(frame,shift,x,z)
        local r_s,r_a=x*frame.across[1]+z*frame.across[3],x*frame.along[1]+z*frame.along[3]
        return r_a>=frame.a0-KEEP_CLEAR_M and r_a<=frame.a1+KEEP_CLEAR_M
            and r_s>shift+frame.t0-KEEP_CLEAR_M and r_s<shift+frame.t1+KEEP_CLEAR_M
    end
    local function publish(candidate,version,matrices,settled)
        candidate.pending={matrices=matrices,settled=settled}
        for part,matrix in ipairs(matrices) do
            if not live(candidate,version) then return false end
            local id=part+8
            requested[id]=true
            -- solid=true, not solid=false. As far as the trials show the parts have no physics bodies of their own: in
            -- the 2026-11-18 logs, t158 to t173, the SDK's "World objects: BMX reskate/bmx/<part> has N physics bodies"
            -- line for the riding bike's parts says 0 for most creations; where bodies were found, the same part said 0
            -- at other Mounts (t162 rear_wheel, 3 bodies; t164 cranks, 3 bodies), and in t161 three parts each
            -- reported one body, 535, the same one (below). So the bike collides with nothing either way. With
            -- solid=true the parked parts made no such line in trials t176 to t178 (2026-11-19).
            -- But an object made not solid is searched for bodies for 5 s and
            -- every body found is ghosted, for good (world_entities.cpp bodies_for, lines 470-510, in the SDK at
            -- 5fa1e060); the search walks the new object's memory and accepts any bodies of one owner (find_bodies,
            -- lines 87-120). For the riding bike's parts, which are set solid=false, it found bodies that are not
            -- theirs: in trial t161 (2026-11-18, ReSkate.log lines 623 to 632) front_wheel, cranks and handlebars each
            -- reported "1 physics body", the same body 535, ghosted. Solid with no attachment, bodies_for returns
            -- before any search (line 474); such an object moves at most once every 16 ms (world_entities_contract.h
            -- movement_due), which a settle does not notice.
            local ok,yes=invoke(type(R.entities)=="table" and R.entities.set,
                id,G.blueprints[part],{matrix=matrix},false,nil,{solid=true})
            if ok and yes==true then accepted[id]=true end
            if not live(candidate,version) then
                -- A cancelled in-flight setter can return after cleanup. Keep its ID owed
                -- until a new removal request returns, even if its acceptance is unknown.
                requested[id]=true;remove();return false
            end
            -- The batch is not atomic. Keep its candidate and all attempted IDs for retry/cleanup.
            if not ok or yes~=true then return false end
        end
        candidate.matrices=matrices;candidate.settled=settled;candidate.pending=nil
        return true
    end
    -- observed: the name leave read just now (false when that read gave none), so a leave reads the level once.
    local function publish_now(candidate,observed)
        if observed==nil then observed=observe_level() end
        if not observed or observed~=candidate.world or current~=candidate or closed then return false end
        local version=generation
        local now=clock(candidate,version)
        if not now or candidate.retry_at and now<candidate.retry_at then return false end
        candidate.retry_at=now+RETRY_MS
        local pending=candidate.pending
        if publish(candidate,version,pending.matrices,pending.settled) then
            candidate.retry_at=nil;return true
        end
        return false
    end
    function object:suspend()
        generation+=1
        unloadings_at_suspend=unloadings
        -- The next Mount ends the watch of this ride's end for good: a refused Mount's resume does not start one.
        if current then current.suspended=true;current.watch=nil;current.watched=true end
        -- Spawn calls suspend before native create. A thrown removal must not let it create
        -- while an old visual request remains; Spawn's existing protected update stops it.
        if not remove() then error("parked visual removal unavailable before mount",0) end
    end
    function object:resume()
        if closed or calling or not current or not current.suspended then return false end
        generation+=1
        local candidate=current
        candidate.suspended=false
        if not candidate.pending then
            candidate.retry_at=nil
            candidate.pending={matrices=candidate.matrices,settled=candidate.settled}
        end
        return publish_now(candidate)
    end
    function object:leave(sample,pose,world)
        -- Core passes the level it read when the Mount armed. A level that unloaded since this ride's Mount suspended
        -- this object refuses the ride's bike, also when the next level reads the same name.
        if closed or calling or type(world)~="string" or #world==0
            or unloadings_at_suspend~=unloadings or current and current.suspended then return false end
        -- The level is read here, as step no longer reads it while nothing is parked. A name that cannot be read
        -- leaves the last one read, so the comparison below is with that.
        local seen=unloadings
        local observed=observe_level()
        if closed or calling or unloadings~=seen or level~=world or current and current.suspended then return false end
        local version=generation
        local ok,matrices=pcall(Visual.from_sample,sample,pose)
        if not ok or not matrices or closed or generation~=version then return false end
        local q=sample.rotation
        local root=M.sub({sample.position.x,sample.position.y,sample.position.z},M.turn(q,G.com))
        local forward=M.turn(q,{0,0,1})
        local yaw=math.atan2(forward[1],forward[3])
        local heading={math.sin(yaw),0,math.cos(yaw)}
        -- Retain the detached measured candidate even if this one publication or level read fails.
        generation+=1
        local candidate={root=root,forward=heading,world=world,matrices=matrices,
            pending={matrices=matrices,settled=false}}
        current=candidate
        return publish_now(candidate,observed or false)
    end
    -- Removals still owed while no candidate is shown: one whose call raised in level_unloading, clear or suspend.
    -- Retried here, before the level is read, at most once a RETRY_MS by the game's clock (and at once when it went
    -- back further than that), so an old level's parts are not left drawn in the next and no owed ID is forgotten.
    local function retry_owed()
        if next(requested)==nil or current and not current.suspended then return end
        local version=generation
        local called,now=invoke(type(R.time)=="table" and R.time.now)
        if closed or generation~=version or not called or not M.finite(now) then return end
        if cleanup_at and now<cleanup_at and now>=cleanup_at-RETRY_MS then return end
        cleanup_at=now+RETRY_MS
        remove()
    end
    function object:step()
        if closed or calling then return end
        -- Nothing parked, pending, settled or suspended: no SDK call and nothing allocated (invoke packs a table), from
        -- the plugin's load to the first ride's end, while riding and through a level's loading. In trial t174
        -- (2026-11-19) the game died during the play level's load (exit 0xc0000409, no dump; 29 later launches of the
        -- same files did not), when this step read the level every tick. Two readings of the SDK's source found no way
        -- for that read to end the game and the cause is not known; but nothing needs the read while nothing is
        -- parked, and it cost every tick (the tick cost's parked section was 0.004 to 0.009 ms in t176 to t178 across
        -- riding and parked ticks, against 0.001 to 0.002 ms in t175 on 20281f90). The level is read where it is
        -- needed: leave, bounds_checked and held_box. Removals still owed are retried as before, without the read.
        if not current then
            if next(requested)~=nil then retry_owed() end
            return
        end
        retry_owed()
        if closed or calling or not observe_level() then return end
        local candidate=current
        if not candidate or candidate.suspended then return end
        local version=generation
        -- again: the watch's read of a rider at rest where the bike lies (below); this tick's attempt is then the one more
        -- attempt, with that read.
        local again=nil
        if candidate.settled and not candidate.pending then
            -- The watch, from the attempt that laid the bike: a tick counted each step, one skater.get every
            -- WATCH_TICKS ticks and no other call, WATCH_READS reads at most, and nothing after it ends. A read the
            -- settle attempt would not take ends it. A rider still at this read and the read before is at rest; a rider
            -- who moved more than REST_M at either is not acted on, also when they are crossing the bike. A rider at
            -- rest is checked against where the bike lies, with KEEP_CLEAR_M: not too near, nothing happens and the
            -- watch goes on, as the game may yet move the rider (it did 1 to 5 s after the ride's end, WATCH_READS);
            -- too near, the watch ends and the attempt below runs once more, on this tick, with this read, at the
            -- offset back the bike was laid at (BEHIND; none, as before, for a lay in place, the kept one too). The
            -- lying bike keeps its matrices and stays settled until new ones are published.
            local watch=candidate.watch
            if not watch then return end
            watch.ticks+=1
            if watch.ticks<WATCH_TICKS then return end
            watch.ticks=0;watch.reads+=1
            local gone,x,z=rider(candidate,version)
            if gone then return end
            if not x then candidate.watch=nil;return end
            local still=(x-watch.x)^2+(z-watch.z)^2<=REST_M^2
            local rest=still and watch.still
            watch.x,watch.z,watch.still=x,z,still
            if not (rest and too_near(watch.frame,watch.shift,x,z)) then
                if watch.reads>=WATCH_READS then candidate.watch=nil end
                return
            end
            candidate.watch=nil
            again={x=x,z=z,place=watch.place,shift=watch.shift,behind=watch.behind}
        elseif candidate.pending or not candidate.behind then
            -- A first attempt, or a pending publication's retry, which comes before any moved-back attempt; a
            -- moved-back attempt reads no clock and waits for none: it runs on the tick after the attempt before it.
            local now=clock(candidate,version)
            if not now or candidate.retry_at and now<candidate.retry_at then return end
            candidate.retry_at=now+RETRY_MS
            if candidate.pending then
                local pending=candidate.pending
                publish(candidate,version,pending.matrices,pending.settled)
                return
            end
        end
        -- Which moved-back attempt this is (an index of BEHIND), or nil for a first attempt; the one more attempt takes
        -- the stage the bike was laid at.
        local stage
        if again then stage=again.behind else stage=candidate.behind end
        -- Streaming can take longer than a few frames. Retry at most once per half second.
        -- The bike is laid down beside where the ride ended, clear of the rider. After a Return from an upright stop
        -- the game stands the rider on the skateboard at the bike's own root (trial t176, 2026-11-19: the Return's look
        -- 4 cm from the leave's root), so a bike laid where it stood was drawn through the rider's foot and board in
        -- every close screenshot between rides of trials t176 to t178; after a crash the rider is somewhere else
        -- (t207, LAY_CLEAR_M). So the rider's place is read once an attempt, here, first and moved-back alike, and
        -- then by the watch above (skater.get; not available, the rider is taken to be at the ride's end, which gives
        -- the place of 194a94b4); the one more attempt after the watch takes the watch's read and reads nothing itself.
        -- A first attempt tries three places, the first whose ground passes taken: to the side the bike has always
        -- reclined to, to the other side with the recline mirrored, in that order unless the other side's shift is
        -- smaller by more than SIDE_PREFER_M, and then in place as before, refused when its ground is more than SINK_M
        -- over the ride's end, or beyond the limits of before (IN_PLACE_NEAR_RESIDUAL_M) within KEEP_CLEAR_M of the
        -- rider read; within those limits but that near the rider, it is kept, not laid, and the round's moved-back
        -- attempts are tried first (below). A place more than SIDE_STEP_M over the floor (below) is refused when this
        -- attempt's reading at the ride's end has come up.
        -- A moved-back attempt (stage) tries the two sides only, by the same rules, with the whole
        -- footprint moved back against the heading by BEHIND[stage] of its extent along the heading before the shift
        -- is found, so the shift, the order of the sides, the rays and the watch's too_near all take the moved
        -- footprint; the plane is still carried back to the ride's end's own x,z.
        -- Each side place is moved off the ride's end along the way the bike's own top points once reclined on
        -- flat ground (shift), until its nearest box corner is LAY_CLEAR_M beyond the rider, or not at all when the
        -- rider is beyond the bike's ends or its far side; and its ground is measured where it will lie, on seven rays;
        -- a side place whose ground is more than SINK_M over the ride's end is refused, and one more than SIDE_STEP_M
        -- over or under it when it is as far from the ground found under the ride's end (one more ray, cast only then
        -- or for the floor's test, once an attempt). At most 19 rays a first attempt (7, 7 and 5, or 7, 1, 7 and 4: in
        -- place reuses the ray at the ride's end) and 15 a moved-back one (7, 1 and 7), and never two attempts on one
        -- tick: with the Return's look's 45 on the same tick, 64 at most, the SDK's limit a tick for the plugin
        -- (plugin_api.cpp raycast refuses the ray after raycasts_per_tick, 64 in plugin_vm.h). The floor's test casts
        -- the ray at the ride's end when the attempt has not, within those counts, so an attempt may cast it where
        -- 9ec90eef cast none. None passing at a first attempt, or in place kept, the bike stays as the ride left it and
        -- the round's moved-back attempts run on the next ticks; none passing at the last of them, the kept place is
        -- laid on that tick, else the next round's first attempt comes RETRY_MS after this round's, as before, until
        -- GIVE_UP_ATTEMPTS.
        local root=candidate.root
        -- The rider from the ride's end, (rx,rz); (0,0) when the read gives no plain table with a finite vector position.
        local rx,rz=0,0
        if again then rx,rz=again.x,again.z
        else
            local gone,x,z=rider(candidate,version)
            if gone then return end
            if x then rx,rz=x,z end
        end
        local on_line=math.abs(rx*candidate.forward[3]-rz*candidate.forward[1])<=RIDER_AT_END_M
        -- A ray straight down at (x,z) from 1 m over the ride's end to 20 m under it. nil: a miss, a hit off its x,z
        -- or out of that reach; the second result says the candidate went during the ray.
        local function ray(x,z)
            local called,hit=invoke(R.world.raycast,vector.create(x,root[2]+1,z),vector.create(x,root[2]-20,z))
            if not live(candidate,version) then return nil,true end
            if not called or typeof(hit)~="vector" or not M.finite(hit.x) or not M.finite(hit.y) or not M.finite(hit.z)
                or hit.y>root[2]+1 or hit.y<root[2]-20 or math.abs(hit.x-x)>.025 or math.abs(hit.z-z)>.025 then return nil end
            return hit
        end
        -- The ray at the ride's end's own x,z, once cast in this attempt: its hit, or false for none.
        local at_end=nil
        -- The floor: the lowest height a usable ray at the ride's end's own x,z has read for this ride's end, in any
        -- attempt, first, moved-back or the one more (the ray of the SIDE_STEP_M rule, or in place's first, which is
        -- the same ray when a side cast it, or the floor's own test's, below); nil until one has. It stays with the
        -- candidate through suspend and resume and goes with it: the next ride's end starts with none. A place whose
        -- ground, carried back to the ride's end's own x,z, is more than SIDE_STEP_M over it, after the tests there
        -- were before, is refused only when this attempt's own reading at the ride's end's own x,z (at_end) shows the
        -- ground there has come up: no usable hit, or one more than SIDE_STEP_M over the floor. When the attempt has
        -- not cast that ray yet it is cast then, for this test, and feeds the floor like any reading there; a reading
        -- within SIDE_STEP_M of the floor, or under it (it has just lowered it), leaves the place judged as at 9ec90eef.
        -- While the floor is unknown, or for a place within SIDE_STEP_M of it or under it, there is no test and no ray.
        -- A drop that reads the same at every attempt is taken as ground that was there; only a reading at the ride's
        -- end's own x,z that has come up is taken to say something has come to stand there. In trial t463 (2026-11-20,
        -- the plugin at 96a2cdde with the trial copy's TRIAL_PARK lines, ReSkate.log; "Ride ended: following body
        -- observation unavailable", line 641) the first attempt's ray at the ride's end, in place's first, read ground
        -- 0.574 m under the ride's end (line 658), and nothing passed for four tries; at the fifth try's first attempt,
        -- 2.065 s after the leave, in place's five rays read 0.207 to 0.423 m over the ride's end, the one at its own
        -- x,z 0.313 m, 0.887 m over what the first attempt's ray had read there (line 730): its plane 0.314 m over the
        -- ride's end, inside SINK_M, the rider read 0.660 m from its footprint, so it was taken (line 731) and the bike
        -- laid there (lines 732, 733). What those rays met is not in the log. Now it is refused (tests only; the case
        -- replays the log's rays): that ray read 0.887 m over the floor, and the plane is 0.888 m over it. Known: the
        -- floor is known only once such a ray has given a hit, so something read over the ride's end at the very first
        -- one is not told from ground, as before; something that has come to stand beside the ride's end but not over
        -- its own x,z is not seen by this test, so a place on it is judged as at 9ec90eef (within SIDE_STEP_M of the
        -- ride's end's height it is taken, as before); a reading there that has come up by no more than SIDE_STEP_M
        -- refuses nothing; and an attempt may cast the one ray at the ride's end where 9ec90eef cast none. A ray there
        -- that reads far down (a gap, or the drop under a ride that ended in the air beyond an edge) refuses nothing
        -- while it reads the same: the top behind is still taken (BEHIND). But a reading there that has come up refuses
        -- every place more than SIDE_STEP_M over the floor wherever it lies, also one whose own rays read as before:
        -- after a ride off a top more than SIDE_STEP_M high, something read over the ride's end's own x,z alone refuses
        -- the top behind, the bike stays as the ride left it while that reading lasts, and GIVE_UP_ATTEMPTS removes it
        -- when it lasts six rounds, where 9ec90eef laid it on the top on the third tick (constructed worlds, tests
        -- only).
        local function lower(hit)
            if hit and (candidate.floor==nil or hit.y<candidate.floor) then candidate.floor=hit.y end
        end
        -- A ray at each spot and the plane fitted to the hits about (cx,cz). nil refuses this place only: a ray with
        -- no hit, an uneven plane or one too steep. The second result says the candidate went during a ray. reuse:
        -- the first spot is the ride's end's own x,z, and at_end is taken for its ray when it was cast.
        local function ground(cx,cz,spots,reuse)
            local points={}
            for i,spot in ipairs(spots) do
                local hit
                if i==1 and reuse and at_end~=nil then hit=at_end or nil
                else
                    local gone
                    hit,gone=ray(spot[1],spot[2])
                    if gone then return nil,true end
                    -- Where it stood's own first ray is this attempt's reading at the ride's end (the floor, step).
                    if i==1 and reuse then at_end=hit or false;lower(hit) end
                end
                if not hit then return nil end
                points[#points+1]={dx=hit.x-cx,dz=hit.z-cz,y=hit.y}
            end
            local plane=Survey.survey_plane(points)
            -- A high sample is not a horizontal platform. Wait for consistent
            -- ground rather than moving the retained bike onto broken terrain.
            -- The slope tolerance only covers vector rounding at the 35 degree edge.
            if not plane or not M.finite(plane.a) or not M.finite(plane.b) or not M.finite(plane.c)
                or not M.finite(plane.residual) or plane.residual>PLANE_RESIDUAL_M
                or plane.b^2+plane.c^2>MAX_SLOPE^2+1e-7 then return nil end
            return plane
        end
        -- Each corner of the eight parts' boxes under matrices, less (ox,oy,oz); false when a part has no box.
        local function corners(matrices,ox,oy,oz,each)
            for part,matrix in ipairs(matrices) do
                local box=bounds[part]
                if not box then return false end
                for _,x in ipairs({box[1][1],box[2][1]}) do
                    for _,y in ipairs({box[1][2],box[2][2]}) do
                        for _,z in ipairs({box[1][3],box[2][3]}) do
                            each(matrix[1]*x+matrix[5]*y+matrix[9]*z+matrix[13]-ox,
                                matrix[2]*x+matrix[6]*y+matrix[10]*z+matrix[14]-oy,
                                matrix[3]*x+matrix[7]*y+matrix[11]*z+matrix[15]-oz)
                        end
                    end
                end
            end
            return true
        end
        -- The bike on the plane about (cx,cz) with that side's recline, its lowest box corner CLEARANCE_M over it.
        local function rest(cx,cz,plane,side)
            local normal=M.unit({-plane.b,1,-plane.c})
            local rotation=resting_rotation(normal,candidate.forward,side)
            if not rotation then return nil end
            local matrices=Visual.matrices({cx,plane.a,cz},rotation)
            if not matrices then return nil end
            local low=math.huge
            if not corners(matrices,cx,plane.a,cz,function(dx,dy,dz) low=math.min(low,normal[1]*dx+normal[2]*dy+normal[3]*dz) end) then
                return nil
            end
            -- Measure the gap along the support normal, and move vertically to it: a side place has already been
            -- moved clear of the rider, and the vertical move changes no distance from the ride's end across.
            local shift=(CLEARANCE_M-low)/normal[2]
            for _,matrix in ipairs(matrices) do matrix[14]+=shift end
            return matrices
        end
        -- A side place, from the boxes on flat ground with that side's recline at the ride's end: u, the horizontal
        -- of the bike's own up axis (the way that side lies), the corners' extent [t0,t1] along u and [a0,a1] along
        -- the heading (shipped boxes: t0 about -0.010, t1 about 1.025, a0 and a1 about -0.729 and 0.729; at a
        -- moved-back attempt both less behind, 0.729 or 1.458 m), and the shift along u. The extents are of the bike
        -- reclined on flat ground; on a sloped plane it rests reclined on that plane, so its corners can lie a little
        -- beyond them (a half-back lay's front-most corner up to 8 mm ahead of the ride's end on the constructed planes to
        -- 35 degrees tried in night 14, 3.4 mm on t438's paving in its case). With the rider r_s along u
        -- and r_a along the heading from the ride's end: none when the rider is beyond the bike's ends, further than
        -- ALONG_CLEAR_M along, or beyond its far side, LAY_CLEAR_M past t1;
        -- otherwise enough to put the nearest corner LAY_CLEAR_M beyond the rider, and none if it already is. A rider
        -- on_line is taken to be on the plane (r_s = 0), as at an upright stop; then the shift is LAY_CLEAR_M - t0,
        -- 0.430 m (0.310 m, the offset of 194a94b4, while LAY_CLEAR_M was 0.30 m). The smaller of the two sides' shifts
        -- is never more than about 0.43 m and the larger never more than t1 + 2*LAY_CLEAR_M - t0, about 1.88 m. nil
        -- without boxes.
        local function side_frame(side)
            local flat=resting_rotation({0,1,0},candidate.forward,side)
            if not flat then return nil end
            local up=M.turn(flat,{0,1,0})
            local length=math.sqrt(up[1]^2+up[3]^2)
            if not (length>.5) then return nil end
            local across,along={up[1]/length,0,up[3]/length},candidate.forward
            local matrices=Visual.matrices(root,flat)
            if not matrices then return nil end
            local t0,t1,a0,a1=math.huge,-math.huge,math.huge,-math.huge
            if not corners(matrices,root[1],root[2],root[3],function(dx,_,dz)
                local t,a=dx*across[1]+dz*across[3],dx*along[1]+dz*along[3]
                t0,t1,a0,a1=math.min(t0,t),math.max(t1,t),math.min(a0,a),math.max(a1,a)
            end) then return nil end
            -- A moved-back attempt moves the whole footprint back against the heading by its stage's share of the
            -- footprint's own length, before the shift is found, so the shift, the rays and too_near all take the
            -- moved footprint.
            local behind=0
            if stage then behind=BEHIND[stage]*(a1-a0);a0,a1=a0-behind,a1-behind end
            local r_s=on_line and 0 or rx*across[1]+rz*across[3]
            local r_a=rx*along[1]+rz*along[3]
            local shift=0
            if r_a>=a0-ALONG_CLEAR_M and r_a<=a1+ALONG_CLEAR_M and r_s<t1+LAY_CLEAR_M then
                shift=math.max(0,LAY_CLEAR_M+r_s-t0)
            end
            return {side=side,across=across,along=along,t0=t0,t1=t1,a0=a0,a1=a1,shift=shift,behind=behind}
        end
        -- The place of a side's frame: the root moved shift along u and behind back against the heading, and seven
        -- spots for the ground, the centre and four corners of the lying bike's footprint (a rectangle along the
        -- heading) and two more across its middle, a quarter of its width in from each long side. The corners alone
        -- leave the footprint's middle unseen across about 0.52 m (the shipped boxes: 1.03 m wide): a bench or low wall
        -- along the heading there was missed and the bike drawn through it. With the two more, no span across the
        -- middle is wider than a quarter of the width, 0.26 m.
        local function side_place(frame)
            local across,along,t0,t1,a0,a1=frame.across,frame.along,frame.t0,frame.t1,frame.a0,frame.a1
            local x,z=root[1]+across[1]*frame.shift,root[3]+across[3]*frame.shift
            local function spot(t,a) return {x+across[1]*t+along[1]*a,z+across[3]*t+along[3]*a} end
            local am=(a0+a1)/2
            local spots={spot((t0+t1)/2,am),spot(t0,a0),spot(t1,a0),spot(t1,a1),spot(t0,a1),
                spot(t0+(t1-t0)/4,am),spot(t0+3*(t1-t0)/4,am)}
            -- The spots moved with a0 and a1; the bike's origin, about which the plane is fitted and the bike rests,
            -- moves back with them.
            if frame.behind>0 then x,z=x-along[1]*frame.behind,z-along[3]*frame.behind end
            return {x=x,z=z,spots=spots}
        end
        local first,other=side_frame(1),side_frame(-1)
        -- Publish a place this attempt gives: side 1 or -1 (place) at its frame's shift, or in place (place 0, which
        -- the watch takes as side 1 at shift 0). A first or moved-back attempt starts the watch from the rider it read
        -- (the ride's end when it read none), holding where the bike lies, its moved frame and the stage it was laid
        -- at; the kept place, laid at the round's last moved-back attempt, starts it from that attempt's read as a lay
        -- in place: the first side's unmoved frame at shift 0 and no stage. The watch counts once the publication
        -- completes, by a later retry when this one fails part-way. The one
        -- more attempt publishes nothing when it gives the place the bike lies in, or a place within KEEP_CLEAR_M of
        -- the rider it was made for (too_near): a side at the rule's shift is always clear of them, but in place, taken
        -- when both sides are refused, lies on the first side's footprint at shift 0, which is where a rider too near a
        -- bike lying on that side is. Found by review in constructed worlds (a kerb under one side, a lip under the
        -- other), not in the game; without the test the bike was laid over the rider.
        local in_place=first
        local function lay(place,frame,matrices)
            local shift=place==0 and 0 or frame.shift
            if again and again.place==place and again.shift==shift then return end
            if again and (not frame or too_near(frame,shift,again.x,again.z)) then return end
            -- Laying the bike ends the round and drops any place kept in place; the watch keeps the stage a side was
            -- laid at for its one more attempt, and none for in place, also when it is the kept place laid at the
            -- round's last moved-back attempt.
            if not again then candidate.behind=nil;candidate.fallback=nil end
            if not again and not candidate.watched and frame then
                candidate.watched=true
                candidate.watch={x=rx,z=rz,still=false,ticks=0,reads=0,place=place,shift=shift,frame=frame,
                    behind=place~=0 and stage or nil}
            end
            publish(candidate,version,matrices,true)
        end
        if first and other and other.shift<first.shift-SIDE_PREFER_M then first,other=other,first end
        for _,frame in ipairs({first or false,other or false}) do
            local side=frame and frame.side
            local place=frame and side_place(frame)
            if place then
                local plane,gone=ground(place.x,place.z,place.spots)
                if gone then return end
                -- The plane carried back to the ride's end: more than SINK_M over it is not ground the bike rode on but
                -- something standing over the ride's end, refused with no more rays; more than a kerb from it either
                -- way, and as far from the ground found under the ride's end, is another level of ground. The ride's
                -- end in the air (t207) is over its ground, and one left under the ground (t398) under it.
                local back=plane and plane.a+plane.b*(root[1]-place.x)+plane.c*(root[3]-place.z)
                if plane and back-root[2]>SINK_M then plane=nil
                elseif plane and math.abs(back-root[2])>SIDE_STEP_M then
                    if at_end==nil then
                        local hit
                        hit,gone=ray(root[1],root[3])
                        if gone then return end
                        at_end=hit or false
                        lower(hit)
                    end
                    if not at_end or math.abs(back-at_end.y)>SIDE_STEP_M then plane=nil end
                end
                -- More than a kerb over the floor (lower, above), it is refused only when this attempt's own reading at
                -- the ride's end's own x,z has come up: no usable hit, or one more than a kerb over the floor. That ray
                -- is cast here when the attempt has not cast it, and feeds the floor; a reading within a kerb of the
                -- floor leaves the place as it was judged above.
                if plane and candidate.floor and back-candidate.floor>SIDE_STEP_M then
                    if at_end==nil then
                        local hit
                        hit,gone=ray(root[1],root[3])
                        if gone then return end
                        at_end=hit or false
                        lower(hit)
                    end
                    if not at_end or at_end.y-candidate.floor>SIDE_STEP_M then plane=nil end
                end
                local matrices=plane and rest(place.x,place.z,plane,side)
                if matrices then lay(side,frame,matrices) return end
            end
        end
        if stage then
            -- A moved-back attempt tries the two sides only: in place at the ride's end is what the first attempt
            -- refused or kept. None passing, the next stage comes on the next tick; after the last, the round is one
            -- miss, unless a place was kept.
            if again then return end
            if stage<#BEHIND then candidate.behind=stage+1;return end
            -- The round's first attempt kept in place at the rider's feet (below): laid there now, on this tick, from
            -- the kept matrices, with no ray or rider read more; a lay in place in every respect, and not a miss. It
            -- was judged at the first attempt and is not judged again: a reading at the ride's end that came up at this
            -- attempt, refusing the sides behind, does not stop it. Where it stood refused by the floor's test at the
            -- first attempt is no place and was not kept (below).
            local fallback=candidate.fallback
            if fallback then lay(0,fallback.frame,fallback.matrices) return end
            candidate.behind=nil
            candidate.misses=(candidate.misses or 0)+1
            if candidate.misses>=GIVE_UP_ATTEMPTS then object:clear() end
            return
        end
        -- Neither side passed: in place, as before, on the five world-axis rays round the ride's end; the first is at
        -- the ride's end itself, so a ray cast there for a side in this attempt is used again, not cast twice. Its
        -- plane more than SINK_M over the ride's end, or more than SIDE_STEP_M over the floor with its own first ray
        -- come up, is refused as a side's is; under them, as before, it is not. Beyond the limits of before
        -- (IN_PLACE_NEAR_RESIDUAL_M) it is taken only clear of the rider read.
        local spots={}
        for _,offset in ipairs({{0,0},{.6,0},{-.6,0},{0,.6},{0,-.6}}) do spots[#spots+1]={root[1]+offset[1],root[3]+offset[2]} end
        local plane,gone=ground(root[1],root[3],spots,true)
        if gone then return end
        -- Its own first ray has fed the floor by now and is this attempt's reading at the ride's end (a plane here means
        -- it gave a hit), so both count for the floor's test, as for a side.
        if plane and (plane.a-root[2]>SINK_M
            or candidate.floor and plane.a-candidate.floor>SIDE_STEP_M and at_end.y-candidate.floor>SIDE_STEP_M) then
            plane=nil
        end
        local near=in_place and too_near(in_place,0,rx,rz)
        local matrices=plane
            and (plane.residual<=IN_PLACE_NEAR_RESIDUAL_M and plane.a-root[2]<=SIDE_STEP_M or in_place and not near)
            and rest(root[1],root[3],plane,1)
        -- Within the limits of before but within KEEP_CLEAR_M of the rider read (too_near of the first side's frame at
        -- shift 0; with no frame there is no such test), a first attempt lays nothing: the place (its matrices and that
        -- frame) is kept with the ride's end, and the round's moved-back attempts run on the next two ticks; the first
        -- side behind that passes takes the bike, and when neither does the kept place is laid at the last (above). In
        -- the trials of 2026-11-20 (the plugin at 96a2cdde with the trial copy's TRIAL_PARK lines, ReSkate.log) such a
        -- place was taken wherever the rider was: in t443 (the ride ended upright at a bike rack by the Return) both
        -- sides were refused and it was laid with the rider read 0.042 m from its footprint (lines 654 to 656), the one
        -- more attempt then giving the same place (lines 664 to 667); in t450, t451 and t458 ("Ride ended: following
        -- body observation unavailable", lines 638, 630 and 640), with where it stood's plane 0.591, 0.630 and 0.643 m
        -- under the ride's end, it was laid with the rider read 0.073 and 0.163 m from its footprint and 0.069 m inside
        -- it (t450 line 654, t451 line 646, t458 line 658); in t467 (ended "input source began cleanup ... menu_open",
        -- line 630; where it stood's plane 0.307 m under the ride's end, line 647) 0.018 m inside it (line 648). In t459
        -- (a knock-down, line 639; where it stood's ray at the ride's end 0.278 m under it), one of in place's rays read
        -- 0.517 m over the ride's end (line 655), so there was no place there, and the half-length attempt laid the bike
        -- behind, 0.424 m clear of the rider (lines 659 to 666). Offline, not the game:
        -- sim7.py on t431's survey of t443's square found its sides half a length back 0.2141 and 0.0119 m off their
        -- planes and the first side a whole length back 0.0065 m (night 15's facts). Which way these go now is tests
        -- only. The bike stays drawn as the ride left it two ticks longer when the places behind are tried before the
        -- kept place is laid. The one more attempt keeps nothing: lay refuses such a place for it, as before.
        if matrices and (again or not near) then lay(0,in_place,matrices) return end
        -- No place, or one kept. At a first attempt it is not yet a miss: the round's first moved-back attempt runs at
        -- the next step that reaches the search, with no clock read. The round's miss is counted at its last moved-back
        -- attempt (above) when no place was kept, and the GIVE_UP_ATTEMPTS-th for this ride's end removes the bike: clear
        -- drops the candidate, so step makes no call after it but retry_owed's for a removal that raised. The held set
        -- and the level's name are kept. The one more attempt is not counted, keeps nothing and starts no moved-back
        -- attempt: the bike lies where it lies.
        if again then return end
        if matrices then candidate.fallback={matrices=matrices,frame=in_place} end
        candidate.behind=1
    end
    -- main.lua's handler for the SDK's level_unloading. Unlike unload it leaves this object open, so the next ride to
    -- end leaves its bike again. In this order, each before the removal calls, which can reenter: the generation fences
    -- every call in flight (a publish loop, a removal, a level, clock or ray read), whose result is then dropped; the
    -- candidate measured in the old world is dropped (live needs both, so either alone already stops a publish loop or
    -- a settle in flight); the held set is forgotten, as the next level's model may differ; the level name is
    -- forgotten, so the next name read is a change even when it is the same name; the count of unloadings refuses a
    -- leave by a ride whose Mount suspended before now. Then every requested ID is asked to go; one whose removal
    -- raised stays owed and step retries it (retry_owed).
    function object:level_unloading()
        generation+=1;current=nil
        held=false
        level=nil
        unloadings+=1
        cleanup_at=nil
        return remove()
    end
    -- The plugin's unload: closed for good.
    function object:unload()
        closed=true -- Fence late callbacks before the first cleanup call can reenter.
        -- The plugin is unloading: the set is forgotten here too. A later whole check holds a set again.
        held=false
        self:clear()
    end
    function object:status()
        return {visible=next(accepted)~=nil,settled=current~=nil and current.settled==true,
            pending=current~=nil and current.pending~=nil,
            cleanup_pending=(closed or current==nil or current.suspended==true) and next(requested)~=nil}
    end
    return object
end
return P
