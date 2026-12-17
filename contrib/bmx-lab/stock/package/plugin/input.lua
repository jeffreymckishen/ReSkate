-- Policy port of Engine/Game/BMX/bmx_input.h. No native service is used here.
-- Sticks: +X right, +Y forward. Outputs are requests, never execution receipts.
local catalog = require("./catalog")
local Input = {}
local Mapper = {}
Mapper.__index = Mapper

local defaults = {
    deadzone = 0.12, neutral_threshold = 0.18, trick_threshold = 0.62,
    -- A little cubic response gives small ground corrections more room on the stick while keeping full lock.
    steer_curve = 0.3,
    hop_back_threshold = 0.72, hop_forward_threshold = 0.55, hop_lateral_limit = 0.35,
    -- A flick held back this long is a full hop, and the least flick hops at hop_flick_floor of it (about 0.22 m
    -- of the full 0.61 m). At 0.25 s and a floor of 0.25 a quick flick rose about 4 cm, too little to feel.
    hop_flick_seconds = 0.30, hop_charge_seconds = 0.12, hop_flick_floor = 0.6, manual_threshold = 0.22,
    -- Once a flick is charging, the stick may stray this far sideways on its way forward before the hop is let go:
    -- a thumb flicks in an arc, and at hop_lateral_limit an arc of more than about 20 degrees cancelled the hop.
    hop_release_lateral_limit = 0.75,
    trigger_neutral = 0.05, max_sample_seconds = 0.10, modifier_threshold = 0.2,
    -- In the air the stick at trick_threshold picks a trick. A stick held out picks again only once it has been
    -- eased below trick_rearm, or moved into another slot. A modifier let go up to trick_modifier_pre_seconds
    -- before the stick still counts, and a stick that found no trick waits trick_modifier_post_seconds for one.
    trick_rearm = 0.47, trick_modifier_pre_seconds = 0.10, trick_modifier_post_seconds = 0.06,
    -- Controller rides allow a second bumper to arrive just after a hard
    -- flick. Direct input consumers can keep instant full-stick singles.
    settle_full_flick = false,
    -- A button press or stick push within this many seconds of leaving the ground
    -- opens a selection if both are held at take-off. Zero disables early picks.
    trick_early_seconds = 0.15,
    -- A flick hop's pull crosses the manual band in one to three frames, so a manual starts only once the stick
    -- has been in the band this long: a hop gets no nose-up kick on its way.
    manual_entry_seconds = 0.10,
    -- A manual output this long before the stick goes on to full back is kept up while the hop charges, at
    -- manual_preload (about 30 degrees), so a hop from a manual leaves from the back wheel.
    manual_carry_seconds = 0.25, manual_preload = 0.6,
    -- From a manual the stick goes this far back before a hop charges, and the manual stays at the top of its
    -- band on the way. The band ended at hop_back_threshold, so the highest manual sat on the hop's threshold:
    -- raw -.80 for three frames, early in a manual held at -.70, charged a hop and dropped the front.
    manual_hop_back_threshold = 0.85,
    -- The left stick turns the bike in the air only when the rider means it. A stick pushed out of the middle, or
    -- pushed air_turn_push further on from a carve held part way, no more than air_turn_wind_seconds before the
    -- wheels leave the ground counts, so pushing it as you pop does; one held longer, steering through a corner
    -- into a hop, does not, as before, until in the air it comes back to the middle, crosses to the other side, or
    -- is pushed air_turn_push further out than the least it has been held since take-off (a carve held part way,
    -- then pushed on to full lock). chop-phys's turn hops hold full lock for 6 s before each hop, and in the game
    -- they turned 16 degrees in the air from the carve's own yaw.
    air_turn_wind_seconds = 0.3, air_turn_push = 0.4,
    -- Back on the ground for no longer than this in the middle of a flight, a wheel touching the top of a kerb, the
    -- turn keeps the arming it had, as the kernel keeps the flight through two steps of support (forces.lua
    -- AIR_TURN_TOUCH), 0.033 or 0.034 s in Mapping's whole milliseconds, and not three. Armed afresh there, a stick
    -- held from before the hop was not armed for the rest of the flight.
    air_turn_touch_seconds = 0.04,
    -- R3 pressed in the air no more than this before the wheels touch, the touch's own step counted, hops on the
    -- first grounded update with time: thrown away there, a re-hop pressed a little early did nothing. It has that
    -- one chance; with a modifier on, onto pegs, or older than this plus 2 steps by then, it is dropped. 0 turns it off.
    hop_early_seconds = 0.10,
}

-- Held time is a sum of steps: whole milliseconds from Mapping, or the native step of 1/60 s in float32
-- (.01666666567) offline, six of which come to .0999999940. Compared within this much, both reach a threshold on
-- the same step; within 1e-9 the offline world entered and carried a manual a step later than the game.
local HELD_SLACK = 1e-6

