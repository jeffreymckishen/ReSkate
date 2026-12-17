-- Experimental one-session entry coordinator. The pinned lifecycle owns every
-- input lease, body, Follow, force, pose, equipment transition and cleanup call.
local Entry={}
local PREP_COLD="native body producer setup pending; call prepare again explicitly"
local PREP_CLOCK="waiting for a fresh qualified 60 Hz physics step"
local PREP_PHASE="owned bodies require the current local client phase outside multiplayer"
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function text(v,fallback) return type(v)=="string" and string.sub(v,1,180) or fallback end
local function call(fn,...)
    if type(fn)~="function" then return table.pack(false,"required method unavailable") end
    return table.pack(pcall(fn,...))
end
local settings_valid=require("./y_button").settings_valid
local function clean(s)
    return plain(s) and s.phase=="done" and s.bike_cleanup_complete==true
        and s.bike_authority==false and s.cleanup_pending==false and s.cleanup_unknown==false
        and s.stock_toggle_blocked==false and s.unloaded~=true
end
local function nonzero_u64(v)
    return type(v)=="string" and #v<=20 and v:match("^[1-9][0-9]*$")~=nil
        and (#v<20 or v<="18446744073709551615")
end
local function grind_help(ride)
    if not plain(ride) or ride.phase~="observing" or ride.stop_requested~=false or ride.unknown~=false then return nil end
    local g,accepted=ride.grind,ride.model_history
    if not plain(g) or g.active~=true or g.native_grind~=false or g.wheel_grounded~=false
        or g.prediction_only~=true or g.scope~="measured_peg_support"
        or (g.side~="left" and g.side~="right") or not finite(g.support_steps)
        or g.support_steps<3 or g.support_steps%1~=0 or not nonzero_u64(g.serial)
        or g.serial~=ride.last_serial or not nonzero_u64(g.accepted_sequence)
        or not plain(accepted) or accepted.kind~="predictive_accepted" or accepted.serial~=g.serial
        or accepted.sequence~=g.accepted_sequence then return nil end
    -- Only the current measured pair and its accepted response name a grind.
    -- An approach, old prediction or native trick name says nothing about it.
    if g.phase=="double_peg" then return "Double-peg grind: B to slow, R3 to hop off." end
    if g.phase=="peg_stall" then return "Double-peg stall: R3 to hop off." end
    return nil
end
-- A display/intent classification only. The lifecycle still proves all cleanup.
local function fall_cause(s)
    local ride=plain(s) and s.stop_latched==true and s.ride or nil
    local issue=plain(ride) and ride.stop_requested==true and ride.issue or nil
    if type(issue)=="string" and (issue:match("^measured tilt [%d%.]+ deg over the %d+ deg Ride stop$")
        or issue:match("^measured roll rate [%d%.]+ rad/s over the %d+ rad/s Ride stop$")
        or issue:match("^hit something at [%d%.]+ m/s$")
        or issue=="rider came off the bike"
        -- Core's own stop when the game bails the hidden on-foot rider mid-ride (bike_runtime_core.lua knocked_down).
        or issue=="rider was knocked down") then return text(issue) end
    return nil
end
-- One line of what the lifecycle says, for the log. The ledger is cleared at the next load, so this is what outlives a launch.
local function lifecycle_line(s)
    local e=plain(s.equipment) and s.equipment or {}
    local r=plain(e.receipt) and e.receipt or {}
    local f=plain(e.first_fall) and e.first_fall or {}
    local ride=plain(s.ride) and s.ride or {}
    local source=plain(s.source) and s.source or {}
    local spawn=plain(s.spawn) and s.spawn or {}
    -- The facts Core read last, frozen at a stop, so a readiness stop says which one failed. The switch's settle
    -- suffix says why a switch that did not reach its target gave up (settle_deadline says only that it did).
    -- Its still run is printed only once the switch is done: it grows on every tick of a step-off's settle, and
    -- printed there it made this line 29 times in a second (game trial t634, 2026-11-26).
    local ready=plain(s.readiness) and s.readiness or {}
    local initial=plain(s.initial_readiness) and s.initial_readiness or {}
    local suffix=plain(e.suffix) and e.suffix or {}
    -- The SDK's last capture and lease receipts as the Source read them. source= alone says only that cleanup is
    -- waiting: after the unplugs of 2026-11-13 it read cleanup_unknown for the rest of the launch and the log could
    -- not say what the SDK still held. nil before a capture or lease was read, and after a new arm.
    local capture=plain(source.capture_state) and source.capture_state or {}
    local lease=plain(source.lease_state) and source.lease_state or {}
    -- Spawn's own last words once it has closed, and its count of creates: in the user's session of 2026-11-16 the
    -- third Mount's Spawn stopped before any create (22:20:32.507), and the log could not say why. Left out while Spawn
    -- runs, where its detail changes each tick of the asset check and would print a line for each.
    local spawn_closed=spawn.phase=="closed" or spawn.phase=="cleanup_unknown"
    return string.format("core=%s detail=%q stop=%q ride_issue=%q bike_clean=%s pending=%s unknown=%s blocked=%s gear_unknown=%s late=%s closed=%s"
        .." source=%s gear=%s/%s/%s attempt=%s retained=%s pulse=%s press=%s neutral=%s debt=%s mask=%s fall_state=%s fall_ragdoll=%s fall_wipeouts=%s/%s"
        .." origin=%s miss=%s refusal=%s ready_state=%s ready_ragdoll=%s ready_wipeouts=%s/%s baseline_wait=%s%s settle_failure=%s still_ms=%s"
        .." capture=%s/%s capture_debt=%s capture_quarantined=%s lease=%s/%s spawn_creates=%s spawn_detail=%q",
        tostring(s.phase),text(s.detail,""),text(s.stop_reason,""),text(ride.issue,""),tostring(s.bike_cleanup_complete),tostring(s.cleanup_pending),
        tostring(s.cleanup_unknown),tostring(s.stock_toggle_blocked),tostring(s.gear_unknown),tostring(s.cleanup_expired),tostring(s.startup_closed),
        tostring(source.phase),tostring(e.phase),tostring(e.outcome),tostring(e.reason),tostring(e.attempt),tostring(e.retained),
        tostring(r.status),tostring(r.press_publications),tostring(r.neutral_publications),tostring(r.report_debt),tostring(r.first_rejection_mask),
        tostring(f.state),tostring(f.ragdoll),tostring(f.wipeouts),tostring(f.baseline_wipeouts),
        tostring(spawn.origin),tostring(spawn.reuse_miss),tostring(spawn.creation_refusal),
        tostring(ready.state),tostring(ready.ragdoll),tostring(ready.wipeouts),tostring(initial.wipeouts),tostring(e.baseline_wait),
        type(e.baseline_why)=="string" and " baseline_why="..e.baseline_why or "",tostring(suffix.last_failure),tostring(e.phase=="done" and suffix.still_ms or nil),
        tostring(capture.phase),tostring(capture.reason),tostring(capture.debt),tostring(capture.quarantined),
        tostring(lease.status),tostring(lease.reason),tostring(spawn.creation_attempts),spawn_closed and text(spawn.detail,"") or "")
end
-- The Return's look: what is round the rider when the Return asks the game for the board, and where to put them.
-- The fault. In game trials t82 (2026-11-15) and t87 (2026-11-16) the bike stopped on the road 0.35 m in front of a
-- 0.196 m kerb's face, and the Return left the rider on foot there (state 504), facing away from the kerb. The game
-- answered the Return's Y by gliding the rider back and up onto the kerb's top, still on foot, with no board; the next
-- Y only shuffled them, and after five requests in 16.5 s the mod stopped with the rider on foot. In t88 (an on-foot
-- rider teleported to spots while the pad pressed Y) the game's own Y failed the same way at that spot, 2.5 cm further
-- out and on the kerb's top at its edge, and gave the board 0.70 m from the face (2 of 2) and at the failing spot with
-- the rider facing the kerb (7 of 7).
-- What a teleport does there. In t92 (2026-11-16 06:40, eight teleports, the pad's Y between some of them; TRIAL_BOARD
-- and TRIAL_STATE lines of its ReSkate.log) each teleport arrived 27 ticks after the send (28 once, act 3), its
-- pending flag true until then. With on_board=true a rider on foot arrived on the board (state 100), 3 of 3 at two
-- places: on the plaza's open ground at rest, 0.08 m from the target (acts 5 and 7); at the failing spot, where the
-- board overlaps the kerb, first read 0.57 m from it, a hop 1.0 to 1.3 s after the send and a slow roll, 3.6 m away
-- 7.8 s later (act 2).
-- With on_board=false, 1.05 m ahead of the failing spot, the rider arrived on foot and the pad's Y gave the board 0.75 s
-- later (act 3). And the engine keeps the option: a teleport that left it out after one with false took a rider who was
-- on the board off it (act 4), and after one with true kept them on (act 6).
-- So before the Return's first stock request rays look round the rider. Level all round, or anything the rays cannot
-- say, and the Return asks with Y as before, on the same tick. A step beside level ground starts a search for a place
-- reach_m away that is level with the rider's ground and clear round them (stand_places, stand_way and stand_spot,
-- round 5 below), and on the first one found one
-- teleport with on_board=true gives the board there, by placement. Once the game is done with it, a rider read on the
-- board ends the Return on the skateboard; one still on foot is asked for the board with Y, as before, from there.
-- While a request is under way the look is made again from wherever the game leaves the rider, so a request the game
-- answers by keeping them on foot can be followed by the placement in place of the next Y, once a Return.
-- The look's reference is the ground under the rider, measured each look by a ray of its own straight down through
-- them (stand_ground), not the rider's reported height. Round 2 (e7a3492a) took the reported height for the ground, and
-- in game trials t99 and t100 (2026-11-16, on e7a3492a) every look, on the open plaza and beside the kerb alike, said
-- "the rays cannot say ... (0 level, 0 raised, 12 lower ...)", so the Return made its old calls: the board after 4 s on
-- the plaza, five Ys and the old stop beside the kerb. Trial t101 (an idle mod, rays cast by hand: TRIAL_RAYS lines of
-- its ReSkate.log) measured why: on foot (state 504) the reported height (skater.get().position.y) was 0.950 m over the
-- ground the ray under the rider found, at the start spot, on the plaza and on the road (199.917 over 198.967, 199.894
-- over 198.944, 199.694 over 198.744), and on the board (state 100) 1.029 m (199.772 over 198.744); round 2's rays ended
-- 0.45 m over the ground and read clear. A ray from 2.0 m over the reported height, through the rider, hit the same
-- ground as one from 0.30 m over it, so world.probe does not see the rider. At the refused spot t101's ring at 0.60 m
-- read the road (198.744) at 0, 30, 60, 90, 270, 300 and 330 deg from the heading and the kerb's top (198.944, +0.200)
-- at 120 to 240; of the places 1.05 m away the ones at 0 and +-45 deg had their centre and all 12 of their ring on the
-- road's height, +-90 their centre on the road, +-135 and 180 their centre on the kerb's top. One teleport
-- {on_board=true} sent by hand to the place ahead (620.700,199.694,1068.931: the rider's own reported y, over ground
-- level with theirs) read pending on the next tick, and 16 ticks after the send (TRIAL_STATE since=16) on the board at
-- 620.730,199.772,1068.857, 0.08 m from it, and there still 12 s later: one of one. That is the trial the target here
-- copies: the place's x and z, and a y that keeps the rider's height over the ground. The SDK passes the y on unchanged
-- as the root's translation to the game's teleport manager, which does its own ground checks
-- (local_placements_runtime.cpp update_position_teleport); in t101 the root read 0.078 m higher than sent, the board's
-- height over the on-foot one. The Return's own placement beside the kerb is untried in the game until a trial of this
-- change: t101 sent the teleport by hand from an idle mod, and the tests (Test/two_cycle_entry_tests.lua,
-- Test/remount_routes_tests.lua) are constructed. Round 3 (516c6a58) was then placed beside the kerb in trial t118, 0.68
-- s after the get-off and 0.08 m from the target.
-- Round 4 (804b3609): a rider over the band is not on level ground. At round 3 a look whose ray found the ground under
-- the rider outside 0.90 to 1.00 m could not say, and the Return asked with Y. Two trials show that Y failing and none
-- shows it working: in t119 (a kerb's very edge, 1.150 m) the game answered it by keeping the rider on foot, and the
-- look from where it left them placed them 7.9 s after the get-off; in t126 (BmxBeta_20261116_t126, its fourth Return,
-- 1.014 m; its ReSkate.log) the look at 14:14:55.431 pressed Y, the Y ended in a fall at 14:14:56.917
-- (gear=done/failed/fall_observed, fall_state=300), a second Y 18 s later with no look before it ended at the settle's
-- deadline at 14:15:21.317, and at 14:16:01.761, 66 s after the get-off, the Entry read entry=skateboard, which it sets
-- only when it reads the rider on the board (state 100): the board came by the game's own doing. The rider was read on
-- foot at 14:16:41.945, after the pad script's next presses. The fault there is the fall and the 66 seconds. So a look
-- that reads more than over_max_m presses no Y and searches; after any failed Y (whatever the switch's reason), once
-- the rider stands on foot again, a look is made from where they stand in place of the next Y, unless the last look
-- from that spot said level or found no place, or that request's own look (stand_watch) was made from there. A look
-- that reads under over_min_m still cannot say and asks with Y: the ground found would be above the feet, and no
-- trial has read one.
-- t126's place, measured: trial t139 (BmxBeta_20261116_t139, its TRIAL_PLACE SCAN lines) teleported a rider on foot to
-- 549.461,200.338,1042.317 heading 1.881 and cast rays round them from an idle mod. The rider read 1.014 m over the
-- ground under them, as t126's Return did, so the reading belongs to the place. The rider stands on a surface about
-- 0.064 m over the ground under their root (the rings ahead read +0.054 to +0.080); concrete barriers ahead and to
-- one side (tops 0.76 to 0.88 m up; level lines 0.30 m up from the rider's centre hit their faces 0.45 to 0.83 m away);
-- a parked truck beyond them (its side 1.28 to 1.39 m away at 0.90 and 1.50 m up, its top 2.04 to 2.24 m up); at
-- 135 deg still the pavement (+0.074 at 1.05 m, +0.079 at 1.65 m); and from 157.5 to 315 deg a road within 0.018 m
-- of the ground under the root out to 2.20 m (the t133 screenshot chop-twice-02-009s.png shows its lane markings).
-- Its level lines from the rider's centre found nothing
-- nearer than 0.45 m in 16 directions at 0.30, 0.90 and 1.50 m up, so the rays did not see whatever the rider carried;
-- t101 showed they do not see the rider, and five looks that matched the geometry without the parked bike show they do
-- not see the bike. In t138 a pavement sloping about 1.7 deg read 0.950 m: a slope does not take the reading out of
-- the band; an edge under the root does.
-- Round 5, after a review of round 4 found a rider placed through a gap in a barrier row, from the pavement into the
-- road, and past a thin fence within 0.45 m of them (the review's worlds, now in Test/two_cycle_entry_tests.lua): a
-- place is one the rider could have reached themself in a straight line, their own level first. (a) The way's lines
-- start at the rider's own centre, so a fence, a railing, a barrier's face, a post, a wall or a vehicle however near
-- them refuses every place behind it; the rider, the parked bike and what the rider carries are not seen (above). (b)
-- They are a body's width: at every height in paths, on the line and at each offset in sides across it. (c) The ground
-- on the way, sampled every cross_step_m from where the rider stands, steps no more than cross_m between neighbours.
-- (d) Over the band the rider stands at about their reported height less root_m (s), and places level with that come
-- first, nearest ring first, then places level with the ground under the root (g); each place is taken at the level
-- its ground is nearer, within level_m, so at t139 the pavement (s+-0.016) is their own level and the road behind
-- (g+-0.018 from 157.5 deg round, 0.046 m and more from s) is not, though it is within level_m of s. In the band s and
-- g are one level, and the order is round 3's. (e) Each tick casts 45 rays at most (look_step). The target is round
-- 3's in the band (the rider's own height over the place's ground) and round 4's over it (the place's ground and
-- root_m: at t119's kerb edge the reported y is 0.196 m over the road).
-- Round 5 in the game (BmxBeta_20261116_t140 to t145, on 91581423): beside t101's kerb (t140, t143, t144) the rider
-- was placed at t101's place ahead, read done and on the board 0.080 m from it 0.50 s after the send; at the kerb's
-- very edge (t141, 1.150 m) on the pavement 1.05 m away at +135 deg, 0.40 s after the send. At t126's spot (t142,
-- t145: 549.493,200.338,1042.332, 1.014 m) the seven places on the pavement were refused and the road 1.05 m away at
-- -45 deg was taken; 0.57 s later the rider read on the board there (state 100) and 0.07 s after that state 402, the
-- game's stall: the t142 screenshot chop-kerb-10-029s.png shows the board across the lip of a low kerb, tail up on
-- it, under the game's "BS Nose Blunt Stall", and the Return waited on (in t145 to the trial's end, 37 s, through A
-- and the left stick). Trial t146 then cast a grid of rays down at that place (TRIAL_PLACE GRID, in its heading's
-- frame): a lip 0.058 to 0.063 m high runs slantwise through it, on the board's own line 0.45 m ahead of its centre,
-- and the ring's points at 0.60 m (within level_m of the place) passed it; everywhere off the lip the grid departs
-- from a plane by 0.001 m.
-- Round 6, so a place is flat under the whole board: after the place's own rays a third tick casts board_along x
-- board_across rays down (35, stand_board) in the frame of the heading the rider is placed with, over 0.84 m along
-- it (a board about 0.8 m long) and 0.56 m across it (a rider about 0.5 m wide), 0.14 m apart, so a lip or a step
-- anywhere under them lies between two neighbouring rays and a thing 0.20 m across or wider meets a ray (t146's
-- grid, 0.15 m apart, found the lip). A narrower low thing can stand between four rays and is not seen: a post or
-- kerb stone up to 0.12 m wide, a round thing up to 0.198 m across, under 0.55 m tall and off the way's lines
-- (round 6's safety review, in constructed worlds; not tried in the game). The
-- ground there must be one plane: each step between neighbouring samples, along and across, is within flat_m of the
-- middle (median) step that way, the ground's own slope. A plane of any slope passes this; the slope a place may
-- have is still the ring's, 0.08 m in 0.60 m (7.6 deg), as before, and a board placed on a slope may roll, as on
-- loop5's grade, which the Return's wait allows. flat_m=0.03: half the lowest lip t146 measured (0.058 m), and 30
-- times the steps of ordinary ground off its slope (0.001 m at most in t146's grids, off the lip). Searches are now at most 1+3*8
-- ticks in the band and 1+3*16 over it. In a world the tests build from t146's grids and t139's scan at t142's rest
-- spot, 91581423 takes the road at -45 deg; this refuses it for the lip and takes the road 1.05 m away at -90 deg,
-- where both grids read within 0.007 m.
-- root_m: t101's on-foot reading over the ground, 0.950 m at three places; the SDK passes the y on to the game's
-- teleport manager, which does its own ground checks (local_placements_runtime.cpp update_position_teleport), and in
-- t101 a y 5.4 cm low read 199.894 after the teleport and the board's own 1.029 m was taken on arrival.
-- far_m=reach_m+ring_m: the second ring's places have their rings just clear of the first ring's centres, for
-- something beside a place 1.05 m away (a bollard, a bin) that is not across the way to the place behind it.
-- cross_m: the highest step taken between neighbouring samples on the way, t101's kerb (0.196 to 0.200 m) and 0.05 m,
-- round 4's own_m; a barrier's top (0.76 m and more at t139), a wall's foot or a hole is more. cross_step_m: a barrier's
-- foot 0.15 m deep or more is sampled; anything thinner and over 0.30 m tall is crossed by the lines.
-- sides: a body 0.50 m wide, lines at 0.125 m steps across it. A rider on a board stands across the deck with their
-- feet along it: ReSkate's own board placement takes 0.48 m of the deck (placement_adapters.h board_ray_offsets,
-- +-0.24 m), and a rider on foot is about that across the shoulders; nothing in the game has measured it. So an opening
-- the way runs through must be 0.50 m wide about the line (nothing within 0.25 m of it either side at those heights),
-- which a rider walking or rolling there passes, and anything 0.125 m across or more inside that width is hit wherever
-- it stands; a thinner post between two lines is not seen, and does not close a way. The game's proxy for other
-- players is a capsule of radius 0.5 m (remote_collision.h proxy_radius), wider than a rider: it would refuse a 0.8 m
-- opening a rider walks through.
-- A look is made only while no request is under way, or by stand_watch while one settles, never both in a tick.
-- ring_m: sees a face 0.375 m away (t88's failing spots) with 0.22 m to spare, and leaves the 0.70 m that worked 0.10 m
-- clear. level_m: the road and the kerb's top differ by 0.200 m (t101's rays); 0.08 m keeps a step of that size out of
-- level ground, and t101's start spot, a slight grade, read within 0.018 m round the rider. step_m: higher than a kerb a
-- rider steps onto is not taken for ground (a car, a bench, a wall), and the look then cannot say. top_m: the rays down
-- start 2 m over the rider's ground, over a rider's height, so a roof or a car lower than that is hit; depth_m: no
-- ground within 0.5 m under the rider's ground is a drop. under_up_m and under_down_m: the ray under the rider runs from
-- 0.30 m over the reported height (t101's ray from there found the ground) to 1.50 m under it, past over_max_m with
-- 0.50 m to spare, so a ground further down is logged with its height rather than as none. over_min_m and over_max_m:
-- t101 read 0.950 m on foot at three places to the millimetre, and the rider the game glided onto the kerb's top in t99
-- and t100 read 199.887 to 199.898, 0.943 to 0.954 m over t101's 198.944 there. 0.05 m either side takes those and
-- float32 rounding, and takes neither the board's 1.029 m nor a ray that found something 5 cm or more off the ground the
-- rider stands on (a grate, a ledge under them, a hole): then the look cannot say, and the Return asks with Y as before.
-- reach_m: the distance t101's places were cast at, 0.45 m past ring_m, so a place's ring does not reach the rider.
-- paths: the way's lines from the rider's centre to the place every 0.25 m from 0.30 m over the lower of where the
-- rider stands and the place's ground (over a kerb) to 1.80 m (a rider's height), so a rail 0.25 m tall or more
-- between them is crossed (round 3's review's rail 0.45 to 0.70 m high).
-- spokes: two rings of rays level out from the place's centre to ring_m, at 1.0 m and 0.55 m over the place's ground,
-- the second turned half a step, 24 directions 15 deg apart, so a post 4 cm thick standing through both is hit wherever
-- it stands within 0.15 m of the centre (0.15 m * sin 7.5 deg is under its 2 cm half-width); further out the gap
-- between neighbouring spokes grows to 0.16 m at the ring, and anything under 0.55 m tall between the ring's points is
-- not seen. up_m: the ray up from a place starts 0.30 m over its ground.
-- Rays a tick (look_step): 21 at most on a look's first tick, then 41 or 45 for a place's way, 37 for the place and
-- 35 for the ground under the board, under the SDK's 64 (64 with parked_bike.lua's 19 on the same tick). The board's
-- 35 do not fit beside the place's 37, so they take a tick of their own.
-- queue_ms: a pending flag read false this long after the send, and never read true, counts as the game done with
-- the teleport: 600 ms, a margin over the play runtime's 500 ms sender (a request still waiting reads pending on
-- both runtimes, so it is not the margin that keeps a late teleport out); the merged runtime sends a plugin's
-- teleport on the same tick (t567/t580/t581, 2026-11-23). wait_ms
-- bounds the whole wait for the teleport; settle_ms and settle_samples are the rider read the same way (on the board,
-- held in a stall on it, or standing on foot) for that long before the Return goes on; a stall read so long ends the
-- Return on the skateboard (return_step). looks: the most looks a Return makes. move_m and turn_rad:
-- a rider who moves or turns more than this since a look is not placed from it. still_ms, still_samples and still_mps,
-- with move_m: a rider on the board at a kerb or ledge after the Return's Y, read so for still_ms, is told so on the HUD,
-- and one held there no faster than still_mps within move_m, over still_samples reads, is told to press Y (t915, t930:
-- the slide reached 7 m/s, the hold read 0.01 to 0.035 m/s). They change only words. Of these numbers the game has shown
-- only what t101 measured above; ring_m, the eight places and reach_m are the ones its rays were cast at.
local PENDING_UNSEEN_MS=600
local STAND=table.freeze({ring_m=.60,rays=12,level_m=.08,step_m=.45,top_m=2.0,depth_m=.5,reach_m=1.05,
    under_up_m=.30,under_down_m=1.50,over_min_m=.90,over_max_m=1.00,root_m=.950,far_m=1.65,
    cross_m=.25,cross_step_m=.15,sides=table.freeze({0,.125,-.125,.25,-.25}),
    move_m=.05,turn_rad=math.rad(5),queue_ms=PENDING_UNSEEN_MS,wait_ms=6000,settle_ms=250,settle_samples=3,
    gap_ms=250,looks=8,still_ms=1000,still_samples=10,still_mps=.10,
    directions=table.freeze({0,45,-45,90,-90,135,-135,180}),paths=table.freeze({.30,.55,.80,1.05,1.30,1.55,1.80}),
    spokes=table.freeze({table.freeze({1.0,0}),table.freeze({.55,15})}),up_m=.30,
    board_along=table.freeze({-.42,-.28,-.14,0,.14,.28,.42}),board_across=table.freeze({-.28,-.14,0,.14,.28}),flat_m=.03})
-- The unit direction deg degrees round from heading (the SDK's atan2 of the facing's x and z), as the Mount's survey turns.
local function stand_dir(heading,deg)
    local a=math.rad(deg)
    local fx,fz,lx,lz=math.sin(heading),math.cos(heading),math.cos(heading),-math.sin(heading)
    return math.cos(a)*fx+math.sin(a)*lx,math.cos(a)*fz+math.sin(a)*lz
end
-- One vertical ray's plain answer: the y of what it hit on its own line, "clear", or nil (no answer, or one off the ray).
local function stand_hit(raw,from,to)
    if type(raw)~="table" or getmetatable(raw)~=nil then return nil end
    if raw.status=="clear" then return "clear" end
    local p=raw.position
    if raw.status~="hit" or typeof(p)~="vector" or not finite(p.x) or not finite(p.y) or not finite(p.z)
        or math.abs(p.x-from.x)>.025 or math.abs(p.z-from.z)>.025 or p.y>from.y+.001 or p.y<to.y-.001 then return nil end
    return p.y
end
-- One vertical ray's answer against the ground g under the rider: "level" (with the ground's y), "step" (raised
-- ground), "drop" (lower, or none within depth_m), "high" (something over step_m, not ground) or "unknown".
local function stand_class(raw,from,to,g)
    local y=stand_hit(raw,from,to)
    if y==nil then return "unknown" end
    if y=="clear" then return "drop" end
    local d=y-g
    if math.abs(d)<=STAND.level_m then return "level",y end
    if d<0 then return "drop" end
    if d<=STAND.step_m then return "step" end
    return "high"
end
-- Whether r has moved or turned since o, or is not read standing (nil).
local function stand_moved(r,o)
    if not r then return true end
    local turn=(r.heading-o.heading+math.pi)%(2*math.pi)-math.pi
    return (r.x-o.x)^2+(r.z-o.z)^2>STAND.move_m^2 or math.abs(r.y-o.y)>STAND.move_m or math.abs(turn)>STAND.turn_rad
end
function Entry.new(R,Runtime,Survey,options)
    assert(type(R)=="table" and type(Runtime)=="table" and type(Survey)=="table","entry dependencies required")
    local slot=type(options)=="table" and options.slot or 0
    assert(finite(slot) and slot%1==0 and slot>=0 and slot<=3,"controller slot required")
    local two_cycle=type(options)=="table" and options.experimental_two_cycle==true
    local auto_return=type(options)=="table" and options.auto_return==true
    local auto_recover=type(options)~="table" or options.auto_recover~=false
    local parked_bike=type(options)=="table" and options.parked_bike or nil
    local session_renewable=type(options)=="table" and options.session_renewable==true
    -- The one storage key a load keeps, main.lua's bike mode switch: fresh_namespace clears every other key, and the
    -- first ride's proof (preflight_clear) accepts it as the only one. Core and the equipment owner never write it.
    local settings_key=type(options)=="table" and type(options.settings_key)=="string" and #options.settings_key<=64
        and string.match(options.settings_key,"^[%w_]+$") and options.settings_key or nil
    -- main.lua's tick cost (tick_cost.lua): told this Entry's phase as each step begins, its lifecycle changes, and the
    -- survey's read of the rider; Spawn tells it its rider checks. Without it nothing here changes.
    local timing=type(options)=="table" and type(options.tick_cost)=="table" and options.tick_cost or nil
    local ride_settings=type(options)=="table" and plain(options.ride_settings) and options.ride_settings or nil
    local made=call(two_cycle and Runtime.new_experimental_two_cycle or Runtime.new,R,{qualification_only=true,
        session_renewable=session_renewable,parked_bike=parked_bike,tick_cost=timing,ride_settings=ride_settings})
    assert(made[1] and made.n==2 and type(made[2])=="table","one inert lifecycle owner required")
    local owner=made[2] -- Constructed exactly once; never replaced or rearmed here.
    local admitted=type(options)=="table" and options.admitted==true
    local direct_policy=call(owner.observed_onfoot_policy,owner)
    local direct_onfoot=admitted and session_renewable and direct_policy[1] and direct_policy.n==2
        and direct_policy[2]=="observed_onfoot_v1"
    local capability=call(owner.playable_grade_policy,owner)
    local gentle_grade=admitted and session_renewable and capability[1] and capability.n==2
        and capability[2]==Survey.PLAYABLE_GRADE_POLICY and type(Survey.playable_survey_judge)=="function"
        and type(Survey.playable_survey_plane)=="function" and type(Survey.playable_survey_on_plane)=="function"
    -- A closed/non-session caller keeps the old survey, rather than inheriting the new packet shape.
    if not gentle_grade and type(Survey.legacy_v2)=="table" then Survey=Survey.legacy_v2 end
    local long_platform=gentle_grade and Survey.PLAYABLE_SURFACE_POLICY=="long_platform_support_v3"
    local function judge(...)
        if gentle_grade then return Survey.playable_survey_judge(...) end
        return Survey.survey_judge(...)
    end
    local phase,detail="idle",admitted and "Choose Mount where you want to ride." or "This experimental source build is closed."
    local used,mount_issued,return_pending,stock_attempted=false,false,false,false
    local attempts_used=0
    local STOCK_RETRIES,STOCK_RETRY_MS,NOTICE_MS,RETURN_LIMIT_MS=4,500,4000,45000
    -- A rider the game has not stood up yet spends none of RETURN_LIMIT_MS: after a crash the game kept riders down
    -- for 17 s, 24 s and over 45 s in the trials. This much longer cap still ends a Return that never finishes.
    local RETURN_HARD_MS=180000
    -- Time a Return has spent where the game could take the switch, and the previous tick's clock and answer.
    local return_used,return_seen,return_open=0,nil,false
    -- All of that time, the rider down or not, for the hard cap. Whether the rider was down as of the last tick, from
    -- that tick's own read of the rider: a state the switch cannot act on, ragdolled or in the air. Core's refusal of
    -- the switch is not used for it. Core gives the same refusal for a level change, and no switch is asked for while a
    -- control is held, so its last answer can be stale for a rider who has stood up since.
    local return_total,return_down=0,false
    -- An unswitchable state pauses the Return's ordinary timeout, but a grind,
    -- airtime or unreadable sample is not evidence that the rider must get up.
    local return_get_up=false
    -- The rider read held in a stall (state() fourth answer) on each Return tick since first, last and n reads, with no
    -- gap over STAND.gap_ms; nil when the last read was not one.
    local return_stall=nil
    -- Whether the game has the rider ragdolled while Entry waits on the player outside a Return (DOWN_WAITS), read at
    -- most every 250 ms in step(). help_line runs every frame and reads nothing itself.
    -- A Mount that waits to prepare, survey or ask for the bike is in it too, on any ride, not only a launch's first:
    -- the rider has to be standing for the bike to be asked for (on a first ride a rider who is down is given back
    -- then, given_back), so getting up is what that rider has to do next.
    local DOWN_WAITS={blocked=true,spent=true,fallen=true,stopped=true,preflight_refused=true,
        preparing=true,surveying=true,awaiting_mount=true}
    local rider_down,down_read_at=false,nil
    local notice,notice_until,last_clock=nil,0,nil
    local mount_charged,last_stop,logged_phase,logged_line=false,nil,nil,nil
    local logged_help_phase,logged_help_text=nil,nil
    -- What this Mount's stop has told the rider, so a stop is told once and not every tick it stays latched. Each
    -- accepted Mount clears it: the same refusal twice in a row is two refusals, and each is told.
    local stop_told=nil
    -- The frame clock: how long the game's frames are, and how much of each the mod's own tick took, so a ride's end
    -- line can say whether the frame it ended on was long and whether the mod made it long. The SDK's input lease trusts
    -- its "no menu is open" reading for lease::maximum_age_ms, 100 ms, after its last client tick (Engine/Game/Input/
    -- input_lease.h, Extension/Input/native_input_source.cpp native_menu_closed): in game trial t23 (2026-11-14) a 100 ms
    -- stall in the plugin's tick ended all three rides 12 ms later with the lease revoked/menu_open, and 40 and 70 ms
    -- stalls did not. The clock is reskate.time.now, the SDK's steady_clock in milliseconds as a double (Extension/
    -- Plugins/plugin_runtime.cpp now_ms), the clock Core and the plugin limits use. at[i] is when the Entry's step of
    -- tick i began, which main.lua calls first in its tick, and spent[i] how long from there to main.lua's tick_done at
    -- the end of the same tick: the mod's own time in that tick. A ring of 256 ticks, made once, so a riding tick grows no
    -- table, builds no string and logs nothing: it reads the clock twice and stores two numbers. 256 ticks is a whole
    -- second at up to 255 frames a second; past that the window is the last 255 ticks, and the line says how many.
    local frame={n=256,i=0,open=false,gap=nil,at=table.create(256,-1),spent=table.create(256,-1)}
    function frame.now()
        local now=R.time and R.time.now
        if type(now)~="function" then return nil end
        local ok,v=pcall(now)
        return ok and finite(v) and v>=0 and v or nil
    end
    function frame.mark()
        local now=frame.now()
        frame.open=false
        if not now then frame.gap=nil;return end
        local last=frame.i>0 and frame.at[frame.i] or -1
        frame.i=frame.i%frame.n+1
        frame.at[frame.i],frame.spent[frame.i]=now,-1
        frame.gap=last>=0 and now>=last and now-last or nil
        frame.open=true
    end
    function frame.done()
        if not frame.open then return end
        frame.open=false
        local now=frame.now()
        local at=frame.at[frame.i]
        if now and now>=at then frame.spent[frame.i]=now-at end
    end
    -- For the end line only: this tick's gap (from the start of the last tick's step to the start of this one), and over
    -- the ticks that began in the second up to this one the longest gap and the longest of the mod's own ticks. This
    -- tick's own time is not known yet, so the mod's longest is of the ticks before it.
    function frame.line()
        if frame.i==0 then return "frame unmeasured" end
        local newest=frame.at[frame.i]
        local longest_gap,longest_tick,ticks=-1,-1,0
        local i=frame.i
        for _=1,frame.n-1 do
            local before=i==1 and frame.n or i-1
            local t,p=frame.at[i],frame.at[before]
            if t<0 or newest-t>1000 then break end
            ticks+=1
            if p>=0 and t>=p and t-p>longest_gap then longest_gap=t-p end
            if frame.spent[i]>longest_tick then longest_tick=frame.spent[i] end
            i=before
        end
        local function ms(v) return v>=0 and string.format("%.1f ms",v) or "unmeasured" end
        return string.format("frame gap=%s; last 1 s: longest gap %s, longest mod tick %s, %d ticks",
            ms(frame.gap or -1),ms(longest_gap),ms(longest_tick),ticks)
    end
    -- Whether a ride's end is the game's long frame, for what the rider is told. All of these hold:
    -- - the tick the end was seen on came 90 ms or more after the one before. The lease's permit runs 100 ms on the
    --   SDK's tick clock, which this reads a little later each tick, so 90 leaves room for the difference.
    -- - the facts Core read last (status().readiness) had the game focused, in play, and no game menu or ReSkate
    --   interface open: a real menu is not a hitch even when opening it took a long frame. For a lease loss those facts
    --   are this tick's, read before the Source's step; for the stalled tick below they are the tick's before.
    -- - and either the Source stopped itself on a lease the SDK ended for a reason a stalled frame gives (Core's
    --   SOURCE_STOP prefix): menu_open (the permit lapsed), client_not_ready (no client tick for lease::lifetime_ms,
    --   250 ms), deadline (no renewal for 250 ms) or source_stale (no fresh pad report for 100 ms); or Core stopped on
    --   a tick longer than its own 250 ms (bike_runtime_core.lua MAX_TICK_MS).
    -- A lost pad (source_unavailable, source_changed), lost focus, a context change and the rest are never a hitch.
    frame.hitch_ms=90
    frame.hitch_reasons=table.freeze({menu_open=true,client_not_ready=true,deadline=true,source_stale=true})
    function frame.hitch(s)
        if not frame.gap or frame.gap<frame.hitch_ms or not plain(s) then return false end
        local ready=plain(s.readiness) and s.readiness or {}
        if ready.focused~=true or ready.gameplay~=true or ready.interface_closed~=true or ready.game_menu_closed~=true then
            return false
        end
        if s.stop_reason=="invalid, stalled or reversed wall tick" then return true end
        local source=plain(s.source) and s.source or {}
        local lease=plain(source.lease_state) and source.lease_state or {}
        return (lease.status=="revoked" or lease.status=="expired") and frame.hitch_reasons[lease.reason]==true
            and type(s.stop_reason)=="string" and string.sub(s.stop_reason,1,27)=="input source began cleanup "
    end
    local function trace(line) call(R.log,"[BMX] "..line) end
    -- Shown without reading the clock. A reason given with it is what the log keeps: the lifecycle's own words,
    -- which say why to someone reading the log but nothing a rider can act on, so the rider is told the message.
    -- The time it is shown from is the later of the Entry's last clock read and the frame clock's read at the start of
    -- this tick (frame.mark), which has no side effect. The Entry reads its own clock only in some phases and, through
    -- help_line, only while a notice is up, so through a ride last_clock stays at the Mount's last read: with it alone a
    -- ride's end notice on a ride over 4 s long was already out of date when it was set, and the HUD showed the phase's
    -- own line in its place (found in the chain tests of this change, Test/remount_routes_tests.lua; not seen in game).
    local function announce(message,reason)
        if reason then trace(reason);trace("told: "..message) else trace(message) end
        local from=last_clock or 0
        if frame.open and frame.at[frame.i]>from then from=frame.at[frame.i] end
        notice,notice_until=text(message,""),from+NOTICE_MS
    end
    -- What the rider is told to press, for the controls main.lua's bike mode picks (set_controls). In bike mode Y gets
    -- on the bike from the board or on foot (y_button.lua), so these lines name only Y, though LB + A still works.
    -- ride_stopped is what a ride that ended by itself tells the rider: any end other than a fall is the same to them,
    -- the bike stopped and they can ride again once back on the board. With auto_return the ride's end starts a Return
    -- on the same tick, and a Mount is refused until that reaches the board, so the notice says where the rider is
    -- going instead (RIDE_RETURNING), as a fall with no mount left does. moved is a first ride's survey that the rider
    -- moved away from before the bike was asked for, unrested a Mount the capture watchdog stopped while the pad
    -- was away from rest, and ground a survey whose closing check read the ground off its floor (floor_changed).
    -- get_up and not_standing answer a Mount that Core refuses only for how the rider is at the press (RIDER_NOT_READY below): get_up for a rider the game has down, in the words of the
    -- HUD's own "Press A to get up.", and not_standing for one in the air or with the game not in front or in play.
    -- "Down" there is the game's ragdoll flag, which is wider than knocked down (ragdolled below, t17): a rider
    -- hanging from a ledge reads the same, and get_up's words still fit, as A is what stands them up there too.
    -- menu_wait, prep_online and prep_late answer a first ride's preparation that ran out of time (prep_timed_out):
    -- menu_wait when its last tick found the game not in plain play (a game menu, the hub, another window, or a loading
    -- screen, which the SDK also reads as not in play: throwdown_menu.cpp, !loading && !in_menu), prep_online when the
    -- SDK's last answer was PREP_PHASE, prep_late when the SDK's prepare had not answered ready. PREP_PHASE names
    -- multiplayer, but the SDK gives it whenever owned_bodies.cpp eligible() is false (read in the source, not seen in
    -- the game): in a multiplayer session or while joining a lobby, and also when its tick's ready flag is false
    -- (client_tick.cpp: a level request loading, debug_busy being the same read, or the named context not ready), when
    -- that tick is 250 ms or more old, on another thread, or when the multiplayer model cannot be read. So prep_online
    -- says the game was not ready and asks the rider to leave a session only if they are in one, then try again. stale
    -- answers a first ride's passing survey that grew too old while the Mount waited to ask for the bike.
    local WORDS={
        lb_a={ride_stopped="The ride stopped. Hold LB and press A to ride again.",
            step_off="Step off your skateboard with Y, then hold LB and press A.",
            moved="Stand still while the bike gets ready. Hold LB and press A again.",
            unrested="Let go of the controls while the bike gets ready. Hold LB and press A again.",
            ground="The ground here won't do for the bike. Move to open ground, then hold LB and press A.",
            off_board="Press Y for your skateboard, then hold LB and press A.",
            board="Get on your skateboard, then hold LB and press A.",
            ride_again="Hold LB and press A to ride again.",
            let_go="Let go of every control for a moment, then hold LB and press A.",
            close_menus="Close menus and let go of the controls, then hold LB and press A.",
            controller="Check the controller is connected and let go of the controls, then hold LB and press A.",
            get_up="Press A to get up, then hold LB and press A.",
            not_standing="Stand still on the ground with menus closed, then hold LB and press A.",
            menu_wait="The bike can't get ready while a menu or loading screen is up or the game is in the background. Close menus, then hold LB and press A.",
            prep_late="The bike wasn't ready in time. Hold LB and press A to try again.",
            prep_online="The game wasn't ready for the bike. Leave any online session, wait, then hold LB and press A.",
            stale="The bike waited too long. Close menus and let go of the controls, then hold LB and press A.",
            -- The fifth request's stop where the last look found a step beside the rider and nowhere to place them
            -- (stock_stop): Y on foot is the game's own there, and brings the board. 88 characters.
            no_board="The game wouldn't give the board here. Walk to open ground, then press Y for your board.",
            -- The fifth request's stop where the SDK refused the Return's Y because the controller was not there
            -- (stock_stop, stand.pad_lost): t662, t781, t848 and t885. With bike mode off, Y on foot is the game's own
            -- and brings the board. "Check" rather than "reconnect": the SDK refuses so too when the game's last read
            -- of a connected controller is over 100 ms old, as the words.controller line hedges. 63 characters.
            return_pad="Check the controller is connected, then press Y for your board.",
            help={fallen="The ride ended. Hold LB and press A to ride again.",
                preflight_refused="No room here or too steep: move, then hold LB and press A.",
                blocked="That didn't finish. Get on your skateboard, then hold LB and press A.",
                spent="That didn't finish. Get on your skateboard, then hold LB and press A."}},
        y={ride_stopped="The ride stopped. Press Y to ride again.",
            step_off="Press Y to get on the bike.",
            moved="Stand still while the bike gets ready. Press Y again.",
            unrested="Let go of the controls while the bike gets ready. Press Y again.",
            ground="The ground here won't do for the bike. Move to open ground, then press Y.",
            off_board="Press Y to ride again.",
            board="Press Y to ride again.",
            ride_again="Press Y to ride again.",
            let_go="Let go of every control for a moment, then press Y.",
            close_menus="Close menus and let go of the controls, then press Y.",
            controller="Check the controller is connected and let go of the controls, then press Y.",
            get_up="Press A to get up, then press Y.",
            not_standing="Stand still on the ground with menus closed, then press Y.",
            menu_wait="The bike can't get ready while a menu or loading screen is up or the game is in the background. Close menus, then press Y.",
            prep_late="The bike wasn't ready in time. Press Y to try again.",
            prep_online="The game wasn't ready for the bike. Leave any online session, wait, then press Y.",
            stale="The bike waited too long. Close menus and let go of the controls, then press Y.",
            -- In bike mode a Y from the stopped Return asks for the bike again (mount_gate reopens it, y_button.lua).
            -- 81 characters.
            no_board="The game wouldn't give the board here. Walk to open ground, then press Y to ride.",
            -- The same stop with the controller not there (stand.pad_lost; t662, t781, t848, t885): in bike mode a Y
            -- after it asks for the bike again, as for no_board, and the words are hedged as above. 56 characters.
            return_pad="Check the controller is connected, then press Y to ride.",
            -- In bike mode a second Y is the likely mistake. y_button.lua keeps Y from the game while a Mount waits with
            -- nothing asked of the game's input, but it cannot while the step-off's own Y or the mount is under way,
            -- and a Y the game sees then steps the rider off or brings out the board and ends the attempt. So these
            -- two lines say not to press it.
            help={fallen="The ride ended. Press Y to ride again.",
                preflight_refused="No room here or too steep: move, then press Y.",
                blocked="That didn't finish. Press Y to ride again.",
                spent="That didn't finish. Press Y to ride again.",
                stepping_off="Stepping off the board for the bike: stand still and don't press Y.",
                mounting="Getting on the bike: let go of the controls and don't press Y.",
                -- A remount's step-off that reads the rider standing on foot, for the second before help_line asks
                -- them for Y: stepping_off is said only to a rider on the board.
                remount_on_foot="Getting back on the bike."}}}
    if direct_onfoot then
        WORDS.lb_a.help.blocked="That didn't finish. Hold LB and press A to ride again."
        WORDS.lb_a.help.spent=WORDS.lb_a.help.blocked
    end
    -- A ride the game's own long frame ended (frame_hitch below): the rider did nothing wrong, and the truth is that the
    -- game hitched. 73 and 60 characters, and 67 for the automatic Return's line.
    WORDS.lb_a.hitched="The game hitched and the ride stopped. Hold LB and press A to ride again."
    WORDS.y.hitched="The game hitched and the ride stopped. Press Y to ride again."
    -- A step-off ReSkate refused as busy, twice or with no ask-again in time (step_busy below): no Y went out and the
    -- rider is where they were. 71 and 59 characters.
    WORDS.lb_a.game_busy="The game was busy, so the bike didn't start. Hold LB and press A again."
    WORDS.y.game_busy="The game was busy, so the bike didn't start. Press Y again."
    local words=WORDS.lb_a
    local RIDE_RETURNING="The ride stopped. Going back to the skateboard."
    local HITCH_RETURNING="The game hitched and the ride stopped. Going back to the skateboard."
    -- A Mount whose Spawn stopped because the rider moved after the survey (moved_before_bike). 65 characters.
    local MOVED_RETURNING="You moved while the bike got ready. Going back to the skateboard."
    local stock_retries,stock_retry_at=0,nil
    -- This Return's look (STAND), made new by each Return: nothing of one Return's carries into the next. Its
    -- pad_lost (the last failed Y was refused for a missing controller) and kept (the last failed Y was kept on foot,
    -- the rider still) choose the HUD's lines in stock_stop and help_line.
    local stand=nil
    -- The lease reasons the SDK gives when the controller's reports stopped or its stream changed under the ride:
    -- unplugged, switched off, or not read by the game for a while. Here so that return_step sees it too. Of the
    -- three, only source_unavailable can come back as a Return request's refusal (request_refused:source_unavailable,
    -- t662, t781, t848, t885); source_stale and source_changed revoke a pulse already under way and reach the switch
    -- another way, and are kept in the Return's gate only as a precaution.
    local SOURCE_GONE={source_unavailable=true,source_stale=true,source_changed=true}
    local second_prepare_pending,second_terrain_pending=false,false
    -- Pad and stock state rest for 300 ms before the step-off is armed; the switch's baseline reads speed and
    -- keeps 600 ms for a moving rider. A later Mount or terrain retry on foot waits 600 ms, with no speed read here.
    -- No single-number copy ran 300 ms here; the step-off wait ran in combined launches t634-t676.
    local SECOND_QUIET_MS,SECOND_ONFOOT_QUIET_MS=300,600
    local second_admitted_at,second_quiet_at,second_quiet_last,second_quiet_samples=nil,nil,nil,0
    -- The step-off from the board asked for again by itself, once a Mount (step_off): step_retried says it was,
    -- step_retry holds when and why while it waits, and step_attempt is the switch's attempt before it was asked.
    local step_retried,step_retry,step_attempt=false,nil,nil
    -- The SDK has eight native body slots a game launch, shared by every plugin; input leases are cleared at their
    -- acknowledgement and cost nothing. An SDK that cannot reuse a parked body spends a slot on every mount, so the
    -- cap stays at eight. Spawn asks to re-activate this VM's parked bike instead, and the first create that says where
    -- its body came from (Spawn's origin) lifts the cap: the SDK's own refusal then says when no body is left. The
    -- cap is a defensive check: a ReSkate without world.physics.reuse refuses the manifest, so never loads the mod.
    local attempt_limit=two_cycle and 8 or 1
    -- Whether the SDK reports an origin: nil until a create has made a body.
    local body_reuse=nil
    -- Mounts whose create the SDK refused for a retry, or whose Spawn closed before any create (uncreated): they made
    -- no body and reserved nothing, so they spend none of the cap. attempts_used still counts them, since it also says
    -- which cycle comes next. One a Mount at most.
    local unspent,mount_refunded=0,false
    local function mount_left() return attempt_limit==nil or attempts_used-unspent<attempt_limit end
    local fallen,recover_pending,recover_wait_context=nil,false,nil
    -- The automatic remount after a crash, fall or knock-down: auto_mount is set only while Recover's own Mount runs,
    -- and second_recovering says the step-off now waiting is that Mount's. second_off_board says that step-off's last
    -- sample read the rider off the board.
    local auto_mount,second_recovering,second_off_board=false,false,false
    local second_onfoot=false
    local second_origin=nil
    -- Whether that last sample read the rider standing on foot (504, not ragdolled), who gets back on the board only
    -- with a Y, rather than one the game still has down; and since when the samples have read them standing.
    local second_off_standing,second_off_since=false,nil
    -- What the HUD says while blocked when the failure knows more than the general line does. Both are keys of words,
    -- so a line still up says the controls picked since.
    local blocked_help=nil
    -- What the HUD says while a first ride's Mount waits on where the rider is, in place of the terrain line.
    local refused_help=nil
    local surface_help=nil
    -- A hold on the game's input from elsewhere in the mod (set_input_hold): y_button.lua's, true while it keeps Y from
    -- the game. While any button is hidden the SDK refuses every input lease, capture and pulse as interference
    -- (input_capture.cpp input_pulse_available), so the two calls that hand the game's input on, the step-off's
    -- prepare_next_mount and the mount's request_mount, wait for it to end. hold_waiting: one of them is waiting for
    -- it, and for nothing else. It ends as soon as that call waits for something else as well, a menu or a new quiet.
    local input_hold,hold_waiting=nil,false
    local stopped,cancel_sent,cancelled,unloaded,ticking=false,false,false,false,false
    local generation,latest,known=0,nil,false
    -- A refused reservation may own cleanup without ever having started a ride. Show its reason after every owner
    -- is clean; a spent reservation still needs a fresh game before another mount.
    local function blocked_mount_help()
        if not known or (phase~="blocked" and phase~="spent" and phase~="stopped") or not clean(latest)
            or latest.reserve_attempted~=true or latest.publish_attempted~=false or latest.published_seen~=false then return nil end
        local receipt=latest.terminal_receipt
        if not plain(receipt) or receipt.terminal~=true or receipt.phase~="abandoned" or receipt.reason~="motion_owned" then return nil end
        return "Mounting was blocked. Stop other movement tools, then restart the game to try again."
    end
    local prep_at,prep_last,prep_calls,survey=nil,nil,0,nil
    -- A first ride's wait for a rider still moving at the Mount (rest_step), in one table because this closure is near
    -- Luau's limit of locals: from (the gate's first read, moved on across a gap), moved (the wait has begun), still_at
    -- and samples (the window at rest), last (the last read), told (its end was logged), unread (an unreadable speed
    -- was logged). Each first-ride preparation starts it empty.
    local rest={}
    -- Whether the last tick that read the game for a preparation or a survey found it out of plain play (environment):
    -- a game menu open, the game not in front, or not in play, as in the opening hub. help_line and prep_timed_out
    -- read it. Each preparation clears it as it starts, so its HUD line does not name a menu from the attempt before
    -- (the first review of 28d7a429 saw a later ride's preparation start with the line from one that ended in a menu).
    -- prep_why is the SDK's last not-ready answer to this preparation's prepare, which prep_timed_out reads.
    local env_waiting,prep_why=false,nil
    local object={}
    local return_plan,return_position
    -- Terrain refusals of one Mount intent: each new intent starts a new list.
    local MAX_TERRAIN_REFUSALS=8
    local terrain_refusals={}
    -- These exact fields exist in the pinned facade's pre-admission status.
    -- No Core, Source, body, Follow or equipment owner exists in this state.
    local function inert(s)
        return plain(s) and s.schema==1 and s.kind=="bike-lifecycle-v1" and s.phase=="idle"
            and s.qualification_only==true and s.mount_enabled==false and s.used==false
            and s.bike_authority==false and s.cleanup_pending==false and s.cleanup_unknown==false
            and s.stock_toggle_blocked==false and s.unloaded==false
            and plain(s.equipment) and s.equipment.phase=="idle"
            and s.equipment.retained==false and s.equipment.unloaded==false
            and plain(s.startup) and s.startup.pending==false and s.startup.loaded==0
            and s.startup.core_ready==false and s.startup.backend_ready==false
    end
    -- What to tell the rider when the SDK made no body and left nothing to clean up (bike_spawn.lua create_refusal).
    -- A level change does not help the "change_level" refusals here: rides do not carry on past one in this launch.
    local NO_BODY={restart="No bike is left this launch: restart the game to ride again.",
        change_level="The bike can't be made here: restart the game to ride again."}
    -- A retry refusal is told only as the ride stops: the chain stays clean, so the next Mount asks again.
    local NOT_READY="The bike was not ready: mount again."
    local function refusal()
        local b=known and plain(latest) and latest.spawn
        return plain(b) and b.creation_refusal or nil
    end
    local function no_body() local class=refusal();return class and NO_BODY[class] or nil end
    -- Whether this Mount's Spawn was asked for the bike and closed before any create, as the third Mount's did in the
    -- user's session of 2026-11-16 (22:20:32.507). It made no body and took no body slot, so like a retry refusal it
    -- spends none of the cap. Whether that Mount owes anything is Core's to prove (cycle_ready's uncreated).
    local function uncreated()
        local b=known and plain(latest) and latest.spawn
        return plain(b) and b.used==true and b.phase=="closed" and b.creation_attempts==0 and b.body==false
            and b.creation_refusal==nil
    end
    -- Whether Spawn stopped because the rider moved or turned from where the survey measured the ground
    -- (bike_spawn.lua grade_actor), before any create.
    local function moved_before_bike()
        local b=known and plain(latest) and latest.spawn
        return uncreated() and type(b.detail)=="string"
            and string.find(b.detail,"^Grade actor/heading/freshness changed[%w ]*: rider moved ")~=nil
    end
    -- Whether the hold is on now. Only a plain true holds, so an Entry no one set a hold on is as before.
    local function held_input()
        if input_hold==nil then return false end
        local out=call(input_hold)
        return out[1] and out[2]==true
    end
    -- Where a button kept from the game costs the Mount under way nothing (y_button.lua): the stock state the rider
    -- waits in while nothing of the game's input is live or asked for, and nothing will be without asking the hold
    -- first. A later ride waits at 100 before its step-off, or at 504 before observed-on-foot preparation;
    -- 504 while a ride prepares,
    -- surveys and waits to ask for the bike. nil everywhere else (a step-off armed, a mount asked for, a ride, a
    -- Return), and while a hand-over waits for the hold, so that it is let go. A hand-over that then waits for a menu
    -- or a new quiet names its state again (hold_waiting).
    local function hold_state()
        if hold_waiting or cancelled or unloaded or mount_issued or return_pending or stock_attempted then return nil end
        if phase=="stepping_off" then return second_prepare_pending and (second_onfoot and 504 or 100) or nil end
        if phase=="preparing" or phase=="surveying" or phase=="awaiting_mount" then return 504 end
        return nil
    end
    -- Whether the settings key holds the setting main.lua writes, read now.
    local function settings_kept()
        local stored=call(R.storage and R.storage.get,settings_key)
        return stored[1] and stored.n==2 and settings_valid(stored[2])
    end
    local function preflight_clear()
        if attempts_used>=2 and two_cycle then
            if not used or mount_issued or return_pending or stock_attempted or second_prepare_pending
                or stopped or cancel_sent or cancelled or unloaded or not known or not clean(latest)
                or not finite(second_admitted_at) then return false end
            local observed=call(owner.status,owner)
            if not observed[1] or observed.n~=2 or not clean(observed[2]) then return false end
            -- The old owner proves either its newer504 ACK or a fresh observed
            -- on-foot504 admission, with no successor request in either lane.
            -- Its ledger is legitimately nonempty; do not reuse the cold proof.
            local ready=call(owner.second_preflight_ready,owner,second_admitted_at)
            local proof=second_onfoot and ready[3]=="observed_onfoot"
                or not second_onfoot and finite(ready[3]) and ready[3]%1==0 and ready[3]>=2
            return ready[1] and ready.n==3 and ready[2]==true and proof
        end
        if attempts_used~=1 or not used or mount_issued or return_pending or stock_attempted
            or stopped or cancel_sent or cancelled or unloaded or not known or not inert(latest) then return false end
        local out=call(owner.status,owner)
        if not out[1] or out.n~=2 or not inert(out[2]) then return false end
        local keys=call(R.storage and R.storage.keys)
        if not keys[1] or keys.n~=2 or not plain(keys[2]) then return false end
        local first,name=next(keys[2])
        if first==nil then return true end
        -- Only the rider's settings can survive a restart. No ride writes them.
        -- Any other key, or a second one beside it, still refuses.
        if type(first)=="string" then name=first end
        if settings_key==nil or name~=settings_key or next(keys[2],first)~=nil then return false end
        return settings_kept()
    end
    local function stop_once(why,cancel)
        if cancel then if cancel_sent then return end;cancel_sent=true
        else if stopped then return end;stopped=true end
        local out=call(owner.request_stop,owner,why)
        if not out[1] or out[2]~=true then detail="Stop requested; cleanup status must remain visible." end
    end
    local function fail(why)
        phase,detail="blocked",text(why,"Operation failed; no retry in this session.")
        blocked_help=nil
        return_pending=false;second_prepare_pending=false;second_terrain_pending=false;recover_pending=false;generation+=1
        -- A preparation that never asked for a bike used none of the launch's mounts.
        if mount_charged and not mount_issued then attempts_used-=1 end
        mount_charged=false
        -- The log keeps why. The rider is shown the blocked help line, which says what to do next, and a notice still
        -- up from before, such as a ride's end, is cleared so that it cannot hide that line.
        trace("Stopped: "..detail)
        notice=nil
        -- A later equipment transaction has independent authority from the ride stop.
        stop_once("experimental entry: "..detail,stock_attempted)
    end
    local function clock()
        local out=call(R.time and R.time.now)
        local now=out[2]
        if not out[1] or out.n~=2 or not finite(now) or now<0 or last_clock and now<last_clock then
            fail("Clock unavailable or reversed; attempt ended.");return nil
        end
        last_clock=now;return now
    end
    -- A Mount that cannot start says why on the HUD for a few seconds, rather than doing nothing. The log says it
    -- too, so a report that Mount did nothing can be read from it.
    local function tell(message)
        trace("told: "..message)
        notice,notice_until=message,(clock() or 0)+NOTICE_MS
        return false,message
    end
    local function environment(overlay_allowed)
        local f=call(R.input and R.input.focus)
        local m=call(R.menu and R.menu.game)
        if not f[1] or f.n~=2 or not plain(f[2]) or type(f[2].focused)~="boolean"
            or type(f[2].gameplay)~="boolean" or type(f[2].interface_open)~="boolean"
            or not m[1] or m.n~=2 or not plain(m[2]) or type(m[2].open)~="boolean" then
            fail("Focus or menu readiness unavailable.");return false
        end
        return f[2].focused and f[2].gameplay and not m[2].open
            and (overlay_allowed or not f[2].interface_open)
    end
    local function actor()
        local out=call(R.skater and R.skater.get)
        local a=out[2]
        if not out[1] or out.n~=2 or not plain(a) or typeof(a.position)~="vector"
            or not finite(a.position.x) or not finite(a.position.y) or not finite(a.position.z) or not finite(a.heading) then
            fail("Rider position or heading unavailable.");return nil
        end
        return a
    end
    -- Every button up and both sticks and triggers at rest. An unreadable pad delays nothing.
    local function pad_released()
        local pad=call(R.input and R.input.gamepad)
        local p=pad[2]
        if not pad[1] or pad.n~=2 or not plain(p) or not plain(p.buttons) then return true end
        for _,name in {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"} do
            if p.buttons[name]==true then return false end
        end
        for _,name in {"left_x","left_y","right_x","right_y","left_trigger","right_trigger"} do
            if not finite(p[name]) then return true end
        end
        return p.left_x^2+p.left_y^2<=(7849/32767)^2 and p.right_x^2+p.right_y^2<=(8689/32767)^2
            and p.left_trigger<=30/255 and p.right_trigger<=30/255
    end
    -- Whether the game could take the stock switch: focused, in play, no menu open. No Y may be sent otherwise.
    -- An unreadable answer says yes, so a Return's time limit still runs when this cannot be told.
    local function switch_possible()
        local f=call(R.input and R.input.focus)
        local m=call(R.menu and R.menu.game)
        if not f[1] or f.n~=2 or not plain(f[2]) or not m[1] or m.n~=2 or not plain(m[2]) then return true end
        return not (f[2].focused==false or f[2].gameplay==false or f[2].interface_open==true or m[2].open==true)
    end
    local function state()
        local out=call(R.skater and R.skater.telemetry)
        local w=out[1] and out.n==2 and plain(out[2]) and out[2] or nil
        local watch=w and plain(w.watch) and w.watch or nil
        local get_up=w and w.skater==true and watch and watch.valid==true
            and (watch.state==300 or watch.ragdoll_known==true and watch.ragdoll==true) or false
        if not out[1] or out.n~=2 or not plain(out[2]) or not plain(out[2].watch)
            or (out[2].watch.state~=100 and out[2].watch.state~=504) then
            -- Mid grind, mid fall, mid air: the stock switch waits for a state it can act on.
            -- The fourth answer: the rider held in a stall on the board, state 402 (t142 and t145: state=402
            -- previous=100, the board lying across a kerb's lip under the game's "BS Nose Blunt Stall"), not
            -- ragdolled, not in the air, no teleport pending. Only return_step reads it.
            -- The fifth answer, the reading itself: the rider on the board at a kerb or ledge, any state 400 to 499 or
            -- 701 (402 among them) with the same guard, and a speed, a position and the state-change counter to tell a
            -- slide from a hold. In t915 and its replay t930 a Return's Y left the rider on the board at a kerb's lip,
            -- reading 403 through about 10 s of sliding 40 m down the kerb at up to 7 m/s and then a held stall (0.01
            -- to 0.035 m/s, the position constant to the millimetre, watch.changes constant), so the number alone does
            -- not tell them apart. Only return_step and the HUD read it; the Return waits on it as on any other state.
            -- 402 is the one kerb state the Return ends on by itself (the fourth answer), so it is never told to press Y.
            local guard=w~=nil and w.skater==true and watch~=nil and watch.valid==true
                and watch.ragdoll_known==true and watch.ragdoll==false and w.airborne==false and w.teleport_pending==false
            local stall=guard and watch.state==402
            local s,p=guard and watch.state,guard and w.position
            local ledge=guard and type(s)=="number" and (s>=400 and s<=499 or s==701) and finite(w.speed)
                and type(watch.changes)=="number" and typeof(p)=="vector" and finite(p.x) and finite(p.z) and w or nil
            detail="Waiting for the rider to settle.";return nil,nil,get_up,stall,ledge
        end
        -- The second answer: the game still has the rider down, ragdolled or in the air, which Core's switch refuses
        -- until it is over (bike_admission.lua upright, bike_runtime_core.lua request_stock_toggle).
        return w.watch.state,w.watch.ragdoll==true or w.airborne==true,get_up
    end
    -- Whether the game has the rider ragdolled, read now. The HUD's "Press A to get up." and what a Mount pressed by
    -- a rider who is down is told both come from this one read, so they agree.
    -- The flag is not only for a rider lying on the ground. In t17 (2026-11-14 08:38) a rider hanging from a planter
    -- ledge read state 504 with ragdoll true, under the game's own prompt "A Climb". A Mount pressed there logged
    -- "Mount cannot start: Rider is not standing ready" and was told "Press A to get up, then hold LB and press A.",
    -- and the next Mount, pressed once they stood, was accepted. A climbs, so the words held; a line written for
    -- this flag should not assume the rider is lying down.
    local function ragdolled()
        local out=call(R.skater and R.skater.telemetry)
        return out[1] and out.n==2 and plain(out[2]) and plain(out[2].watch) and out[2].watch.ragdoll==true
    end
    local function fresh_namespace()
        local out=call(R.storage and R.storage.keys)
        if not out[1] or out.n~=2 or not plain(out[2]) then
            phase,detail="blocked","Unreadable lifecycle storage; no Mount in this session."
            return false
        end
        -- Records from an earlier launch describe a ride that ended with that game. Left here they would refuse
        -- every later Mount, here and in Core's marker check. What they say goes to the log first, the one place it lasts.
        local previous=call(R.storage and R.storage.get,"bmx_bike_lifecycle_v1")
        if previous[1] and plain(previous[2]) then trace("previous launch: "..lifecycle_line(previous[2])) end
        for key,value in pairs(out[2]) do
            local name=type(key)=="string" and key or value
            -- A malformed setting is cleared so the package defaults apply.
            if settings_key==nil or name~=settings_key or not settings_kept() then
                local cleared=call(R.storage.set,name,nil)
                if not cleared[1] then
                    phase,detail="blocked","Earlier lifecycle storage could not be cleared; no Mount in this session."
                    return false
                end
            end
        end
        return true
    end
    local namespace_clear=fresh_namespace()
    -- now is the clock prep_step read just before this, after the SDK's prepare answered ready.
    local function start_survey(now)
        local version=generation
        local a=actor();if not a or generation~=version or cancelled or unloaded then return end
        -- This read of the rider is the one the survey and the grade Spawn checks against are made from.
        if timing then timing:survey_read(now) end
        local p={a.position.x,a.position.y,a.position.z}
        survey={state="running",phase="floor",p=p,heading=a.heading,next=1,ticks=0,floor={},misses=0,hits=0,unavailable=0,
            rays=Survey.survey_floor_rays(p,a.heading)}
        if long_platform then survey.closing={};survey.obstacle_ticks=0;survey.clearance_count=0 end
        phase,detail="surveying","Checking the full clear area; stay still."
    end
    local function terrain_only(verdict,displayed)
        -- Something in the way is somewhere to move away from, the same as a slope: no mount has been asked for.
        if plain(verdict) and verdict.pass==false and survey and (survey.misses~=0 or survey.hits~=0
            or survey.unavailable~=0 or verdict.blocked~=0) then return true end
        if not plain(verdict) or type(verdict.pass)~="boolean" or not survey
            or survey.misses~=0 or survey.hits~=0 or survey.unavailable~=0
            or verdict.floor_misses~=0 or verdict.floor_rays~=#survey.floor or verdict.blocked~=0
            or not plain(survey.plane) or not finite(survey.plane.residual) or survey.plane.residual<0
            or not finite(verdict.slope_deg) or verdict.slope_deg<0
            or not finite(verdict.downhill_deg) or not finite(verdict.downhill_dir_deg)
            or not finite(verdict.residual_mm) or verdict.residual_mm<0 then return false end
        if verdict.pass then return not gentle_grade and displayed~=nil and displayed>.05 end
        if gentle_grade then
            return long_platform and verdict.optional_terrain_raised==true
                or survey.plane.residual>Survey.PLAYABLE_GRADE_RESIDUAL_M
                or verdict.slope_deg>Survey.PLAYABLE_GRADE_SLOPE_DEG
                or finite(verdict.outer_residual_mm) and verdict.outer_residual_mm>Survey.SURVEY_RESIDUAL_M*1000
        end
        return survey.plane.residual>Survey.SURVEY_RESIDUAL_M
            or verdict.slope_deg>Survey.SURVEY_SLOPE_DEG
            or verdict.downhill_deg>Survey.SURVEY_DOWNHILL_DEG
            or -verdict.downhill_deg>Survey.SURVEY_UPHILL_DEG
    end
    local function terrain_refused(verdict,now,displayed,why)
        if not terrain_only(verdict,displayed) then return false end
        local version=generation
        local clear=preflight_clear()
        if generation~=version or cancelled or unloaded then return true end
        if not clear then return false end
        local count=#terrain_refusals>0 and terrain_refusals[#terrain_refusals].index+1 or 1
        terrain_refusals[#terrain_refusals+1]=table.freeze({index=count,at=now,reason=why,
            residual_mm=verdict.residual_mm,slope_deg=verdict.slope_deg,downhill_deg=verdict.downhill_deg})
        trace(string.format("Mount refused by the ground: %s slope=%s downhill=%s residual=%s count=%d",
            tostring(why),tostring(verdict.slope_deg),tostring(verdict.downhill_deg),tostring(verdict.residual_mm),count))
        if Survey.PLAYABLE_SURFACE_POLICY then
            -- A blocked spot consumed no native mount. Keep a bounded history
            -- without locking the player out for trying other places.
            if #terrain_refusals>MAX_TERRAIN_REFUSALS then table.remove(terrain_refusals,1) end
            surface_help=why
        elseif count>=MAX_TERRAIN_REFUSALS then return false end
        generation+=1;refused_help=nil
        phase,detail="preflight_refused","Terrain preflight "..tostring(count)..": "..why
            ..(Survey.PLAYABLE_SURFACE_POLICY and ". Move a little, then choose Mount again."
                or ". No mount requested. Move to a flat clear area, then choose Mount again.")
        return true
    end
    -- On the first ride nothing is asked of the game before request_mount, and preflight_clear proves the owner still
    -- holds nothing, so a Mount undone only by where the rider is (on the board, or off the spot the survey checked)
    -- waits for their next Mount and a new survey, as a terrain refusal does, rather than ending the launch's rides.
    -- A later cycle keeps its own proof: either the guarded step-off's ACK or
    -- the direct lane's current on-foot observation with clean prior ownership.
    -- message is a key of words, kept so the HUD line follows a change of controls.
    -- any_cycle lets a later cycle retry too, for a refusal that comes where a terrain refusal does (survey_step):
    -- preflight_clear then takes that cycle's own proof, as terrain_refused does.
    local function first_ride_retry(why,message,any_cycle)
        if attempts_used~=1 and not any_cycle then return false end
        local version=generation
        local clear=preflight_clear()
        if generation~=version or cancelled or unloaded then return true end
        if not clear then return false end
        generation+=1;refused_help=message;surface_help=nil
        phase,detail="preflight_refused",why
        tell(words[message])
        return true
    end
    -- Core's reason when the old ride is proven clean and only the rider, read at that moment, is not standing ready
    -- (RIDER_NOT_READY in bike_runtime_core.lua, passed on by bike_runtime.lua). The two are the same text, and
    -- Test/remount_routes_tests.lua runs them together. Only a mount on foot is refused this way: the board's gate
    -- reads nothing of the rider. The facade gives the same reason when it gives back the launch's first Mount.
    local RIDER_NOT_READY="Rider is not standing ready"
    -- The facade gives back a first Mount for what the rider did, before any Core (give_back in bike_runtime.lua): at
    -- its admission, when request_mount answers RIDER_NOT_READY, or during its startup, when its status turns inert
    -- again with the reason as its detail. That Mount then waits for the next one, as a terrain refusal does, told
    -- what to do in the words a later ride uses: to get up or to stand still for a rider not standing ready, to step
    -- off for one who got on the board, to stand still for one the game counted a wipeout for. A reason the facade
    -- has no words for here ends the Mount. The facade's word is not the proof: first_ride_retry's preflight_clear
    -- reads the owner inert and storage holding nothing of a ride, and without that the Mount ends as before. Before
    -- this, every Mount after such a first one was told the bike was stuck (the survey retry's review, constructed
    -- cases V10 and V13, 2026-11-15; not seen in a game trial). request_mount was asked, so the detail says the Mount
    -- was given back rather than that none was requested.
    -- Each reason: what the detail asks for, and the words told (for RIDER_NOT_READY, chosen by the ragdoll read).
    local GIVEN_BACK={[RIDER_NOT_READY]={"Stand on the ground, then choose Mount again."},
        ["Rider got on the skateboard while the bike got ready"]={"Step off the skateboard, then choose Mount again.","step_off"},
        ["Rider wiped out while the bike got ready"]={"Stand still, then choose Mount again.","moved"}}
    local function given_back(why)
        local row=type(why)=="string" and GIVEN_BACK[why]
        if not row then return false end
        trace("Mount cannot start: "..why)
        mount_issued=false
        if first_ride_retry(why.."; given back before the game was asked for a bike. "..row[1],
            row[2] or ragdolled() and "get_up" or "not_standing") then return true end
        mount_issued=true
        return false
    end
    local function survey_finish(verdict,now)
        -- Keep S2d's display rule for lab owners. The closed playable owner
        -- instead requires a measured gentle plane and aligned Spawn placement.
        local slope=plain(verdict) and verdict.slope_deg
        local displayed=finite(slope) and tonumber(string.format("%.2f",slope)) or nil
        survey.state="done";survey.verdict=verdict;survey.at=now
        survey.pass=plain(verdict) and verdict.pass==true and displayed~=nil and (gentle_grade or displayed<=.05)
        if not survey.pass then
            local why=text(plain(verdict) and verdict.pass==true and "Survey slope must display 0.05 degrees or less for this profile."
                or plain(verdict) and verdict.why,"Clear-area survey refused.")
            if not terrain_refused(verdict,now,displayed,why) then fail(why) end
            return
        end
        phase,detail="awaiting_mount","Survey passed. Close menus and release all controls."
    end
    -- A closing check of the survey read the ground off the floor it had just measured: the same rays cast again
    -- answered differently, so the spot, or something crossing it, is what to move away from. A probe that cannot be
    -- read lands here too, as an unreadable obstacle ray lands in a terrain refusal. It comes in the middle of the
    -- same survey whose end a terrain refusal comes at, with only world.probe asked since, so preflight_clear's proof
    -- covers it as it does that refusal, and the next Mount surveys afresh. A proof that does not hold still ends the
    -- attempt. Until t53 (2026-11-15 11:23:04.351, the first
    -- Mount of the launch beside a mailbox, concrete blocks and a tree grate) this always ended it, and every later
    -- Mount was told the bike was stuck: the Core had never been asked for anything, so it was never clean to reopen.
    local function floor_changed()
        if not first_ride_retry("Survey floor changed; no mount requested. Move to open ground, then choose Mount again.",
            "ground",true) then
            fail("Survey floor changed; attempt ended.")
        end
    end
    local function cast(ray)
        local out=call(R.world and R.world.probe,vector.create(ray.from[1],ray.from[2],ray.from[3]),vector.create(ray.to[1],ray.to[2],ray.to[3]))
        if not out[1] or out.n~=2 or not plain(out[2]) then return "unavailable" end
        return out[2].status,out[2].status=="hit" and out[2].position or nil,out[2]
    end
    local function survey_step(now)
        local version=generation
        local cap=Survey.SURVEY_RAYS_PER_TICK
        survey.ticks+=1
        if survey.phase=="floor" then
            local last=math.min(#survey.rays,survey.next+cap-1)
            for i=survey.next,last do
                local ray=survey.rays[i];local status,at,raw=cast(ray)
                if generation~=version or cancelled or unloaded then return end
                if long_platform then
                    local row=Survey.floor_observation(ray,raw);survey.floor[i]=row
                    if row.status=="unavailable" or ray.required and row.status~="hit" then survey.misses+=1 end
                else
                    local v=status=="hit" and Survey.survey_floor_hit(ray,at) or nil
                    if v then survey.floor[#survey.floor+1]={dx=ray.dx,dz=ray.dz,y=v[2]} else survey.misses+=1 end
                end
            end
            survey.next=last+1;if survey.next<=#survey.rays then return end
            if gentle_grade then survey.plane=Survey.playable_survey_plane(survey.floor,survey.p,survey.heading)
            else survey.plane=Survey.survey_plane(survey.floor) end
            local floor=judge(survey.heading,survey.floor,survey.misses,survey.plane,0,survey.p)
            if floor.pass~=true then survey_finish(floor,now);return end
            survey.phase="obstacles";survey.rays=Survey.survey_obstacle_rays(survey.p,survey.heading,survey.plane);survey.next=1
            return
        end
        local closing_count=long_platform and 3 or 1
        local last=math.min(#survey.rays,survey.next+cap-closing_count-1)
        for i=survey.next,last do
            local status,_,raw=cast(survey.rays[i])
            if generation~=version or cancelled or unloaded then return end
            if long_platform and status=="clear" then
                if Survey.clear_result(raw) then survey.clearance_count+=1 else status="unavailable" end
            end
            if status=="hit" then survey.hits+=1 elseif status~="clear" then survey.unavailable+=1 end
        end
        survey.next=last+1
        if long_platform then
            survey.obstacle_ticks+=1
            local rows={}
            for i,ray in ipairs(Survey.survey_check_rays(survey.p,survey.heading,survey.obstacle_ticks)) do
                local _,_,raw=cast(ray)
                if generation~=version or cancelled or unloaded then return end
                rows[i]=Survey.floor_observation(ray,raw)
            end
            if not Survey.check_closing(survey.plane,rows,survey.p,survey.heading,survey.obstacle_ticks) then
                floor_changed();return
            end
            survey.closing[survey.obstacle_ticks]=rows
        else
            local ray=Survey.survey_check_ray(survey.p,survey.heading);local status,at=cast(ray)
            if generation~=version or cancelled or unloaded then return end
            local checked=status=="hit" and Survey.survey_floor_hit(ray,at) or nil
            local on_plane=gentle_grade and Survey.playable_survey_on_plane or Survey.survey_on_plane
            if not on_plane(survey.plane,ray,checked) then
                floor_changed();return
            end
        end
        if survey.next>#survey.rays then
            survey_finish(judge(survey.heading,survey.floor,survey.misses,survey.plane,survey.hits+survey.unavailable,survey.p),now)
        end
    end
    -- A first ride's Mount pressed while the rider still walks or slows waits here, before each prepare call, for them to
    -- stop, so the survey is taken where they stand: in t742 (2026-11-26) a chord pressed at 4.7 m/s was refused 233 ms
    -- after it, and the standing chord 5 s later rode. It only reads: nothing is asked of the SDK or of the game's input,
    -- so a kept A or Y costs nothing. Only the left stick pushed or a speed over 0.05 m/s starts the wait, so a rider
    -- who stands still but is down or in the air at the Mount keeps the facade's give-back and its words
    -- (Test/remount_routes_tests.lua). Once it has begun, at rest is the board switch's still rule
    -- (equipment_transition.lua still_speed: 0.05 m/s, 0.1 m/s up or down) on foot in 504, not in the air, with the
    -- stick let go, as the rows lag the stick by about 300 ms (round nine's walks, t651 to t707), for 300 ms and
    -- three reads with no gap over 250 ms. A field that cannot be read is
    -- not moving, as for the pad (pad_released) and unlike still_speed: a telemetry that cannot be read must not hold
    -- a Mount that went on before, and mount_step still refuses a move after the survey. A game so slow that every
    -- read follows a gap over 250 ms never fills the window; the preparation's own 30 s then end the Mount with its
    -- words (found in review, not seen in a trial). A rider still at the first read goes on that tick, as before. The
    -- bound, 2.5 s from the gate's first read, does not run across a gap such as a menu, so a rider who stands still
    -- while it is up goes on once it closes: round nine's walks came to rest 577 to 780 ms after the stick was let go
    -- (t651, t683, t653, t660, t707), so with the 300 ms window a stick let go up to about 1.4 s into the wait goes
    -- (t742's, let go 760 ms after the chord's A, would have gone at about 1.6 to 1.8 s).
    -- A rider who goes down or gets on the board during the wait is told what they are told after a survey. Later
    -- cycles keep their own waits (first_ride_retry refuses them, and their step-off already waits for a still rider).
    local function rest_step(now)
        if attempts_used~=1 then return true end
        local gap=rest.last and now-rest.last or 0
        if rest.from and gap>250 then rest.from+=gap end
        rest.from=rest.from or now;rest.last=now
        local t=call(R.skater and R.skater.telemetry)
        local w=t[1] and t.n==2 and plain(t[2]) and t[2] or nil
        local watch=w and plain(w.watch) and w.watch or nil
        local pad=call(R.input and R.input.gamepad)
        local p=pad[1] and pad.n==2 and plain(pad[2]) and pad[2] or nil
        local stick=p~=nil and finite(p.left_x) and finite(p.left_y) and p.left_x^2+p.left_y^2>(7849/32767)^2
        local speed=w and finite(w.speed) and w.speed or nil
        local vertical=w and finite(w.vertical) and w.vertical or nil
        local function read() return string.format("speed=%s vertical=%s stick=%s",tostring(speed),tostring(vertical),stick and "pushed" or "rest") end
        if (speed==nil or vertical==nil) and not rest.unread then
            rest.unread=true
            trace("Mount's rest check could not read the rider's "..(speed==nil and "speed" or "vertical speed")
                .."; it counts as not moving, so only what can be read starts or holds the wait.")
        end
        local walking=stick or speed~=nil and speed>.05
        if walking and not rest.moved then rest.moved=true;trace("Mount waits for the rider to stop: "..read()) end
        if not rest.moved then return true end
        -- Down by state()'s own rule.
        if w and w.skater==true and watch and watch.valid==true
            and (watch.state==300 or watch.ragdoll_known==true and watch.ragdoll==true) then
            if not first_ride_retry("Rider went down while the Mount waited for them to stop; no mount requested.","get_up") then
                fail("Rider went down while the Mount waited; attempt ended.")
            end
            return false
        end
        if watch and watch.state==100 then
            if not first_ride_retry("Rider got on the skateboard while the Mount waited for them to stop; no mount requested."
                .." Step off the skateboard, then choose Mount again.","step_off") then
                fail("Start on foot for this experimental ride.")
            end
            return false
        end
        local still=not walking and (vertical==nil or math.abs(vertical)<=.1)
            and not (w and (w.airborne==true or w.teleport_pending==true))
            and not (watch and finite(watch.state) and watch.state~=504)
        if not still then
            if rest.told then rest.told=false;trace("Mount waits again: the rider moved before the survey; "..read()) end
            rest.still_at,rest.samples=nil,0
        elseif not rest.still_at or gap>250 then rest.still_at,rest.samples=now,1
        else rest.samples+=1 end
        if rest.still_at and now-rest.still_at>=300 and rest.samples>=3 then
            if not rest.told then
                rest.told=true;trace(string.format("Rider at rest %d ms after the Mount waited; preparing.",math.floor(now-rest.from)))
            end
            return true
        end
        if now-rest.from>=2500 then
            if not first_ride_retry("Rider still moving 2500 ms after the Mount; no mount requested."
                .." Stand still, then choose Mount again.","moved") then
                fail("Rider did not stop for the Mount; attempt ended.")
            end
            return false
        end
        detail="Waiting for the rider to stop; nothing requested yet."
        return false
    end
    -- A preparation that ran out of its 30 s or its 20 calls. On the launch's first ride nothing has been asked of the
    -- SDK by then but reads and world.physics.prepare, and the SDK's prepare keeps no owner, definition, slot or body
    -- (owned_bodies.cpp prepare: it only asks once for the process's producer setup), so the Mount waits for the next
    -- one, as a terrain refusal does, once first_ride_retry's own proof holds. What held it is a game menu, the game
    -- out of play or out of front, or the SDK not ready yet: in t61 (2026-11-15 15:56:27.832 to 15:56:57.832) the first
    -- Mount was pressed under the opening hub and the timeout made every later Mount of the launch say the bike was
    -- stuck. Its log has no line for prepare (the SDK's prepare logs nothing), so how often it was asked is not known;
    -- a 30 s end means the game read out of plain play on all but at most 19 of the preparation's ticks. A Mount whose
    -- last not-ready answer from the SDK was PREP_PHASE is told prep_online, not that the bike was late; PREP_PHASE
    -- can mean an online session or a game not yet ready, as the words above WORDS list. A later cycle keeps its end.
    local function prep_timed_out()
        local menu=env_waiting
        local online=prep_why==PREP_PHASE
        if not first_ride_retry("Preparation timed out; no mount requested. "
            ..(menu and "A menu was open, or the game was not in play or in front."
                or online and "The native body service answered that bodies need the local client outside multiplayer."
                or "The native body service did not answer ready.")
            .." Choose Mount again.",menu and "menu_wait" or online and "prep_online" or "prep_late") then
            fail("Preparation timed out; no mount was requested.")
        end
    end
    local function prep_step(now)
        if now-prep_at>=30000 or prep_calls>=20 then prep_timed_out();return end
        if prep_last and now-prep_last<100 then return end
        local version=generation
        local ready=environment(true)
        if generation~=version or cancelled or unloaded or phase~="preparing" then return end
        env_waiting=not ready
        if not ready then return end
        -- Before prepare, so the wait spends none of its twenty calls.
        if not rest_step(now) then return end
        if generation~=version or cancelled or unloaded or phase~="preparing" then return end
        prep_calls+=1;prep_last=now
        local out=call(R.world and R.world.physics and R.world.physics.prepare)
        if generation~=version or cancelled or unloaded then return end
        if not out[1] or type(out[2])~="boolean" or out[2] and out.n~=2 or not out[2] and out.n~=3 then
            fail("Preparation failed or returned an unknown result.");return
        end
        local returned=clock()
        if not returned or generation~=version or cancelled or unloaded then return end
        if returned-prep_at>=30000 then prep_timed_out();return end
        if out[2] then start_survey(returned);return end
        if out[3]~=PREP_COLD and out[3]~=PREP_CLOCK and out[3]~=PREP_PHASE then
            fail(text(out[3],"Native preparation refused."));return
        end
        prep_why=out[3]
        detail="Preparing the native body service; no body has been requested."
    end
    local function mount_step(now)
        local version=generation
        -- With a menu open the request waits for the menu, not for the hold, so hold_waiting ends as the step-off's
        -- does. Nothing waits here once the menu closes: the request is asked for on that tick, before y_button.lua
        -- could keep Y again.
        if not environment(false) then hold_waiting=false;return end
        if state()~=504 then
            if phase~="blocked" and not first_ride_retry("Mount needs the rider on foot; no mount requested."
                .." Step off the skateboard, then choose Mount again.","step_off") then
                fail("Start on foot for this experimental ride.")
            end
            return
        end
        local a=actor();if not a then return end
        local fresh,why=Survey.survey_fresh(survey,a,now)
        if not fresh then
            -- Moved or turned since the survey is only where the rider is. A survey too old to trust, or one that
            -- cannot be read, is not, and still ends the attempt.
            local moved=type(why)=="string" and (string.find(why,"^rider moved")~=nil or string.find(why,"^rider turned")~=nil)
            -- A passing survey grows too old only while this step waits: above for a menu, the overlay or the game out of
            -- play or front, below for a button the mod keeps from the game, or across a stall of the game's clock. The
            -- first ride has asked nothing of the SDK by then but reads, prepare and world.probe, so it waits for the next
            -- Mount and a new survey, as a rider who moved does. Before this it ended the launch's rides.
            local stale=type(why)=="string" and string.find(why,"^survey older than ")~=nil
            if not (moved and first_ride_retry(text(why).."; no mount requested. Stand still, then choose Mount again.","moved")
                or stale and first_ride_retry(text(why).."; no mount requested. Close menus and let go of the controls, then choose Mount again.","stale")) then
                fail(text(why,"Survey is no longer fresh."))
            end
            return
        end
        if generation~=version or cancelled or unloaded then return end
        -- The mount's lease and capture would be refused under a hidden button: wait until it is given back, which
        -- y_button.lua does once Y is up. The survey's own age limit still applies.
        if held_input() then hold_waiting=true;return end
        hold_waiting=false
        local support
        if long_platform then
            support=Survey.support_packet(survey.floor,survey.closing,survey.p,survey.heading,survey.plane,survey.clearance_count)
            if not support then fail("The support could not be checked before mounting. Try again.");return end
        end
        mount_issued=true -- Burn before callback, even if the owner refuses or raises.
        mount_charged=false
        local grade
        if gentle_grade and survey.verdict.grade_required==true then
            grade=table.freeze({policy=Survey.PLAYABLE_GRADE_POLICY,
                origin=table.freeze({survey.p[1],survey.plane.a,survey.p[3]}),
                actor_position=table.freeze({survey.p[1],survey.p[2],survey.p[3]}),
                b=survey.plane.b,c=survey.plane.c,residual=survey.plane.residual,heading=survey.heading,
                surface=Survey.PLAYABLE_SURFACE_POLICY,
                support=support,
                at_ms=survey.at,expires_ms=survey.at+Survey.SURVEY_MAX_AGE_MS})
        end
        local out
        if grade then out=call(owner.request_mount,owner,slot,grade)
        else out=call(owner.request_mount,owner,slot) end
        if generation~=version or cancelled or unloaded then return end
        if not out[1] or out[2]~=true then
            if out[3]==RIDER_NOT_READY and given_back(out[3]) then return end
            fail(text(out[3],"Mount refused; no retry in this session."));return
        end
        phase,detail="mounting","Mount armed. Keep controls released while the lifecycle takes ownership."
    end
    local function handback_step(version)
        if not return_plan then return true end
        local function live() return generation==version and not cancelled and not unloaded and return_pending end
        local now=clock();if not live() then return false,"cancelled" end
        -- Reserve the existing native5s queue lifetime plus100ms observed
        -- convergence INSIDE the original stop+20s window, never after it.
        -- A switch whose Y waited for a held controller, or for the game to be in front, can match its target with
        -- less than that left. Nothing has been placed, so the caller goes on without the placement ("unplaced").
        if not return_position.attempted and (not now or now<return_plan.stop_ms or now+5100>=return_plan.expires_ms) then
            return false,"unplaced"
        end
        -- A placement the game has finished with cannot land later, so one that never held still at its target is not
        -- a reason to stop. In loop5 (2026-11-04), on a grade, the rider was placed on the board, which turned and rolled
        -- 5.7 m downhill: the 20 s ran out on a rider already on the skateboard, and the Return blocked. A rider the
        -- game is done placing who then holds on the board for 1 s already went on before this, from where they were
        -- ("settled", below). What reaches the deadline is a rider who had not held on the board for a second by then
        -- (in the air, grinding, down, off the board, or only just back on it): that Return also goes on from where the
        -- rider is ("unconfirmed"), and the ordinary path waits for a downed rider to get up. One the game may still be carrying out stays blocked, as does one whose read cannot say.
        local function late(why)
            if return_position.queued and not return_position.observed then
                local watch=call(R.skater and R.skater.telemetry);if not live() then return false,"cancelled" end
                if watch[1] and watch.n==2 and plain(watch[2]) and watch[2].teleport_pending==false then return false,"unconfirmed" end
            end
            return false,why
        end
        if not now or now<return_plan.stop_ms then return false,"Return position deadline expired; final Return blocked" end
        if now>=return_plan.expires_ms then return late("Return position deadline expired; final Return blocked") end
        if not environment(false) or not live() then return false,"Return position context lost" end
        if return_position.last_poll and now-return_position.last_poll<50 then return false,"pending" end
        return_position.last_poll=now
        local allowed=call(R.input and R.input.allowed);if not live() then return false,"cancelled" end
        local level=call(R.level and R.level.current);if not live() then return false,"cancelled" end
        if not allowed[1] or allowed.n~=2 or allowed[2]~=true or not level[1] or level.n~=2
            or not plain(level[2]) or level[2].name~=return_plan.level then return false,"Return permission or level changed" end

        if not return_position.attempted then
            local p=return_plan.ground
            -- This location came from the live epoch-bound qualified batch,
            -- not a post-park or unclassified ray and not a static-world pin.
            local watch=call(R.skater and R.skater.telemetry);if not live() then return false,"cancelled" end
            local w=watch[2]
            if not watch[1] or watch.n~=2 or not plain(w) or w.skater~=true or w.teleport_pending~=false or w.airborne~=false
                or not plain(w.watch) or w.watch.valid~=true or w.watch.state~=100 or w.watch.ragdoll_known~=true
                or w.watch.ragdoll~=false or w.watch.wipeouts~=return_plan.wipeouts then
                -- A rider held in a stall (state 402, not ragdolled, not in the air) is on the board but not on the
                -- stock pose this placement needs. Round 6: return_step waits on it and, once it holds, goes on without
                -- the placement, rather than blocking the Return as an unknown read.
                if watch[1] and watch.n==2 and plain(w) and w.skater==true and w.teleport_pending==false and w.airborne==false
                    and plain(w.watch) and w.watch.valid==true and w.watch.state==402 and w.watch.ragdoll_known==true
                    and w.watch.ragdoll==false and w.watch.wipeouts==return_plan.wipeouts then return false,"stalled" end
                return false,"Fresh grounded-stock Return context unavailable"
            end
            now=clock();if not live() then return false,"cancelled" end
            -- The reads above take time too; a window that closed during them is the same as one closed before.
            if not now or now+5100>=return_plan.expires_ms then return false,"unplaced" end
            return_position.attempted=true;return_position.unknown=true -- burn before callback; never retry
            return_position.target=table.freeze({p[1],p[2]+return_plan.actor_floor_clearance_m,p[3]})
            return_position.sent_ms=now;return_position.pending_seen=false
            local q=return_position.target
            -- The generic per-request option preserves the intended stock
            -- equipment target; actual100 convergence is required while the game may still carry the placement out.
            -- The flag reads the live SDK queue and game manager: a request still queued, even for 5 s before the SDK
            -- drops it, reads pending. Once it reads false after 600 ms without a pending read, or true then false,
            -- a rider who holds on the board for 1 s ends the Return where they are, on the target or not (loop7,
            -- below the observation reads).
            local sent=call(R.skater and R.skater.teleport,vector.create(q[1],q[2],q[3]),return_plan.heading,{on_board=true})
            if not live() then return false,"cancelled" end
            if not sent[1] or sent.n~=2 or sent[2]~=true then
                local refused=sent[1] and sent.n==3 and sent[2]==false and type(sent[3])=="string"
                return_position.unknown=not refused;return_position.phase=refused and "refused" or "unknown"
                return false,refused and "Return placement refused: "..text(sent[3],"refused") or "Return placement result unknown; no retry or final Return"
            end
            return_position.unknown=false;return_position.queued=true;return_position.phase="queued"
            now=clock();if not live() then return false,"cancelled" end
            if not now or now>=return_plan.expires_ms then return_position.unknown=true;return false,"Return request crossed original deadline" end
            detail="Return placement queued after stock ACK; waiting for actual grounded100 position."
            return false,"pending"
        end
        local watch=call(R.skater and R.skater.telemetry);if not live() then return false,"cancelled" end
        local actor=call(R.skater and R.skater.get);if not live() then return false,"cancelled" end
        now=clock();if not live() then return false,"cancelled" end
        if not now then return false,"Return position observation crossed original deadline" end
        if now>=return_plan.expires_ms then return late("Return position observation crossed original deadline") end
        local w,a=watch[2],actor[2]
        -- Last-value diagnostics from these EXISTING reads only. Absence is
        -- unknown, never zero/false; this projection grants no effect authority.
        local previous_sample_ms=return_position.sample_ms
        return_position.sample_ms=now
        return_position.actual_state=nil;return_position.actual_pending=nil
        return_position.actual_position=nil;return_position.actual_heading_rad=nil
        return_position.horizontal_error_m=nil;return_position.vertical_error_m=nil;return_position.heading_error_deg=nil
        if watch[1] and watch.n==2 and plain(w) then
            if type(w.teleport_pending)=="boolean" then return_position.actual_pending=w.teleport_pending end
            if plain(w.watch) and w.watch.valid==true and finite(w.watch.state) and w.watch.state%1==0 then
                return_position.actual_state=w.watch.state
            end
        end
        if actor[1] and actor.n==2 and plain(a) and typeof(a.position)=="vector"
            and finite(a.position.x) and finite(a.position.y) and finite(a.position.z) and finite(a.heading) then
            local p=return_position.target
            local dx,dy,dz=a.position.x-p[1],a.position.y-p[2],a.position.z-p[3]
            return_position.actual_position=table.freeze({a.position.x,a.position.y,a.position.z})
            return_position.actual_heading_rad=a.heading
            return_position.horizontal_error_m=math.sqrt(dx*dx+dz*dz);return_position.vertical_error_m=dy
            return_position.heading_error_deg=math.deg((a.heading-return_plan.heading+math.pi)%(2*math.pi)-math.pi)
        end
        local state_text=return_position.actual_state~=nil and tostring(return_position.actual_state) or "unknown"
        local pending_text=return_position.actual_pending~=nil and tostring(return_position.actual_pending) or "unknown"
        local errors=return_position.horizontal_error_m and string.format(" h%.3fm v%+.3fm yaw%+.2fdeg",
            return_position.horizontal_error_m,return_position.vertical_error_m,return_position.heading_error_deg) or " pose unknown"
        return_position.diagnostic="state "..state_text.." pending "..pending_text..errors
        detail="Return observation: "..return_position.diagnostic
        if watch[1] and watch.n==2 and plain(w) and w.teleport_pending==true then return_position.pending_seen=true end
        -- What both endings below need of the rider: on the board, out of ragdoll, not crashed since the stop. On the
        -- board is state 100, or 402, held in a stall on it (t142), for the held second only: the target is matched
        -- only on 100.
        local rider=watch[1] and watch.n==2 and plain(w) and w.skater==true and type(w.teleport_pending)=="boolean"
            and plain(w.watch) and w.watch.valid==true and w.watch.ragdoll_known==true and w.watch.ragdoll==false
            and w.watch.wipeouts==return_plan.wipeouts and (w.watch.state==100 or w.watch.state==402)
            and actor[1] and actor.n==2 and plain(a)
        -- Sparse samples do not establish a sustained suffix, for either ending.
        -- Use the equipment owner's existing maximum observation gap.
        local broken=not previous_sample_ms or now<=previous_sample_ms or now-previous_sample_ms>250
        local matched=false
        if rider and typeof(a.position)=="vector"
            and finite(a.position.x) and finite(a.position.y) and finite(a.position.z) and finite(a.heading) then
            local p=return_position.target
            local dx,dy,dz=a.position.x-p[1],a.position.y-p[2],a.position.z-p[3]
            local turn=(a.heading-return_plan.heading+math.pi)%(2*math.pi)-math.pi
            matched=w.watch.state==100 and w.teleport_pending==false and a.airborne==false and w.airborne==false
                and dx*dx+dz*dz<=.25*.25 and math.abs(dy)<=.25 and math.abs(turn)<=math.rad(5)
        end
        if matched then
            return_position.first_settled=nil;return_position.settled_samples=0
            if broken then return_position.first_match=nil;return_position.samples=0 end
            return_position.first_match=return_position.first_match or now
            return_position.samples=(return_position.samples or 0)+1
            if now-return_position.first_match>=100 and return_position.samples>=3 then
                return_position.observed=true;return_position.phase="observed"
                return_position.observed_ms=now;return_position.position=table.freeze({a.position.x,a.position.y,a.position.z})
                detail="Grounded100 Return position observed after the stock target and ACK."
                return true
            end
            return false,"pending"
        end
        return_position.first_match=nil;return_position.samples=0
        -- A rider the game is done placing who stays on the board ends the Return where they are. loop7 (2026-11-04
        -- 22:35, the log's 2 s CHOP_BEAT details): the placement read pending at 16.8, just after the switch; by 18.8 it
        -- was done and the rider was grinding 1.7 m above the target and 2.8 m from it (state 403, the game's grind
        -- state, held over two reads, so on a ledge or rail rather than falling); from 22.8 they were on the board
        -- 7 m off it, turned 70 deg, and stood almost still in a traffic lane with Mount unavailable while the Return
        -- waited out its 20 s. Just before the deadline they were slammed (the feed showed a Light and a Harsh Slam, a
        -- traffic SUV stopped beside them), most likely by a car. "Done placing" is a pending flag read true and then
        -- false, or false 600 ms after the send when pending was never read. The flag is live: a waiting SDK request
        -- reads pending until carried out or dropped after 5 s. The merged runtime sends on the plugin's tick; t567,
        -- t580 and t581 (2026-11-23) missed that short pending interval at 50 ms polls and waited out 5.1 s. The
        -- rider may roll on the board, as on loop5's grade, so there is no stillness rule, only a held second of reads.
        local done=rider and w.teleport_pending==false
            and (return_position.pending_seen==true or now-return_position.sent_ms>=PENDING_UNSEEN_MS)
        if done and a.airborne==false and w.airborne==false and return_position.queued==true and not return_position.observed then
            if broken then return_position.first_settled=nil;return_position.settled_samples=0 end
            return_position.first_settled=return_position.first_settled or now
            return_position.settled_samples=(return_position.settled_samples or 0)+1
            if now-return_position.first_settled>=1000 and return_position.settled_samples>=3 then
                return_position.phase="settled";return_position.settled_ms=now
                return false,"settled"
            end
        else return_position.first_settled=nil;return_position.settled_samples=0 end
        return false,"pending"
    end
    -- The stop after the fifth request, as it was at ca345253: the same fail, so the same stop call (stock_attempted is
    -- set as it was then, when the failed request's flag was still up). Only where the last look found a step beside
    -- the rider and nowhere to place them does the HUD say what helps: Y on foot is the game's own, and brings the board.
    local function stock_stop()
        stock_attempted=true
        fail("Stock transition ended without an observed skateboard.")
        -- A Return whose Ys the SDK refused for want of the controller (t662, t781, t848, t885 ended so, the harness's
        -- pad unplugged) says to check it, before the general line: what helps there is the controller, not the ground.
        if stand and stand.pad_lost then blocked_help="return_pad";announce(words.return_pad)
        elseif stand and stand.last and stand.last.verdict=="none" then blocked_help="no_board";announce(words.no_board) end
    end
    -- The rider as the look reads them: standing on foot (504, not ragdolled, on the ground, no teleport pending),
    -- with a position and heading, or nil. A read that fails ends nothing. The telemetry read is the second answer.
    local function stand_rider()
        local t=call(R.skater and R.skater.telemetry)
        local w=t[1] and t.n==2 and plain(t[2]) and t[2] or nil
        local watch=w and plain(w.watch) and w.watch or nil
        if not w or w.skater~=true or w.teleport_pending~=false or w.airborne~=false or not watch or watch.valid~=true
            or watch.state~=504 or watch.ragdoll_known~=true or watch.ragdoll~=false then return nil,w end
        local g=call(R.skater and R.skater.get)
        local a=g[1] and g.n==2 and plain(g[2]) and g[2] or nil
        if not a or typeof(a.position)~="vector" or not finite(a.position.x) or not finite(a.position.y)
            or not finite(a.position.z) or not finite(a.heading) or a.airborne~=false then return nil,w end
        return {x=a.position.x,y=a.position.y,z=a.position.z,heading=a.heading},w
    end
    local function stand_cast(x1,y1,z1,x2,y2,z2)
        local from,to=vector.create(x1,y1,z1),vector.create(x2,y2,z2)
        local out=call(R.world and R.world.probe,from,to)
        return out[1] and out.n==2 and out[2] or nil,from,to
    end
    -- A vertical ray from top_m over the ground g under the rider to depth_m under it, at x, z (stand_class).
    local function stand_down(x,z,g)
        local raw,from,to=stand_cast(x,g+STAND.top_m,z,x,g-STAND.depth_m,z)
        return stand_class(raw,from,to,g)
    end
    -- The ground under the rider, the look's reference: a ray of its own straight down through the rider's place, from
    -- under_up_m over their reported height to under_down_m under it. world.probe does not see the rider (t101: a ray
    -- from 2.0 m over the reported height hit the same ground as one from 0.30 m over it). The ground's y, or nil and why
    -- the rays cannot say.
    local function stand_ground(r)
        local raw,from,to=stand_cast(r.x,r.y+STAND.under_up_m,r.z,r.x,r.y-STAND.under_down_m,r.z)
        local y=stand_hit(raw,from,to)
        if y==nil then return nil,"no answer for the ground under the rider" end
        if y=="clear" then return nil,string.format("no ground within %.2f m under the rider",STAND.under_down_m) end
        return y
    end
    -- Whether the straight line between two points is clear: "clear", "hit" or "unknown".
    local function stand_line(x1,y1,z1,x2,y2,z2)
        local raw=stand_cast(x1,y1,z1,x2,y2,z2)
        if not plain(raw) or raw.status~="clear" and raw.status~="hit" then return "unknown" end
        return raw.status
    end
    -- The rider's own ring: "level" all round, "search" (raised or lower ground beside level ground), or "unknown"
    -- when a ray gave no answer, hit something that is not ground (over step_m: a car, a wall, a pole), or no ray found
    -- ground level with the ground g under the rider, so the rays cannot say where the rider stands. Also the counts.
    local function stand_ring(r,g,live)
        local n={level=0,step=0,drop=0,high=0,unknown=0}
        for i=0,STAND.rays-1 do
            local ux,uz=stand_dir(r.heading,i*360/STAND.rays)
            local class=stand_down(r.x+STAND.ring_m*ux,r.z+STAND.ring_m*uz,g)
            if not live() then return "cancelled","" end
            n[class]+=1
        end
        local said=string.format("%d level, %d raised, %d lower, %d not ground, %d unanswered",n.level,n.step,n.drop,n.high,n.unknown)
        if n.unknown>0 or n.high>0 or n.level==0 then return "unknown",said end
        if n.level==STAND.rays then return "level",said end
        return "search",said
    end
    -- The look's places, by the ground at their centres, cast on the look's first tick (8 rays in the band, 16 over it):
    -- in the band the eight places reach_m away whose ground is level with the ground g under the rider, in the order
    -- of directions (round 3's order); over the band the eight reach_m away and the eight far_m away, each taken at the
    -- level its ground is nearer, where the rider stands (l.s) or the ground under them (l.ground), within level_m:
    -- those level with where they stand first, nearest ring first, then those level with the ground under them. Each
    -- ray runs from top_m over the higher of the look's levels to depth_m under the lower. A place that is neither is
    -- refused here, a line each. l.order gets the rest; "unknown" with the place when a ray gave no answer, as the
    -- order cannot be known without every centre.
    local function stand_places(o,l,head,live)
        local hi,lo=l.ground,l.ground
        if l.over then hi,lo=math.max(l.s,l.ground),math.min(l.s,l.ground) end
        local own,root={},{}
        for _,reach in l.over and {STAND.reach_m,STAND.far_m} or {STAND.reach_m} do
            for _,deg in STAND.directions do
                local ux,uz=stand_dir(o.heading,deg)
                local cx,cz=o.x+reach*ux,o.z+reach*uz
                local raw,from,to=stand_cast(cx,hi+STAND.top_m,cz,cx,lo-STAND.depth_m,cz)
                if not live() then return "cancelled" end
                local y=stand_hit(raw,from,to)
                if y==nil then return "unknown",reach,deg end
                local p={x=cx,z=cz,ux=ux,uz=uz,reach=reach,deg=deg,y=y}
                local why
                if y=="clear" then why="no ground under it"
                elseif not l.over then
                    if math.abs(y-l.ground)<=STAND.level_m then p.level,p.kind=l.ground,"ground";own[#own+1]=p
                    else why=string.format("its ground %.3f is %+.3f m from the ground under the rider",y,y-l.ground) end
                else
                    local ds,dg=y-l.s,y-l.ground
                    if math.abs(ds)<=STAND.level_m and math.abs(ds)<=math.abs(dg) then p.level,p.kind=l.s,"stand";own[#own+1]=p
                    elseif math.abs(dg)<=STAND.level_m then p.level,p.kind=l.ground,"root";root[#root+1]=p
                    else why=string.format("its ground %.3f is %+.3f m from where they stand and %+.3f m from the ground under them, neither within %.2f m",
                        y,ds,dg,STAND.level_m) end
                end
                if why then trace(string.format("%s: the place %.2f m away at %+d deg is refused: %s.",head,reach,deg,why)) end
            end
        end
        for _,p in root do own[#own+1]=p end
        l.order=own
        if l.over then
            trace(string.format("%s: %d places level with where they stand, %d with the ground under them; looking at them in that order.",
                head,#own-#root,#root))
        end
        return "ok"
    end
    -- The way to place p, the first of its two ticks: the rider could have walked or rolled there in a straight line.
    -- The ground on the way is sampled every cross_step_m from the rider out to the place's centre, each sample a ray
    -- down from top_m over the higher of l.start (where the rider stands) and the place's ground to depth_m under the
    -- lower; from l.start on, neighbouring samples may differ by cross_m at most (a kerb, not a barrier's foot, a wall
    -- or a hole), and none may find no ground. Then level lines from the rider's own centre to the place's, at each
    -- height in paths over the lower of the two, on the line and at each offset in sides across it (a body's width):
    -- anything between the rider and the place, however near the rider, refuses it. 6 or 10 samples and 35 lines: 41
    -- rays reach_m out, 45 far_m out. "clear", "refused" with why, or "unknown" when a ray gave no answer.
    local function stand_way(o,l,p,live)
        local hi,lo=math.max(l.start,p.y),math.min(l.start,p.y)
        local n=math.floor(p.reach/STAND.cross_step_m+.5)-1
        local prev=l.start
        for k=1,n+1 do
            local d,y=p.reach,p.y
            if k<=n then
                d=k*STAND.cross_step_m
                local x,z=o.x+d*p.ux,o.z+d*p.uz
                local raw,from,to=stand_cast(x,hi+STAND.top_m,z,x,lo-STAND.depth_m,z)
                if not live() then return "cancelled" end
                y=stand_hit(raw,from,to)
                if y==nil then return "unknown" end
                if y=="clear" then return "refused",string.format("no ground on the way %.2f m out",d) end
            end
            if math.abs(y-prev)>STAND.cross_m then
                return "refused",string.format("the ground on the way steps %+.3f m %.2f m out, more than %.2f m",y-prev,d,STAND.cross_m)
            end
            prev=y
        end
        local px,pz=stand_dir(o.heading,p.deg+90)
        for _,dy in STAND.paths do
            for _,off in STAND.sides do
                local line=stand_line(o.x+off*px,lo+dy,o.z+off*pz,p.x+off*px,lo+dy,p.z+off*pz)
                if not live() then return "cancelled" end
                if line=="unknown" then return "unknown" end
                if line=="hit" then
                    return "refused",string.format("something in the way, %.2f m up%s",dy,off==0 and " on the line" or string.format(", %+.3f m beside the line",off))
                end
            end
        end
        return "clear"
    end
    -- The place itself, the second tick: nothing over it lower than top_m over its ground (a ray up from its centre),
    -- its 12 ring points at ring_m level with the level it is taken at (within level_m), and its 24 spokes, level lines
    -- out to ring_m at the spokes' heights over its ground, clear (a rail or a post a ray down misses). 37 rays. "place",
    -- "refused" with why, or "unknown" when a ray gave no answer.
    local function stand_spot(o,l,p,live)
        local up=stand_line(p.x,p.y+STAND.up_m,p.z,p.x,p.y+STAND.top_m,p.z);if not live() then return "cancelled" end
        if up=="unknown" then return "unknown" end
        if up=="hit" then return "refused",string.format("a roof lower than %.1f m over its ground",STAND.top_m) end
        for i=0,STAND.rays-1 do
            local vx,vz=stand_dir(o.heading,i*360/STAND.rays)
            local k=stand_down(p.x+STAND.ring_m*vx,p.z+STAND.ring_m*vz,p.level);if not live() then return "cancelled" end
            if k=="unknown" then return "unknown" end
            if k~="level" then return "refused",string.format("the ground within %.2f m of it is not level",STAND.ring_m) end
        end
        for _,spoke in STAND.spokes do
            for i=0,STAND.rays-1 do
                local vx,vz=stand_dir(o.heading,i*360/STAND.rays+spoke[2])
                local line=stand_line(p.x,p.y+spoke[1],p.z,p.x+STAND.ring_m*vx,p.y+spoke[1],p.z+STAND.ring_m*vz)
                if not live() then return "cancelled" end
                if line=="unknown" then return "unknown" end
                if line=="hit" then return "refused",string.format("something stands beside it, %.2f m over its ground",spoke[1]) end
            end
        end
        return "place"
    end
    -- The ground under the board and the rider's feet, the third tick (round 6, over STAND): rays down at board_along x
    -- board_across points in the frame of the heading the rider is placed with, each from top_m over the place's ground
    -- to depth_m under it. The ground is one plane when every step between neighbouring samples, along the board and
    -- across it, is within flat_m of the median step that way (the plane's own slope): a lip, a step or a thing standing
    -- under the board makes a step off it in every row or column it crosses, and a lip crosses each row or column once
    -- at most, so the medians stay the slope. 35 rays. "place", "refused" with why, or "unknown" when a ray gave no
    -- answer.
    local function stand_board(o,p,live)
        local fx,fz=stand_dir(o.heading,0)
        local lx,lz=stand_dir(o.heading,90)
        local along,across=STAND.board_along,STAND.board_across
        local y={}
        for i,a in along do
            y[i]={}
            for j,c in across do
                local x,z=p.x+a*fx+c*lx,p.z+a*fz+c*lz
                local raw,from,to=stand_cast(x,p.y+STAND.top_m,z,x,p.y-STAND.depth_m,z);if not live() then return "cancelled" end
                local h=stand_hit(raw,from,to)
                if h==nil then return "unknown" end
                if h=="clear" then
                    return "refused",string.format("no ground under the board %+.2f m along it, %+.2f m across it",a,c)
                end
                y[i][j]=h
            end
        end
        local function median(t)
            local s={};for k,v in t do s[k]=v end;table.sort(s)
            local n=#s
            return n%2==1 and s[(n+1)/2] or (s[n/2]+s[n/2+1])/2
        end
        local da,dc={},{}
        for i=1,#along-1 do for j=1,#across do da[#da+1]=y[i+1][j]-y[i][j] end end
        for i=1,#along do for j=1,#across-1 do dc[#dc+1]=y[i][j+1]-y[i][j] end end
        local ma,mc=median(da),median(dc)
        local worst,why=STAND.flat_m,nil
        for i=1,#along-1 do for j=1,#across do
            local off=y[i+1][j]-y[i][j]-ma
            if math.abs(off)>worst then
                worst=math.abs(off)
                why=string.format("%+.3f m off its slope between %+.2f and %+.2f m along it, %+.2f m across it",off,along[i],along[i+1],across[j])
            end
        end end
        for i=1,#along do for j=1,#across-1 do
            local off=y[i][j+1]-y[i][j]-mc
            if math.abs(off)>worst then
                worst=math.abs(off)
                why=string.format("%+.3f m off its slope between %+.2f and %+.2f m across it, %+.2f m along it",off,across[j],across[j+1],along[i])
            end
        end end
        if why then return "refused",string.format("the ground under the board is not flat: %s, more than %.2f m",why,STAND.flat_m) end
        return "place"
    end
    -- One look from l.origin. Its first tick: the ground under the rider (1 ray); in the band the rider's ring (12),
    -- and where it is not level the places' centres (8, stand_places): 21 at most; over the band the places' centres
    -- (16): 17. Then each place in l.order takes up to three ticks, its way (stand_way), if that is clear the place
    -- itself (stand_spot), and if that passes the ground under the board (stand_board): a search is at most 1+3*8
    -- ticks in the band and 1+3*16 over it (0.42 s and 0.82 s at 60 Hz). True
    -- once it has its answer in l.verdict: "level", "unknown" (the rays cannot say), "place" (l.place), "none" (a step
    -- beside the rider and no place to put them) or "moved" (the rider moved, turned or stopped standing during the
    -- search); l.line says it. l.ground: the ground under the rider, measured each look.
    local function look_step(l,version)
        local function live() return generation==version and not cancelled and not unloaded and return_pending end
        local o=l.origin
        local head=l.label or "Return look"
        local at=string.format("%.3f,%.3f,%.3f heading %.3f",o.x,o.y,o.z,o.heading)
        local function none()
            l.verdict="none"
            l.line=l.over and string.format("no place level with where they stand or with the ground under them, %.2f or %.2f m away",STAND.reach_m,STAND.far_m)
                or string.format("no level, clear place %.2f m away",STAND.reach_m)
            return true
        end
        if not l.next then
            local g,why=stand_ground(o);if not live() then return false end
            if not g then l.verdict,l.line="unknown","the rays cannot say round "..at..": "..why;return true end
            local over=o.y-g
            at..=string.format(", ground %.3f, %.3f m under the rider",g,over)
            if over<STAND.over_min_m then
                -- Under the band the ray found something higher than a standing rider's feet under their root (inside
                -- their legs); no trial has read one, so the look cannot say and the Return asks with Y as at 4b3d061d.
                l.verdict,l.line="unknown",string.format("the rays cannot say round %s: a rider standing on foot reads %.2f to %.2f m over it",
                    at,STAND.over_min_m,STAND.over_max_m)
                return true
            end
            l.ground=g
            if over>STAND.over_max_m then
                -- Over the band the ground under the root is lower than the rider's feet: they are not standing on level
                -- ground, and stand at about their reported height less root_m. No Y is pressed here: t119 and t126 (on
                -- 4b3d061d) asked with Y here, and the game kept the rider on foot (1.150 m) and answered with a fall
                -- (1.014 m). The search starts on this tick.
                l.over,l.s=true,o.y-STAND.root_m;l.start=l.s
                trace(string.format("%s: round %s: a rider standing on level ground reads %.2f to %.2f m over it, so they stand at about %.3f (their height less %.3f m) and not on level ground; no Y here: looking for a place level with where they stand, then one level with the ground under them, %.2f m then %.2f m away.",
                    head,at,STAND.over_min_m,STAND.over_max_m,l.s,STAND.root_m,STAND.reach_m,STAND.far_m))
            else
                local verdict,said=stand_ring(o,g,live);if not live() then return false end
                if verdict=="level" then
                    l.verdict,l.line="level",string.format("level ground within %.2f m of %s",STAND.ring_m,at);return true
                end
                if verdict~="search" then l.verdict,l.line="unknown","the rays cannot say round "..at.." ("..said..")";return true end
                l.start=g
                trace(string.format("%s: the ground within %.2f m of %s is not level (%s); looking %.2f m away.",
                    head,STAND.ring_m,at,said,STAND.reach_m))
            end
            local ok,reach,deg=stand_places(o,l,head,live);if not live() then return false end
            if ok=="unknown" then l.verdict,l.line="unknown",string.format("the rays cannot say at %.2f m, %+d deg",reach,deg);return true end
            l.next,l.stage=1,"way"
            if #l.order==0 then return none() end
            return false
        end
        local r=stand_rider();if not live() then return false end
        if stand_moved(r,o) then l.verdict,l.line="moved","the rider moved or stopped standing during the search";return true end
        -- The search is from where the look began (o), not from the read just made, which may be up to move_m off it.
        local p=l.order[l.next]
        local found,why
        if l.stage=="way" then
            found,why=stand_way(o,l,p,live);if not live() then return false end
            if found=="clear" then l.stage="spot";return false end
        elseif l.stage=="spot" then
            found,why=stand_spot(o,l,p,live);if not live() then return false end
            if found=="place" then l.stage="board";return false end
        else
            found,why=stand_board(o,p,live);if not live() then return false end
        end
        if found=="unknown" then l.verdict,l.line="unknown",string.format("the rays cannot say at %.2f m, %+d deg",p.reach,p.deg);return true end
        if found=="place" then
            l.verdict="place"
            if l.over then
                -- The target is the place's own ground and the standing root height t101 measured, not the rider's
                -- reported y: that y is what the band could not trust.
                local ty=p.y+STAND.root_m
                l.place={x=p.x,y=ty,z=p.z,deg=p.deg,heading=o.heading,reach=p.reach}
                l.line=string.format("a place level with %s at %.3f,%.3f,%.3f (%.2f m at %+d deg), its ground %.3f: %+.3f m from where they stand and %+.3f m from the ground under them; sent at its ground and %.3f m",
                    p.kind=="stand" and "where they stand" or "the ground under them",p.x,ty,p.z,p.reach,p.deg,p.y,p.y-l.s,p.y-l.ground,STAND.root_m)
            else
                -- The target keeps the rider's own height over the ground, as t101 sent it by hand (the rider's reported
                -- y over a place level with their ground) and the game put the rider on the board there.
                local ty=o.y+(p.y-l.ground)
                l.place={x=p.x,y=ty,z=p.z,deg=p.deg,heading=o.heading,reach=p.reach}
                l.line=string.format("a level, clear place at %.3f,%.3f,%.3f (%.2f m at %+d deg), its ground %.3f",p.x,ty,p.z,p.reach,p.deg,p.y)
            end
            return true
        end
        trace(string.format("%s: the place %.2f m away at %+d deg is refused: %s.",head,p.reach,p.deg,why))
        l.next+=1;l.stage="way"
        if l.next>#l.order then return none() end
        return false
    end
    -- The placement: one teleport a Return, burned before it is sent, with on_board=true. Every teleport this mod sends
    -- says on_board=true (handback_step's too), never false: the engine keeps the option for later teleports that leave
    -- it out, the game's own among them, and in t92 one sent after an on_board=false teleport took a rider who was on the
    -- board off it (act 4). The placement goes where the look found its place, facing the rider's own heading, and only
    -- while the rider still stands where the look was made. Refused, it moved no one: the Return asks with Y now and
    -- keeps the measured placement. Any other answer that is not a plain yes may have moved the rider: Y now, without it.
    -- Queued, the measured placement is not sent, as it would put the board back where the bike stopped, against the
    -- step, where t92's act 2 hopped and rolled. True when the Return asks with Y now, false while it waits.
    local function place_send(version,now)
        local s,l=stand,stand.place_look
        local q=l.place
        local function live() return generation==version and not cancelled and not unloaded and return_pending end
        local where=string.format("%.3f,%.3f,%.3f (%.2f m at %+d deg) heading %.3f",q.x,q.y,q.z,q.reach,q.deg,q.heading)
        local r=stand_rider();if not live() then return false end
        if stand_moved(r,l.origin) then
            s.phase="closed";trace("Return look: the rider moved or stopped standing since the look; no placement to "..where..".")
            return true
        end
        s.phase,s.sent,s.pending_seen,s.sent_ms="waiting",true,false,now -- burned before the callback; never sent again
        local sent=call(R.skater and R.skater.teleport,vector.create(q.x,q.y,q.z),q.heading,{on_board=true})
        if not live() then return false end
        if sent[1] and sent.n==3 and sent[2]==false and type(sent[3])=="string" then
            s.phase="closed"
            trace("Return look: the placement on the board at "..where.." was refused: "..text(sent[3],"refused").."; it is not sent again.")
            return true
        end
        if not sent[1] or sent.n~=2 or sent[2]~=true then
            s.phase="closed"
            trace("Return look: the placement on the board at "..where.." gave no plain answer; it is not sent again.")
        else trace("Return look: placing the rider on the board at "..where.."; queued.") end
        if return_plan then
            trace("Return placement not sent: the rider was placed on the board clear of the ground where the bike stopped.")
            return_plan,return_position=nil,nil
        end
        return s.phase=="closed"
    end
    -- Run before each stock request of a Return, once the controls are let go and no request is under way: true when
    -- the request may go now, false to wait a tick (or when the Return ended). Its first look is made on the request's
    -- own tick, so on level ground, or where the rays cannot say, the request goes on that tick as at ca345253. A
    -- search takes up to three ticks a place, at most 24 more ticks in the band and 48 over it. A placement chosen after a request the game kept on foot
    -- (stand.phase "place") is sent on the tick that request's retry would have gone. stand.final: that request was the
    -- fifth, so a placement that leaves the rider on foot ends in the fifth request's stop, as before.
    local function stand_step(version)
        local s=stand
        local function live() return generation==version and not cancelled and not unloaded and return_pending end
        local function go()
            if s.final then s.final=false;stock_stop();return false end
            return true
        end
        local now=clock();if not now or not live() then return false end
        if s.phase=="place" then
            local asked=place_send(version,now);if not live() then return false end
            return asked and go()
        end
        if s.phase=="closed" then return go() end
        if s.phase=="open" then
            local r=stand_rider();if not live() then return false end
            -- Not standing on foot now: this request goes as before, and the look waits for one that finds them standing.
            if not r then return true end
            s.look={origin=r};s.looks+=1;s.phase="look"
        end
        -- A look after a failed Y (stand.again, set where the request's answer is read in return_step), from where the
        -- rider stands once they are on foot again. Not standing yet: a request left goes as before, and the look waits
        -- for one that finds them standing; after the fifth, the old stop at once, as at 4b3d061d.
        if s.phase=="again" then
            local r=stand_rider();if not live() then return false end
            if not r then
                if s.final then s.phase="closed";return go() end
                return true
            end
            s.look={origin=r,label="Return look, after a Y that ended "..s.again};s.looks+=1;s.phase="look"
        end
        local done=look_step(s.look,version);if not live() then return false end
        if not done then return false end
        s.last,s.phase=s.look,"closed"
        local head=s.look.label or "Return look"
        if s.look.verdict=="place" then
            trace(head..": "..s.look.line..".")
            s.place_look,s.phase=s.look,"place"
            local asked=place_send(version,now);if not live() then return false end
            return asked and go()
        end
        if s.final then trace(head..": "..s.look.line.."; no request is left.");return go() end
        trace(head..": "..s.look.line.."; asking for the board with Y.")
        return true
    end
    -- While a request's switch settles, the look made again from where the game leaves the rider (in t87 the Y glided
    -- them onto the kerb's top), ready for the request's answer: once the rider has stood still for settle_ms over
    -- settle_samples reads, one look from there, made again if they move. It casts rays and reads the rider, and nothing
    -- else, so the request's own calls are unchanged. None once a placement has been sent, and at most looks a Return.
    local function stand_watch(version,now)
        local s=stand
        if not now or s.off or s.sent or s.phase~="closed" and s.phase~="again" then return end
        local r=stand_rider();if generation~=version or cancelled or unloaded or not return_pending then return end
        local l=s.watch
        if l and stand_moved(r,l.origin) then s.watch,l=nil,nil end
        if not r then s.still=nil;return end
        if l then
            if l.verdict then return end
            if look_step(l,version) and generation==version and not cancelled and not unloaded then
                if l.verdict=="moved" then s.watch=nil;return end
                s.last=l
                trace("Return look, a request under way: "..l.line..".")
            end
            return
        end
        if s.looks>=STAND.looks then return end
        local still=s.still
        if not still or stand_moved(r,still.origin) or now-still.last>STAND.gap_ms then
            s.still={origin=r,first=now,last=now,n=1};return
        end
        still.last=now;still.n+=1
        if now-still.first<STAND.settle_ms or still.n<STAND.settle_samples then return end
        s.still=nil;s.watch={origin=still.origin};s.looks+=1
        if look_step(s.watch,version) and generation==version and not cancelled and not unloaded then
            s.last=s.watch;trace("Return look, a request under way: "..s.watch.line..".")
        end
    end
    -- The rider after the placement: "board" (state 100), "stall" (402) or "foot" (504), each not ragdolled and on the
    -- ground, with a position; nil otherwise. The telemetry read is the second answer.
    local function stand_read()
        local t=call(R.skater and R.skater.telemetry)
        local w=t[1] and t.n==2 and plain(t[2]) and t[2] or nil
        local watch=w and plain(w.watch) and w.watch or nil
        local g=call(R.skater and R.skater.get)
        local a=g[1] and g.n==2 and plain(g[2]) and g[2] or nil
        if not w or w.skater~=true or w.airborne~=false or not watch or watch.valid~=true or watch.ragdoll_known~=true
            or watch.ragdoll~=false or not a or typeof(a.position)~="vector" or not finite(a.position.x)
            or not finite(a.position.y) or not finite(a.position.z) or a.airborne~=false then return nil,w end
        -- 402: held in a stall on the board (state(), t142).
        local class=watch.state==100 and "board" or watch.state==504 and "foot" or watch.state==402 and "stall" or nil
        return class,w,a.position
    end
    -- The wait for the placement: done once the game is done with the teleport (its pending flag read true and then
    -- false, or false queue_ms after the send when pending was never read, as handback_step counts it). The flag reads
    -- the live SDK queue and game manager: a request queued for 5 s before being dropped reads pending throughout.
    -- The merged runtime sends on the plugin's tick; t571/t590 (2026-11-23) read this look's short pending interval.
    -- The rider must then read the same way, on the board, held in a stall on it or standing on foot, for settle_ms
    -- over settle_samples reads with no gap over gap_ms; at most wait_ms after the send. The Return then goes on from
    -- where the rider is: on the board or held in a stall on it it ends on the skateboard (return_step), on foot it
    -- asks with Y. A Cancel or an unload meanwhile leaves the teleport queued (Entry's cancel and unload). True
    -- when done.
    local function stand_wait(version,now)
        local s=stand
        if not now then return false end
        if now-s.sent_ms>=STAND.wait_ms then
            s.phase="closed"
            trace("Return look: the rider was not read settled "..STAND.wait_ms.." ms after the placement; the Return goes on from where they are.")
            return true
        end
        local class,w,p=stand_read();if generation~=version or cancelled or unloaded or not return_pending then return false end
        if w and w.teleport_pending==true then s.pending_seen=true end
        local done=w~=nil and w.teleport_pending==false and (s.pending_seen or now-s.sent_ms>=STAND.queue_ms)
        if not done or not class then s.settle_first,s.settle_last,s.settle_n,s.settle_class=nil,nil,0,nil;return false end
        if class~=s.settle_class or not s.settle_last or now-s.settle_last>STAND.gap_ms then
            s.settle_first,s.settle_n,s.settle_class=now,0,class
        end
        s.settle_last=now;s.settle_n+=1
        if now-s.settle_first<STAND.settle_ms or s.settle_n<STAND.settle_samples then return false end
        s.phase="closed"
        local q=s.place_look.place
        trace(string.format("Return look: the game is done with the placement; the rider is %s at %.3f,%.3f,%.3f, %.3f m from it%s.",
            class=="board" and "on the board" or class=="stall" and "on the board, held in a stall (state 402)," or "on foot",
            p.x,p.y,p.z,math.sqrt((p.x-q.x)^2+(p.z-q.z)^2),class=="foot" and "; asking for the board with Y" or ""))
        return true
    end
    local function return_step()
        local version=generation
        local started=clock()
        local open=switch_possible()
        if generation~=version or cancelled or unloaded then return end
        -- Capture can owe held controls long after a fall. Observe the rider even
        -- while that cleanup is pending, so its ordinary Return clock and prompt
        -- do not keep the pre-fall state. This read grants no effect or stock input.
        local observed,down,get_up,stall,ledge=state();if generation~=version or cancelled or unloaded then return end
        -- A stall is counted from this read, every tick, so a rider held in one is known by the end of the tick.
        if stall and started then
            if not return_stall or started-return_stall.last>STAND.gap_ms then return_stall={first=started,last=started,n=1}
            elseif started>return_stall.last then return_stall.last=started;return_stall.n+=1 end
        else return_stall=nil end
        -- For the HUD and the log only: how long the rider has been on the board at a kerb or ledge after the Return's
        -- Y (stand.ledge), and how long held still there (stand.held: the same state and state-change count, no faster
        -- than still_mps, within move_m of where the window began). In t918 and t920 A and the stick did nothing in such a
        -- hold and the game's Y stepped the rider off at once; in t930 that Y let the Return go on by itself. Before the
        -- Y the rider is on foot, so such a read is not a rider on a kerb. Nothing here changes what the Return does.
        -- A 402 hold starts no still window: the stall rule below ends the Return on the board by itself once the
        -- switch has settled, so a 402 held line could only show inside the settle, telling the rider to press a Y
        -- that would step them off a Return about to finish there (the round fourteen review). It still slides.
        if stand and started and stock_attempted and ledge then
            local l,h=stand.ledge,stand.held
            if not l or started-l.last>STAND.gap_ms then l={first=started,last=started};stand.ledge=l
            elseif started>l.last then l.last=started end
            if not l.said and started-l.first>=STAND.still_ms then
                l.said=true
                trace(string.format("Return: the rider is on the board in state %d at %.2f m/s for 1 s (not ragdolled, not in the air); the Return waits for them.",
                    ledge.watch.state,ledge.speed))
            end
            local p=ledge.position
            if h and ledge.speed<=STAND.still_mps and ledge.watch.state==h.state and ledge.watch.changes==h.changes
                and math.sqrt((p.x-h.at.x)^2+(p.z-h.at.z)^2)<=STAND.move_m and started-h.last<=STAND.gap_ms then
                if started>h.last then h.last=started;h.n+=1 end
            elseif ledge.speed<=STAND.still_mps and ledge.watch.state~=402 then
                h={first=started,last=started,n=1,state=ledge.watch.state,changes=ledge.watch.changes,at=p};stand.held=h
            else h=nil;stand.held=nil end
            if h and not h.said and started-h.first>=STAND.still_ms and h.n>=STAND.still_samples then
                h.said=true
                trace(string.format("Return: the rider is on the board in state %d, held still for 1 s (%.2f m/s, moved %.3f m); the game's Y steps them off, and the Return waits for that.",
                    h.state,ledge.speed,math.sqrt((p.x-h.at.x)^2+(p.z-h.at.z)^2)))
            end
        elseif stand then stand.ledge,stand.held=nil,nil end
        -- Held: read in a stall on this tick's read and on every tick for settle_ms over settle_samples reads.
        local function stall_held()
            return return_stall~=nil and return_stall.last==started and started-return_stall.first>=STAND.settle_ms
                and return_stall.n>=STAND.settle_samples
        end
        -- Unswitchable states, ragdoll and airtime pause the ordinary Return
        -- budget. The get-up prompt needs separate positive fall evidence.
        -- Upright stock with a control held still counts toward RETURN_LIMIT_MS.
        local was_down=return_down
        return_down=observed==nil or down
        return_get_up=get_up==true
        -- Logged once per spell down, so a trial can tell a crash's wait from an ordinary Return passing through.
        if return_down and not was_down then
            trace("Return waits for the rider: "..(observed==nil and "neither on the board nor on foot" or "ragdolled or in the air")..".")
        end
        -- A request's rider seen down while it was under way, so its answer is not told as one the game kept on foot.
        if return_down and stock_attempted then stand.down_seen=true end
        -- A request after a kept one that puts the rider on the board is no longer one the game kept on foot. In t895
        -- the rider read state 100 for half a second before the switch reported the board, and the HUD said they were
        -- kept on foot while they stood on it. Only the HUD reads kept, and an answer that keeps them on foot sets it again.
        if observed==100 and stock_attempted and stand then stand.kept=false end
        -- Only a tick that the game could take the switch at both ends counts toward the limit. Time in another
        -- window or a menu, when no Y may be sent, does not run out a Return that is waiting to send one. A gap
        -- between ticks, as when the game stops ticking out of focus, counts as no more than 250 ms.
        if started and return_seen and started>return_seen and open and return_open then
            local spent=math.min(started-return_seen,250)
            return_total+=spent
            if not was_down and not return_down then return_used+=spent end
        end
        return_seen,return_open=started,open
        if return_used>=RETURN_LIMIT_MS or return_total>=RETURN_HARD_MS then
            return_used,return_total,return_seen,return_open,return_down=0,0,nil,false,false
            fail("Return did not finish: "..text(known and latest.detail,"lifecycle unknown"));return
        end
        -- Only while the request's switch settles, after its Y was pressed and let go (equipment_transition.lua), so the
        -- look is made from where the game left the rider after that Y.
        if stock_attempted and known and plain(latest) and plain(latest.equipment) and latest.equipment.phase=="settling" then
            stand_watch(version,started)
            if generation~=version or cancelled or unloaded then return end
        end
        if not known or not clean(latest) then detail="Returning: waiting for confirmed cleanup; no stock input sent.";return end
        if return_plan and stock_attempted and not return_position.attempted then
            -- The stock press can end with no Y in the game: the SDK revokes or expires it in warmup while the
            -- controller is held. That transaction let go of everything and matched no target, and nothing has
            -- been placed, so this Return goes on without its placement, the same as one that measured no
            -- position. The ordinary path below finds the rider still on foot and re-arms the switch.
            local e=latest.equipment
            if plain(e) and (e.phase=="done" or e.phase=="idle") and e.retained==false and e.unloaded==false
                and e.storage_fault==false and e.outcome~="target_observed" and e.outcome~="unresolved" then
                return_plan,return_position=nil,nil
            end
        end
        if return_plan and stock_attempted then
                -- Stock's physical transition can replace its root. Place only
                -- AFTER that exact transaction has observed100 and cleared ACK.
                local e=latest.equipment
                local receipt=plain(e) and e.terminal_receipt or nil
                if not stock_attempted or not plain(e) or e.phase~="done" or e.outcome~="target_observed"
                    or e.initial_state~=504 or e.expected_state~=100 or e.retained~=false or e.acknowledged~=true
                    or e.qualified_transition~=true or e.current_transition~=true or e.unloaded~=false or e.storage_fault~=false
                    or not plain(receipt) or receipt.terminal~=true or receipt.claim_released~=true
                    or receipt.report_debt~=false or receipt.quarantined~=false then
                    fail("Matched clean stock100 target and ACK required before Return placement.");return
                end
                local ready,why=handback_step(version)
                if generation~=version or cancelled or unloaded then return end
                if not ready and why=="unplaced" then
                    -- The switch matched its target, so the rider is on the board, but too late to place them. The
                    -- Return goes on as one that measured no position: the rider stays where the switch left them and
                    -- the ordinary path below finishes on the skateboard.
                    trace("Return placement skipped: the stock switch finished too late in its 20 s window.")
                    return_plan,return_position=nil,nil
                elseif not ready and why=="stalled" then
                    -- Nothing has been placed. A stall that holds is the rider on the board: the Return goes on
                    -- without its placement and the ordinary path below ends it on the skateboard. A shorter one waits,
                    -- and a 100 after it is placed as before.
                    if not stall_held() then return end
                    trace("Return placement skipped: the rider is held in a stall on the board (state 402).")
                    return_plan,return_position=nil,nil
                elseif not ready and why=="settled" then
                    -- The game is done with the placement and the rider has held on the board for a second, off the
                    -- target. Waiting out the 20 s left them standing in the road in loop7, so the Return finishes
                    -- where they are now, as below, and the next Mount surveys that ground.
                    -- "Done with" rather than "placed": the SDK may have dropped the request instead of carrying it out.
                    trace("The game is done with the Return placement, off its target ("..text(return_position.diagnostic,"pose unknown")
                        .."); the rider is on the board, so the Return finishes there.")
                    return_plan,return_position=nil,nil
                elseif not ready and why=="unconfirmed" then
                    -- The game placed the rider, or dropped the placement, and in the whole 20 s the rider neither held
                    -- still at the target nor held on the board for a second: in the air, grinding, down or off the
                    -- board at the end, as the slammed rider of loop7 was, or only just back on it. Where they are is where the Return goes on from: the ordinary path
                    -- below waits for them to get up, and the next Mount surveys that ground.
                    trace("Return placement not confirmed in its 20 s window ("..text(return_position.diagnostic,"pose unknown")
                        .."); the Return goes on from where the rider is.")
                    return_plan,return_position=nil,nil
                elseif not ready then
                    if why~="pending" then
                        return_position.phase="blocked";return_position.reason=why
                        return_position.unknown=return_position.unknown or return_position.queued and not return_position.observed
                        fail(why..(return_position.diagnostic and "; "..return_position.diagnostic or ""))
                    end
                    return
                end
        end
        -- During a queued placement handback_step tolerates missing/transient
        -- samples without admitting an effect. A queued placement reaches this
        -- fresh state check and final Return path only after its actual100
        -- convergence, once the game is done with it and the rider has held on
        -- the board for a second ("settled"), or at the deadline once a fresh
        -- read says the game no longer has it pending ("unconfirmed"). The last
        -- two drop the plan.
        -- The placement's wait (stand_wait): nothing else of the Return runs until the game is done with it.
        if stand.phase=="waiting" then
            local done=stand_wait(version,started)
            if generation~=version or cancelled or unloaded or not done then return end
        end
        local still_down,still_get_up,stalled
        observed,still_down,still_get_up,stalled=state();if generation~=version or cancelled or unloaded then return end
        -- A rider held in a stall is on the board: read so on this read and on every tick for settle_ms over
        -- settle_samples reads, the Return ends on the skateboard as on state 100, whether a placement or a Y put them
        -- there. In t145 a rider placed on the board read state 402 for the 37 s to the trial's end, through A and the
        -- left stick held forward, and the Return waited on them (it would have run to RETURN_HARD_MS). A 402 read for
        -- less than that, then 100 or 504, goes on as either.
        local held=observed==nil and stalled and stall_held()
        if observed==nil and not held then return end
        if held then
            trace(string.format("Return: the rider is on the board, held in a stall (state 402, not ragdolled, not in the air) for %.0f ms; the Return ends on the skateboard.",
                started-return_stall.first))
        end
        if observed==100 or held then
            if return_plan and (not stock_attempted or return_position.observed~=true) then return_plan,return_position=nil,nil end
            return_pending=false
            if two_cycle and mount_left() then
                local ready=call(owner.can_prepare_next_mount,owner)
                if generation~=version or cancelled or unloaded then return end
                if not ready[1] or ready[2]~=true then
                    recover_pending=false
                    phase,detail="spent",no_body() or "Skateboard observed; prior cycle did not qualify a clean successor. No further attempt."
                    return
                end
            end
            phase,detail="skateboard",two_cycle and mount_left() and "Skateboard observed. Mount first obtains on-foot504 again." or "Skateboard observed; the bounded attempts are spent."
            return
        end
        if stock_attempted then
            -- Pressing something during the switch ends it on foot. A few more goes before giving up.
            stock_retries+=1
            -- The game took this request's Y (the switch settles only after a confirmed press and release) and kept the
            -- rider standing on foot for the whole settle, as it did t87's first two requests beside the kerb. If the
            -- look made while it was under way (stand_watch) found a place from where the rider still stands, and no
            -- placement has been sent in this Return, the board is given by placement on the tick the next request
            -- would have gone, in its place; it costs no try. Anything else, and the Return goes on exactly as before.
            -- Any request that ended without the board is a failed Y, whatever its reason: kept on foot to the settle's
            -- deadline (t87, t119), a fall (t126's first: fall_observed), or the deadline (t126's second). In t126 (on
            -- 4b3d061d) the Return then pressed Y again 18 s after the fall, from where it left the rider, with no look,
            -- and the board came only 66 s after the get-off, by the game's own doing. So once the rider stands on foot again the board is given by
            -- placement from a look made where they now stand, in place of the next Y; it costs no try, and one
            -- placement a Return stays the rule. No look is made again from a spot whose last look said level or found
            -- no place, nor after a request whose own look (stand_watch) was made where the rider now stands, and the
            -- Return goes on as before; so on level ground every Y, stop and teleport is the one it was at 4b3d061d
            -- (the level-ground rows of Test/two_cycle_entry_tests.lua). Its SDK reads are not all 4b3d061d's: the
            -- rider is read here at the answer of every failed Y, whatever its reason (stand_rider: one telemetry read,
            -- and one skater.get when they stand on foot), where 4b3d061d read them so only after a Y the game kept on
            -- foot; a rider down at the answer is read again before the next Y (stand_step, "again"); and a look that
            -- could not say, or one from where the rider no longer stands, is made again, with its rays and its own
            -- reads of the rider. Round 5's regression review traced these against 4b3d061d: with rays, five falls or
            -- five interrupted presses add five telemetry and five skater.get reads, four slumps four telemetry reads;
            -- with no rays, two telemetry, two skater.get and one probe a fall.
            local e=latest.equipment
            local why=plain(e) and type(e.reason)=="string" and text(e.reason,"unknown") or "unknown"
            -- For the HUD only (stock_stop, help_line). A Y the SDK refused for want of the controller marks the Return,
            -- any other answer clears that but readiness_lost, which leaves it: t848's four refusals were followed by
            -- readiness_lost with the game out of focus. kept is set below only for a Y the game kept on foot.
            if stand then
                local gone=why:match("^request_refused:(.+)$")
                if gone and SOURCE_GONE[gone] then stand.pad_lost=true elseif why~="readiness_lost" then stand.pad_lost=false end
                stand.kept=false
            end
            local final=stock_retries>STOCK_RETRIES
            local again=not stand.off and not stand.sent and (stand.phase=="closed" or stand.phase=="again") and stand.looks<STAND.looks
            if not still_down then
                local r=stand_rider();if generation~=version or cancelled or unloaded then return end
                local l=stand.watch
                local fresh=l and l.verdict and not stand_moved(r,l.origin) and l or nil
                local last=stand.last
                -- No look is made while a request settles once a placement has been sent (stand_watch), and each request
                -- clears the last one's, so a fresh look here is always from before any placement.
                local place=fresh and fresh.verdict=="place"
                -- A look already made from here needs no other: this request's own (made from where the Y left the
                -- rider, whatever it said), or the last one, if the rider stands where it was made and it said level or
                -- found no place. One from before the Y that could not say, or from where the rider no longer stands, is
                -- made again. Each look counts toward STAND.looks.
                local seen=fresh~=nil or last~=nil and not stand_moved(r,last.origin) and (last.verdict=="level" or last.verdict=="none")
                -- After the fifth, only a rider read standing is looked at: the look is made on this tick (below), and
                -- with no rider to look from the old stop comes on this tick, as it did at 4b3d061d.
                local look=not place and again and not seen and (r~=nil or not final)
                local suffix=place and "; giving the board by placement instead of asking again"
                    or look and "; looking again from where they stand before "..(final and "the Return stops" or "the next Y") or ""
                local now_at=r and string.format(", now at %.3f,%.3f,%.3f",r.x,r.y,r.z) or ""
                if why=="settle_deadline" and not stand.down_seen then stand.kept=true;trace("The game kept the rider on foot after the Return's Y"..now_at..suffix..".")
                elseif why=="settle_deadline" then trace("The Return's Y ran to the settle's deadline (settle_deadline) with the rider down; they are on foot again"..now_at..suffix..".")
                elseif why=="fall_observed" then trace("The Return's Y ended in a fall (fall_observed); the rider is on foot again"..now_at..suffix..".")
                else trace("The Return's Y ended without the board ("..why.."); the rider is on foot"..now_at..suffix..".") end
                if place then
                    stand.place_look,stand.phase,stand.final=fresh,"place",final
                    stock_attempted=false;return
                end
                if look then
                    stand.phase,stand.again,stand.final="again",why,final;stock_attempted=false
                    -- After the fifth no request follows, so the look starts now: where it says level or cannot say
                    -- (both on its first tick), the old stop comes on the tick it came at 4b3d061d. A search takes
                    -- further ticks, and goes on in stand_step once the controls are let go.
                    if final then stand_step(version) end
                    return
                end
                if stand.phase=="again" then stand.phase="closed" end
            elseif again and not final then
                -- Down at the answer (ragdolled or in the air): the look waits for them to stand (stand_step), and the
                -- next Y goes as before if they are still down when it would. After the fifth request the old stop
                -- comes at once, as at 4b3d061d: at 804b3609 the look waited here for a rider who stayed down, to the
                -- Return's 180 s hard limit (RETURN_HARD_MS).
                stand.phase,stand.again,stand.final="again",why,final;stock_attempted=false;return
            end
            if final then stock_stop();return end
            stock_attempted=false;return
        end
        if not environment(false) then return end
        if generation~=version or cancelled or unloaded then return end
        local retry_clock=clock()
        if stock_retry_at and (not retry_clock or retry_clock<stock_retry_at) then return end
        -- The stock switch fails if the rider is still holding anything, and someone who has just crashed usually is.
        if not pad_released() then detail="Let go of the controls to go back to the skateboard.";return end
        local go=stand_step(version)
        if generation~=version or cancelled or unloaded or not go then return end
        if return_plan then
            local now=clock()
            if generation~=version or cancelled or unloaded then return end
            if not now or now<return_plan.stop_ms or now+5100>=return_plan.expires_ms then
                return_plan,return_position=nil,nil
            end
        end
        stock_attempted=true -- One existing equipment transaction, never a per-tick pulse.
        stand.watch,stand.still,stand.down_seen=nil,nil,nil -- each request's answer is read against a look made while it was under way
        local out=call(owner.request_stock_toggle,owner,slot)
        if generation~=version or cancelled or unloaded then return end
        if not out[1] or out[2]~=true then
            -- Still moving or just landed: no transaction started, so this tries again as the rider settles. Core
            -- refuses a rider still down after a crash (bike_runtime_core.lua request_stock_toggle), and the read above
            -- has already kept that wait out of the Return's time.
            stock_attempted=false;stock_retry_at=(clock() or 0)+STOCK_RETRY_MS;detail="Waiting for the rider to settle.";return
        end
        return_down=false
        phase,detail="returning","Stock transition armed. Release all controls and wait for the skateboard."
    end
    local function reset_second_quiet()
        second_quiet_at,second_quiet_last,second_quiet_samples=nil,nil,0
    end
    local function second_quiet(now,expected)
        expected=expected or 100
        -- This aggregate pad observation can only delay admission. It proves no
        -- selected-slot identity or native consumption; the original equipment
        -- owner still supplies every selected-slot baseline, pulse and ACK guard.
        local pad=call(R.input and R.input.gamepad)
        local a=call(R.skater and R.skater.get)
        local telemetry=call(R.skater and R.skater.telemetry)
        local p,w=pad[2],telemetry[2]
        local watch=plain(w) and w.watch or nil
        if not pad[1] or pad.n~=2 or not plain(p) or not plain(p.buttons)
            or not a[1] or a.n~=2 or not plain(a[2]) or type(a[2].airborne)~="boolean"
            or not telemetry[1] or telemetry.n~=2 or not plain(w) or w.skater~=true
            or type(w.airborne)~="boolean" or type(w.teleport_pending)~="boolean"
            or not plain(watch) or watch.valid~=true or not finite(watch.state)
            or watch.state<0 or watch.state%1~=0 or watch.state>4294967295
            or watch.ragdoll_known~=true or type(watch.ragdoll)~="boolean" then
            fail("Fresh released controls and grounded stock readiness unavailable.");return false
        end
        local released=true
        for _,name in {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"} do
            if type(p.buttons[name])~="boolean" then fail("Pad release observation is malformed.");return false end
            released=released and not p.buttons[name]
        end
        for _,name in {"left_x","left_y","right_x","right_y"} do
            if not finite(p[name]) or math.abs(p[name])>32768/32767 then fail("Pad stick observation is malformed.");return false end
        end
        for _,name in {"left_trigger","right_trigger"} do
            if not finite(p[name]) or p[name]<0 or p[name]>1 then fail("Pad trigger observation is malformed.");return false end
        end
        -- Match the SDK's circular XInput rest thresholds, including noise.
        released=released and p.left_x^2+p.left_y^2<=(7849/32767)^2
            and p.right_x^2+p.right_y^2<=(8689/32767)^2
            and p.left_trigger<=30/255 and p.right_trigger<=30/255
        if expected==504 and (watch.state~=504 or watch.ragdoll) then
            fail(second_onfoot and "Observed on-foot preparation lost its504 baseline."
                or "Terrain retry lost its acknowledged on-foot504 baseline.");return false
        elseif expected==100 and (watch.state==504 or watch.state==300 or watch.ragdoll) then
            local sample="state "..tostring(watch.state).." ragdoll "..tostring(watch.ragdoll)
            if second_recovering then
                -- The remount after a crash waits for a rider the game has not put on the board yet: in the user's
                -- crash of 2026-11-02 the board read once, then the rider read off it 1.1 s later. This waits, with
                -- the quiet window started again, inside the step-off's existing 60 s admission deadline.
                -- A rider standing on foot does not go back to the board by themselves: the HUD asks for Y (help_line).
                if not second_off_board then trace("Recover step-off waits for the board: "..sample..".") end
                local standing=watch.state==504 and watch.ragdoll==false
                if standing and not (second_off_board and second_off_standing) then second_off_since=now end
                second_off_board,second_off_standing=true,standing
                reset_second_quiet();return false
            end
            trace("Step-off sample off the board: "..sample..".")
            fail("Attempt two lost its stock100 baseline before admission.");return false
        end
        if expected==100 then second_off_board=false end
        if not released or watch.state~=expected or a[2].airborne or w.airborne or w.teleport_pending then
            reset_second_quiet();return false
        end
        if not second_quiet_last or now<=second_quiet_last or now-second_quiet_last>250 then
            second_quiet_at,second_quiet_samples=now,1
        else second_quiet_samples+=1 end
        second_quiet_last=now
        return now-second_quiet_at>=(expected==504 and SECOND_ONFOOT_QUIET_MS or SECOND_QUIET_MS) and second_quiet_samples>=10
    end
    local function second_terrain_step(now)
        local version=generation
        if not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000 then
            fail("Second Mount admission deadline expired; no terrain retry.");return
        end
        if now-prep_at>=30000 then fail("Preparation timed out; no mount was requested.");return end
        if not environment(false) then reset_second_quiet();return end
        if generation~=version or cancelled or unloaded then return end
        local quiet=second_quiet(now,504)
        if generation~=version or cancelled or unloaded then return end
        if not quiet then
            if phase~="blocked" then detail="Release controls and settle on acknowledged504 before the new full terrain survey." end
            return
        end
        local clear=preflight_clear()
        if generation~=version or cancelled or unloaded then return end
        if not clear then fail("Second preflight owner or acknowledged504 proof lost; no retry.");return end
        local checked=clock()
        if not checked or generation~=version or cancelled or unloaded then return end
        if checked<second_admitted_at or checked-second_admitted_at>=60000 then
            fail("Second Mount admission deadline expired; no terrain retry.");return
        end
        second_terrain_pending=false -- no Y, archive or admission callback here
        prep_step(checked)
    end
    -- A remount after a crash whose step-off ran out of time with the rider off the board says plainly what to do.
    local function second_expired(why)
        local stranded=phase=="stepping_off" and second_recovering and second_off_board
        fail(why)
        if stranded then blocked_help="off_board";announce(words.off_board) end
    end
    -- t60, t75 and t76 (2026-11-15): after a ride and a Return, the player's LB + A on the board passed the step-off's
    -- quiet and armed its stock switch. The chord's own A had pushed the skateboard: the TRIAL_JOINTS root (joint 1)
    -- stood still until the press, then moved off, and the rider rolled off the raised pavement beside the trial spot,
    -- a drop of 0.31 to 0.38 m in the root's height, reading in the air for 0.10 to 0.12 s (TRIAL_DOWN: state 200,
    -- 201 in the air, 100 in the air, 100 on the ground; it logs only once the Mount has stopped, so that the drop
    -- began as the switch armed or began its baseline is from the times). Where the rider stood fits when the drop
    -- came: t60, t75 and t76 started at z 1066.455 and dropped after the quiet, while t70 and t74 started at
    -- z 1066.849, 0.4 m nearer the edge, dropped inside the quiet, and their first press rode. That is not isolated:
    -- in t70 and t74 the earlier Mount had stopped by itself 0.6 s after it began (readiness lost; no ride and no
    -- Return), and the quiet lasted 1.55 to 1.57 s, not 0.87 s. In t60, t75 and t76 the switch
    -- saw its baseline change, or its arm's state change, and sent no Y; Core then answered STEP_STOP and the Mount
    -- ended blocked. The same chord about 8 s later rode. So the step-off asks again by itself, once a Mount, when
    -- that is all that happened: Core's answer is STEP_STOP, the switch ended before its Y (its attempt unchanged, so
    -- its arm ended, or one attempt on that ended baseline_changed, which the switch answers before it asks for any
    -- Y), the game is in plain play, and the rider is on the board, on the ground or in the air, not down. The repeat
    -- waits for a new quiet on the board, as the first did; if the rider is off the board or down, or has not had that
    -- quiet within STEP_RETRY_MS, it ends as before. t83 (22:56:17.578, the same spot at z 1066.456) shows the repeat
    -- after an arm that ended: the root had rolled 0.9 m by 22:56:18.312 and dropped 0.35 m by 18.812, the arm
    -- ended at 18.465 with state 200, and the one press rode at 22:56:23.799 with one pulse.
    local STEP_STOP="Fresh target and equipment ACK required"
    local STEP_RETRY_MS=3000
    -- t141 (2026-11-16 21:20:21.906): the step-off's one Y request was refused by ReSkate as busy (gear=done/failed/
    -- request_refused:busy), and the Mount ended "Stopped: Fresh target and equipment ACK required" and blocked, with no
    -- ask-again, as the test above admits only a switch that ended before it asked. A refusal is ReSkate's answer to
    -- the request itself: pulse() answered no handle and a reason (plugin_api_input_pulse.cpp request, from
    -- native_input_pulse.cpp request, which refuses before it makes any entry or presses anything), so no Y went out.
    -- The step-off asks again once, under the same guards as above, for the reasons that read in ReSkate's code as a
    -- moment's state rather than a lasting one: busy (the input gate, another press of the pulse service, or the
    -- actor's control word held for one call; what held it in t141 is not known, and a lasting cause is not ruled
    -- out, which is why it is asked again only once), client_tick_stale (the client tick over 250 ms old, as in a long
    -- frame) and rate_limited (the service's starts of the last 1000 ms). Every other reason is not asked again: a menu,
    -- focus, the controller, the actor, capacity, the clock, cleanup_pending (which leaves a revoked entry behind) or a
    -- reason ReSkate does not name.
    -- An answer that is not a known refusal (pulse raised, or a handle came back) is the adapter's unknown outcome,
    -- which keeps its duty (retained) and is never one of these.
    -- t905 (22:38:22.170): the second Mount's step-off was accepted, but the SDK revoked its Y before any
    -- press (status revoked, reason clock_unavailable, press_publications 0, first_rejection_mask 256), the switch ended
    -- no_confirmed_report_pair and the Mount stopped blocked with no Y sent. t637 had the same revoke on a Return, whose
    -- own retry asked again and rode. So that receipt is asked again too, once and under the same guards: the SDK's
    -- clock is a moment's state, like busy. Only it counts: in t611 to t917, 19 of 21 revokes came after a press (mask
    -- 1280 or 131072), and a second Y after a press could put the rider back on the board; reason interference before a
    -- press is the player touching the pad in the warmup, and an expired or cancelled pulse is not the SDK's clock.
    local STEP_REFUSED_AGAIN={busy=true,client_tick_stale=true,rate_limited=true}
    -- The reason ReSkate gave when it refused the step-off's request, read from the switch's status (equipment_runtime.lua
    -- status, request_result), or nil when its request was not refused that way.
    local function step_refusal(e)
        local r=plain(e) and plain(e.request_result) and e.request_result or nil
        if not r or r.known~=true or r.accepted~=false or type(r.reason)~="string" or r.reason=="" or e.retained~=false
            or e.phase~="done" or e.outcome~="failed" or e.reason~="request_refused:"..r.reason then return nil end
        return r.reason
    end
    -- A step-off whose request ReSkate refused as busy again, or whose ask-again did not come true in time, ends with no
    -- Y sent, the Mount given back and the rider left where the game has them; the Mount goes back to the skateboard,
    -- where the next press starts a new attempt, and the HUD says why for NOTICE_MS.
    local function step_busy(reason)
        fail("ReSkate refused the step-off's Y request ("..reason.."); no Y was sent.")
        phase,detail="skateboard","Skateboard observed. The step-off's request was refused; Mount asks again."
        announce(words.game_busy,"The Mount is back on the skateboard; the next press starts a new attempt.")
    end
    local BOARD_SIDE={[100]=true,[103]=true,[200]=true,[201]=true}
    local function board_side()
        local out=call(R.skater and R.skater.telemetry)
        local watch=out[1] and out.n==2 and plain(out[2]) and plain(out[2].watch) and out[2].watch or nil
        return watch~=nil and BOARD_SIDE[watch.state]==true and watch.ragdoll==false,watch and watch.state
    end
    local function step_off(now)
        local version=generation
        if second_prepare_pending then
            if step_retry and (now-step_retry.at>STEP_RETRY_MS or not board_side()) then
                if step_retry.refused then step_busy(step_retry.refused) else fail(step_retry.why) end
                return
            end
            if not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000 then
                second_expired("Second Mount admission deadline expired; no step-off request.");return
            end
            -- A menu or a control touched after the quiet passed starts a new quiet, and the step-off no longer waits
            -- for the hold but for that: hold_waiting ends, so hold_state() names 100 again and y_button.lua keeps Y
            -- from the game for it. Left set, Y stayed the game's through the quiet, which was 600 ms then. A Y
            -- pressed there stepped the rider off and ended the attempt (the second review of 1827ac54).
            if not environment(false) then reset_second_quiet();hold_waiting=false;return end
            if generation~=version or cancelled or unloaded then return end
            if not known or not clean(latest) then fail("Previous Return is no longer fully clean.");return end
            local quiet=second_quiet(now,second_onfoot and 504 or 100)
            if generation~=version or cancelled or unloaded then return end
            if not quiet then
                hold_waiting=false
                if phase~="blocked" then detail=second_onfoot and "Let go of the controls to mount here on foot."
                    or "Release controls and settle on stock100 before the single guarded step-off." end
                return
            end
            -- The step-off's own Y would be refused under a hidden button. The controls have just read released, so
            -- the hold can end at once; the quiet above still holds on the next tick, and the 60 s still runs.
            if held_input() then hold_waiting=true;return end
            hold_waiting=false
            -- Intent was spent at the Mount action. Release of that same chord
            -- must precede admission; preserve its original60s equipment arm.
            second_prepare_pending=false
            local gear=known and plain(latest) and plain(latest.equipment) and latest.equipment or nil
            step_attempt=gear and finite(gear.attempt) and gear.attempt or nil
            local prepared=call(second_onfoot and owner.prepare_next_onfoot or owner.prepare_next_mount,owner,slot,second_admitted_at)
            if generation~=version or cancelled or unloaded then return end
            if not prepared[1] or prepared[2]~=true then fail(text(prepared[3],"Second preparation refused."));return end
            detail=second_onfoot and "On-foot position observed. Keep controls released while the bike gets ready."
                or "Step-off armed once. Keep menus closed and controls released for the504 ACK."
            return
        end
        local out=call(owner.next_mount_ready,owner)
        if generation~=version or cancelled or unloaded then return end
        if not out[1] or out.n~=3 or type(out[2])~="boolean" then fail("On-foot preparation status unavailable.");return end
        if not out[2] then
            if out[3]=="pending" then return end
            local e=known and plain(latest) and plain(latest.equipment) and latest.equipment or nil
            -- Only the request this step-off made: one attempt on from the switch's attempt before it was asked.
            local refused=e and step_attempt and e.attempt==step_attempt+1 and step_refusal(e) or nil
            if refused then trace("Step-off's Y request refused by ReSkate: "..refused.."; no Y was sent.") end
            local again=refused~=nil and STEP_REFUSED_AGAIN[refused]==true and out[3]==STEP_STOP
            -- t905: this step-off's request, its receipt ended and acknowledged, revoked by the SDK's clock before any
            -- press was published (the comment at STEP_REFUSED_AGAIN). A missing count is not proof of none.
            local tr=e and plain(e.terminal_receipt) and e.terminal_receipt or nil
            local dropped=e~=nil and step_attempt~=nil and e.attempt==step_attempt+1 and e.phase=="done"
                and e.outcome=="failed" and e.reason=="no_confirmed_report_pair" and e.retained==false
                and e.acknowledged==true and tr~=nil and tr.terminal==true and tr.status=="revoked"
                and tr.reason=="clock_unavailable" and tr.press_publications=="0" and tr.claim_released==true
                and tr.report_debt==false and tr.quarantined==false
            local unsent=e and step_attempt and (e.attempt==step_attempt
                or e.attempt==step_attempt+1 and (e.reason=="baseline_changed" or again)) or dropped
            if not step_retried and out[3]==STEP_STOP and unsent then
                local plain_play=environment(false)
                if generation~=version or cancelled or unloaded then return end
                local on_board,read=board_side()
                if plain_play and on_board then
                    step_retried=true;step_retry={at=now,why=out[3],refused=again and refused or nil}
                    second_prepare_pending=true;reset_second_quiet()
                    trace("Step-off asked for again, once: "..(again and "ReSkate refused its request ("..refused..")"
                        or dropped and "the SDK ended its Y before any press (revoked, mask "
                        ..tostring(tr.first_rejection_mask)..")"
                        or "the stock switch ended before its Y ("
                        ..(e.attempt==step_attempt and "its arm ended" or "baseline_changed")..")")..", state "
                        ..tostring(read).."; no Y was sent.")
                    detail="Release controls and settle on stock100 before the single guarded step-off."
                    return
                end
            end
            -- Refused as busy again, or not asked again because the game was not in plain play or the rider not on the
            -- board at the decision: no Y went out, and the Mount ends without blocking.
            if again then step_busy(refused);return end
            fail(text(out[3],"On-foot preparation failed."))
            return
        end
        if state()~=504 or generation~=version or cancelled or unloaded then
            if generation==version and not cancelled and not unloaded then
                fail(second_onfoot and "Fresh observed on-foot target required."
                    or "Fresh acknowledged on-foot target required.")
            end
            return
        end
        prep_at=now;prep_last=nil;prep_calls=0;survey=nil;env_waiting=false
        phase,detail="preparing",second_onfoot and "Fresh on-foot504 observed. Checking the room here."
            or "On-foot504 + ACK observed. Preparing a fresh survey for attempt two."
    end
    -- What the player can do about cleanup that has not finished, or that nothing they do will help.
    local function waiting_text()
        local e=known and plain(latest) and latest.equipment
        local s=known and plain(latest) and latest.source
        if plain(e) and e.retained==true and e.phase~="done" then return words.let_go end
        if plain(s) and s.phase~="complete" and s.phase~="idle" then
            -- A release still waiting after the controller went away waits for that controller back and at rest, and
            -- no menu is in its way. After the unplugs of 2026-11-13 this said to close menus. A stream the SDK saw
            -- end closes by itself (lease_source.lua drain) and never gets here.
            local lease=plain(s.lease_state) and s.lease_state or nil
            if lease and SOURCE_GONE[lease.reason] then return words.controller end
            return words.close_menus
        end
        return "The bike is stuck: restart the game to ride again."
    end
    -- What decides a Mount outside a terrain retry before anything is asked of the rider: whether a ride that ended
    -- can be reopened, whether a mount is left, whether the mod is free, and which state the ride starts from. It
    -- changes nothing, so next_start_state() can ask it every tick, and mount() acts on its answers: nil and the
    -- start state, or a refusal, "waiting" (cleanup has not finished), "stuck" (no clean successor), "not_ready" (a
    -- clean successor, and a rider who is down, in the air or out of play for the moment), "spent" (no mount left)
    -- or "busy". The third answer says the phase is one a Mount reopens. The fourth, with "stuck" and "not_ready", is
    -- the lifecycle's own reason, for mount() to log.
    -- Until t12 (2026-11-14) every refusal of a reopened ride was "stuck". There a mount on foot had stopped because
    -- the rider was shoved, they were then run over, and LB + A pressed lying on the road under "Press A to get up."
    -- said to restart the game: Core's on-foot gate had read them ragdolled and refused.
    local function mount_gate()
        local start=attempts_used>=1 and 100 or 504
        if attempts_used>=1 and direct_onfoot and state()==504 then start=504 end
        local reopen=(phase=="blocked" or phase=="spent" or phase=="fallen") and attempts_used>=1 and two_cycle
        if reopen then
            if not known or not clean(latest) then return "waiting" end
            local ready=call(owner.can_prepare_next_mount,owner,start)
            if not ready[1] or ready[2]~=true then
                local why=ready[1] and text(ready[3],"no reason given") or "readiness check raised: "..text(ready[2],"unknown error")
                -- Only a plain refusal with exactly that reason is the rider's: anything else stays stuck.
                return ready[1] and ready[2]==false and ready[3]==RIDER_NOT_READY and "not_ready" or "stuck",nil,reopen,why
            end
        end
        if not mount_left() then return "spent",nil,reopen end
        if unloaded or ticking or cancelled or not namespace_clear
            or used and (not two_cycle or not reopen and phase~="skateboard") then return "busy",nil,reopen end
        -- The first ride starts on foot. A later ride can prove the current
        -- on-foot state directly; starting on the board still needs the mod's
        -- own step-off and its genuine target and ACK.
        return nil,start,reopen
    end
    -- Whether a terrain retry can be asked for at all; mount() and next_start_state() share it.
    local function retry_open() return not (unloaded or ticking or cancelled or not namespace_clear) end
    function object:mount()
        if not admitted then return false,"Experimental source admission is closed." end
        surface_help=nil
        -- Riding the board to a better spot ends that step-off: this Mount starts again from the board.
        if phase=="preflight_refused" and attempts_used>=2 and state()==100 then fail("Moved on the board after the step-off.") end
        if phase=="preflight_refused" then
            if not retry_open() then return false,"Preflight retry unavailable." end
            local version=generation
            -- In a later cycle this press is a new Mount intent with its own 60 s: finding a flat spot can take a
            -- rider longer than the press that began the cycle allowed. The proof below then reads the new time.
            if attempts_used>=2 and two_cycle then
                local pressed=clock()
                if not pressed or generation~=version or cancelled or unloaded then return false,detail end
                pressed=math.floor(pressed)
                local renewed=call(owner.renew_second_admission,owner,second_admitted_at,pressed)
                if generation~=version or cancelled or unloaded then return false,detail end
                if not renewed[1] or renewed[2]~=true then
                    fail(text(renewed[3],"Terrain retry could not renew its Mount time."));return false,detail
                end
                second_admitted_at=pressed
            end
            local clear=preflight_clear()
            if generation~=version or cancelled or unloaded then return false,detail end
            if not clear then fail("Preflight owner or storage proof lost; no retry.");return false,detail end
            local current=state()
            if generation~=version or cancelled or unloaded then return false,detail end
            if current~=504 then
                -- Riding the board to a better spot is what a refusal asks for. On the first ride nothing has been
                -- asked of the game yet (the proof above), so this says to step off first and the retry stays open.
                if attempts_used==1 then refused_help="step_off";return tell(words.step_off) end
                fail("Preflight retry requires on-foot504; no retry.");return false,detail
            end
            local now=clock()
            if not now or generation~=version or cancelled or unloaded then return false,detail end
            if attempts_used>=2 and (not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000) then
                fail("Second Mount admission deadline expired; no terrain retry.");return false,detail
            end
            -- Keep the reserved attempt; the deadline is this press's (above).
            -- Only a NEW survey/preparation is allowed; no old-owner Y repeats.
            if second_onfoot then
                local here=actor();if not here then return false,detail end
                second_origin={here.position.x,here.position.z}
            end
            generation+=1;prep_at=now;prep_last=nil;prep_calls=0;survey=nil;hold_waiting=false;env_waiting=false;prep_why=nil;rest={}
            -- A notice still up said why an earlier Mount or retry did not start, and this one has (as below).
            notice=nil
            second_terrain_pending=attempts_used>=2
            if second_terrain_pending then reset_second_quiet() end
            phase,detail="preparing","Retrying terrain preflight; stay on foot and still. Prior refusals remain recorded."
            return true
        end
        -- A Return that could not finish leaves a cleaned-up ride: Mount from the board may go again.
        local refused,start,reopen,why=mount_gate()
        if refused=="waiting" then return tell(waiting_text()) end
        if refused=="stuck" or refused=="not_ready" then
            -- The log keeps the lifecycle's reason, once for this press: next_start_state() asks the same gate every
            -- tick and logs nothing. In t12 the log said only what the rider was told, and not why.
            trace("Mount cannot start: "..why)
            if refused=="stuck" then return tell(no_body() or "The bike is stuck: restart the game to ride again.") end
            -- Nothing is wrong with the bike, and nothing of the stopped ride changes: its phase, its mounts and its
            -- help line stay, and the same Mount goes once the rider stands. A rider the game has down has to get
            -- up first, which only they can do; anyone else is told where to be.
            return tell(ragdolled() and words.get_up or words.not_standing)
        end
        local reopened=reopen and phase or nil
        if reopen then phase="skateboard" end
        if refused=="spent" then return tell("All "..attempt_limit.." mounts are used: restart the game to ride again.") end
        if refused then return false,"Consumed, busy or retained attempt; not available." end
        if state()~=start then
            if start==504 then return tell(words.step_off) end
            -- A Mount from a blocked or spent ride that cannot start yet leaves it as it was, so its help line stays
            -- up rather than an empty one for 'skateboard'. A fall keeps 'skateboard': Recover and auto-return read it.
            if reopened=="blocked" or reopened=="spent" then phase=reopened end
            return tell(words.board)
        end
        -- A later ride from the board's phase reads no readiness before its step-off (mount_gate asks Core only for a
        -- reopened ride), and state() reads a rider lying down as 504. In t765, t768, t815 and t824 a Mount pressed
        -- lying down started the step-off, its first quiet read stopped it ("Observed on-foot preparation lost its504
        -- baseline.") and the HUD said "That didn't finish.". Refused here as the first and a reopened ride refuse it:
        -- nothing started, nothing charged, the same words.
        if attempts_used>=1 and direct_onfoot and start==504 and not reopen and not auto_mount and ragdolled() then
            trace("Mount cannot start: rider is down at an on-foot Mount from the skateboard phase")
            return tell(words.get_up)
        end
        local origin
        if attempts_used>=1 and direct_onfoot and start==504 then
            local here=actor();if not here then return false,detail end
            origin={here.position.x,here.position.z}
        end
        attempts_used+=1;used=true;generation+=1;stop_told=nil;mount_refunded=false;hold_waiting=false
        -- A notice still up said why an earlier Mount did not start, or how the last ride ended, and often what to
        -- press: in bike mode "Press Y to ride again." This Mount has started, and its phase's own line says what is
        -- under way. Left up for its 4 s, it asked for Y while the step-off's own Y went out, where a Y the game sees
        -- ends the attempt. fail() clears it for the same reason.
        notice=nil
        -- A fall belongs to the ride that fell. Kept into this one, a stop before it rides, such as a refused capture or
        -- lease, read as a second fall and the mod got back on by itself after every refusal (the capture-retry review,
        -- 2026-11-05).
        fallen=nil
        terrain_refusals={}
        mount_charged=attempts_used>=2
        local version=generation
        if attempts_used>=2 then
            -- Burn the second intent before ALL fallible callbacks. Return's
            -- prior cleanup is archived by the private owner first. The direct
            -- lane records an observation, never an equipment transition.
            second_onfoot=direct_onfoot and start==504
            second_origin=origin
            phase,detail="stepping_off",second_onfoot and "Let go of the controls to mount here on foot."
                or "Attempt two is spent. Close menus and release controls before the guarded stock100 to on-foot504 transition."
            mount_issued=false;return_pending=false;stock_attempted=false;stopped=false;cancel_sent=false
            if not known or not clean(latest) then fail("Previous Return is not fully clean.");return false,detail end
            local current=state()
            if generation~=version or cancelled or unloaded then return false,detail end
            if current~=(second_onfoot and 504 or 100) then
                fail(second_onfoot and "Current grounded on-foot504 changed before preparation."
                    or "Attempt two requires current stock100 after Return. Already on foot or unreadable state spends this intent.")
                return false,detail
            end
            local now=clock()
            if not now or generation~=version or cancelled or unloaded then return false,detail end
            second_admitted_at=math.floor(now);reset_second_quiet()
            step_retried,step_retry,step_attempt=false,nil,nil
            second_recovering,second_off_board,second_off_standing,second_off_since=auto_mount,false,false,nil
            second_prepare_pending=true
            return true
        end
        phase,detail="preparing","Preparing, then surveying the clear area. Stay on foot and still."
        prep_at=clock();rest={}
        if not prep_at or cancelled or unloaded or phase~="preparing" then return false,detail end
        return true
    end
    -- The state a Mount pressed now starts from: 504 on foot for the first ride and terrain retries, and the current
    -- stock state for a later ride with direct-on-foot support. Older callers need 100 for later rides.
    -- nil when mount() would refuse for a reason other than where the
    -- rider is. That includes a rider Core reads as not standing ready (mount_gate's "not_ready"), as it did when
    -- that refusal was told as "stuck": bike mode then gives Y back to the game exactly where it did before, and a Y
    -- pressed there is handed to mount(), which says what the rider has to do (y_button.lua press).
    -- It is mount()'s own rule (mount_gate, retry_open) and changes nothing, so y_button.lua asks it every
    -- tick; the proofs mount() runs once the rider is in that state stay mount()'s. A later cycle's terrain retry
    -- answers 504 though mount() also takes the board there, ending that step-off for a new one: 504 keeps it.
    function object:next_start_state()
        if not admitted then return nil end
        if phase=="preflight_refused" then return retry_open() and 504 or nil end
        local refused,start=mount_gate()
        if refused then return nil end
        return start
    end
    -- Which controls the rider's lines name: "lb_a", the default, or "y" for main.lua's bike mode.
    function object:set_controls(kind)
        if type(kind)~="string" or not WORDS[kind] then return false end
        words=WORDS[kind]
        return true
    end
    -- fn() answers true while the mod keeps a game button from the game (y_button.lua); nil takes the hold away.
    -- Nothing is handed the game's input while it answers true, and status().hold_state says where a hold costs nothing.
    function object:set_input_hold(fn)
        if fn~=nil and type(fn)~="function" then return false end
        input_hold=fn
        return true
    end
    function object:return_to_skateboard()
        if unloaded or ticking or cancelled or not mount_issued or return_pending or stock_attempted then
            return false,"Return is unavailable; Cancel may stop an unfinished preparation."
        end
        return_pending=true;return_plan=nil;return_position=nil;stock_retries=0;stock_retry_at=nil;return_used,return_seen,return_open=0,nil,false
        return_total,return_down,return_get_up,return_stall=0,false,false,nil
        -- A Recover's Return makes no look, and so no placement, and asks with Y as it did before the look: its wait for
        -- the fallen rider (recovery_stock_wait) refuses a pending teleport, and with a placement queued it blocked the
        -- session on the next tick (the round-2 review's probe on the constructed Entry fixture; main.lua passes
        -- auto_recover=false, so the shipped mod starts no Recover on its own).
        if recover_pending then stand={phase="closed",sent=false,looks=0,off=true}
        else stand={phase="open",sent=false,looks=0} end
        generation+=1;phase,detail="returning","Stopping the bike before returning to the skateboard."
        if type(owner.request_return)=="function" then
            stopped=true -- one capture/stop callback, even if it refuses or raises
            local version=generation
            local out=call(owner.request_return,owner)
            if generation~=version or cancelled or unloaded then return false,"Return cancelled" end
            if not out[1] or out[2]~=true or out.n~=2 and out.n~=3 then
                -- Core stops the bike even when it cannot measure where to put the rider, and its status then carries
                -- why (return_capture_issue) beside the stop. That Return goes on as one that measured no position,
                -- the same as Return after a fall, which Core also answers with no position: the switch still waits
                -- for Core's finished cleanup and passes Core's own checks.
                if out[1] and out[2]==false then
                    local s=call(owner.status,owner)
                    if generation~=version or cancelled or unloaded then return false,"Return cancelled" end
                    if s[1] and s.n==2 and plain(s[2]) and s[2].stop_latched==true and type(s[2].return_capture_issue)=="string"
                        and s[2].unloaded==false and s[2].session_retired~=true then
                        trace("Return goes on without a placement: "..text(out[3],"capture refused"))
                        return true
                    end
                end
                -- The cold/busy facade may refuse before it reaches Core stop.
                -- Reissue the ordinary idempotent stop rather than suppress cleanup.
                stopped=false;fail(text(out[3],"Live Return capture failed; cleanup continues."));return false,detail
            end
            local p=out[3]
            if p~=nil then
                if not plain(p) or not table.isfrozen(p) or p.schema~="measured_return_position_v1"
                    or not plain(p.ground) or not table.isfrozen(p.ground) or not finite(p.ground[1]) or not finite(p.ground[2]) or not finite(p.ground[3])
                    or not finite(p.actor_floor_clearance_m) or p.actor_floor_clearance_m<0 or p.actor_floor_clearance_m>2
                    or not finite(p.heading) or not finite(p.stop_ms) or not finite(p.expires_ms)
                    or p.expires_ms-p.stop_ms~=20000 or type(p.level)~="string" or not finite(p.wipeouts) then
                    fail("Malformed measured Return handoff; no stock input.");return false,detail
                end
                return_plan=p;return_position={phase="prepared",attempted=false,queued=false,observed=false,unknown=false}
            end
        else stop_once("explicit return to skateboard",false) end
        return true
    end
    local function recovery_stock_wait(version)
        -- Only a positively known fallen300 may wait; this grants no stock
        -- input authority and never changes the ordinary Return state contract.
        -- A rider the game is still standing up, which after a knock-down can read any state for a while, is left to
        -- that ordinary Return rather than stopped here: it waits for a state it can act on, Core refuses its switch
        -- until the rider is upright and on the ground, and that wait does not run out its time limit.
        local out=call(R.skater and R.skater.telemetry)
        if generation~=version or cancelled or unloaded then return false end
        local w=out[2];local watch=plain(w) and w.watch or nil
        if not out[1] or out.n~=2 or not plain(w) or not plain(watch) or watch.valid~=true
            or not finite(watch.state) or watch.state%1~=0
            or watch.state~=300 and watch.state~=100 and watch.state~=504 then
            return false
        end
        if not recover_wait_context and watch.state~=300 then return false end
        local initial=known and latest.initial_readiness
        if not out[1] or out.n~=2 or not plain(w) or w.skater~=true or w.teleport_pending~=false
            or type(w.airborne)~="boolean" or not plain(watch) or watch.valid~=true
            or watch.ragdoll_known~=true or type(watch.ragdoll)~="boolean"
            or not plain(initial) or type(initial.level)~="string" or #initial.level==0 or #initial.level>200
            or not finite(initial.wipeouts) or initial.wipeouts<0 or initial.wipeouts%1~=0
            or not finite(latest.stop_ms) or latest.stop_ms<0
            or latest.stop_latched~=true or latest.stock_requested~=false then
            fail("Fall recovery needs known same-owner stock context and original stop time.");return false
        end
        if not recover_wait_context then
            recover_wait_context={stop_ms=latest.stop_ms,level=initial.level,wipeouts=initial.wipeouts}
        end
        local c=recover_wait_context
        local level=call(R.level and R.level.current)
        if generation~=version or cancelled or unloaded then return false end
        local now=clock()
        if generation~=version or cancelled or unloaded then return false end
        if not now or now<c.stop_ms then
            fail("Original fall cleanup deadline expired before stock recovery.");return false
        end
        if latest.stop_ms~=c.stop_ms or initial.level~=c.level
            or not level[1] or level.n~=2 or not plain(level[2]) or level[2].name~=c.level then
            fail("Fall recovery stock context changed; no switch was sent.");return false
        end
        -- Past the original cleanup window a rider still down is the ordinary Return's to wait for, as above.
        if now>=c.stop_ms+20000 then return false end
        if watch.state==300 then
            detail="Fall recovery: waiting for known stock300 to settle within the original cleanup window."
            return_down=true;return_get_up=true;return true
        end
        -- Still ragdolled or in the air on the board or on foot: Core refuses the switch until the rider stands.
        return false -- Existing Return, stock target/ACK and successor checks decide.
    end
    local function recoverable()
        return admitted and two_cycle and attempts_used>=1 and mount_left() and mount_issued and fallen~=nil
            and not recover_pending and not return_pending and not unloaded and not ticking and not cancelled
            and namespace_clear and known and latest.cleanup_unknown==false
            and (phase=="fallen" or phase=="skateboard")
    end
    function object:recover()
        if not recoverable() then return false,"Recovery needs a known fall, a cleanable attempt and a mount left." end
        recover_pending=true -- One explicit intent before any Return callback can reenter.
        recover_wait_context=nil
        if phase=="skateboard" then return true end
        local out=call(self.return_to_skateboard,self)
        if not out[1] or out[2]~=true or cancelled or unloaded then
            recover_pending=false;return false,text(out[3],"Recovery Return was refused or cancelled.")
        end
        return true
    end
    -- A Cancel or an unload while the look's placement is queued cannot take it back: the SDK has no call that withdraws
    -- a queued teleport (none of the reskate.skater calls in Extension/Plugins/plugin_api*.cpp does, and the queue is
    -- cleared only where the game carries a request out or after 5 s, local_placements_runtime.cpp
    -- update_position_teleport). So the game may still put the rider on the board there. Nothing here acts on that
    -- arrival: the Return is over (generation moves on, and every look and wait checks it), and a later Mount's
    -- admission waits for teleport_pending false (bike_admission.lua).
    local function stand_left(why)
        if stand and stand.phase=="waiting" then
            stand.phase="interrupted"
            trace("Return look: "..why.." with the placement still queued; the SDK cannot withdraw it, and nothing here acts on its arrival.")
        end
    end
    function object:cancel()
        if unloaded then return false,"Entry is unloaded." end
        stand_left("cancelled")
        if return_position and return_position.queued and not return_position.observed then
            return_position.unknown=true;return_position.phase="interrupted"
        end
        cancelled=true;return_pending=false;second_prepare_pending=false;second_terrain_pending=false;recover_pending=false;generation+=1
        phase,detail="cancelled","Cancelled. The lifecycle continues cleanup; this session cannot remount."
        stop_once("explicit playable cancel",true)
        return true
    end
    function object:step(dt_ms)
        if unloaded then return end
        if ticking then self:cancel();return end
        frame.mark()
        -- The phase this tick began in: a string the Entry already holds, so nothing is made for it.
        if timing then timing:began(phase) end
        ticking=true
        local function advance()
            local out=call(owner.step,owner,dt_ms)
            if out[1] and out.n==2 and plain(out[2]) then latest=out[2];known=true
            else known=false;fail("Lifecycle step unavailable; cleanup remains required.") end
            -- The first body made settles it for the launch: an origin lifts the cap, a body without one keeps it.
            local b=known and two_cycle and body_reuse==nil and plain(latest.spawn) and latest.spawn or nil
            if b and type(b.origin)=="string" then body_reuse=true;attempt_limit=nil
            elseif b and (b.body==true or b.follow_handed_off==true) then body_reuse=false end
            if not cancelled and phase~="blocked" then
            if return_pending then
                return_get_up=false
                if recover_pending and not stock_attempted and known and clean(latest) then
                    local version=generation
                    local waiting=recovery_stock_wait(version)
                    if generation~=version or cancelled or unloaded or phase=="blocked" then return end
                    if waiting then return end
                end
                return_step()
            elseif phase=="stepping_off" or phase=="preparing" or phase=="surveying" or phase=="awaiting_mount" then
                local now=clock()
                if now then
                    if second_onfoot and second_origin then
                        local here=actor();if not here then return end
                        local dx,dz=here.position.x-second_origin[1],here.position.z-second_origin[2]
                        if dx*dx+dz*dz>.5*.5 then
                            fail("Moved more than half a metre while preparing the on-foot mount.")
                            blocked_help="moved";announce(words.moved);return
                        end
                    end
                    if attempts_used>=2 and (not second_admitted_at or now<second_admitted_at or now-second_admitted_at>=60000) then
                        second_expired("Second Mount admission deadline expired; no new survey or mount.");return
                    end
                    if phase=="stepping_off" then step_off(now)
                    elseif phase=="preparing" then
                        if second_terrain_pending then second_terrain_step(now) else prep_step(now) end
                    elseif phase=="surveying" then
                        local version=generation
                        local ready=environment(true)
                        if generation==version and not cancelled and not unloaded and phase=="surveying" then
                            env_waiting=not ready
                            if ready then survey_step(now) end
                        end
                    elseif phase=="awaiting_mount" then mount_step(now) end
                end
            elseif mount_issued and known and phase~="skateboard" and phase~="spent" then
                -- Only the facade's give_back turns an asked-for owner inert again.
                if inert(latest) then
                    if not given_back(latest.detail) then fail("The first Mount was given back, but the owner or storage is not clear; no retry.") end
                elseif latest.phase=="following" and latest.stop_latched~=true then
                    -- Recovery keeps the reason for the crash. Clear it only once
                    -- a ride the player asked for has actually started.
                    fallen=nil
                    if not second_recovering then last_stop=nil end
                    phase,detail="riding","One-session bike active. Return or Cancel remains available."
                elseif latest.stop_latched==true or latest.phase=="done" then
                    -- A refused create is not a fall, even on the remount after one: the board comes back, and a
                    -- retry refusal waits for the rider's Mount rather than asking again by itself.
                    fallen=fall_cause(latest) or not refusal() and fallen or nil
                    if two_cycle and (refusal()=="retry" or uncreated()) and not mount_refunded then mount_refunded=true;unspent+=1 end
                    local refused=not fallen and (no_body() or refusal()=="retry" and NOT_READY) or nil
                    local why=fallen or refused or text(latest.stop_reason,"Ride stopped")
                    if why~=stop_told then
                        stop_told,last_stop=why,why
                        -- The Source's capture watchdog (lease_source.lua advance) stops a cycle whose capture has
                        -- not reached capturing 4 s after its first capture attempt, admitted or not, so it also
                        -- stops admissions refused or retried for that long. Only the pad away from rest on the stop
                        -- tick is told to let go. t24 (2026-11-14) is taken to be the watchdog from its timing, as its
                        -- log names no reason: the first capture=waiting_neutral line is 23:58:20.136, the stop
                        -- 23:58:24.136, exactly the 4000 ms, and every status line from 23:58:20.117 to the stop read
                        -- pad=held (a line is printed only when it changes).
                        local unrested=not fallen and not refused and plain(latest.source)
                            and latest.source.reason=="capture watchdog expired" and not pad_released()
                        -- A fall or knock-down says the rider came off and what comes next; a refusal already says
                        -- what to do. Core's reason goes to the log, the menu page and the dedupe above.
                        local hitched=not fallen and not refused and not unrested and frame.hitch(latest)
                        -- A Spawn that stopped because the rider moved or turned after the survey says so: the bike
                        -- was not made, and standing still is what makes the next one.
                        local moved=not fallen and not refused and not unrested and not hitched and moved_before_bike()
                        local told=refused or fallen and "The rider came off. "..(not auto_return and words.ride_again
                            or auto_recover and mount_left() and "Getting back on the bike."
                            or "Going back to the skateboard.")
                            or unrested and words.unrested
                            or moved and (auto_return and MOVED_RETURNING or words.moved)
                            or hitched and (auto_return and HITCH_RETURNING or words.hitched)
                            or auto_return and RIDE_RETURNING or words.ride_stopped
                        -- The frame part goes to the log only: the dedupe, the menu page's "Last ride ended" and the
                        -- stopped detail keep Core's reason alone.
                        announce(told,not refused and "Ride ended: "..why.." | "..frame.line() or nil)
                    end
                    if fallen then phase,detail="fallen","Bike stopped after a fall: "..fallen
                        ..(mount_left() and ". Recover can return and mount again."
                            or ". No mounts are left; Return remains available.")
                    else phase,detail="stopped",refused or text(latest.stop_reason,"Ride stopped; cleanup continues. Return remains available.") end
                end
            end
            end
        end
        local advanced=pcall(advance)
        ticking=false
        -- One line for each change of what Entry and Core say, and none for the ticks of a ride.
        if known and not (phase=="riding" and logged_phase=="riding") then
            local line="entry="..phase.." attempts="..attempts_used.." "..lifecycle_line(latest)
            if line~=logged_line then
                logged_line=line;trace(line.." pad="..(pad_released() and "rest" or "held"))
                -- The phases this line shows date the stages of a Mount and a ride's start and end (tick_cost.lua).
                if timing then timing:lifecycle(phase,latest.phase) end
            end
        end
        logged_phase=phase
        -- A crash can leave the rider lying after the mod has stopped waiting for them: in loop5 (2026-11-04) the
        -- board rolled away on a grade, the Return blocked, and the rider lay on the road under 'Get on your
        -- skateboard' for four minutes. A down rider reads state 504 with ragdoll set (chain2); only the ragdoll is
        -- used, so a rider in the air or mid grind is not told to get up.
        if DOWN_WAITS[phase] and not cancelled and not unloaded then
            local now=clock()
            if now and (not down_read_at or now<down_read_at or now-down_read_at>=250) then
                down_read_at=now
                rider_down=ragdolled()
                -- A Mount pressed lying down is told to get up first (mount). Once the rider is up that notice is
                -- stale, and the phase's own line says what comes next.
                if not rider_down and (notice==WORDS.lb_a.get_up or notice==WORDS.y.get_up) then notice=nil end
            end
        else rider_down,down_read_at=false,nil end
        if not advanced then known=false;fail("Entry step failed; cleanup remains required.")
        -- A ride that ended on its own hands the player back straight away: a fall gets back on the bike, anything
        -- else returns to the skateboard, ready to mount again. A fall with no mount left to spend, which happens only
        -- with an SDK that cannot reuse a parked body, is anything else.
        elseif auto_return and auto_recover and phase=="fallen" and recoverable() then call(self.recover,self)
        elseif auto_return and (phase=="stopped" or phase=="fallen" and (not auto_recover or not mount_left()))
            and not return_pending and not recover_pending and not cancelled and not unloaded then
            call(self.return_to_skateboard,self)
        elseif recover_pending and not cancelled and not unloaded and phase=="skateboard" then
            recover_pending=false -- Consume before fresh Mount callbacks; no automatic retry.
            auto_mount=true
            local out=call(self.mount,self)
            auto_mount=false
            if not out[1] or out[2]~=true then fail(text(out[3],"Recovery Mount refused; the intent is spent.")) end
        end
        if phase=="blocked" or phase=="preflight_refused" then
            local help=self:help_line()
            if help and (phase~=logged_help_phase or help~=logged_help_text) then
                logged_help_phase,logged_help_text=phase,help;trace("help: "..help)
            end
        else logged_help_phase,logged_help_text=nil,nil end
    end
    -- Core already detached this small score view in the last normal step.
    -- HUD reads never poll the lifecycle or turn presentation into evidence.
    -- What the player should be doing while the mod is busy, in plain words for the HUD. The lines for a ride that
    -- ended or a Mount that did not start name the controls, so they are in words.help.
    local HELP={preparing="Getting the bike ready: stand still.",surveying="Checking for room: stand still.",
        awaiting_mount="Close menus and let go of the controls.",mounting="Getting on the bike: let go of the controls.",
        stepping_off="Stepping off the board: stand still and let go of the controls.",
        returning="Going back to the skateboard: let go of the controls.",
        -- A Return asking again after the game kept a still rider on foot (t830, t885): they had already let go, so the
        -- line says what happened. It names no button, so it serves both sets of controls. 80 characters.
        return_kept="The game kept you on foot. Trying again: stand still and let go of the controls.",
        -- A Return's Y that left the rider on the board at a kerb's lip (t915 and its replay t930): about 10 s sliding
        -- 40 m down the kerb, then held there still. The Return waits for both, so the slide's line says only that. 77
        -- characters.
        return_sliding="Your board is sliding along a kerb or ledge. Going back waits for it to stop.",
        -- The hold (t915, t930): A and the stick did nothing (t918), and the game's Y stepped the rider off at once (t918,
        -- t920), after which the Return went on by itself (t930). The Y is the game's own there (y_button.lua gives the
        -- game its Y while the phase is returning), so the line serves both sets of controls. Never for 402, which the
        -- Return ends on the board by itself (return_step). 62 characters.
        return_held="Your board is held on a kerb or ledge. Press Y to step off it."}
    function object:help_line()
        local mount_blocked=blocked_mount_help()
        if notice and not mount_blocked then
            local now=clock()
            if now and now<notice_until then return notice end
            notice=nil
        end
        -- Letting go of the controls cannot help a rider the game has not stood up yet. The game leaves a crashed rider
        -- lying until a button is pressed: in crash1 (2026-11-04) the rider was still down after four minutes with the
        -- controller at rest, and in getup1 one A tap stood them up and the Return went on. So the line says to press A.
        if phase=="returning" and return_down then
            if return_get_up then return "Press A to get up." end
            -- A rider on the board at a kerb or ledge after the Return's Y, for a second (return_step's stand.ledge and
            -- stand.held): under that the old line stays, as 103 lasts 70 to 80 ms and 402 and 701 flicker up to about
            -- 0.28 s at a kerb's lip (t635, t668).
            local h,l=stand and stand.held,stand and stand.ledge
            if h and h.last-h.first>=STAND.still_ms and h.n>=STAND.still_samples then return HELP.return_held end
            if l and l.last-l.first>=STAND.still_ms then return HELP.return_sliding end
            return "Waiting for the rider to settle."
        end
        -- Only while the request after a kept one is under way (stock_attempted, from its Y to its answer): while it
        -- waits for released controls, a look or Core's refusal, the let-go line below is the true one.
        if phase=="returning" and stand and stand.kept and stock_attempted then return HELP.return_kept end
        if phase=="stepping_off" and second_onfoot then return "Getting the bike ready here: stand still and let go of the controls." end
        -- A remount after a crash whose step-off reads the rider off the board waits for them (second_quiet). One the
        -- game still has down is waited for. One standing on foot gets back on the board only with a Y, which is said
        -- once the standing reads have lasted 1 s, so that a single odd read does not ask a rider on the board for Y.
        if phase=="stepping_off" and second_recovering and second_off_board then
            if not second_off_standing then return "Press A to get up." end
            local now=clock()
            if now and second_off_since and now-second_off_since>=1000 then
                return "Press Y for your skateboard, then let go of the controls."
            end
            -- Bike mode's step-off line says not to press Y, which holds only for a rider on the board: this one is
            -- asked for Y in a moment. Until then the line says only what is under way.
            if words.help.remount_on_foot then return words.help.remount_on_foot end
        end
        -- A preparation or survey that waits for the game says so: a menu, the opening hub or another window is in
        -- front, and getting up cannot happen there. env_waiting is the last such read (prep_step, step).
        if env_waiting and (phase=="preparing" or phase=="surveying") then return "Getting the bike ready once menus are closed." end
        -- Whatever this phase asks for next, a rider still lying down has to get up first.
        if rider_down and DOWN_WAITS[phase] then return "Press A to get up." end
        if mount_blocked then return mount_blocked end
        -- The later ride's terrain retry waits in second_quiet, every control at rest, as its step-off on foot (above)
        -- did; its first try said so and the retry said only to stand still.
        if phase=="preparing" and second_terrain_pending then return "Getting the bike ready here: stand still and let go of the controls." end
        -- A first ride that ended before Core was made leaves nothing a Mount can reopen: mount() never finds a
        -- finished cleanup on the facade's own status (bike_runtime.lua status, bike_admission.lua snapshot), so it
        -- answers that the bike is stuck. The HUD says the same rather than asking for a Mount that cannot start.
        -- Core's own status reports core_ready, so later rides keep their lines.
        if phase=="blocked" and attempts_used>=1 and known and plain(latest) and plain(latest.startup)
            and latest.startup.core_ready==false and latest.startup.pending==false then
            return "The bike is stuck: restart the game to ride again."
        end
        if phase=="blocked" and blocked_help then return words[blocked_help] end
        if phase=="preflight_refused" and refused_help then return words[refused_help] end
        if phase=="preflight_refused" and surface_help then return surface_help end
        if phase=="riding" and known and latest.phase=="following" and latest.stop_latched==false
            and latest.bike_authority==true and latest.cleanup_unknown==false and latest.unloaded==false then
            local help=grind_help(latest.ride)
            if help then return help end
            if plain(latest.ride) then
                local turn,balance,tricks=latest.ride.spin_notice,latest.ride.balance_notice,latest.ride.trick_notice
                if type(tricks)=="string" then
                    turn=type(turn)=="string" and turn.."  /  "..tricks or tricks
                end
                if type(balance)=="string" then
                    return type(turn)=="string" and balance.."  /  "..turn or balance
                end
                if type(turn)=="string" then return turn end
            end
        end
        -- A request that waits only for a button the mod keeps from the game (mount_step, hold_waiting) is reached
        -- with the game focused, in play and no menu or overlay open (environment(false) first), so the line names
        -- no menu: t741, t743 and t748 (2026-11-26) showed 'Close menus' for about 0.8 s with the chord's A held.
        if phase=="awaiting_mount" and hold_waiting then return "Let go of the controls to get on the bike." end
        return words.help[phase] or HELP[phase]
    end
    -- main.lua calls this last in its tick: the mod's own time in the tick, for the ride's end line (frame above).
    function object:tick_done() frame.done() end
    function object:score_view()
        local ride=known and plain(latest) and latest.ride or nil
        if not plain(ride) then return nil,"ride_unavailable","unavailable" end
        -- The fourth value is the held-trick ledger's view (held_score.lua), nil when the ride has none.
        return ride.mod_score,ride.mod_score_issue,ride.mod_landing_phase,ride.held_score
    end
    function object:status()
        local history=table.clone(terrain_refusals);table.freeze(history)
        return table.freeze({phase=phase,detail=detail,admitted=admitted,slot=slot,mount_intent_used=used,
            terrain_refusal_count=#history,terrain_refusal_limit=MAX_TERRAIN_REFUSALS,terrain_refusals=history,
            preflight_retry_available=phase=="preflight_refused" and not cancelled and not unloaded,
            mount_requested=mount_issued,return_requested=return_pending,stock_attempted=stock_attempted,cancelled=cancelled,
            fall_reason=fallen,last_stop=last_stop,recovery_pending=recover_pending,recovery_available=recoverable(),
            prepare_calls=prep_calls,survey_state=survey and survey.state or "not_started",
            core_phase=known and latest.phase or "unknown",return_position=return_position and table.freeze(table.clone(return_position)) or nil,
            lifecycle_detail=known and (plain(latest.spawn) and text(latest.spawn.detail,nil) or text(latest.detail,nil)
                or text(latest.stop_reason,"Lifecycle status observed.")) or "Lifecycle status is unknown; no stock switch is allowed.",
            bike_authority=not known or latest.bike_authority~=false,
            attempts_used=attempts_used,attempt_limit=attempt_limit,body_reuse=body_reuse,
            new_allocation_each_cycle=two_cycle and body_reuse~=true,
            cleanup_pending=not known or latest.cleanup_pending~=false,cleanup_unknown=not known or latest.cleanup_unknown~=false,
            stock_toggle_blocked=not known or latest.stock_toggle_blocked~=false,session_reusable=false,
            hold_state=hold_state(),hold_waiting=hold_waiting})
    end
    function object:unload()
        if unloaded then return end
        stand_left("unloaded")
        if return_position and return_position.queued and not return_position.observed then
            return_position.unknown=true;return_position.phase="interrupted"
        end
        unloaded=true;cancelled=true;return_pending=false;second_prepare_pending=false;second_terrain_pending=false;recover_pending=false;generation+=1
        local out=call(owner.unload,owner)
        if out[1] and out.n==2 and plain(out[2]) then latest=out[2];known=true else known=false end
        phase,detail="unloaded","Unloaded; native cleanup remains with the lifecycle and SDK."
    end
    return table.freeze(object)
end
return table.freeze(Entry)