-- The early hop's ground time allowance (hop_early_seconds): 2 native steps, for a landing first seen in a
-- zero-second projection and taken up by the next update.
local HOP_EARLY_GROUND_SECONDS = 2 / 60
-- The native step, for a take-off first seen in a zero-second projection (trick_early_seconds): the body left the
-- ground at least a step after the last update with time, so a press is that much older than the update says.
local NATIVE_SECONDS = 1 / 60
-- An early hop's press must come at least this long after the wheels left. One sooner is late for the take-off (the lip
-- grace, not in slice 2), not early for a landing: off a 25 degree kicker at 6 m/s, R3 pressed 2 steps past the lip
-- popped from the lip's top as a wheel touched it again, and the bike went over (ride_fall_tests).
local HOP_EARLY_AIR_SECONDS = 0.10
-- An R3 hop on this many grounded updates with time after a landing from a flight of HOP_EARLY_AIR_SECONDS or more
-- is sent as a landing hop (hop_landing, the update's number), which the kernel gives back the speed the landing has
-- not yet taken out (forces.lua, the hop block). Without it such hops took off at 3.12 and 2.87 m/s in round sixteen's
-- trials against 3.39 from rest. Eight, part I's contract after slice 3's physics review: a landing off a 1 m or 2 m
-- drop takes longer to take the fall out than one from a hop, and with four an R3 on the fifth update took off at
-- 3.076 m/s (1 m) and 3.204 (2 m) against 3.387 on the fourth, 10 cm lower for a press 17 ms later
-- (review-physics\probe_thl.lua). With none back an R3 on the eighth takes off at 3.363 (1 m) and 3.374 (2 m), so
-- from the ninth on the landing has taken the fall out; on the flat the four more updates give back 0.02 m/s or less.
-- With eight, on two_hop_landing_tests' pipeline: updates 1 to 8 take off at 3.3735 to 3.3868 m/s after both drops, on
-- the flat and astride a 0.2 m step, and the ninth, with none back, at 3.3745 (1 m), 3.3778 (2 m), 3.3805 and 3.3818.
local LANDING_GIVE_BACK_UPDATES = 8

-- The air trick's modifiers, in this order: LB, RB, LT, RT.
local MODIFIERS = 4

local function finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

local function copy(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

local function sanitize(source)
    source = source or {}
    local result = {}
    local function bounded(name, low, high)
        local value = source[name]
        return clamp(finite(value) and value or defaults[name], low, high)
    end
    result.deadzone = bounded("deadzone", 0, 0.45)
    result.steer_curve = bounded("steer_curve", 0, 1)
    result.neutral_threshold = bounded("neutral_threshold", 0.05, 0.40)
    result.trick_threshold = bounded("trick_threshold", math.max(0.55, result.neutral_threshold + 0.10), 0.95)
    result.hop_back_threshold = bounded("hop_back_threshold", 0.55, 0.95)
    result.hop_forward_threshold = bounded("hop_forward_threshold", 0.40, 0.95)
    result.hop_lateral_limit = bounded("hop_lateral_limit", 0.10, 0.50)
    result.hop_flick_seconds = bounded("hop_flick_seconds", 0.04, 0.75)
    result.hop_charge_seconds = bounded("hop_charge_seconds", 0.02, 1.00)
    result.hop_flick_floor = bounded("hop_flick_floor", 0.25, 1)
    result.hop_release_lateral_limit = bounded("hop_release_lateral_limit", result.hop_lateral_limit, 0.9)
    result.trick_rearm = bounded("trick_rearm", result.neutral_threshold + 0.05, result.trick_threshold - 0.10)
    result.trick_modifier_pre_seconds = bounded("trick_modifier_pre_seconds", 0, 0.3)
    result.trick_modifier_post_seconds = bounded("trick_modifier_post_seconds", 0, 0.3)
    result.trick_early_seconds = bounded("trick_early_seconds", 0, 0.3)
    result.settle_full_flick = source.settle_full_flick == true
    result.manual_threshold = bounded("manual_threshold", 0.05, result.hop_back_threshold - 0.10)
    result.trigger_neutral = bounded("trigger_neutral", 0.01, 0.20)
    result.modifier_threshold = bounded("modifier_threshold", math.max(0.1, result.trigger_neutral + 0.05), 0.95)
    result.max_sample_seconds = bounded("max_sample_seconds", 0.01, 0.25)
    result.manual_entry_seconds = bounded("manual_entry_seconds", 0, 0.3)
    result.manual_carry_seconds = bounded("manual_carry_seconds", 0, 1)
    result.manual_preload = bounded("manual_preload", 0, 1)
    result.manual_hop_back_threshold = bounded("manual_hop_back_threshold", result.hop_back_threshold, 0.95)
    result.air_turn_wind_seconds = bounded("air_turn_wind_seconds", 0, 1)
    result.air_turn_push = bounded("air_turn_push", 0.1, 1)
    result.air_turn_touch_seconds = bounded("air_turn_touch_seconds", 0, 0.2)
    result.hop_early_seconds = bounded("hop_early_seconds", 0, 0.2)
    return result
end

function Input.actions()
    return {
        active = false, hop_pressed = false, hop_kind = "none", steer = 0, front_weight = 0, rear_weight = 0,
        pedal = 0, brake = 0, preload = 0, hop_strength = 0, manual = 0, nose_manual = 0, manual_held = false,
        manual_held_amount = 0, nose_manual_held = false, nose_manual_held_amount = 0, hop_early = 0, hop_landing = 0,
        handlebar = "none", tailwhip = "none", air_pitch = 0, air_yaw = 0, movement = catalog.none,
    }
end

-- Fill the same defaults as the C++ RawInput aggregate. A caller-supplied
-- device is a uint32 routing key. A source adapter must separately track exact
-- native lease/source/context identity and reset gestures when that changes.
function Input.raw(source)
    source = source or {}
    local result = {
        left_x = 0, left_y = 0, right_x = 0, right_y = 0, pedal = 0, brake = 0,
        available = false, focused = true, menu_open = false, device = 0,
        quick_hop = false, left_trigger = 0, right_trigger = 0,
        left_shoulder = false, right_shoulder = false,
    }
    for key in pairs(result) do
        if source[key] ~= nil then result[key] = source[key] end
    end
    return result
end

local function normalize(settings, x, y, steering)
    x, y = clamp(x, -1, 1), clamp(y, -1, 1)
    local length = math.sqrt(x * x + y * y)
    local dead = settings.deadzone
    -- Let the left thumb make small corrections sooner. Blend back into the
    -- existing curve before a third of the throw, preserving full lock.
    if steering and dead == defaults.deadzone then
        dead = 0.10 + 0.02 * clamp((length - 0.10) / 0.22, 0, 1)
    end
    if length <= dead then return { x = 0, y = 0, magnitude = 0 } end
    local magnitude = (math.min(length, 1) - dead) / (1 - dead)
    local lateral = x / length * magnitude
    if steering then
        -- Suppress a slightly off-axis pump or flip without a step at the edge.
        local margin = math.min(dead, math.abs(y) * 0.16)
        lateral *= clamp((math.abs(x) - margin) / 0.12, 0, 1)
        -- A partial pump can clear the radial deadzone with no extra
        -- sideways travel. Keep the first correction near the response
        -- of a straight left or right push, then let the radial curve take over.
        if settings.deadzone == defaults.deadzone then
            local travel = math.max(0, math.abs(x) - 0.10)
            local limit = travel * (1 + math.min(1, travel / 0.12))
            lateral = clamp(lateral, -limit, limit)
        end
    end
    return { x = lateral, y = y / length * magnitude, magnitude = magnitude }
end

-- On a change of ground, update restores an uninterrupted manual entry
-- separately. Whether the stick still holds one (_manual_held, and
-- _nose_held for a nose manual), whether that one was established enough to
-- carry into a charge (_manual_established), and whether a landing may go into
-- one (_land_armed), carry across it.
function Mapper:_clear_gestures()
    self._rear_armed, self._air_pitch_armed, self._land_trick_armed = false, false, false
    self._hop_pending, self._charge_seconds, self._release_seconds = false, 0, 0
    self._manual_seconds, self._manual_side, self._manual_carry, self._manual_live = 0, nil, false, false
    self._air_turn_armed, self._air_turn_side, self._air_turn_least = false, 0, 0
    -- The air trick's gesture (_air_trick). The first step in the air is its baseline (_trick_start). _trick_below:
    -- the stick has been below trick_rearm since it last picked, so the next push is fresh; _trick_unspent: a fresh
    -- push that reached trick_threshold where no trick is, so its first selecting slot is still fresh;
    -- _trick_out: at trick_threshold or more on the last step. _trick_slot is the slot last remembered,
    -- _trick_read_slot the slot of the latest step at trick_threshold, and _trick_last the trick picked last
    -- (or the one the take-off's stick and chord would pick). A pending selection waits for its chord.
    -- _trick_latch remembers the Invert slot where both shoulders were down
    -- together. It clears on leaving that slot or ending the selection.
    self._trick_start, self._trick_below, self._trick_unspent, self._trick_out = true, false, false, false
    self._trick_slot, self._trick_read_slot, self._trick_last = -1, -1, catalog.none
    self._trick_pending, self._trick_age, self._trick_kind, self._trick_latch = false, 0, "none", false
    -- How long ago a modifier was pressed with the stick not out (part way, say, from a manual held through
    -- take-off), so the stick going out just after it is the press's (_air_trick).
    self._trick_press_seconds = math.huge
    self._shoulder_age = math.huge
    self._waited_single = false
    self._land_return = nil
    -- Per modifier (LB, RB, LT, RT): on at the last step, how long since it was let go, whether it may still count
    -- once let go (not used up by a pick since it was pressed), and whether the pending selection counts it.
    local on, off, usable, pre = self._mod_on, self._mod_off, self._mod_usable, self._trick_pre
    for i = 1, MODIFIERS do on[i], off[i], usable[i], pre[i] = false, math.huge, true, false end
end

function Mapper:reset()
    self._gated, self._device_known, self._context_known = true, false, false
    self._quick_hop_held = false
    self._kerb_age, self._kerb_touch = nil, false
    self._manual_held, self._manual_established, self._land_armed, self._manual_held_amount = false, false, false, 0
    self._nose_held, self._nose_held_amount = false, 0
    -- Which side of the middle the left stick is on (0 in it), and for how long it has been out there; the least it
    -- has been held out since it was last pushed air_turn_push further, and how long ago that push was.
    self._steer_side, self._steer_out_seconds = 0, 0
    self._steer_least, self._steer_pushed_seconds = 0, math.huge
    -- The air turn's arming as the bike last came down, and how long it has been on the ground since.
    self._air_turn_kept, self._ground_seconds = nil, 0
    self._flip_side, self._flip_age, self._flip_held, self._flip_edge = 0, math.huge, nil, false
    -- How long the stick has been in the landing manual's band in the air, and on which side (-1 back, 1 forward,
    -- 0 none). Not a gesture: it has to reach the landing (update).
    self._air_band_seconds, self._air_band_side = 0, 0
    -- A pull begun on a wheel can span brief losses of support. Keep its
    -- clock separate from a new manual being set up entirely in the air.
    self._entry_seconds, self._entry_side = 0, 0
    -- The trick's modifiers and stick on the ground (_ground_trick): on at the last step, and how long ago each was
    -- pressed, or the stick pushed out, with math.huge for none since the last touch.
    local on, age = self._gmod_on, self._gmod_age
    for i = 1, MODIFIERS do on[i], age[i] = false, math.huge end
    self._gpush_age, self._gstick_below = math.huge, true
    -- The early hop (hop_early_seconds): how long ago R3 was pressed in the air, math.huge for none, and whether a
    -- landing has given it a chance. A held press can wait one step for the rear tyre.
    self._hop_early_age, self._hop_early_chance, self._hop_needs_pair = math.huge, false, false
    -- How long the wheels have been off the ground since they last left it (0 on the ground).
    self._air_seconds = 0
    -- A landing made the manual live (update) and the first grounded update with time has not yet said whether it
    -- is sent: an R3 hop there takes the landing instead, and then no landing manual is counted.
    self._land_manual_new = false
    self:_clear_gestures()
end

function Mapper:settings()
    return copy(self._settings)
end

function Mapper:configure(settings)
    self._settings = sanitize(settings)
    self:reset()
end

function Input.new(settings)
    local mapper = setmetatable({ _settings = sanitize(settings), _grounded = true, _device = 0,
        -- Made once here and refilled on a reset, so a step in the air makes no table.
        _mod_on = {}, _mod_off = {}, _mod_usable = {}, _trick_pre = {}, _gmod_on = {}, _gmod_age = {},
        -- What the air trick did, for the ride's log. They count over the mapper's life: a reset, a lost source
        -- or a new flight does not clear them, so a reader takes the change over a flight.
        _count_fired = 0, _count_committed = 0, _count_no_modifier = 0, _count_unbuilt = 0, _count_same = 0,
        _count_held = 0, _count_land_manual = 0, _count_early = 0, _count_hop_early = 0, _counts = nil }, Mapper)
    mapper:reset()
    return mapper
end

-- The air trick's counts: fired (a fresh push, slot change or press opened a selection), committed (a trick was
-- sent), the selections dropped for no modifier, for no built trick there, or for the trick just picked, and
-- held (the stick reached trick_threshold but had not been eased back since it last picked). land_manual: a
-- landing went into the manual the stick was pulled into in the air; early: a selection opened at take-off by a
-- modifier or stick put on just before it (also counted in fired); hop_early: a hop sent from R3 pressed just
-- before a landing (hop_early_seconds). The same frozen table comes back until a count changes.
function Mapper:trick_counts()
    local counts = self._counts
    if counts == nil then
        counts = table.freeze({ fired = self._count_fired, committed = self._count_committed,
            no_modifier = self._count_no_modifier, unbuilt = self._count_unbuilt, same = self._count_same,
            held = self._count_held, land_manual = self._count_land_manual, early = self._count_early,
            hop_early = self._count_hop_early })
        self._counts = counts
    end
    return counts
end

-- The right stick on the ground. Part way back is a manual, its height set by
-- how far back; all the way back charges a hop and a flick forward pops it.
-- The same band forward is the nose manual, and forward the band has no top:
-- nothing else is bound to a full forward stick on the ground, so all the way
-- forward holds the nose manual at its highest. Ending where the back band
-- ends, it sent none from right_y .8 to 1. A manual starts only after
-- manual_entry_seconds in the band, then follows the stick at once. One that
-- was established when the stick went on to full back is held at
-- manual_preload while the hop charges, and eased back into the band it goes
-- on as a manual; the step the hop pops sends none, the rider pushing the bars
-- forward to pop. From a live manual the band's top manual reaches on to
-- manual_hop_back_threshold, so a hop charges only past that. A nose manual is
-- never carried into a hop's charge, so pulling back to flick-hop lets it go
-- first: carried, it sent a rear manual of manual_preload on every charge step.
function Mapper:_ground(rear, seconds, out)
    local settings = self._settings
    if rear.magnitude <= settings.neutral_threshold and not self._hop_pending then self._rear_armed = true end
    local live = self._manual_live
    self._manual_live = false
    local top = rear.y > 0 and math.huge or live and settings.manual_hop_back_threshold or settings.hop_back_threshold
    local aligned = math.abs(rear.x) <= settings.hop_lateral_limit
    local back = aligned and rear.y <= -top
    local amount = math.abs(rear.y)
    local band = aligned and amount >= settings.manual_threshold and amount < top
    local balance = band and math.min(1, (amount - settings.manual_threshold) / (settings.hop_back_threshold - settings.manual_threshold)) or 0
    -- Out of the back band toward the middle or forward, a held manual is let go, and out of the forward band toward
    -- the middle or back, a held nose manual.
    if rear.y > -settings.manual_threshold then self._manual_held, self._manual_established = false, false end
    if rear.y < settings.manual_threshold then self._nose_held = false end
    if not self._hop_pending and self._rear_armed and back then
        self._hop_pending, self._rear_armed = true, false
        self._charge_seconds, self._release_seconds = 0, 0
        self._manual_carry = live and self._manual_side == -1
            and (self._manual_established or self._manual_seconds >= settings.manual_carry_seconds - HELD_SLACK)
        self._manual_established = self._manual_carry
    end
    if self._hop_pending then
        local carry = self._manual_carry
        self._manual_seconds = 0
        -- A charge starts only with the stick straight back (aligned), but goes on with it this far out of line.
        if math.abs(rear.x) > settings.hop_release_lateral_limit then
            self._hop_pending = false
            if carry then self._rear_armed, self._manual_carry = true, false end
            return
        end
        if back then
            self._charge_seconds = math.min(self._charge_seconds + seconds, settings.hop_charge_seconds)
            self._release_seconds = 0
        else
            self._release_seconds = self._release_seconds + seconds
        end
        if self._release_seconds > settings.hop_flick_seconds then
            -- Eased back with no flick: the hop lapses and the stick is the manual's again, a carried manual going
            -- straight on. Left unarmed after a charge that carried none, the band gave nothing until the stick
            -- had been back in the middle.
            self._hop_pending, self._rear_armed, self._manual_carry = false, true, false
        else
            out.preload = self._charge_seconds / settings.hop_charge_seconds
            if rear.y >= settings.hop_forward_threshold then
                out.hop_pressed, out.hop_kind = true, "flick"
                out.hop_strength = clamp(out.preload, settings.hop_flick_floor, 1)
                out.preload, self._hop_pending, self._manual_carry = 0, false, false
                return
            end
            if carry and (back or band and rear.y < 0) then
                out.manual, self._manual_live = back and settings.manual_preload or balance, true
            end
            return
        end
    end
    local side = rear.y < 0 and -1 or 1
    if self._rear_armed and band then
        if self._manual_side ~= nil and self._manual_side ~= side then self._manual_seconds, live = 0, false end
        self._manual_side = side
        self._manual_seconds = self._manual_seconds + seconds
        if live or self._manual_seconds >= settings.manual_entry_seconds - HELD_SLACK then
            if side < 0 then
                out.manual, self._manual_held = balance, true
                if self._manual_seconds >= settings.manual_carry_seconds - HELD_SLACK then self._manual_established = true end
            else
                out.nose_manual, self._nose_held = balance, true
            end
            self._manual_live = true
        end
    else
        self._manual_seconds, self._manual_side = 0, nil
    end
end

local function landing_side(settings, rear)
    if math.abs(rear.x) > settings.hop_lateral_limit then return 0 end
    if rear.y <= -settings.manual_threshold and rear.y > -settings.hop_back_threshold then return -1 end
    if rear.y >= settings.manual_threshold then return 1 end
    return 0
end

-- In the air nothing is held up, but a landing can go into a manual: one the
-- stick still holds from take-off, or, once the stick has been back in the
-- middle, one it is pulled into before landing. A trick modifier, or the
-- stick pushed over for a trick, takes that away until the middle again. Only
-- a stick that has been back in the middle in this flight counts as pushed
-- over (_land_trick_armed), so one held at the top of the band since take-off,
-- or full back charging a hop, is still the manual. Taken for a trick, both
-- were lost on a single step's lost support. A trick picked on this step
-- (committed) takes it away too, as a pick with a modifier just let go has no
-- modifier on. A nose manual is held the same way, so a landing with the stick
-- forward lands back in one. _land_trick_armed keeps the arming tricks had
-- before they could be picked from a stick eased part way back: armed the way
-- tricks are now, below trick_rearm, a manual at 0.35 pulled to the top of its
-- band would lose the landing. The time the stick has stayed in the band since, armed and with nothing else on,
-- is the manual's entry: one in it manual_entry_seconds by the touch is live on the landing step, where it
-- waited out the entry again on the ground.
function Mapper:_air_manual(rear, raw, committed, seconds)
    local settings = self._settings
    if rear.y > -settings.manual_threshold then self._manual_held, self._manual_established = false, false end
    if rear.y < settings.manual_threshold then self._nose_held = false end
    local neutral = self:_modifiers_neutral(raw)
    -- A softer trick chord should not steal the top of an unmodified manual.
    local cutoff = math.max(0.70, settings.trick_threshold)
    if not neutral or (self._land_trick_armed or self._land_return) and rear.magnitude >= cutoff
        or committed then
        self._land_armed, self._manual_held, self._manual_established = false, false, false
        self._nose_held = false
        self._land_return = nil
    elseif rear.magnitude <= settings.neutral_threshold then
        self._land_armed = true
        self._land_return = nil
    elseif not self._land_armed then
        -- Returning part way releases a trick. Only a *new* push into
        -- the manual band can lift a wheel. A stick coming home slowly
        -- or resting on the rearm edge must leave the bike level.
        if rear.magnitude < settings.trick_rearm then
            self._land_return = math.min(self._land_return or 1, rear.magnitude)
        elseif self._land_return and math.abs(rear.x) <= settings.hop_lateral_limit
            and math.abs(rear.y) >= self._land_return + 0.12 then
            self._land_armed, self._land_trick_armed, self._land_return = true, true, nil
        end
    end
    if rear.magnitude <= settings.neutral_threshold then self._land_trick_armed = true
    elseif rear.magnitude >= cutoff then self._land_trick_armed = false end
    local side = self._land_armed and neutral and not committed and landing_side(settings, rear) or 0
    if side == 0 then self._air_band_seconds, self._air_band_side = 0, 0
    elseif side == self._air_band_side then self._air_band_seconds = self._air_band_seconds + seconds
    else self._air_band_seconds, self._air_band_side = seconds, side end
end

local function vertical_amount(settings, front, raw)
    -- A spin can keep the left stick out even with no pitch input.
    -- Measure vertical rest on its own and keep the radial limit at full tilt.
    local amount = math.abs(front.y)
    if amount > 0 and raw.left_x ~= 0 then
        amount = math.min(amount, math.abs(normalize(settings, 0, raw.left_y, true).y))
    end
    return amount
end

function Mapper:_air_pitch(front, amount, out)
    local settings = self._settings
    if amount <= settings.neutral_threshold then self._air_pitch_armed = true; return end
    if not self._air_pitch_armed then return end
    if amount > settings.manual_threshold then
        local strength = clamp((amount - settings.manual_threshold) / (1 - settings.manual_threshold), 0, 1)
        out.air_pitch = front.y < 0 and -strength or strength
    end
end

-- Which side of the middle the left stick is across: -1, 0 in the neutral band, or 1.
local function steer_side(settings, front)
    if front.x > settings.neutral_threshold then return 1 end
    if front.x < -settings.neutral_threshold then return -1 end
    return 0
end

-- The left stick across in the air is a turn of the bike about its own up, once armed (air_turn_wind_seconds):
-- armed at take-off by a fresh push, or in the air by the middle, the other side, or a further push. Unarmed it
-- sends none, so a stick held from a corner through a hop leaves the bike as before. Once armed it stays armed
-- for the flight.
function Mapper:_air_turn(front, raw, out)
    local settings = self._settings
    local side, amount = steer_side(settings, front), math.abs(front.x)
    if not self._air_turn_armed then
        if side == 0 or side ~= self._air_turn_side or amount >= self._air_turn_least + settings.air_turn_push - HELD_SLACK then
            self._air_turn_armed = true
        else
            self._air_turn_least = math.min(self._air_turn_least, amount)
        end
    end
    -- Apply the deadzone to the output only. Otherwise a carve held over
    -- the lip looks like the stick came home, arming a turn on release.
    -- Keep light sideways inputs near their horizontal response even
    -- when pitch increases the radial magnitude. Fade out the remaining
    -- turn inside the flip gesture. At a walk the bike also reads steer.
    if front.y ~= 0 and amount < 0.6 then
        local axial = normalize(settings, raw.left_x, 0, true).x
        local fade = clamp((0.6 - math.abs(raw.left_x)) / 0.2, 0, 1)
        local vertical = clamp((math.abs(front.y) - 0.65) / 0.13, 0, 1)
        local inside = clamp((0.38 - amount) / 0.15, 0, 1)
        out.steer = (front.x + (axial - front.x) * fade) * (1 - vertical * inside)
    end
    if self._air_turn_armed and math.abs(out.steer) > settings.neutral_threshold then out.air_yaw = out.steer end
end

function Mapper:_modifiers_neutral(raw)
    return not raw.left_shoulder and not raw.right_shoulder
        and raw.left_trigger <= self._settings.trigger_neutral and raw.right_trigger <= self._settings.trigger_neutral
end

-- The modifier set the catalog numbers its tricks by (catalog.lua), or -1 with none.
local function chord_set(lb, rb, lt, rt)
    if lb and rt then return 0 end
    if rb and lt then return 1 end
    if lb and rb then return 2 end
    if lb then return 3 end
    if rb then return 4 end
    if lt and rt then return 5 end
    if lt then return 6 end
    if rt then return 7 end
    return -1
end

-- The right stick's slot: 0 forward, then round to the right, 4 back. Forward and back are 60 degrees wide.
local function slot_at(degrees)
    degrees = degrees % 360
    if degrees < 30 or degrees > 330 then return 0 end
    if degrees > 150 and degrees < 210 then return 4 end
    return math.floor((degrees + 22.5) / 45) % 8
end

local function stick_degrees(rear)
    local degrees = math.atan2(rear.x, rear.y) * 180 / math.pi
    if degrees < 0 then degrees = degrees + 360 end
    return degrees
end

local function stick_slot(rear)
    return slot_at(stick_degrees(rear))
end

-- A held stick counts as moved into another slot only once it is this many degrees past the edge of the slot
-- remembered. Without it a stick and LB held through take-off at about 110 degrees, drifting a few degrees across
-- the edge between the one hander and the barspin, picked a trick by itself, and one wobbling on that edge picked
-- on every step (40 in 40 steps, the input review of slice 1).
local SLOT_KEEP_DEGREES = 8

local function kept_slot(degrees, remembered)
    if remembered >= 0 and (slot_at(degrees - SLOT_KEEP_DEGREES) == remembered
        or slot_at(degrees + SLOT_KEEP_DEGREES) == remembered) then
        return remembered
    end
    return slot_at(degrees)
end

-- How long a selection that snaps to a cell a thumb crosses on its way to a built neighbour waits before it commits,
-- so the stick is out there on the third step; a stick let go or a selection closed commits it at once. This applies
-- to the Crankflip (both triggers, slot 4) and Invert (LB+RB, slots 2 and 6). A curved flick to a back diagonal
-- is read at 180 degrees for one or two steps on its way (slice 3's review, probe_sweep.lua: 's5 180>135' k1 and k2
-- and seven more), and at 7d6fb151, the back cell unbuilt, the selection followed it on to the Tailwhip; committed on
-- its first step the Crankflip took it. LB+RB aimed at the back-right diagonal crosses 112.5 degrees as easily (part
-- I's review, probe_sweep2.lua: 's2 90>135' and '90>180', k1 and k2): 1ab6e55d picked the No Hander there, the Invert
-- committed on its first step took it. Two steps keeps every such case what it was; a stick held in the cell for three
-- steps picks the cell's trick, as before. The cost: the stick must be out two steps sooner for the last trick of a
-- full 0.61 m hop, by step 21 for the Crankflip (instead of 23) and by step 19 for the Invert (its last accepted pick
-- is 21). Compared with half a native step to spare, as Mapping's whole milliseconds make two steps 33 ms.
local CELL_SETTLE_SECONDS = 2 / 60

-- Slots 0, 1 and 7 never pick a trick: the forward stick left over from a hop's pop sweeps up to 40 degrees
-- either way, so a trick there would start by itself.
local function selecting(slot)
    return slot >= 2 and slot <= 6
end

-- The built trick a modifier set and slot pick, with the bar or tail turn it asks for; catalog.none for the rest.
-- A trick snaps from the slots beside it, so a stick that misses by a slot still picks it. The eight picks that
-- were exact before (34, 44, 52, 56, 36, 42, 66, 72) are unchanged. Round 17 adds the Crankflip on both triggers
-- straight back and the Suicide No Hander on LB+RB back, its neighbours forgiving as for the others. Both sideways
-- slots on LB+RB pick the Invert. Wait for a curved flick to reach a back diagonal first (CELL_SETTLE_SECONDS).
local function snap(set, slot)
    if not selecting(slot) then return catalog.none, "none", "none" end
    if set == 2 then
        if slot == 2 or slot == 6 then return 22, "none", "none" end -- Invert
        if slot >= 3 and slot <= 5 then return 24, "none", "none" end -- Suicide No Hander
    elseif set == 3 then
        if slot == 2 or slot == 6 then return 36, "none", "none" end -- One Hander Left
        return 34, "left", "none" -- Barspin Left
    elseif set == 4 then
        if slot == 2 or slot == 6 then return 42, "none", "none" end -- One Hander Right
        return 44, "right", "none" -- Barspin Right
    elseif set == 5 then
        if slot <= 3 then return 52, "none", "right" end -- Tailwhip Right
        if slot >= 5 then return 56, "none", "left" end -- Tailwhip Left
        return 54, "none", "none" -- Crankflip
    elseif set == 6 then return 66, "none", "none" -- One Footer Left
    elseif set == 7 then return 72, "none", "none" end -- One Footer Right
    return catalog.none, "none", "none"
end

-- A trigger goes on above modifier_threshold and, once on (was), stays on until it is back at trigger_neutral: a
-- finger resting near the threshold went on and off, and each time on was a fresh press, a One Footer every six
-- steps for as long as it rested there.
local function modifier_on(settings, raw, i, was)
    if i == 1 then return raw.left_shoulder end
    if i == 2 then return raw.right_shoulder end
    local value = i == 3 and raw.left_trigger or raw.right_trigger
    return value > settings.modifier_threshold or was == true and value > settings.trigger_neutral
end

function Mapper:_count(name)
    self[name] = self[name] + 1
    self._counts = nil
end

-- Take-off establishes the air baseline. Check this sample against the last
-- ground sample first, or a fresh push or press on this exact step disappears
-- into the baseline. Only a later air step can commit the selection.
function Mapper:_trick_baseline(rear, raw, seconds)
    local settings = self._settings
    -- A held projection has no new input and still costs one native step of
    -- the early window, as a take-off with time would.
    self:_ground_trick(rear, raw, seconds > 0 and seconds or NATIVE_SECONDS)
    local on, off, usable, pre = self._mod_on, self._mod_off, self._mod_usable, self._trick_pre
    local pressed = math.huge
    for i = 1, MODIFIERS do
        local now = self._gmod_on[i]
        if now then pressed = math.min(pressed, self._gmod_age[i]) end
        on[i], off[i], usable[i], pre[i] = now, now and 0 or math.huge, true, false
    end
    self._trick_start, self._trick_pending, self._trick_unspent, self._trick_latch = false, false, false, false
    self._shoulder_age = math.min(self._gmod_age[1], self._gmod_age[2])
    local held = rear.magnitude >= settings.trick_rearm
    self._trick_below, self._trick_out = not held, rear.magnitude >= settings.trick_threshold
    self._trick_slot, self._trick_read_slot, self._trick_last = -1, -1, catalog.none
    if held then
        local slot = stick_slot(rear)
        self._trick_slot = slot
        if self._trick_out then self._trick_read_slot = slot end
        self._trick_last = snap(chord_set(on[1], on[2], on[3], on[4]), slot)
    end
    if settings.trick_early_seconds <= 0 then return end
    local window = settings.trick_early_seconds + HELD_SLACK
    if not self._trick_out then
        -- From a manual the stick can still be part way out when the
        -- modifier arrives. Keep its age for the ordinary press-then-push rule.
        if held and pressed <= window then self._trick_press_seconds = pressed end
        return
    end
    if not selecting(self._trick_slot) or math.min(self._gpush_age, pressed) > window
        or chord_set(on[1], on[2], on[3], on[4]) == -1 then return end
    self._trick_pending, self._trick_age, self._trick_kind = true, 0, "push"
    if self._trick_last == 22 then self._trick_latch = self._trick_read_slot end
    -- The modifiers on now take part, as those on when a selection opens in the air do.
    for i = 1, MODIFIERS do pre[i] = on[i] end
    self:_count("_count_fired")
    self:_count("_count_early")
end

-- The trick's modifiers and stick on the ground, for the take-off (_trick_baseline): an off-to-on press, or the
-- stick pushed out to trick_threshold from below trick_rearm, starts its age; held, it grows; let go, it has none.
-- A touch takes the state from the last step in the air with no age (update), so what was held there is not fresh
-- and a press on the touch step itself is.
function Mapper:_ground_trick(rear, raw, seconds)
    local settings = self._settings
    local on, age = self._gmod_on, self._gmod_age
    for i = 1, MODIFIERS do
        local now = modifier_on(settings, raw, i, on[i])
        if not now then age[i] = math.huge
        elseif not on[i] then age[i] = 0
        else age[i] = age[i] + seconds end
        on[i] = now
    end
    if rear.magnitude < settings.trick_rearm then
        self._gstick_below, self._gpush_age = true, math.huge
    elseif rear.magnitude >= settings.trick_threshold and self._gstick_below then
        self._gstick_below, self._gpush_age = false, 0
    else
        self._gpush_age = self._gpush_age + seconds
    end
end

-- A trick in the air needs a chord and the stick out (trick_threshold, in a selecting slot) at the same time,
-- and one of them fresh: a push from below trick_rearm, the stick moved into another slot, or a modifier pressed
-- with the stick out. So the button may come before or after the stick. A fresh event opens a pending selection;
-- each step it reads the chord (a modifier on now, or let go no more than trick_modifier_pre_seconds before it
-- opened and pressed since the last pick) and the latest slot the stick was out in, so a curved flick reads
-- where it ended up. It picks once that gives a built trick, except that a single trigger waits
-- trick_modifier_post_seconds for the other one (both are a tailwhip), and a slot change onto the trick just
-- picked picks nothing. Otherwise it is dropped once that window has closed, or once the stick is let go below
-- trick_rearm. A pick sends a one-step pulse, as before: movement, and handlebar or tailwhip for a spin.
-- Before this, only a stick that had been in the middle in this flight picked, on the step it reached
-- trick_threshold, with its modifier already down and in the exact slot; the rest was thrown away without a word.
-- Returns whether a trick was picked on this step.
function Mapper:_air_trick(rear, raw, out, seconds)
    local settings = self._settings
    if self._trick_start then self:_trick_baseline(rear, raw, seconds); return false end
    local on, off, usable, pre = self._mod_on, self._mod_off, self._mod_usable, self._trick_pre
    local pressed = false
    local new_shoulder = raw.left_shoulder and not on[1] or raw.right_shoulder and not on[2]
    self._shoulder_age = new_shoulder and 0 or self._shoulder_age + seconds
    for i = 1, MODIFIERS do
        local now = modifier_on(settings, raw, i, on[i])
        if now then
            if not on[i] then pressed, usable[i] = true, true end
            off[i] = 0
        elseif on[i] then
            off[i] = 0 -- let go on this step
        else
            off[i] = off[i] + seconds
        end
        on[i] = now
    end
    local magnitude = rear.magnitude
    local was_out, out_now = self._trick_out, magnitude >= settings.trick_threshold
    local gone = magnitude < settings.trick_rearm
    self._trick_out = out_now
    if pressed and not out_now then self._trick_press_seconds = 0
    else self._trick_press_seconds = self._trick_press_seconds + seconds end
    if gone then self._trick_below, self._trick_unspent = true, false end
    local fresh
    if out_now then
        local degrees = stick_degrees(rear)
        local slot = slot_at(degrees)
        local picks = selecting(slot)
        self._trick_read_slot = slot
        if self._trick_below then
            self._trick_below, self._trick_slot = false, slot
            if picks then fresh = "push" else self._trick_unspent = true end
        -- A fresh flick may cross a forward diagonal before reaching its first trick.
        -- Keep the eight-degree margin for a stick held through takeoff or already spent.
        elseif (self._trick_unspent and picks) or kept_slot(degrees, self._trick_slot) ~= self._trick_slot then
            self._trick_slot = slot
            if picks then
                fresh = self._trick_unspent and "push" or "slot"
                self._trick_unspent = false
            end
        end
        if pressed and picks and fresh ~= "push" then fresh = "press" end
        -- A modifier pressed with the stick part way out, the stick then going on out within
        -- trick_modifier_pre_seconds: the press is the fresh half. A button and then the stick picked nothing from a
        -- stick that had not been below trick_rearm, as from a manual near the top of its band through a hop.
        if not fresh and not was_out and picks
            and self._trick_press_seconds <= settings.trick_modifier_pre_seconds + HELD_SLACK then
            fresh = "press"
        end
        -- Pushed out again without being eased back: not fresh, and counted so a log can say so.
        if not fresh and not was_out and picks and not self._trick_pending then self:_count("_count_held") end
    end
    local opened = false
    if fresh then
        if not self._trick_pending then
            self._trick_pending, self._trick_age, self._trick_kind, opened = true, 0, fresh, true
            self._waited_single = false
            local window = settings.trick_modifier_pre_seconds + HELD_SLACK
            for i = 1, MODIFIERS do pre[i] = not on[i] and usable[i] and off[i] <= window end
            self:_count("_count_fired")
        elseif fresh ~= "slot" then
            -- A push or a press while a slot change waits makes it fresh enough to pick the same trick again.
            self._trick_kind = fresh
            -- A press starts the single trigger's wait again: timed from the stick, LT three or four steps after it
            -- and RT a step later gave a One Footer, and the Tailwhip was then refused as busy.
            if fresh == "press" then self._trick_age, opened = 0, true end
        end
    end
    if not self._trick_pending then return false end
    if not opened then self._trick_age = self._trick_age + seconds end
    -- A modifier on while a selection waits counts until it closes, so a trigger tapped for three steps with the
    -- stick out is still a One Footer when the wait for the other trigger ends.
    for i = 1, MODIFIERS do
        if on[i] and usable[i] then pre[i] = true end
    end
    local lt, rt = on[3] or pre[3], on[4] or pre[4]
    local lb, rb = on[1] or pre[1], on[2] or pre[2]
    -- Keep the press latch for jitter, but ignore release pressure on
    -- each spent trigger independently. Both can be easing off after
    -- a crankflip when the stick moves before the next modifier.
    -- An unused tap can still complete a chord.
    local threshold = settings.modifier_threshold
    if not usable[3] and raw.left_trigger <= threshold then lt = false end
    if not usable[4] and raw.right_trigger <= threshold then rt = false end
    local set = chord_set(lb, rb, lt, rt)
    local id, handlebar, tailwhip = snap(set, self._trick_read_slot)
    -- The No Hander needs both shoulders down on the step it picks, not one let go within the pre window: the hands
    -- leave the bars for as long as the stick is held, which a shoulder already let go cannot mean. Such a step picks
    -- nothing, as LB+RB back did before round 17. The Invert (LB+RB sideways), another pose held while the stick is held,
    -- takes the same rule, but waits (CELL_SETTLE_SECONDS) before it picks: so for it the rule is a latch, both
    -- shoulders down on a step of the wait with the stick out in its cell. Read live on the pick step, a rider who
    -- pressed both, pushed right and let it all go within two steps lost the Invert that a Crankflip's tap keeps. The
    -- latch is dropped once the stick reads another cell, so a stick moved on to the No Hander's with a shoulder up
    -- picks nothing there, and back in the Invert's it needs both down again. Out means at trick_rearm or more, where
    -- the read slot still holds the cell: set only past trick_threshold, the stick pushed right and both shoulders
    -- pressed as it eased to 0.6 never picked the Invert, though the same pads pick the No Hander and the Crankflip
    -- (f3-review\probe_b.lua). The let-go step is below trick_rearm, so a chord pressed only then is still no Invert.
    if id == 22 then
        if self._trick_latch ~= self._trick_read_slot then self._trick_latch = false end
        if on[1] and on[2] and not gone then self._trick_latch = self._trick_read_slot end
        if not self._trick_latch then id = catalog.none end
    else
        self._trick_latch = false
        if id == 24 and not (on[1] and on[2]) then id, handlebar, tailwhip = catalog.none, "none", "none" end
    end
    local closed = self._trick_age >= settings.trick_modifier_post_seconds - HELD_SLACK
    local built = id ~= catalog.none
    local same = built and self._trick_kind == "slot" and id == self._trick_last
    -- The Crankflip and the Invert wait CELL_SETTLE_SECONDS from the selection's opening (or the press that renewed
    -- it) unless the stick is let go or the selection has closed; meanwhile it stays open and follows the stick.
    -- A hard flick can beat the second shoulder by two ticks too. Count
    -- from the press so a shoulder held before the flick has no extra lag.
    local single = (set == 3 or set == 4) and (magnitude < 0.8
        or settings.settle_full_flick and (on[1] or on[2]) and self._shoulder_age < CELL_SETTLE_SECONDS - NATIVE_SECONDS / 2)
    if (id == 54 or id == 22 or single) and not same and not closed and not gone
        and self._trick_age < CELL_SETTLE_SECONDS - NATIVE_SECONDS / 2 then
        if single then self._waited_single = true end
        return false
    end
    if built and not same and (closed or gone or (set ~= 6 and set ~= 7)) then
        out.movement, out.handlebar, out.tailwhip = id, handlebar, tailwhip
        if settings.settle_full_flick and self._waited_single
            and self._trick_age >= CELL_SETTLE_SECONDS - NATIVE_SECONDS / 2 then
            if id == 36 or id == 42 then out.hand_settled = true
            elseif id == 34 or id == 44 then out.bar_settled = true end
        end
        -- A tap can commit with the stick already centred.
        if id == 22 and self._trick_latch == 6 then out.invert_side = "left" end
        -- A curved flick can settle just across a slot edge. Measure the next
        -- roll from the accepted direction and spend the push even if it began forward.
        self._trick_slot, self._trick_unspent = self._trick_read_slot, false
        self._trick_last, self._trick_pending, self._trick_press_seconds = id, false, math.huge
        self._trick_latch = false
        -- The modifiers that took part are used up: let go, they no longer count for the next pick.
        for i = 1, MODIFIERS do
            if on[i] or pre[i] then usable[i] = false end
            pre[i] = false
        end
        self:_count("_count_committed")
        return true
    end
    if same or closed or gone then
        self._trick_pending, self._trick_latch = false, false
        for i = 1, MODIFIERS do pre[i] = false end
        if same then self:_count("_count_same")
        elseif set == -1 then self:_count("_count_no_modifier")
        else self:_count("_count_unbuilt") end
    end
    return false
end

local numeric_fields = { "left_x", "left_y", "right_x", "right_y", "pedal", "brake", "left_trigger", "right_trigger" }
local boolean_fields = { "available", "focused", "menu_open", "quick_hop", "left_shoulder", "right_shoulder" }

local function update(self, source, context, seconds, allow_zero)
    local raw = Input.raw(source)
    local grounded = context == nil or context.grounded == nil or context.grounded
    -- Supported by the pegs alone (Mapping's hop_supported), not by a wheel.
    local peg = context ~= nil and context.peg == true
    -- On the front wheel alone, as in a nose-first landing (Mapping's front_only): an early hop sent there threw the
    -- bike over the bars off a 35 degree kicker at 6 m/s (ride_fall_tests). Never send one on that support.
    local front_only = context ~= nil and context.front_only == true
    local valid = type(grounded) == "boolean" and finite(raw.device) and raw.device % 1 == 0
        and raw.device >= 0 and raw.device <= 4294967295
    for _, field in ipairs(numeric_fields) do valid = valid and finite(raw[field]) end
    for _, field in ipairs(boolean_fields) do valid = valid and type(raw[field]) == "boolean" end
    if not valid or not raw.available or not raw.focused or raw.menu_open
        or not finite(seconds) or seconds < 0 or (seconds == 0 and not allow_zero)
        or seconds > self._settings.max_sample_seconds then
        self:reset()
        return Input.actions()
    end
    if not self._device_known or self._device ~= raw.device then
        self:reset()
        self._device_known, self._device = true, raw.device
    end
    local front = normalize(self._settings, raw.left_x, raw.left_y, true)
    local rear = normalize(self._settings, raw.right_x, raw.right_y)
    local pedal, brake = clamp(raw.pedal, 0, 1), clamp(raw.brake, 0, 1)
    if self._gated then
        if front.magnitude > self._settings.neutral_threshold or rear.magnitude > self._settings.neutral_threshold
            or pedal > self._settings.trigger_neutral or brake > self._settings.trigger_neutral
            or raw.quick_hop or not self:_modifiers_neutral(raw) then return Input.actions() end
        self._gated = false
    end
    -- How long the left stick has been out of the middle on this side; crossing straight over starts it again. A
    -- push air_turn_push further out than the least it has been held since the last such push is fresh as well.
    local side = steer_side(self._settings, front)
    local amount = math.abs(front.x)
    if side == 0 or side ~= self._steer_side then
        self._steer_out_seconds, self._steer_least, self._steer_pushed_seconds = 0, amount, math.huge
    end
    if side ~= 0 then
        self._steer_out_seconds = self._steer_out_seconds + seconds
        self._steer_pushed_seconds = self._steer_pushed_seconds + seconds
        if amount >= self._steer_least + self._settings.air_turn_push - HELD_SLACK then
            self._steer_least, self._steer_pushed_seconds = amount, 0
        else
            self._steer_least = math.min(self._steer_least, amount)
        end
    end
    self._steer_side = side
    -- Track a deliberately vertical push across takeoff. A pump held into
    -- the jump or a diagonal carve must not start a flip.
    -- Crossing the edge of the vertical sector or bobbling around the
    -- threshold must not refresh a pump held through the lip. Once pushed,
    -- require a deliberate ease-off or a reversal before another attempt.
    local vertical = math.sign(front.y)
    -- Use the same vertical travel as pitch. A sideways correction
    -- must not lift a steady pump across the flip threshold.
    local pitch = vertical_amount(self._settings, front, raw)
    if vertical ~= self._flip_side or pitch < 0.65 then
        self._flip_side, self._flip_age, self._flip_held, self._flip_edge = 0, math.huge, nil, false
    end
    -- A thumb can land just outside the vertical sector on its first
    -- sample. Allow two steps to settle inside it, then tolerate small
    -- sideways noise during a hold. A carve cannot start or renew the push.
    local straight = amount <= (self._flip_held and 0.25 or 0.23)
    if self._flip_side == 0 and pitch >= 0.82 then
        self._flip_side, self._flip_age = vertical, amount <= 0.245 and 0 or math.huge
        self._flip_edge = not straight
    else
        self._flip_age += seconds
    end
    if self._flip_edge then
        if self._flip_age > 0.035 or amount > 0.245 or pitch < 0.78 then self._flip_age = math.huge end
        if straight then self._flip_edge = false end
    end
    local flip = straight and pitch >= 0.78 and self._flip_side or 0
    -- A pair of taps separated by a carve is not a held push. Leaving
    -- the sector breaks the hold without refreshing the original push.
    if flip == 0 then self._flip_held = nil
    else self._flip_held = self._flip_held and self._flip_held + seconds or 0 end
    local entry_side = not peg and not raw.quick_hop and brake <= self._settings.trigger_neutral
        and self:_modifiers_neutral(raw) and landing_side(self._settings, rear) or 0
    if not self._context_known or self._grounded ~= grounded then
        local known = self._context_known
        if known and not grounded then
            -- A bank can interrupt a manual during its entry delay. Let the
            -- same pull earn a landing as long as it stays in the band.
            local entering = self._rear_armed and self._manual_seconds > 0
                and self._manual_side == landing_side(self._settings, rear)
            self._land_armed = self._manual_held or self._nose_held or entering
        end
        local kept = known and grounded and { armed = self._air_turn_armed, side = self._air_turn_side,
            least = self._air_turn_least } or nil
        if known and grounded then
            -- The ground's trick state starts from the air's last step, before _clear_gestures takes it: a modifier
            -- or stick held through the touch is not fresh at the next take-off, one pressed on this step is.
            local on, age, air = self._gmod_on, self._gmod_age, self._mod_on
            for i = 1, MODIFIERS do on[i], age[i] = air[i], math.huge end
            self._gstick_below, self._gpush_age = self._trick_below, math.huge
        end
        local band, band_side = self._air_band_seconds, self._air_band_side
        self._air_band_seconds, self._air_band_side = 0, 0
        -- The early hop's one chance comes with a landing on the wheels, the press then no more than
        -- hop_early_seconds old with this update's time and no modifier on. Otherwise, and on any take-off, the
        -- press is dropped: on pegs or with LB held it would wait, to fire later from a rail or once LB was let go.
        local early = self._hop_early_age + seconds <= self._settings.hop_early_seconds + HELD_SLACK
        self._hop_needs_pair = front_only
        self._hop_early_chance = known and grounded and early and not peg and (not front_only or raw.quick_hop)
            and self:_modifiers_neutral(raw)
        if not self._hop_early_chance then self._hop_early_age = math.huge end
        self:_clear_gestures()
        self._land_manual_new = false
        -- The grounded updates with time since a landing from a real flight, for a landing hop (hop_landing); nil in
        -- the air, after a flight shorter than HOP_EARLY_AIR_SECONDS (a bump or a kerb's edge), or once past
        -- LANDING_GIVE_BACK_UPDATES. _air_seconds is still the flight's here.
        self._land_updates = (known and grounded and self._air_seconds >= HOP_EARLY_AIR_SECONDS - HELD_SLACK) and 0 or nil
        if not grounded then
            local touch = self._air_turn_kept
            if known and touch and self._ground_seconds <= self._settings.air_turn_touch_seconds + HELD_SLACK then
                -- Only touched the ground: the flight goes on as it was.
                self._air_turn_armed, self._air_turn_side, self._air_turn_least = touch.armed, touch.side, touch.least
            else
                -- Taking off, the air turn is armed by a stick in the middle or one pushed out of it just now, or
                -- pushed on just now from a carve held part way: armed only by the push out of the middle, a carve
                -- on 0.3 to 0.8 of the stick thrown to full lock as the rider popped, a step before the wheels left,
                -- turned no more than the carve's yaw, 3 to 16 degrees at 2 to 7.5 m/s. Its history is unknown on a
                -- first context in the air, so only the middle arms it there.
                local wind = self._settings.air_turn_wind_seconds + HELD_SLACK
                self._air_turn_armed = side == 0
                    or known and (self._steer_out_seconds <= wind or self._steer_pushed_seconds <= wind)
                self._air_turn_side, self._air_turn_least = side, math.abs(front.x)
            end
        end
        self._air_turn_kept, self._ground_seconds = kept, 0
        if known and grounded then
            -- Landing: the stick is armed if the air allowed a manual, and a
            -- manual still held comes back at once, on the wheel it was held
            -- on, so a step's flicker of lost support or a hop with the stick
            -- held leaves it as it was.
            self._rear_armed = self._land_armed
            self._manual_live = self._manual_held or self._nose_held
            self._manual_side = self._manual_held and -1 or self._nose_held and 1 or nil
            -- Restore time only for the same uninterrupted entry. _ground
            -- adds this sample once, including zero on a projected touch.
            if not self._manual_live and self._land_armed and entry_side ~= 0
                and entry_side == band_side and entry_side == self._entry_side then
                band = math.max(band, self._entry_seconds)
                self._manual_seconds, self._manual_side = band, band_side
            end
            -- A manual the stick was pulled into in the air, in the band its entry time by the touch, is live on
            -- this step as if entered on the ground. It used to wait out manual_entry_seconds again there, five
            -- steps of nothing after the wheels touched. Seen first in a zero-second projection (Mapping's
            -- _held_ground) it is live there, and counted once, on the first grounded update with time if an R3 hop
            -- there has not taken it. Not onto the pegs alone: no wheel is there to manual on.
            if self._land_armed and not self._manual_live and band_side ~= 0 and not peg
                and band >= self._settings.manual_entry_seconds - HELD_SLACK then
                self._manual_live, self._manual_side = true, band_side
                self._manual_seconds = self._settings.manual_entry_seconds
                self._land_manual_new = true
            end
        end
        self._context_known, self._grounded = true, grounded
    end
    if grounded then self._ground_seconds = self._ground_seconds + seconds end
    self._air_seconds = grounded and 0 or self._air_seconds + seconds
    local out = Input.actions()
    local quick_hop_pressed = raw.quick_hop and not self._quick_hop_held
    self._quick_hop_held = raw.quick_hop
    -- A held press in a measured kerb gap can use the second contact on
    -- the lower road. Never carry a tap, trick chord or bounce through it.
    local kerb = context and context.kerb
    local touched = self._kerb_touch
    self._kerb_touch = false
    if not kerb or peg or seconds == 0 or not raw.quick_hop or not self:_modifiers_neutral(raw) then
        self._kerb_age = nil
    elseif kerb == "gap" and quick_hop_pressed and not grounded
        and self._settings.hop_early_seconds > 0 then
        self._kerb_age = 0
    elseif self._kerb_age then
        self._kerb_age += seconds
        -- The window ends at first contact. A tyre touching at 100 ms
        -- still needs one more fresh observation to confirm support.
        if touched then
            if kerb == "settled" and grounded and seconds <= NATIVE_SECONDS + .002 then
                out.hop_early = self._kerb_age
                self:_count("_count_hop_early")
            end
            self._kerb_age = nil
        elseif self._kerb_age > self._settings.hop_early_seconds + HELD_SLACK
            or seconds > 2 * NATIVE_SECONDS + .002 then
            self._kerb_age = nil
        elseif grounded and kerb == "touch" then
            self._kerb_touch = true
        elseif grounded or kerb ~= "gap" then
            self._kerb_age = nil
        end
    end
    out.active, out.steer, out.front_weight, out.rear_weight = true, front.x, front.y, rear.y
    if grounded then
        local curve = self._settings.steer_curve
        out.steer = front.x * (1 - curve + curve * front.x * front.x)
    end
    local function trigger(value)
        if value <= self._settings.trigger_neutral then return 0 end
        return (value - self._settings.trigger_neutral) / (1 - self._settings.trigger_neutral)
    end
    out.pedal, out.brake = grounded and trigger(pedal) or 0, trigger(brake)
    if grounded then
        self:_ground_trick(rear, raw, seconds)
        self:_ground(rear, seconds, out)
        if self._land_updates ~= nil and seconds > 0 then
            self._land_updates = self._land_updates + 1
            if self._land_updates > LANDING_GIVE_BACK_UPDATES then self._land_updates = nil end
        end
        -- A fast 180 can touch front first, then settle on both tyres one update later.
        -- Keep only a held R3 through that step. A tap or a press on pegs expires
        -- immediately. A zero-second projection still never sends a hop.
        local early = false
        if self._hop_early_chance then
            self._hop_early_age = self._hop_early_age + seconds
            if front_only then self._hop_needs_pair = true end
            local holding = raw.quick_hop and self:_modifiers_neutral(raw) and not peg
                and self._ground_seconds <= HOP_EARLY_GROUND_SECONDS + .001
            if self._hop_needs_pair and not holding then
                self._hop_early_age, self._hop_early_chance = math.huge, false
            elseif seconds > 0 and not (front_only and self._land_updates == 1) then
                early = not peg and not front_only and self:_modifiers_neutral(raw)
                    and (not self._hop_needs_pair or context and context.paired_hop == true)
                    and self._hop_early_age <= self._settings.hop_early_seconds + HOP_EARLY_GROUND_SECONDS + HELD_SLACK
                if early then out.hop_early = self._hop_early_age; self:_count("_count_hop_early") end
                self._hop_early_age, self._hop_early_chance = math.huge, false
            end
        end
        if quick_hop_pressed or early or out.hop_early > 0 then
            -- R3 pops at once, from a manual too: this step sends none. A fresh press with the early hop is one hop.
            -- A new press on the front tyre also replaces any tap waiting for the rear.
            self._hop_early_age, self._hop_early_chance = math.huge, false
            out.hop_pressed, out.hop_strength, out.preload, out.hop_kind = true, 1, 0, "quick"
            -- Not on the pegs: no tyre is under the bike there to have speed into the ground. A flick hop is not a
            -- landing hop: its give-back was not measured.
            out.hop_landing = (seconds > 0 and not peg and self._land_updates) or 0
            out.manual, out.nose_manual = 0, 0
            self._hop_pending, self._rear_armed = false, false
            self._charge_seconds, self._release_seconds = 0, 0
            self._manual_seconds, self._manual_carry, self._manual_live = 0, false, false
        end
        if self._land_manual_new and seconds > 0 then
            if self._manual_live then self:_count("_count_land_manual") end
            self._land_manual_new = false
        end
    else
        -- R3 pressed in the air with no modifier on is kept for the landing (hop_early_seconds), and ages; a
        -- modifier on while it waits drops it, so a trick's chord is never also a hop. A press in the flight's first
        -- HOP_EARLY_AIR_SECONDS is not kept.
        if quick_hop_pressed and not self._kerb_age and self._settings.hop_early_seconds > 0 and self:_modifiers_neutral(raw)
            and self._air_seconds >= HOP_EARLY_AIR_SECONDS - HELD_SLACK then
            self._hop_early_age = 0
        elseif self._hop_early_age < math.huge then
            self._hop_early_age = self:_modifiers_neutral(raw) and self._hop_early_age + seconds or math.huge
        end
        -- The trick first, so the landing's manual knows whether a trick was picked on this step.
        local committed = self:_air_trick(rear, raw, out, seconds)
        self:_air_manual(rear, raw, committed, seconds)
        self:_air_pitch(front, pitch, out)
        self:_air_turn(front, raw, out)
        if flip ~= 0 and self._flip_held >= 0.03 and self._flip_age <= 0.20 then out.flip = flip end
    end
    if entry_side ~= 0 and ((grounded and self._rear_armed and self._manual_seconds > 0
        and not self._manual_live and not self._hop_pending and not out.hop_pressed)
        or (not grounded and self._entry_side == entry_side and self._air_band_side == entry_side)) then
        if entry_side ~= self._entry_side then self._entry_seconds = 0 end
        self._entry_side = entry_side
        self._entry_seconds = math.min(self._settings.manual_entry_seconds, self._entry_seconds + seconds)
    else
        self._entry_seconds, self._entry_side = 0, 0
    end
    -- A held push can survive a front tyre touching a ramp. Only flip starts a request.
    if flip ~= 0 and self._flip_held >= 0.03 then out.flip_held = flip end
    -- Whether the stick still holds a manual, on the ground or off it, for the kernel's walk latch: the manual itself
    -- is zero on a step's lost support, and the stick has not been let go. The nose manual's goes the same way, for
    -- the kernel's air hold when a bump throws the bike off the front.
    out.manual_held = self._manual_held
    out.nose_manual_held = self._nose_held
    self:_manual_intent(rear,raw,grounded,out)
    self:_nose_intent(rear,raw,grounded,out)
    return out
end

-- Keep an admitted rear-wheel target through input support suppression, without choosing a new target in air.
function Mapper:_manual_intent(rear,raw,grounded,out)
    local settings=self._settings
    local allowed=self._manual_held and self:_modifiers_neutral(raw) and raw.brake<=settings.trigger_neutral
        and not raw.quick_hop and not self._hop_pending and not out.hop_pressed and out.preload==0
        and out.movement==catalog.none and out.handlebar=="none" and out.tailwhip=="none"
    if grounded then
        self._manual_held_amount=allowed and out.manual>0 and out.manual or 0
    else
        local aligned=math.abs(rear.x)<=settings.hop_lateral_limit and rear.y<=-settings.manual_threshold
        local amount=aligned and math.min(1,(-rear.y-settings.manual_threshold)/(settings.hop_back_threshold-settings.manual_threshold)) or 0
        if not allowed or amount<=0 or amount~=self._manual_held_amount then self._manual_held_amount=0 end
        out.manual_held_amount=self._manual_held_amount
    end
end

-- Losing measured support may suppress the channel without releasing its admitted analog target.
-- A changed air input cannot invent another target, and this number never supplies wheel support.
function Mapper:_nose_intent(rear,raw,grounded,out)
    local settings=self._settings
    local allowed=self._nose_held and self:_modifiers_neutral(raw) and raw.brake<=settings.trigger_neutral
        and not raw.quick_hop and not self._hop_pending and not out.hop_pressed and out.preload==0
        and out.movement==catalog.none and out.handlebar=="none" and out.tailwhip=="none"
    if grounded then
        self._nose_held_amount=allowed and out.nose_manual>0 and out.nose_manual or 0
    else
        local aligned=math.abs(rear.x)<=settings.hop_lateral_limit and rear.y>=settings.manual_threshold
        local amount=aligned and math.min(1,(rear.y-settings.manual_threshold)/(settings.hop_back_threshold-settings.manual_threshold)) or 0
        if not allowed or amount<=0 or amount~=self._nose_held_amount then self._nose_held_amount=0 end
        out.nose_manual_held_amount=self._nose_held_amount
    end
end

function Mapper:update(source, context, seconds)
    return update(self, source, context, seconds, false)
end

-- Distinct ordered source observations can share one native millisecond stamp.
-- Zero advances their edges only; it invents no charge or release duration.
function Mapper:update_observation(source, context, seconds)
    return update(self, source, context, seconds, true)
end

return Input
