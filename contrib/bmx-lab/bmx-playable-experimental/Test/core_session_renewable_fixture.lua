return function(require)
-- One Lua owner for stock switching and a private, fixed zero-force qualification.
-- Require/new are inert. Public mounting remains unavailable: native park and
-- attachment qualification are unresolved. No riding/consumption claim is made.
local EquipmentRuntime=require("./equipment_runtime")
local Admission=require("./bike_admission")
local BikeRuntime={}
local PROBE_BATCHES_PER_SERIAL=4
BikeRuntime.probe_batches_per_serial=PROBE_BATCHES_PER_SERIAL
local vm_attempt_used=false
-- How far the rider's body may be from the bike's, and for how many steps, before they have come off.
local RIDER_OFF_METRES,RIDER_OFF_STEPS=2.5,12
local KEY="bmx_bike_lifecycle_v1"
local MAX=9007199254740991
-- Source proposal only. No option, public request or manifest can open this.
-- The separate Ride469D activation literal also remains false.
local RIDE_COMPOSITION_QUALIFIED=true
-- M1-derived provisional pelvis target P=(0,.95,-.10) in the body frame.
-- Only a reviewed trial enables P-G.com; the tracked -G.com stays unchanged.
local M1_PROVISIONAL_FOLLOW_OFFSET=true
-- LUA-12. Only a reviewed trial copy, whose manifest also adds
-- world.physics.follow.renew, reserves a renewable Follow and renews it. The
-- tracked false reserves the fixed three-second lease and never renews.
local FOLLOW_RENEWAL_QUALIFIED=true
local receipt_revisions={"final_revision","final_native_epoch","returned_revision"}
local receipt_flags={"claim_known","orphaned","park_observed","native_retirement_known","terminal"}

-- The ride window and the Follow lease (B5). A ride ends at
-- min(publish + RIDE_WINDOW_MS, lease_until - LEASE_MARGIN_MS). lease_until has
-- one source: the documented fixed three seconds from the reserve clock read,
-- refined only by an S2 lease report or, for a renewable reserve (LUA-12), an
-- accepted renewal, each anchored to a Lua clock read taken before that call.
-- Only the renewal moves it later. The native clock is not reskate.time.now,
-- so no native deadline is ever compared with a Lua timestamp; only
-- milliseconds left are. Trial copies change RIDE_WINDOW_MS by the same
-- reviewed substitution as the gate literals.
local RIDE_WINDOW_MS=60000
-- closed_ready is checked every tick. The old 600 ms dwell had no recorded reason; t620 (2026-11-26) rode at 170 ms.
local ARM_READY_MS=200
-- Until the 2 s wait below, the dwell counts only while the rider moves up or down at no more than this.
-- The Mount chord's A, pressed on foot, makes the rider jump: in game trials t636 and t637 (2026-11-26) the
-- height rose 0.95 m and was back 1.05 s after the Mount's first line, with both airborne flags false and speed
-- 0.000 throughout. With a 200 ms dwell and nothing else the bike appeared 0.95 s in, the rider 0.3 to 0.4 m up
-- and falling. The Return's target, which is the rider's height then, was 0.31 and 0.37 m too high (t634, t636).
-- In t637 the old 600 ms dwell followed the first Mount's 0.45 s module load and the bike appeared at 1.35 s,
-- after landing; the old 600 ms was not tried on a later Mount pressed on foot. An unread vertical speed keeps
-- that old 600 ms.
-- From the first ready tick that is not level, ready time adds up; after 2 s, ticks that are not level count as
-- unread. While the rider stays ready the level rule holds a Mount for about 2.6 s at most from that first tick;
-- a ready run broken after the 2 s needs the 600 ms again, as every run did before this rule. After the 2 s a
-- Mount may arm while the rider moves up or down. This fallback has no game trial.
-- Since y_button.lua keeps the chord's A from the game on foot, this rule is for the chords it cannot cover: a pad
-- the SDK reads natively, outside the XInput mask, a pad that could not be read, and LB and A arriving together.
local ARM_LEVEL_MPS,ARM_UNREAD_MS,ARM_LEVEL_WAIT_MS=.1,600,2000
local BASE_LEASE_MS=3000
-- The 100 ms force command lifetime, plus clock resolution and call time.
local LEASE_MARGIN_MS=150
-- S2's fixed report bounds. A report that disagrees is refused, not used.
local RENEWAL_WINDOW_MS=500
local LIFETIME_CEILING_MS=120000
-- The longest step Core accepts: a larger dt stops the ride as a stalled tick.
local MAX_TICK_MS=250
-- A renewable Follow is renewed on its first following tick (see
-- renew_follow_once), then only when Core's lease has less than this left, not
-- on every following tick (S1b in game: 137 us a renewal). It is the 150 ms
-- margin, the longest gap to the next tick that Core accepts (MAX_TICK_MS), and
-- 75 ms of that tick's own reads before its renewal, so a lease not renewed now
-- is still live, with its margin, when the next tick renews. An accepted
-- renewal leaves RENEWAL_WINDOW_MS, which must be more. After the first tick's
-- renewal, Core renews none while this much or more is left (about the first
-- 2.5 s of the 3 s base lease), and then every second tick at 60 Hz.
local RENEW_BELOW_MS=LEASE_MARGIN_MS+MAX_TICK_MS+75
local LEASE_REPORT="world.physics.read_follow_lease"
-- S2 accepts one renewal a plugin tick; a renewable Core asks at most once a
-- following tick, after the body read, and only below RENEW_BELOW_MS.
local RENEW_FOLLOW="world.physics.renew_follow"
local SDK_RENEWALS_PER_TICK=1
local RENEWALS_PER_TICK=1
-- Follow reads (B9). A following tick reads the receipt once, then once in
-- the guard before each probe batch and before the one submit; the post-call
-- owner checks read nothing: 1+b+1, 6 with four batches. A stop tick adds at
-- most one throttled cleanup read: 7, under the SDK's 8 receipt reads a tick.
-- The lease report is on its own SDK counter of 8; Core reads it at most once
-- a following tick. Cleanup reads are one per 50 ms poll for the 20 s cleanup
-- watchdog: 400. These replace the old per-VM cap of 400 reads.
local SDK_FOLLOW_READS_PER_TICK=8
local SDK_LEASE_READS_PER_TICK=8
local FOLLOW_READS_PER_TICK=6
local LEASE_READS_PER_TICK=1
local FOLLOW_POLL_MS=50
local CLEANUP_WATCHDOG_MS=20000
local CLEANUP_READS=400
local CLEANUP_LATE_POLL_MS=1000
assert(2+PROBE_BATCHES_PER_SERIAL<=FOLLOW_READS_PER_TICK and FOLLOW_READS_PER_TICK+1<=SDK_FOLLOW_READS_PER_TICK
    and LEASE_READS_PER_TICK<=SDK_LEASE_READS_PER_TICK and CLEANUP_READS*FOLLOW_POLL_MS>=CLEANUP_WATCHDOG_MS
    and RENEWALS_PER_TICK<=SDK_RENEWALS_PER_TICK,
    "Follow read budget exceeds the SDK's per-tick quota or the cleanup watchdog")
assert(RENEW_BELOW_MS<RENEWAL_WINDOW_MS and RENEW_BELOW_MS<BASE_LEASE_MS,"a renewal must outlast its threshold")
BikeRuntime.ride_limits=table.freeze({ride_window_ms=RIDE_WINDOW_MS,base_lease_ms=BASE_LEASE_MS,
    lease_margin_ms=LEASE_MARGIN_MS,renewal_window_ms=RENEWAL_WINDOW_MS,lifetime_ceiling_ms=LIFETIME_CEILING_MS,
    max_tick_ms=MAX_TICK_MS,renew_below_ms=RENEW_BELOW_MS,
    renewals_per_tick=RENEWALS_PER_TICK,sdk_renewals_per_tick=SDK_RENEWALS_PER_TICK,
    follow_renewal_qualified=FOLLOW_RENEWAL_QUALIFIED,
    follow_reads_per_tick=FOLLOW_READS_PER_TICK,lease_reads_per_tick=LEASE_READS_PER_TICK,
    sdk_follow_reads_per_tick=SDK_FOLLOW_READS_PER_TICK,sdk_lease_reads_per_tick=SDK_LEASE_READS_PER_TICK,
    follow_poll_ms=FOLLOW_POLL_MS,cleanup_watchdog_ms=CLEANUP_WATCHDOG_MS,cleanup_reads=CLEANUP_READS})
local function wall(v) return type(v)=="number" and v==v and v>=0 and v<=MAX end

-- Pure read budget. Before the stop, receipt reads count per tick; after it,
-- against the cleanup total. A read at the cap is refused before the SDK call.
function BikeRuntime.follow_read_admitted(tick_reads,cleanup_reads,stopping)
    local function count(v,most) return type(v)=="number" and v%1==0 and v>=0 and v<=most end
    if stopping==true then return count(cleanup_reads,CLEANUP_READS) and cleanup_reads<CLEANUP_READS end
    return stopping==false and count(tick_reads,FOLLOW_READS_PER_TICK) and tick_reads<FOLLOW_READS_PER_TICK
end
function BikeRuntime.lease_read_admitted(tick_reads)
    return type(tick_reads)=="number" and tick_reads%1==0 and tick_reads>=0 and tick_reads<LEASE_READS_PER_TICK
end
function BikeRuntime.renew_admitted(tick_renewals)
    return type(tick_renewals)=="number" and tick_renewals%1==0 and tick_renewals>=0 and tick_renewals<RENEWALS_PER_TICK
end

-- One window check for publication, the following tick and every force guard.
function BikeRuntime.lease_live(now,publish_at,lease_until,session_renewable)
    return wall(now) and wall(publish_at) and wall(lease_until) and now>=publish_at
        and (session_renewable==true or now-publish_at<RIDE_WINDOW_MS) and now<lease_until-LEASE_MARGIN_MS
end
-- The only lease fact before a report: three seconds from the last clock read
-- before reserve_follow. That read precedes the native reserve, so it errs early.
function BikeRuntime.lease_seed(reserve_at)
    if not wall(reserve_at) or reserve_at+BASE_LEASE_MS>MAX then return nil end
    return reserve_at+BASE_LEASE_MS
end

local lease_report_fields={sequence=true,renewable=true,active=true,renewals=true,last_serial=true,remaining_ms=true,
    lifetime_remaining_ms=true,base_ms=true,renewal_ms=true,lifetime_ms=true,revocation=true,dispatch_busy=true}
local session_lease_report_fields=table.clone(lease_report_fields)
session_lease_report_fields.session_renewable=true
local lease_revocations={none=true,deadline=true,lifetime=true,clock=true,client_not_ready=true,focus_lost=true,
    menu_open=true,pause_menu_open=true,debug_control=true,actor_state=true,other=true}
-- S2's read_follow_lease report against Core's single lease source. Returns
-- lease_until, renewals, verdict and why. "refined" may move the deadline
-- earlier, or later only when the report shows more accepted renewals than
-- the last one used. "ignored" leaves both unchanged: a malformed report never
-- extends anything. "stop" is a native lease that is no longer active.
function BikeRuntime.lease_from_report(identity,lease_until,renewals,row,before,sequence,renewable,session_renewable)
    local function ignored(why) return lease_until,renewals,"ignored",why end
    if not wall(lease_until) or not identity.is_u64(renewals) or not identity.is_nonzero_u64(sequence)
        or type(renewable)~="boolean" then return ignored("lease_state_invalid") end
    local is_session=session_renewable==true
    if is_session and renewable~=true then return ignored("lease_state_invalid") end
    if not wall(before) then return ignored("lease_clock_invalid") end
    if type(row)~="table" or getmetatable(row)~=nil then return ignored("lease_report_malformed") end
    -- New SDKs also label finite leases false; old12-field finite DTOs remain valid.
    local session_field=is_session or row.session_renewable==false
    local n=0
    for key in pairs(row) do
        if not (session_field and session_lease_report_fields or lease_report_fields)[key] then return ignored("lease_report_malformed") end
        n+=1
    end
    local function whole(v,most) return type(v)=="number" and v==v and v%1==0 and v>=0 and v<=most end
    -- Session reports explicitly remove only the absolute lifetime. The same
    -- native base/renewal windows and positive active lease remain mandatory.
    local lifetime_ok
    if is_session then
        lifetime_ok=row.session_renewable==true and row.lifetime_ms==0 and row.lifetime_remaining_ms==0
            and whole(row.remaining_ms,BASE_LEASE_MS)
    else
        lifetime_ok=row.lifetime_ms==(renewable and LIFETIME_CEILING_MS or BASE_LEASE_MS)
            and whole(row.lifetime_remaining_ms,row.lifetime_ms) and whole(row.remaining_ms,row.lifetime_remaining_ms)
    end
    if n~=(session_field and 13 or 12) or row.sequence~=sequence or row.renewable~=renewable or type(row.active)~="boolean"
        or not identity.is_u64(row.renewals) or not identity.is_u64(row.last_serial) or not identity.is_u64(row.dispatch_busy)
        or (row.renewals=="0")~=(row.last_serial=="0") or type(row.revocation)~="string" or not lease_revocations[row.revocation]
        or row.base_ms~=BASE_LEASE_MS or row.renewal_ms~=RENEWAL_WINDOW_MS
        or not lifetime_ok
        or not renewable and (row.renewals~="0" or row.remaining_ms~=row.lifetime_remaining_ms)
        or row.active and (row.revocation~="none" or row.remaining_ms==0)
        or row.revocation~="none" and (row.remaining_ms~=0 or row.lifetime_remaining_ms~=0) then
        return ignored("lease_report_malformed")
    end
    if row.revocation~="none" then return lease_until,renewals,"stop","Follow lease revoked: "..row.revocation end
    if not row.active then return lease_until,renewals,"stop","Follow lease is no longer active" end
    local order=identity.compare(row.renewals,renewals)
    if order==nil or order<0 then return ignored("lease_renewals_regressed") end
    local candidate=before+row.remaining_ms
    if candidate>MAX then return ignored("lease_clock_invalid") end
    if order>0 then return candidate,row.renewals,"refined","renewed" end
    if candidate<lease_until then return candidate,renewals,"refined","shortened" end
    return lease_until,renewals,"refined","unchanged"
end

-- S2's renew_follow refusals (contrib/plugin-body-follow.md, Renewal), each the
-- lease source's own fact. "stop": the Follow is stopped or no longer
-- following. "off": this Follow cannot be renewed again, so its lease runs
-- down. Anything else, an unknown or malformed answer included, waits for a
-- later tick and extends nothing.
local renewal_refusals={expired="stop",not_following="stop",client_not_ready="stop",focus_lost="stop",menu_open="stop",
    pause_menu_open="stop",debug_control="stop",actor_state="stop",not_renewable="off",lifetime_exhausted="off"}
-- One renew_follow result r (as table.pack(pcall(...)) packs it) against Core's
-- single lease source. Returns lease_until, verdict and why. Only "renewed"
-- changes the deadline: the native milliseconds left, from the clock read
-- before the call, so call time can only shorten it.
function BikeRuntime.renewal_outcome(lease_until,before,r,session_renewable)
    if not wall(lease_until) or not wall(before) or type(r)~="table" then return lease_until,"wait","renewal_state_invalid" end
    if not r[1] then return lease_until,"off","renewal raised; the lease runs down unrenewed" end
    local v=r[3]
    if r.n==3 and r[2]==true and type(v)=="number" and v%1==0 and v>=1 and v<=(session_renewable==true and BASE_LEASE_MS or LIFETIME_CEILING_MS) then
        if before+v>MAX then return lease_until,"wait","lease_clock_invalid" end
        return before+v,"renewed",before+v<lease_until and "renewed_earlier" or "renewed"
    end
    if r.n==3 and r[2]==false and type(v)=="string" and #v>0 and #v<=200 then
        return lease_until,renewal_refusals[v] or "wait",v
    end
    return lease_until,"wait","renewal returned malformed results"
end

-- An upper bound on the bytes reskate.json.encode makes of a value, or nil
-- where Core gives none; Core's ledger size check then encodes the ledger as
-- before. Under the 48000-byte limit the ledger fits, so a save skips that
-- encode and the ledger is converted once, by storage.set (S1b in game: 641 us
-- an encode, besides storage.set's own conversion). The bound follows the
-- SDK's writer (lua_to_json, then RapidJSON): an integral number within 2^53
-- is an integer of at most 17 bytes and any other finite number at most 26; a
-- string is quoted, with only '"', '\' and control bytes escaped, at most 6
-- bytes each; a list is keys 1 to n alone, and mixed keys are refused. A
-- string with a byte above 127 gets no bound, as the writer validates UTF-8.
-- A table frozen all through cannot change, so its bound is kept.
local bound_cache=setmetatable({},{__mode="k"})
local function json_bound(value,depth)
    local kind=type(value)
    if kind=="boolean" then return 5,true end
    if kind=="number" then
        if value~=value or math.abs(value)==math.huge then return nil end
        return (value%1==0 and math.abs(value)<=9007199254740992) and 17 or 26,true
    end
    if kind=="string" then
        if not string.find(value,'[%c"\\\128-\255]') then return #value+2,true end
        if string.find(value,"[\128-\255]") then return nil end
        local _,special=string.gsub(value,'[%c"\\]',"")
        return #value+2+5*special,true
    end
    if kind~="table" or depth>32 or getmetatable(value)~=nil then return nil end
    local known=bound_cache[value]
    if known then return known,true end
    local length,count,named,listed,frozen=#value,0,false,false,table.isfrozen(value)
    local n=2
    for k,v in pairs(value) do
        count+=1
        local inner,inner_frozen=json_bound(v,depth+1)
        if not inner then return nil end
        frozen=frozen and inner_frozen
        if type(k)=="string" then
            local key=json_bound(k,depth+1)
            if not key then return nil end
            named=true;n+=key+1+inner
        elseif type(k)=="number" and k%1==0 and k>=1 and k<=length then listed=true;n+=inner
        else return nil end
        n+=1 -- A comma; one more than the writer makes.
    end
    if listed and (named or count~=length) then return nil end
    if frozen then bound_cache[value]=n end
    return n,frozen
end
function BikeRuntime.ledger_bound(value)
    local ok,n=pcall(json_bound,value,0)
    return ok and n or nil
end

local pad_axes={"left_x","left_y","right_x","right_y","left_trigger","right_trigger"}
local pad_buttons={"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"}
-- Pure selected-pad policy (B4), not a mount or force capability. Before
-- publication the selected pad must be neutral: the SDK's sample.neutral, its
-- XInput rest thresholds, which Core does not copy, so a controller resting in
-- the hands passes. Without that fact (an older runtime) the pad must be exactly
-- zero, as before. Only the production caller supplies riding, after the private
-- gate and observed publication join; the ride's mapper then acts on bounded
-- axes and boolean buttons.
function BikeRuntime.selected_pad_admitted(frame,slot,riding)
    local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
    if type(slot)~="number" or slot%1~=0 or slot<0 or slot>3 then return false end
    if not plain(frame) or frame.input_ok~=true or not plain(frame.sample) or frame.sample.user~=slot
        or not plain(frame.sample.pad) or frame.sample.pad.playstation~=false
        or not plain(frame.sample.pad.buttons) then return false end
    local pad=frame.sample.pad
    local zero=true
    for _,key in ipairs(pad_axes) do
        local value=pad[key]
        local low=(key=="left_trigger" or key=="right_trigger") and 0 or -1
        if type(value)~="number" or value~=value or value<low or value>1 then return false end
        zero=zero and value==0
    end
    local pressed=false
    for _,key in ipairs(pad_buttons) do
        if type(pad.buttons[key])~="boolean" then return false end
        pressed=pressed or pad.buttons[key]
    end
    if riding==true then return true end
    local neutral=frame.sample.neutral
    if neutral==nil then return zero and not pressed end
    return neutral==true and not pressed
end
-- The pose the follow visual draws the bike's own parts in: Ride's presentation
-- pose (its accepted steer, wheel and crank phases) from Ride's latest status,
-- or nil, the neutral pose, while there is no Ride. Spawn checks it before
-- drawing it, so a malformed pose is refused there with its own reason.
function BikeRuntime.follow_pose(ride_status)
    return type(ride_status)=="table" and ride_status.presentation_pose or nil
end
-- Round nineteen: the rider's body cue of the same accepted step (ride_runtime.lua body_cue), or nil.
function BikeRuntime.follow_body(ride_status)
    return type(ride_status)=="table" and ride_status.presentation_body or nil
end
-- The stop text for a follow visual that did not draw. A refusal carries
-- Spawn's own reason (a pose, the body, the envelope, its clock or a part
-- request), which the plain text hid. A call that threw or was cancelled keeps
-- the plain text, and a stop latched before it keeps its own first cause.
function BikeRuntime.follow_visual_stop(label,r)
    if type(r)=="table" and r[1]==true and r.n==3 and r[2]==false and type(r[3])=="string" and #r[3]>0 then
        return label.." refused: "..r[3]
    end
    return label.." refused or cancelled"
end

-- Bind only callbacks, never an SDK object or activation option. Keeping this
-- adapter inert lets constructed tests exercise the private query path while
-- both riding gates stay closed. Only create_ride supplies the real closures.
function BikeRuntime.probe_batch_adapter(identity,guard,read_serial,invoke,current_owner,stop,category_lane_qualified)
    local allow_category_lane=category_lane_qualified==true
    local last_serial,count=nil,0
    return function(epoch,rays,query_options)
        if type(query_options)~="table" or getmetatable(query_options)~=nil or query_options.require_contact~=true then return nil end
        local identity_lane=query_options.exclude_local_actor==true
        local category_lane=allow_category_lane and query_options.query_preset=="camera"
            and query_options.require_named_actor_categories_absent==true
        local count_options=0
        for key in pairs(query_options) do
            count_options+=1
            if count_options>3 or not (key=="require_contact" or identity_lane and key=="exclude_local_actor"
                or category_lane and (key=="query_preset" or key=="require_named_actor_categories_absent")) then return nil end
        end
        if not (identity_lane and not category_lane and count_options==2
            or category_lane and not identity_lane and count_options==3) or not guard(epoch) then return nil end
        local serial=read_serial()
        local order=1
        if last_serial then order=identity.compare(serial,last_serial) end
        if not identity.is_nonzero_u64(serial) or order==nil or order<0 then
            stop("contact batch native serial regressed or invalid");return nil
        end
        if order>0 then last_serial=serial;count=0 end
        if count>=PROBE_BATCHES_PER_SERIAL then
            stop("fifth contact batch for one native serial refused");return nil
        end
        -- Reserve before invoking a callback: failure or reentry refunds nothing.
        count+=1
        local r=invoke(epoch,rays,query_options)
        if not current_owner(epoch) then stop("Core guard changed during contact query") end
        if not r[1] then error("contact query result unknown",0) end
        return table.unpack(r,2,r.n)
    end
end

-- Three accepted commands leave one slot free in the SDK's four-receipt ring.
-- Sequence and serial high-water marks are exact decimal uint64 strings, never
-- floating point IDs. The native mailbox requires both to increase.
local FORCE_PIPELINE_CAPACITY=3
BikeRuntime.force_pipeline_capacity=FORCE_PIPELINE_CAPACITY
function BikeRuntime.force_transactions_clear(binding)
    return type(binding)=="table" and type(binding.pending)=="table" and #binding.pending==0
        and not binding.inflight and not binding.unknown
end
-- Inert transport seam for constructed tests. Only create_ride supplies the
-- original owner and SDK callbacks; this factory grants no native authority.
function BikeRuntime.force_transaction_adapter(identity,binding,guard,read_serial,invoke,current_owner,stop,unknown)
    assert(binding.pending==nil and not binding.inflight and not binding.unknown,"force transport already bound")
    local original_body=binding.owner.body
    binding.pending={}
    local pending=binding.pending
    local api={}
    local function retain_unknown(why)
        binding.unknown=true;unknown(why);stop(why)
    end
    local function call_transport(operation,...)
        local wrapped=table.pack(pcall(invoke,operation,original_body,...))
        local r=wrapped[2]
        if not wrapped[1] then return table.pack(false,r) end
        if wrapped.n~=2 or type(r)~="table" or type(r.n)~="number" or r.n%1~=0 or r.n<1 or r.n>8
            or type(r[1])~="boolean" then return table.pack(false,"malformed protected force result") end
        return r
    end
    local function selected(sequence)
        if not identity.is_nonzero_u64(sequence) then return nil end
        for _,row in ipairs(pending) do if row.sequence==sequence then return row end end
        return nil
    end
    api.submit=function(epoch,command)
        if binding.inflight or binding.unknown then
            stop("current Core Source/Follow/body/epoch force guard refused")
            return false,"Core force publication guard refused before SDK call"
        end
        local serial=read_serial()
        local order=1
        if binding.last_submit then order=identity.compare(serial,binding.last_submit) end
        if not identity.is_nonzero_u64(serial) or order==nil or order<=0 then
            stop("duplicate or regressed force publication refused")
            return false,"one force transaction per measured serial"
        end
        -- Backpressure is not a publication attempt and consumes no serial,
        -- Follow-read allowance, SDK call or receipt slot. Existing debt stays.
        if #pending>=FORCE_PIPELINE_CAPACITY then return false,"force_pipeline_full" end
        if not guard(epoch) then return false,"Core force publication guard refused before SDK call" end
        binding.last_submit=serial;binding.inflight=true
        local r=call_transport("submit",epoch,command)
        local accepted=r[1] and r.n==4 and r[2]==true and r[3]==nil and identity.is_nonzero_u64(r[4])
        if accepted then
            local next_sequence=not binding.highest_sequence or identity.compare(r[4],binding.highest_sequence)==1
            if next_sequence then
                -- Record admission before a post-call owner check: stop/unload
                -- cannot turn an actual late publication into a clean refusal.
                pending[#pending+1]={sequence=r[4],serial=serial,ack_attempted=false}
                binding.highest_sequence=r[4];binding.sequence=pending[1].sequence
            else
                accepted=false;retain_unknown("force publication reused or regressed its sequence")
            end
        elseif not (r[1] and r.n==3 and r[2]==false and type(r[3])=="string") then
            retain_unknown("force publication outcome unknown")
        end
        binding.inflight=false
        if not current_owner(epoch) then stop("Core guard changed during force publication") end
        if (not accepted and binding.unknown) or not r[1] then error("force publication outcome unknown",0) end
        return table.unpack(r,2,r.n)
    end
    api.receipt=function(sequence)
        -- Cleanup keeps the original body after Core has cleared T.body. It
        -- may inspect every known slot, including when another slot is unknown.
        if binding.inflight or not selected(sequence) then
            retain_unknown("exact original pending receipt sequence required");return nil
        end
        binding.inflight=true
        local r=call_transport("receipt",sequence)
        binding.inflight=false
        if not r[1] or r.n~=2 or type(r[2])~="table" then retain_unknown("force receipt unknown") end
        if not r[1] then error("force receipt unknown",0) end
        return table.unpack(r,2,r.n)
    end
    api.acknowledge=function(sequence)
        local row=selected(sequence)
        if binding.inflight or not row or row~=pending[1] or row.ack_attempted then
            retain_unknown("exact oldest pending sequence required")
            return false,"exact oldest pending sequence required"
        end
        row.ack_attempted=true;binding.inflight=true
        local r=call_transport("acknowledge",sequence)
        if r[1] and r.n==2 and r[2]==true then
            table.remove(pending,1);binding.sequence=pending[1] and pending[1].sequence or nil
        else retain_unknown("force acknowledgement outcome unknown") end
        binding.inflight=false
        if not r[1] then error("force acknowledgement outcome unknown",0) end
        return table.unpack(r,2,r.n)
    end
    return table.freeze(api)
end

-- Private operator copies bind one fresh prelaunch nonce. The tracked Core
-- emits nothing; this adds no module, permission, clock read or actuator.
local MOUNTED_EVIDENCE_NONCE=false
function BikeRuntime.mounted_evidence_producer(nonce,emit)
    if type(nonce)~="string" or #nonce~=32 or not nonce:match("^[a-f0-9]+$") or type(emit)~="function" then return nil end
    local sequence,last_ms,last_at,last_serial,last_ready,attempt=0,nil,nil,nil,nil,nil
    local busy,disabled=false,false
    local function number(v) return type(v)=="number" and v==v and v>=0 and v<=MAX end
    local function count(v) return number(v) and v%1==0 end
    local function serial(v)
        return type(v)=="string" and (v=="0" or #v<=20 and v:match("^[1-9][0-9]*$")
            and (#v<20 or v<="18446744073709551615"))
    end
    local function greater(a,b) return #a>#b or #a==#b and a>b end
    local api={}
    function api:observe(row)
        if busy or disabled or type(row)~="table" or getmetatable(row)~=nil then return false end
        if not number(row.observed_ms) or last_ms and row.observed_ms<last_ms
            or (row.attempt~=1 and row.attempt~=2) or attempt and row.attempt~=attempt then disabled=true;return false end
        last_ms=row.observed_ms
        if not serial(row.body_serial) or not (number(row.native_time) or row.native_time==-1)
            or not (count(row.slot) and row.slot<=3 or row.slot==-1)
            or not (count(row.applied) or row.applied==-1) or not (count(row.acknowledged) or row.acknowledged==-1)
            or type(row.core_phase)~="string" or #row.core_phase>32 or not row.core_phase:match("^[a-z_]+$")
            or type(row.pose_state)~="string" or #row.pose_state>32 or not row.pose_state:match("^[a-z_]+$") then return false end
        for _,key in ipairs({"published","authority","stop","unloaded","pending","unknown","current","same_read","input_current","pose_current"}) do
            if type(row[key])~="boolean" then return false end
        end
        -- ACK counts are historical: with no Ride stop/unknown they follow an
        -- applied receipt and validated successor. Current ownership comes from
        -- this tick's same read and gates, not from those cumulative counters.
        local ready=row.current and row.same_read and row.input_current and row.pose_current
            and row.core_phase=="following" and row.pose_state=="mounted" and row.slot==0
            and row.body_serial~="0" and row.native_time>0 and row.published and row.authority
            and not row.stop and not row.unloaded and not row.pending and not row.unknown
            and row.acknowledged>0 and row.applied>=row.acknowledged
        if ready and last_serial and not greater(row.body_serial,last_serial) then return false end
        -- Denying a previously positive row and stopping are immediate. The
        -- ordinary stream is at most ten small lines a second; it never waits.
        if not row.stop and last_at and row.observed_ms-last_at<100 and not (last_ready and not ready) then return false end
        if sequence>=MAX then disabled=true;return false end
        sequence+=1;attempt=row.attempt;last_at=row.observed_ms;last_ready=ready
        if ready then last_serial=row.body_serial end
        if row.stop or row.unloaded then disabled=true end
        local function bit(v) return v and 1 or 0 end
        local stamp=math.floor(row.observed_ms*1000)/1000
        local line=string.format("BMX_READY_V1|%s|%d|%.0f|%.3f|%s|%.9f|%d|%d|%s|%s|%d|%d|%d|%d|%d|%d|%.0f|%.0f",
            nonce,attempt,sequence,stamp,row.body_serial,row.native_time,row.slot,bit(ready),row.core_phase,row.pose_state,
            bit(row.published),bit(row.authority),bit(row.stop),bit(row.unloaded),bit(row.pending),bit(row.unknown),row.applied,row.acknowledged)
        -- Consume before the log callback. Silence/filtering/write failure is
        -- unavailable evidence to the reader, never a reason to replay or wait.
        busy=true
        local result=table.pack(pcall(emit,line))
        busy=false
        if not result[1] or result.n~=1 then disabled=true;return false end
        return true -- Log API return only; not a file visibility/durability ACK.
    end
    return table.freeze(api)
end

local function new_core(services,options,shared_state,session)
local supplied=services or reskate
local R=type(supplied)=="table" and supplied or {}
local qualification_only=type(options)=="table" and options.qualification_only==true
local session_renewable=type(options)=="table" and options.session_renewable==true
local parked_bike=type(options)=="table" and options.parked_bike or nil
local tick_cost=type(options)=="table" and options.tick_cost or nil
local T=shared_state or {phase="idle",detail="Stock switching and inspection only; native bike qualification unavailable.",
    generation=0,cancel_version=0,calls={},counts={},receipts={},omitted_calls=0,omitted_receipts=0,
    remove_attempted={},remove_accepted={}}
local object={}
local mounted_evidence=BikeRuntime.mounted_evidence_producer(MOUNTED_EVIDENCE_NONCE,function(line)
    if type(R.log)~="function" then error("mounted evidence log unavailable",0) end
    return R.log(line)
end)
local mount_attempt_used=false
local stop_all,latch_stop,source,spawn,equipment,facts,closed_ready,snapshot,flush_removals
local ride,ride_binding,selected_source_frame,stop_ride,drain_ride,observe_ride
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function short(v) return type(v)=="string" and v:gsub("[%c]"," "):sub(1,180) or "unavailable or malformed result" end
local function reason(v) return type(v)=="string" and #v>0 and #v<=200 end
-- Every call resolves its path afresh, so a replaced or removed function is
-- seen at once. Only the split of each literal path is kept: about a hundred
-- lookups a following tick each split their string again (S1 profile).
local path_parts={}
local function lookup(path)
    local parts=path_parts[path]
    if not parts then
        parts={}
        for part in path:gmatch("[^.]+") do parts[#parts+1]=part end
        path_parts[path]=parts
    end
    local value=R
    for i=1,#parts do value=type(value)=="table" and value[parts[i]] or nil end
    return type(value)=="function" and value or nil
end
-- plain's record of deep-frozen tables it may share (see frozen_shape).
local shapes=setmetatable({},{__mode="k"})
local row_shapes={}
for n=4,8 do row_shapes[n]=table.freeze({fields=n,depth=0}) end
local function event(name, result)
    T.counts[name]=(T.counts[name] or 0)+1
    local row={call=name,at_ms=T.now,called=result[1]==true,returns=result[1] and result.n-1 or 0,
        first_type=typeof(result[2])}
    if type(result[2])=="boolean" then row.accepted=result[2] end
    if type(result[3])=="string" then row.reason=short(result[3]) end
    if not result[1] then row.error=short(result[2]) end
    -- A row is never changed once written. Frozen, the snapshot shares it
    -- instead of copying the whole call history every tick.
    table.freeze(row)
    -- Its shape, so plain shares it without walking it: each field is a
    -- boolean, a string of at most 180 bytes or a whole count by construction,
    -- leaving the name's length and the clock to check.
    local at=row.at_ms
    if type(name)=="string" and #name<=1200 and (at==nil or finite(at)) then
        shapes[row]=row_shapes[4+(at~=nil and 1 or 0)+(row.accepted~=nil and 1 or 0)
            +(row.reason~=nil and 1 or 0)+(row.error~=nil and 1 or 0)]
    end
    local calls=T.calls
    local n=#calls
    if n==64 then table.remove(calls,1);T.omitted_calls+=1;n=63 end
    calls[n+1]=row
end
local function call(name, fn, ...)
    if T.session_retired then return {false,"retired Lua session",n=2} end
    local result=table.pack(pcall(fn,...))
    event(name,result)
    return result
end
local function yes(r) return r[1]==true and r.n==2 and r[2]==true end
local function current(g) return not T.stop_latched and not T.unloaded and T.generation==g end
local function clock()
    local r=call("time.now",lookup("time.now"))
    local value=r[2]
    if not r[1] or r.n~=2 or not finite(value) or value<0 or value>MAX or T.now and value<T.now then
        T.clock_unknown=true
        if stop_all then stop_all("invalid or reversed Lua wall clock") end
        return nil
    end
    T.now=value
    return value
end
-- A frozen table whose every nested table is frozen too, with no metatable
-- anywhere, can never change. Once it has passed plain's own checks it is
-- remembered with its field count and depth, and plain shares it instead of
-- copying it: the same checks and limits, applied to a table that cannot
-- differ from what was checked. Call rows, receipts, readiness facts and
-- Ride's status are such tables, and copying them was most of a tick's
-- snapshot (S1 profile). false marks a table that cannot be shared.
local function frozen_shape(value)
    local shape=shapes[value]
    if shape~=nil then return shape end
    shape=false
    shapes[value]=false -- While it is walked: a table that contains itself is copied, never shared.
    if table.isfrozen(value) and getmetatable(value)==nil then
        local fields,depth=0,0
        local ok=true
        for k,v in pairs(value) do
            fields+=1
            if not (type(k)=="string" or type(k)=="number" and finite(k)) then ok=false;break end
            local kind=type(v)
            if kind=="number" then
                if not finite(v) then ok=false;break end
            elseif kind=="string" then
                if #v>1200 then ok=false;break end
            elseif kind=="table" then
                local inner=frozen_shape(v)
                if not inner then ok=false;break end
                fields+=inner.fields
                if inner.depth+1>depth then depth=inner.depth+1 end
            elseif kind~="boolean" then ok=false;break end
        end
        if ok then shape={fields=fields,depth=depth} end
    end
    shapes[value]=shape
    return shape
end
local function plain(value, depth, budget)
    local kind=type(value)
    if kind=="nil" or kind=="boolean" then return value end
    if kind=="number" then assert(finite(value),"nonfinite diagnostic");return value end
    if kind=="string" then assert(#value<=1200,"oversized diagnostic");return value end
    assert(kind=="table" and depth<8,"opaque or deep diagnostic refused")
    local shape=frozen_shape(value)
    if shape then
        budget.n+=shape.fields;assert(budget.n<=3000,"diagnostic field limit")
        assert(depth+shape.depth<8,"opaque or deep diagnostic refused")
        return value
    end
    local out={}
    for k,v in pairs(value) do
        budget.n+=1;assert(budget.n<=3000,"diagnostic field limit")
        assert(type(k)=="string" or type(k)=="number" and finite(k),"invalid diagnostic key")
        -- A scalar value gets plain's own checks here, without a call per field.
        local inner=type(v)
        if inner=="boolean" then out[k]=v
        elseif inner=="number" then assert(finite(v),"nonfinite diagnostic");out[k]=v
        elseif inner=="string" then assert(#v<=1200,"oversized diagnostic");out[k]=v
        else out[k]=plain(v,depth+1,budget) end
    end
    return out
end
local function copied(value) return plain(value,0,{n=0}) end
-- Freezes what copied returned: its own fresh tables, around any it shared.
local function freeze_tree(value)
    if type(value)=="table" and not table.isfrozen(value) then
        for _,v in pairs(value) do freeze_tree(v) end
        table.freeze(value)
    end
    return value
end
local function source_record(f,defer_copy)
    if type(f)~="table" then return nil end
    -- Opaque lease handles and private input epochs never enter the storage DTO.
    local record={phase=f.phase,reason=f.reason,input_ok=f.input_ok,new_observation=f.new_observation,
        generation=f.generation,lease_handle_present=f.lease_handle~=nil,cleanup_pending=f.cleanup_pending,cleanup_unknown=f.cleanup_unknown,
        sample=f.sample,lease_state=f.lease_state,capture_state=f.capture_state}
    -- snapshot immediately validates and detaches the whole DTO with copied;
    -- its source subtree need not be recursively copied twice. Stored step
    -- records still take their own copy and never retain dependency state;
    -- frozen, so each snapshot shares that copy instead of copying it again.
    return defer_copy and record or freeze_tree(copied(record))
end
local function status_of(object)
    if not object then return nil end
    local ok,value=pcall(object.status,object)
    return ok and type(value)=="table" and value or nil
end
local function force_clear()
    -- A completed, acknowledged Follow proves the body parked with its command mailbox cancelled and sealed. Nothing Ride
    -- could not retire can reach the body after that: what is left is Ride's own bookkeeping.
    if T.completed_ack==true then return true end
    if T.ride_unknown==true then return false end
    if not ride_binding then return T.ride_construct_attempted~=true end
    if not BikeRuntime.force_transactions_clear(ride_binding) then return false end
    local row=T.ride_status
    -- This is only the subordinate's local force ledger gate. Native body,
    -- Follow, Source and equipment still require their independent conjunction.
    return type(row)=="table" and row.force_pending==false and row.unknown==false
end
local function source_clean(read_status)
    local f=(read_status or status_of)(source)
    return f and f.phase=="complete" and f.lease_handle==nil and f.cleanup_pending==false and f.cleanup_unknown==false
end
local function visuals_accepted()
    for id=1,8 do if not T.remove_attempted[id] or not T.remove_accepted[id] then return false end end
    return true
end
-- What cycle_ready's capture_only reads from the Source and Spawn: the last capture and lease receipts the Source's
-- cleanup read before its acknowledgements, and Spawn's own count of creates. All three ended lease statuses come on
-- this path, from reading the SDK (native_input_pulse.cpp, input_lease_policy.h): revoked when the Source's release of
-- a still-waiting capture ends the live lease (invalidate(cancelled), as t24 logged), or a menu, focus, unplug seen or
-- context change ends it first; released when the SDK had already ended the capture and the Source's lease_release
-- ends the live lease; expired when the lease's own deadline or source age ran out first.
local function capture_handed_back()
    local f=status_of(source)
    local c,l=f and f.capture_state,f and f.lease_state
    local b=status_of(spawn)
    return type(c)=="table" and c.phase=="complete" and c.debt==false and c.quarantined==false and c.orphaned==false
        and c.callbacks_unknown==false and c.polls_in_flight==0 and c.publications=="0"
        and type(l)=="table" and (l.status=="released" or l.status=="revoked" or l.status=="expired")
        and l.source_released==true and l.capture_reserved==false and l.orphaned==false and l.polls_in_flight==0
        and type(b)=="table" and b.creation_attempts==0 and b.body==false
end
-- What cycle_ready's uncreated reads: a Mount whose capture went live and whose bike was asked for, and whose Spawn
-- then closed by itself before any create. The capture's receipt is the one the Source acknowledges only after the
-- SDK's confirmed handback (lease_source.lua drain): complete, out of debt, no unknown callbacks or poll in flight,
-- not orphaned, and handed back (nothing published, or a neutral release counted) or closed with its stream
-- (quarantined, source_changed). The lease receipt is as capture_handed_back reads it.
local function capture_ended_clean()
    local f=status_of(source)
    local c,l=f and f.capture_state,f and f.lease_state
    return type(c)=="table" and c.phase=="complete" and c.debt==false and c.orphaned==false
        and c.callbacks_unknown==false and c.polls_in_flight==0
        and (c.quarantined==false and (c.publications=="0" or c.neutral_releases~="0")
            or c.quarantined==true and c.reason=="source_changed")
        and type(l)=="table" and (l.status=="released" or l.status=="revoked" or l.status=="expired")
        and l.source_released==true and l.capture_reserved==false and l.orphaned==false and l.polls_in_flight==0
end
-- Spawn's own status of such a Mount: asked for once and closed, no create made, no body, nothing unknown, nothing
-- handed to Follow or released, and every visual it asked for removed through this owner's ledger (none asked for
-- when it stopped on its first update, as in the user's session of 2026-11-16 22:20:32).
local function spawn_closed_clean()
    local b=status_of(spawn)
    return type(b)=="table" and b.phase=="closed" and b.used==true and b.creation_attempts==0 and b.body==false
        and b.creation_unknown==false and b.cleanup_unknown==false and b.follow_handed_off==false
        and b.body_release_attempted==false
        and (b.visual_requested==false or b.visual_requested==true and b.visual_remove_requested==true and visuals_accepted())
end
local function spawn_cleanup_allowed()
    -- Unknown handoff/reservation results can hide SDK ownership even without a handle.
    if not force_clear() or T.handoff_unknown or T.reserve_unknown or T.follow then return false end
    if T.transferred then
        return T.completed_ack==true and T.acknowledged==true
            or T.release_accepted==true and not T.published_seen
    end
    return not T.reserve_attempted and not T.publish_attempted and not T.published_seen
end
local function stop_spawn_when_allowed(why)
    if not spawn then return end
    T.visual_cleanup_deferred=not spawn_cleanup_allowed()
    if T.visual_cleanup_deferred then return end
    -- Removal can advance the native entity lifetime stamp. Keep visuals frozen
    -- while Follow still needs that same lifetime to observe park and complete.
    if parked_bike and T.published_seen and not T.unloaded and not T.parked_visual_attempted then
        T.parked_visual_attempted=true
        local _,sample=spawn:owned_measurement()
        -- The last drawn pose without the Invert's roll: the parked bike is on the ground, where the drawing is the
        -- physics (a ride stopped mid-roll had its first parked frame laid over until it settled).
        local pose=spawn.pose
        if type(pose)=="table" and (pose.trick_roll~=nil or pose.trick_pitch~=nil) then
            pose=table.clone(pose);pose.trick_roll=nil;pose.trick_pitch=nil
        end
        if sample then pcall(parked_bike.leave,parked_bike,sample,pose,T.level) end
    end
    call("spawn.stop",spawn.stop,spawn,why)
    if flush_removals then flush_removals() end
end

local function equipment_clear(read_status)
    local e=(read_status or status_of)(equipment)
    return e and not e.retained and not e.unloaded and (e.phase=="idle" or e.phase=="done")
end
local function source_clear(read_status)
    if not source then return not T.source_armed end
    local read=read_status or status_of
    local s=read(source)
    return s and (not T.source_armed and s.phase=="idle" or source_clean(read))
end
local function unknown_duty(read_status)
    local read=read_status or status_of
    local s=read(source);local b=read(spawn);local e=read(equipment)
    return T.reload_blocked==true or T.marker_unknown==true or T.storage_fault==true or T.clock_unknown==true
        or T.handoff_unknown==true or T.reserve_unknown==true or T.gear_unknown==true
        or T.protocol_unknown==true or T.ride_unknown==true and T.completed_ack~=true
        or T.stop_latched==true and not force_clear()
        or T.ack_attempted==true and T.acknowledged~=true
        or T.release_attempted==true and T.release_accepted~=true
        or s and s.cleanup_unknown==true or b and (b.cleanup_unknown==true or b.creation_unknown==true)
        or e and e.outcome=="unresolved" or T.removal_unknown==true
end
local function stock_blocked(read_status)
    if T.unloaded or T.busy or T.gear_requested or T.startup_pending or T.startup_closed or unknown_duty(read_status) then return true end
    local e=(read_status or status_of)(equipment)
    if e and e.storage_fault==true then return true end
    if not force_clear() or not equipment_clear(read_status) or not source_clear(read_status) then return true end
    if T.intent_inflight or T.active or T.follow or T.body or T.handoff_unknown or T.reserve_unknown then return true end
    if T.used and T.phase~="done" and not T.startup_handoff then return true end
    return false
end
snapshot=function()
    local native_retirement_known
    if session then native_retirement_known=false end
    -- These dependency status methods read only local cached state. Reuse one
    -- detached observation inside this diagnostic copy, never across a call,
    -- tick or actuator callback. Authority helpers keep their ordinary reader.
    local s,b,e=status_of(source),status_of(spawn),status_of(equipment)
    local function read_cached(object)
        if object==source then return s end
        if object==spawn then return b end
        if object==equipment then return e end
        return nil
    end
    return copied({schema=1,kind="bike-lifecycle-v1",storage_key=KEY,
        mount_enabled=false,qualification_only=qualification_only,used=T.used==true,
        bike_authority=T.active==true or T.follow~=nil or T.body~=nil or T.handoff_unknown==true or T.reserve_unknown==true,
        cleanup_pending=T.stop_latched==true and not T.bike_cleanup_complete or T.gear_requested==true
            or T.reload_blocked==true or T.marker_unknown==true,
        cleanup_unknown=unknown_duty(read_cached)==true,stock_toggle_blocked=stock_blocked(read_cached),
        retained_reload_marker=T.reload_blocked==true,marker_unknown=T.marker_unknown==true,
        gear_unknown=T.gear_unknown==true,cleanup_expired=T.cleanup_expired==true,startup_closed=T.startup_closed==true,
        bike_cleanup_complete=T.bike_cleanup_complete==true,
        stock_requested=T.gear_requested==true,equipment_purpose=T.gear_purpose,
        native_follow_lease_ms=BASE_LEASE_MS,qualification_ms=session_renewable and 0 or RIDE_WINDOW_MS,ride_window_ms=session_renewable and 0 or RIDE_WINDOW_MS,
        session_renewable=session_renewable or nil,
        lease_margin_ms=LEASE_MARGIN_MS,reserve_ms=T.reserve_at,publish_ms=T.publish_at,lease_until_ms=T.lease_until,
        lease_renewals=T.lease_renewals,lease_reports=T.lease_reports or 0,lease_report_last=T.lease_report_last,
        lease_report_refused=T.lease_report_refused==true,
        follow_renewal_qualified=FOLLOW_RENEWAL_QUALIFIED,lease_renewable=T.lease_renewable==true,
        lease_renew_calls=T.lease_renew_calls or 0,lease_renew_accepted=T.lease_renew_accepted or 0,
        lease_renew_last=T.lease_renew_last,lease_renew_off=T.lease_renew_off==true,
        renewals_this_tick=T.renewals_tick or 0,
        one_attempt_per_vm=session==nil,experimental_session=session and session.index or nil,
        experimental_attempt_limit=session and "entry" or nil,native_retirement_known=native_retirement_known,session_retired=session and T.session_retired==true or nil,retained_body_slot_limit=8,
        limit_scope=T.lease_renewable and "Eight retained native body slots a launch, shared by every plugin, may already be exhausted. Spawn asks to re-activate this VM's parked body instead of spending one. Core renews its one Follow."
            or "Eight retained native body slots a launch, shared by every plugin, may already be exhausted. Spawn asks to re-activate this VM's parked body instead of spending one. Core requests no Follow renewal.",
        source_freshness_scope=T.lease_renewable and "Selected-input lease renewal. The Follow lease moves later only by an accepted Follow renewal; a copied lease report can only shorten it."
            or "Selected-input lease renewal only. The Follow lease is the reserve seed, which a copied lease report can only shorten.",
        phase=T.phase,detail=T.detail,selected_slot=T.slot,wall_ms=T.now,arm_ms=T.arm_at,
        effect_start_ms=T.effect_at,stop_ms=T.stop_at,stop_reason=T.stop_reason,
        stop_latched=T.stop_latched==true,unloaded=T.unloaded==true,clock_unknown=T.clock_unknown==true,
        storage_fault=T.storage_fault==true,readiness=T.facts,initial_readiness=T.initial_facts,
        capture_attempted=T.capture_attempted==true,capture_refusals=T.capture_refusals or 0,capture_refusal=T.capture_refusal,
        source=source_record(s,true),last_source_step=T.source_record,
        spawn=b,equipment=e,return_position_plan=T.return_position_plan,return_capture_issue=T.return_capture_issue,
        ride_composition_qualified=RIDE_COMPOSITION_QUALIFIED,ride=T.ride_status,
        pose=T.pose_status, -- S2 declared change: the Poser's status and the last sent plan's targets
        board=T.board_status, -- S2c declared change: the Dropper's status, the floor read and the drop and restore times
        force_cleanup_clear=force_clear(),force_cleanup_unknown=T.ride_unknown==true,
        handoff_attempted=T.handoff_attempted==true,body_transferred=T.transferred==true,
        handoff_unknown=T.handoff_unknown==true,reserve_attempted=T.reserve_attempted==true,
        reserve_unknown=T.reserve_unknown==true,reserve_refused=T.reserve_refused==true,
        sequence=T.sequence,publish_attempted=T.publish_attempted==true,published_seen=T.published_seen==true,
        follow_stop_attempted=T.follow_stop_attempted==true,follow_stop_accepted=T.follow_stop_accepted==true,
        receipt=T.receipt,terminal_receipt=T.terminal,receipt_history=T.receipts,omitted_receipts=T.omitted_receipts,
        acknowledge_attempted=T.ack_attempted==true,acknowledged=T.acknowledged==true,
        completed_acknowledged=T.completed_ack==true,ordinary_release_attempted=T.release_attempted==true,
        ordinary_release_accepted=T.release_accepted==true,visual_remove_attempted=T.remove_attempted,
        visual_remove_call_accepted=T.remove_accepted,visual_cleanup_deferred=T.visual_cleanup_deferred==true,
        calls=T.calls,call_counts=T.counts,omitted_calls=T.omitted_calls,
        equipment_storage_prefix="",ledger_limit_bytes=48000,call_history_limit=64,
        follow_history_limit=16,follow_reads_per_tick=FOLLOW_READS_PER_TICK,lease_reads_per_tick=LEASE_READS_PER_TICK,
        follow_reads_this_tick=T.follow_reads_tick or 0,lease_reads_this_tick=T.lease_reads_tick or 0,
        follow_cleanup_reads=CLEANUP_READS,follow_cleanup_reads_used=T.cleanup_reads or 0,
        startup={pending=T.startup_pending==true,loaded=T.startup_loaded or 0,last_module=T.startup_last,
            core_ready=T.core_ready==true,backend_ready=T.backend_ready==true,
            ride_modules_bound=T.ride_modules_bound==true,ride_trick_adapter=T.ride_trick_adapter==true,
            core_instances=T.core_instances or 0,equipment_instances=T.equipment_instances or 0,
            source_instances=T.source_instances or 0,spawn_instances=T.spawn_instances or 0},
        geometry_scope="Original actor+3m/+0.5m spawn; COM attachment and anchor remain unqualified",
        evidence_scope="Host storage cache acceptance only; no disk durability, native consumption or mounted success inferred"})
end
-- Tick-end saves are throttled: every 200 ms, and every second while
-- following (S1b in game: a save and its encode took 1.6 ms, five times a
-- second). Forced saves (each phase change, publication, stop and terminal
-- receipt) are never throttled.
local SAVE_MS,FOLLOW_SAVE_MS,LEDGER_LIMIT=200,1000,48000
local function persist(force)
    if not T.ledger_owned or T.saving or T.storage_fault then return false end
    local throttle=T.phase=="following" and not T.stop_latched and FOLLOW_SAVE_MS or SAVE_MS
    if not force and T.saved_at and T.now and T.now-T.saved_at<throttle then
        -- A quiescent tick makes no later tick-end save; it flushes this once.
        T.persist_dirty=true;return true
    end
    T.saving=true
    local ok,record=pcall(snapshot)
    local fits=false
    if ok then
        local bound=BikeRuntime.ledger_bound(record)
        fits=bound~=nil and bound<=LEDGER_LIMIT
        if not fits then
            local encoded=call("json.encode",lookup("json.encode"),record)
            fits=encoded[1] and encoded.n==2 and type(encoded[2])=="string" and #encoded[2]<=LEDGER_LIMIT
        end
    end
    local accepted=false
    if fits then
        local stored=call("storage.set",lookup("storage.set"),KEY,record)
        accepted=stored[1]==true and stored.n==1 -- Actual API returns zero values; this is not a durability proof.
    end
    T.saving=false
    if accepted then T.saved_at=T.now;T.persist_dirty=false;return true end
    T.storage_fault=true
    if stop_all then stop_all("ledger cache failed; no retry or replacement") end
    return false
end
-- S2 declared change: the rider's mounted pose (mounted_pose.lua, qualified in this trial copy).
-- Its one SDK function, skater.pose, goes through call(), so the call ledger and the per-call
-- timing see it; a raise is raised again with its own value, which MP.classify_probe reads.
-- prepare_backend makes the Poser (it calls nothing). pose_tick runs once a following tick, after
-- the follow visual drew the bike: mount once, then one tick a tick, on that same measured body,
-- with Ride's presentation steer and crank phase. A refusal is kept in T.pose_issue and never stops
-- the ride; the Poser then sends nothing more (Poser:tick on a refused state). pose_stop ends the
-- pose once (skater.pose(nil) when one is held), from stop_all and from unload.
local MP,poser
-- Round nineteen: the rider's body (rider_body.lua), one for the ride, stepped once by each accepted step's body cue
-- and asked for the rider the Poser composes. Bound in prepare_backend with the Poser; nil leaves today's rider.
local RB,rider_body
local ride_camera
-- bike_visual, for the Invert's turned frame (trick_frame); bound in prepare_backend, where bike_spawn has loaded it.
local TrickVisual
local pose_api={skater={pose=function(...)
    local first=...
    local r=call("skater.pose",lookup("skater.pose"),...)
    if first==nil then T.pose_nil_calls=(T.pose_nil_calls or 0)+1;T.pose_nil_accepted=r[1]==true and r[2]==true end
    if not r[1] then error(r[2],0) end
    return table.unpack(r,2,r.n)
end}}
-- The accepted mounted pose opts into local board hiding; no tossed board remains inside the bike.
-- board_drop keeps default toss compatibility for other callers. Its SDK functions, board.bones,
-- board.toss, board.hide and board.clear, go through call(), so the ledger/timing see them; one
-- the services table lacks reads as missing, and the Dropper then refuses with no call. A raise is raised
-- again with its own value. prepare_backend requires the module under pcall and makes the Dropper (it calls
-- nothing); a module that does not load leaves board nil, so every board step below does nothing. pose_step
-- hides the board once, right after the Poser's first mount and only when that mount was accepted.
-- The local hide needs no floor/bone read. Refusal leaves visibility alone and creates no cleanup claim.
-- pose_stop gives it back, so every stop_all and the unload do, and so does pose_tick as soon as the pose is
-- lost mid-ride. A board result is kept in T.board_status and never stops the ride or raises.
local BD,board
local board_calls={}
for _,name in ipairs({"bones","toss","hide","clear"}) do
    local label="board."..name
    board_calls[name]=function(...)
        local r=call(label,lookup(label),...)
        if not r[1] then error(r[2],0) end
        return table.unpack(r,2,r.n)
    end
end
local board_api={board=setmetatable({},{__index=function(_,name)
    local wrapped=board_calls[name]
    if wrapped and lookup("board."..name) then return wrapped end
    return nil
end})}
-- The Dropper's status with the floor read and the drop and restore times; frozen, so the snapshot shares it.
local function board_status()
    if not board then return end
    local st=board:status()
    T.board_status=freeze_tree({state=st.state,presentation=st.presentation,reason=st.reason~=nil and short(st.reason) or nil,ground=st.ground,
        floor=T.board_floor,up_y=st.up_y,upside=st.upside,place_above_floor=st.place_above_floor,
        toss_calls=st.toss_calls,hide_calls=st.hide_calls,hide_result=st.hide_result,clear_calls=st.clear_calls,bones_calls=st.bones_calls,
        toss_result=st.toss_result,clear_result=st.clear_result,
        bones_result=st.bones_result~=nil and short(st.bones_result) or nil,calibration=st.calibration,
        drop_ms=T.board_drop_ms,hide_ms=T.board_hide_ms,restore_ms=T.board_restore_ms,issue=T.board_issue})
end
local function board_drop(mounted,now)
    if not board or T.board_drop_tried or T.pose_stopped then return end
    T.board_drop_tried=true
    local ok,why=pcall(function()
        if not mounted then T.board_issue="the pose did not mount: the board stays in the hand";return end
        -- Local visibility only: no dropped piece or new floor/calibration observation.
        local r=board:drop()
        if r.called then T.board_hide_ms=now end
    end)
    if not ok then T.board_issue=short("board presentation raised: "..tostring(why)) end
    pcall(board_status)
end
local function board_restore()
    if not board or T.board_restore_tried then return end
    T.board_restore_tried=true
    local ok,why=pcall(function()
        local r=board:restore()
        if r.called then T.board_restore_ms=T.now end
    end)
    if not ok then T.board_issue=T.board_issue or short("board restore raised: "..tostring(why)) end
    pcall(board_status)
end
local function pose_xyz(p) return {p[1],p[2],p[3]} end
-- The Poser's status with this copy's counters and, after a sent tick, the plan's hips, wrists
-- (left, right) and ankles (left, right) in the world; frozen, so the snapshot shares it.
local function pose_status(plan)
    local st=poser:status()
    local row={state=st.state,blend=st.blend,weight=st.weight,reason=st.reason~=nil and short(st.reason) or nil,
        capability=st.capability,sends=st.sends,ends=st.ends,last_sent=st.last_sent,qualified=st.qualified,
        issue=T.pose_issue,mount_ms=T.pose_mount_ms,mounted_ms=T.pose_mounted_ms,ticks=T.pose_ticks or 0,
        sent_ticks=T.pose_sent_ticks or 0,nil_calls=T.pose_nil_calls or 0,nil_accepted=T.pose_nil_accepted,
        stopped=T.pose_stopped==true,memo_hits=poser.memo_hits or 0,memo_misses=poser.memo_misses or 0}
    -- Round nineteen: the rider's body (rider_body.lua): the stance's weight, and the largest step its own fields moved
    -- the hips, in metres.
    if rider_body then
        local b=rider_body:status()
        row.body={stance=b.stance,target=b.target,flips=b.flips,steps=b.steps,hip_step_max=b.hip_step_max}
    end
    if plan then
        local t=plan.targets
        row.plan={at_ms=T.now,hips=pose_xyz(t.hips),wrists={pose_xyz(t.wrists[1]),pose_xyz(t.wrists[2])},
            ankles={pose_xyz(t.ankles[1]),pose_xyz(t.ankles[2])}}
    end
    T.pose_status=freeze_tree(row)
end
-- Round nineteen (the fixer's review): the largest foot release of a pose, for the rider's body (rider_body.lua
-- Body:step): its tuck folded a let-go leg across the other one.
local function body_feet(a)
    local function n(x) return type(x)=="number" and x==x and x or 0 end
    return math.max(n(a.release_left_foot),n(a.release_right_foot),n(a.tailwhip_release))
end
local POSE_RELEASED={barspin=0,tailwhip=0,movement_bike_pitch=0,movement_bike_roll=0,barspin_release=0,
    tailwhip_release=0,release_left_hand=0,release_right_hand=0,release_left_foot=0,release_right_foot=0,crankflip=0}
local function pose_step(sample,pose,now,cue)
    T.pose_ticks=(T.pose_ticks or 0)+1
    if not T.pose_mount_ms then
        T.pose_mount_ms=now
        local m=poser:mount(now/1000)
        if m.ok~=true then T.pose_issue=T.pose_issue or short("mount: "..tostring(m.reason)) end
        board_drop(m.ok==true,now) -- Local board hide only after the pose accepted this mount.
    end
    local a=type(pose)=="table" and pose or {}
    local articulation=table.clone(POSE_RELEASED)
    articulation.steer=a.steer or 0;articulation.crank_phase=a.crank_phase or 0
    -- Ride publishes these only with the same accepted articulation step.
    articulation.barspin=a.barspin or 0;articulation.barspin_release=a.barspin_release or 0
    articulation.release_left_hand=a.release_left_hand or 0;articulation.release_right_hand=a.release_right_hand or 0
    articulation.tailwhip=a.tailwhip or 0;articulation.tailwhip_release=a.tailwhip_release or 0
    articulation.release_left_foot=a.release_left_foot or 0;articulation.release_right_foot=a.release_right_foot or 0
    -- Slice 3: the Crankflip's turn of the drawn cranks and the limb targets by name ('hover', 'behind'), which
    -- mounted_pose.lua authors; a name Ride left out stays nil (the pose refuses false or an empty string).
    articulation.crankflip=a.crankflip or 0
    articulation.left_hand_target,articulation.right_hand_target=a.left_hand_target,a.right_hand_target
    articulation.left_foot_target,articulation.right_foot_target=a.left_foot_target,a.right_foot_target
    -- The bike drawn pitched, lifted and shifted onto the ground under a wheel: the hands and feet go with the bars
    -- and pedals drawn now, as they do with the steer. Ordinary riding has none of them.
    articulation.movement_bike_pitch=a.movement_bike_pitch or 0;articulation.movement_bike_lift=a.movement_bike_lift
    articulation.movement_bike_shift=a.movement_bike_shift
    -- Round nineteen: the Invert's roll goes to the poser too, so the rider's own body can bend inside the lay-over;
    -- the frame below is still turned by it as before.
    articulation.trick_roll=a.trick_roll
    -- Use the same measured frame and current articulation as the bike visual.
    -- Delaying only the rider's body shifts its CPU targets away from the requested grips and pedals.
    local body=sample
    local com,rotation=body.position,body.rotation
    -- Part I's Invert: the rider is posed on the bike frame turned by the pose's trick_roll, the same
    -- bike_visual.trick_frame on the same body numbers the follow visual drew the bike from, so the grips and pedals
    -- are where the drawn bars and pedals are. Its frame is a table of doubles: a vector holds single floats and
    -- would put the rider tens of micrometres off the bike hundreds of metres from the origin. The rotation is
    -- normalized first as from_sample normalizes it (force_math normalized), so both turn the same numbers. With no
    -- roll the body's very position and rotation go to the poser, as they always did.
    local roll=a.trick_roll
    if roll~=nil and roll~=0 or a.trick_pitch~=nil and a.trick_pitch~=0 then
        local p,q=body.position,body.rotation
        local n=0 for i=1,4 do n+=q[i]*q[i] end n=math.sqrt(n)
        com,rotation=TrickVisual.trick_frame({p.x,p.y,p.z},{q[1]/n,q[2]/n,q[3]/n,q[4]/n},a)
        if not com then error("trick frame unavailable",0) end
    end
    local input={bike={center_of_mass=com,rotation=rotation},articulation=articulation}
    -- In a manual Ride publishes how far the physics shifts the rider's weight; the rider is posed there,
    -- standing as far as Ride has it up on the pedals, which it eases in and out with the manual, and in a
    -- nose manual on the front wheel as far as Ride has it, forward over the bars as far as the cranks allow.
    if a.rider_shift~=nil then input.rider=MP.manual_rider(a.rider_shift,a.rider_standing,a.rider_nose,a.rider_over) end
    -- Round nineteen: the rider's body from Ride's body cue of the same accepted step (rider_body.lua): stepped once a
    -- new accepted step, it puts its fields on the manual's, which it leaves as they are while the manual has the
    -- rider all the way up; with nothing to add it gives back the manual's rider (nil out of one), today's pose.
    -- An Invert's lay-over (trick_roll) fades the hop's air tuck and reach, so the laid-over rider is the Invert's, and
    -- a let-go foot fades the hop's whole body (body_feet); a nose manual fades its crouch (rider_nose).
    if rider_body then
        rider_body:step(cue,a.trick_roll,body_feet(a))
        input.rider=rider_body:rider(input.rider,a.rider_standing,a.rider_nose)
    end
    if a.rider_pitch then
        input.rider=input.rider or {}
        input.rider.manual_pitch=a.rider_pitch
    end
    local r=poser:tick(now/1000,input)
    -- The full composes (the memo's misses and the composes outside it) go to the body's flight record, for its line.
    if rider_body then rider_body:count_composes((poser.memo_misses or 0)+(poser.memo_skips or 0)) end
    if r.sent==true then T.pose_sent_ticks=(T.pose_sent_ticks or 0)+1 end
    if r.ok~=true and r.reason~=nil then T.pose_issue=T.pose_issue or short(r.reason) end
    if not T.pose_mounted_ms and r.state=="mounted" then T.pose_mounted_ms=now end
    pose_status(r.sent==true and r.plan or nil)
end
local function pose_tick(sample,pose,now,cue)
    if T.pose_dead or T.pose_stopped then return end
    local ok,why=pcall(pose_step,sample,pose,now,cue)
    if not ok then T.pose_dead=true;T.pose_issue=T.pose_issue or short("pose step raised: "..tostring(why)) end
    -- S2c declared change: a pose lost mid-ride (its step raised, or the Poser refused and ended it with
    -- skater.pose(nil); it stays refused, since Core mounts once) leaves the native rider drawn on foot, so
    -- his board goes back to his hand then rather than at the ride's end. board_restore runs once at most.
    if T.board_drop_tried and (T.pose_dead or (poser and poser.state=="refused")) then board_restore() end
end
local function pose_stop()
    if not poser or T.pose_stopped then return end
    T.pose_stopped=true
    local ok,why=pcall(poser.stop,poser)
    if not ok then T.pose_issue=T.pose_issue or short("pose stop raised: "..tostring(why)) end
    pcall(pose_status,nil)
    board_restore() -- Release this plugin's local board override as the pose ends.
end
local function follow_stop_once()
    if not T.follow or T.follow_stop_attempted then return end
    T.follow_stop_attempted=true
    local r=call("follow.stop",lookup("world.physics.stop_follow"),T.follow)
    T.follow_stop_accepted=yes(r)
end
local function emit_mounted_evidence(sample,observed_ms)
    if not mounted_evidence then return end
    local r=T.ride_status
    local metrics=type(r)=="table" and r.metrics or nil
    local pose=T.pose_status
    mounted_evidence:observe({attempt=session and session.index or 0,observed_ms=observed_ms,
        body_serial=type(sample)=="table" and sample.serial or "0",native_time=type(sample)=="table" and sample.time or -1,
        slot=T.slot or -1,core_phase=T.phase,pose_state=type(pose)=="table" and pose.state or "unavailable",
        published=T.published_seen==true,authority=T.active==true and T.body~=nil and T.follow~=nil,
        stop=T.stop_latched==true,unloaded=T.unloaded==true,
        pending=T.stop_latched==true and not T.bike_cleanup_complete or T.gear_requested==true
            or T.reload_blocked==true or T.marker_unknown==true,
        unknown=unknown_duty()==true,
        applied=type(metrics)=="table" and metrics.applied_count or -1,
        acknowledged=type(r)=="table" and r.acknowledged or -1,
        current=T.phase=="following" and not T.stop_latched and not T.unloaded,
        same_read=type(sample)=="table" and type(r)=="table" and r.last_serial==sample.serial
            and r.unknown==false and r.stop_requested==false and T.ride_unknown~=true,
        input_current=T.input_current==true,
        pose_current=type(pose)=="table" and pose.state=="mounted" and pose.stopped==false
            and pose.issue==nil and T.pose_issue==nil and not T.pose_dead and not T.pose_stopped})
end
latch_stop=function(why)
    if not T.stop_latched then
        T.stop_latched=true;T.generation+=1;T.stop_at=T.now;T.stop_reason=short(why)
        T.phase="stopping";T.detail=T.stop_reason;T.stop_needs_cleanup=true
        if mounted_evidence then pcall(emit_mounted_evidence,nil,T.now) end
        -- Pure local Ride stop precedes any reentrant Follow/Source callback.
        if stop_ride then stop_ride(T.stop_reason) end
    end
end
stop_all=function(why)
    latch_stop(why)
    T.cancel_version+=1
    if T.bike_cleanup_complete and T.gear_requested then
        T.phase="stock_stopping";T.detail=short(why)
    end
    if T.cleanup_busy then return end
    T.cleanup_busy=true
    -- Stop known follow FIRST, before Source can release capture or another body read occurs.
    follow_stop_once()
    if ride_camera then
        local view=ride_camera
        ride_camera=nil
        pcall(view.stop,view)
    end
    pose_stop() -- S2 declared change: the rider's pose ends with the Follow
    if T.source_inflight then T.cleanup_busy=false;return end
    if source then call("source.stop",source.stop,source,T.stop_reason) end
    stop_spawn_when_allowed(T.stop_reason)
    -- With the bike already cleaned up, a stock switch finishes on its own bounded deadlines: unloading it here left
    -- gear_requested set with nothing to clear it.
    local stock_after_ride=T.gear_purpose=="stock" and T.bike_cleanup_complete and not T.unloaded
    if equipment and T.gear_requested and not T.gear_cancelled and not stock_after_ride then
        T.gear_cancelled=true
        call("equipment.unload",equipment.unload,equipment)
    end
    T.stop_needs_cleanup=false
    T.cleanup_busy=false
end

local function removal_allowed()
    if not force_clear() then return false end
    if T.transferred then
        return spawn_cleanup_allowed()
    end
    local b=status_of(spawn)
    return b and not b.creation_unknown and not b.cleanup_unknown and not b.body
        and (b.creation_attempts==0 or T.spawn_release_accepted==true or T.creation_refused==true)
end
local function remove_once(id)
    if T.remove_attempted[id] then return end
    T.remove_attempted[id]=true
    local r=call("entities.remove",lookup("entities.remove"),id)
    T.remove_accepted[id]=r[1]==true and r.n==1
    if not T.remove_accepted[id] then T.removal_unknown=true end
end
flush_removals=function()
    if not T.deferred_removals then return end
    if not removal_allowed() then T.visual_cleanup_deferred=true;return end
    T.visual_cleanup_deferred=false
    for id=1,8 do if T.deferred_removals[id] then remove_once(id) end end
end
-- Reconciliation can observe only this stopped owner's original cleanup window.
-- Check fresh clocks around each native read/ACK, not just the tick's old clock:
-- a callback crossing the deadline must not authorize the next call or completion.
local function source_cleanup_open(now)
    local start=T.stop_at or T.effect_at
    -- No end: a release waits for a clean report, so a menu left open can hold it for as long as it stays open, and the
    -- lease contract says not to replace unobserved cleanup with a caller timeout. Reading it changes nothing native.
    return T.stop_latched==true and not T.unloaded and not T.clock_unknown
        and finite(now) and finite(start) and now>=start
end
-- A capture the SDK refuses reserves nothing: Capture::request changes its state only when it admits, and
-- native_input_pulse.cpp expects the owner to retry these three after drain with a fresh issued observation. In
-- loop10 (2026-11-05 00:55) one authority_lost refusal at the fourth Mount latched the stop and spent the chain,
-- though the Source would have asked again on its next fresh observation. Eight bounds the retries in one cycle; the
-- Source's own capture watchdog bounds their time.
local CAPTURE_RETRY_REASONS={authority_lost=true,busy=true,source_stale=true}
local CAPTURE_REFUSAL_LIMIT=8
-- Why the Source stopped by itself, when its own release is what latches the stop. The Source releases only after
-- stop() has set its reason (lease_source.lua stop), and on a nil lease_read it reads the lease receipt before it stops
-- (advance), so both are in its cached status by the time a release reaches this proxy. Until 2026-11-16 this stop said
-- only "input source began cleanup": in t23 (2026-11-14) all three rides a 100 ms stall ended logged that, while the
-- status line printed with it read lease=revoked/menu_open, and the owner's play logs of 2026-11-02 to 06 have 11 such
-- ends whose cause cannot be read. The lease part is the receipt the Source read last; for a stop that is not a nil
-- read (a refused renewal, a lost capture) that receipt is from an earlier read and can still say active/none, and
-- the Source's own reason then says what failed. Called only on that one stop, never on a riding tick.
local function source_stop_reason()
    local f=status_of(source)
    local l=f and f.lease_state
    local lease=type(l)=="table" and tostring(l.status).."/"..tostring(l.reason) or "unread"
    local why=f and type(f.reason)=="string" and f.reason or "no reason given"
    return "input source began cleanup (lease "..lease.."): "..why
end
local input_proxy={}
local input_methods={"lease","lease_read","lease_renew","lease_state","lease_release","lease_acknowledge",
    "lease_capture","lease_capture_state","lease_release_capture","lease_acknowledge_capture"}
for _,method in ipairs(input_methods) do
    local name=method
    local label="input."..name -- The ledger name and SDK path, built once.
    input_proxy[name]=function(...)
        local cleanup_observation=T.stop_latched and (name=="lease_capture_state" or name=="lease_acknowledge_capture"
            or name=="lease_state" or name=="lease_acknowledge")
        if cleanup_observation and not source_cleanup_open(clock()) then
            return nil,"bike source cleanup window closed"
        end
        if T.stop_latched and name=="lease" then return nil,"bike lifecycle cancelled before lease acquisition" end
        if T.stop_latched and name=="lease_renew" then return false,"bike lifecycle cancelled before lease renewal" end
        if name=="lease_release" or name=="lease_release_capture" then
            if not T.stop_latched then latch_stop(source_stop_reason()) end
            follow_stop_once()
        end
        if name=="lease_capture" then
            -- One admitted capture a cycle, and none from inside another capture's callback.
            if T.capture_attempted or T.capture_inflight or T.stop_latched then latch_stop("second or cancelled capture attempt refused");return false,"one-shot capture only" end
            T.capture_inflight=true
        end
        local r=call(label,lookup(label),...)
        if name=="lease_capture" then T.capture_inflight=false end
        if cleanup_observation and not source_cleanup_open(clock()) then
            return nil,"bike source cleanup window closed during callback"
        end
        -- Let Source classify known false versus unknown before outer cleanup.
        -- The reason goes with it: loop5 (2026-11-04) latched this at the fifth Mount and the log could not say which.
        if name=="lease_capture" then
            local refused=r[1]==true and r[2]==false and r.n<=3 and (r[3]==nil or type(r[3])=="string")
            -- Only an admitted or unknown capture can have reserved anything, so only those spend the cycle's one,
            -- and a cycle that was only refused stays untouched for cycle_ready.
            if refused then T.capture_refusals=(T.capture_refusals or 0)+1;T.capture_refusal=short(r[3] or "no reason given")
            else T.capture_attempted=true end
            -- Only a plain true is an admission whose end the Source's cleanup can see; an unknown outcome is not.
            if yes(r) then T.capture_admitted=true end
            -- A refusal the SDK expects to be retried goes back to the Source unchanged, which asks again on its next
            -- fresh observation.
            local retry=refused and CAPTURE_RETRY_REASONS[r[3]]==true and T.capture_refusals<=CAPTURE_REFUSAL_LIMIT
            if not yes(r) and not retry then
                local why=not r[1] and "exception: "..tostring(r[2])
                    or r[2]==false and "refused: "..(type(r[3])=="string" and r[3] or "no reason given")
                    or "malformed result: "..type(r[2]).."/"..tostring(r.n)
                latch_stop("capture refusal, exception or malformed result ("..why..")")
            end
        end
        if not r[1] then error("input "..name.." callback failed",0) end
        return table.unpack(r,2,r.n)
    end
end
local Identity,G,RideRuntime,ride_models,create_refusal
local spawn_api={input=R.input,skater=R.skater,world={physics={}},entities={}}
for _,method in ipairs({"create","read","release"}) do
    local name=method
    local label,path="spawn.body."..name,"world.physics."..name
    spawn_api.world.physics[name]=function(...)
        if name~="release" and T.stop_latched then return nil,"bike lifecycle cancelled before spawn body operation" end
        if name=="release" and T.transferred then return false,"spawn no longer owns body release" end
        local r=call(label,lookup(path),...)
        -- Spawn's own list of refusals that leave no body and nothing to release (bike_spawn.lua create_refusal).
        local refusal=name=="create" and r[1] and r.n==3 and r[2]==nil and create_refusal and create_refusal(r[3])
        if refusal then T.creation_refused=true;T.creation_retry=refusal=="retry" end
        if name=="release" then
            T.spawn_release_accepted=yes(r)
            if not T.spawn_release_accepted then T.protocol_unknown=true end
        end
        if not r[1] then error("spawn body "..name.." callback failed",0) end
        return table.unpack(r,2,r.n)
    end
end
for _,method in ipairs({"bounds","set","status","remove"}) do
    local name=method
    local label="entities."..name
    spawn_api.entities[name]=function(...)
        if name=="set" and T.stop_latched then return false,"bike lifecycle cancelled before visual publication" end
        local args=table.pack(...)
        if name=="remove" and type(args[1])=="number" then
            T.deferred_removals=T.deferred_removals or {}
            T.deferred_removals[args[1]]=true
            if not removal_allowed() then T.visual_cleanup_deferred=true;return end
            remove_once(args[1])
            -- Spawn's void adapter receives request acceptance; the owner keeps
            -- actual native return arity separately and never retries a failure.
            return
        end
        local r=call(label,lookup(label),...)
        if not r[1] then error("entity "..name.." callback failed",0) end
        return table.unpack(r,2,r.n)
    end
end


-- The pad read lets the stock switch wait for the controller at rest before it asks for its Y.
local gear_api={time=R.time,input={focus=R.input and R.input.focus,gamepad=R.input and R.input.gamepad},
    skater={get=R.skater and R.skater.get},level=R.level,json=R.json,storage=R.storage}
gear_api.skater.telemetry=function(...)
    local r=call("equipment.skater.telemetry",lookup("skater.telemetry"),...)
    if not r[1] then error("equipment telemetry callback failed",0) end
    -- Bind the requested direction before EquipmentRuntime takes its baseline.
    if T.gear_arming and (r.n~=2 or type(r[2])~="table" or type(r[2].watch)~="table"
        or r[2].watch.state~=T.gear_initial) then return nil end
    return table.unpack(r,2,r.n)
end
for _,method in ipairs({"pulse","pulse_state","pulse_cancel","pulse_acknowledge"}) do
    local name=method
    gear_api.input[name]=function(...)
        if name=="pulse" then
            if T.unloaded or T.gear_cancelled or T.storage_fault or T.clock_unknown or not T.gear_requested then
                return nil,"stock intent cancelled before pulse"
            end
            local version=T.cancel_version
            local direction=status_of(equipment)
            local observed=facts()
            if T.cancel_version~=version or T.unloaded or T.gear_cancelled or T.storage_fault or T.clock_unknown
                or not T.gear_requested or not direction or direction.initial_state~=T.gear_initial
                or direction.expected_state~=T.gear_expected or not closed_ready(observed,true,true)
                or observed.state~=T.gear_initial then
                return nil,"bound stock direction or fresh readiness refused before pulse"
            end
        end
        local r=call("equipment.input."..name,lookup("input."..name),...)
        -- A Stop during pulse cannot erase a subsequently returned real handle.
        if name=="pulse" and r[1] and typeof(r[2])=="userdata"
            and (T.unloaded or T.gear_cancelled) and not T.late_gear_cancel then
            T.late_gear_cancel=true
            call("equipment.input.late_cancel",lookup("input.pulse_cancel"),r[2])
        end
        if not r[1] then error("equipment input "..name.." callback failed",0) end
        return table.unpack(r,2,r.n)
    end
end
equipment=EquipmentRuntime.new(gear_api)
T.equipment_instances=(T.equipment_instances or 0)+1

local required={"time.now","input.focus","input.allowed","skater.get","skater.telemetry","level.current",
    "menu.game","json.encode","storage.get","storage.set","entities.bounds","entities.set","entities.status","entities.remove",
    "world.physics.create","world.physics.read","world.physics.release","world.physics.reserve_follow","world.physics.publish_follow",
    "world.physics.read_follow","world.physics.stop_follow","world.physics.acknowledge_follow",
    -- The four force closures in create_ride call these; refuse at mount, not mid-ride.
    "world.physics.probe_batch","world.physics.submit","world.physics.receipt","world.physics.acknowledge",
    "input.pulse","input.pulse_state","input.pulse_cancel","input.pulse_acknowledge"}
local function available()
    for _,path in ipairs(required) do if not lookup(path) then return false,path end end
    for _,name in ipairs(input_methods) do if not lookup("input."..name) then return false,"input."..name end end
    return type(vector)=="table" and type(vector.create)=="function","vector.create"
end

-- Frozen: a facts table is never changed after it is read, and the snapshot
-- then shares it rather than copying it each tick. A table passed in is filled with which of the game's answers
-- could be read, and with whether skater.get answered nil and the level's name (bike_admission.lua facts), for a
-- caller that has to tell no skater from an answer not given, and in which level.
facts=function(diagnostic)
    local f=Admission.facts(call,lookup,diagnostic,diagnostic)
    if type(f)=="table" then table.freeze(f) end
    return f
end
local function base_ready(f,stock)
    return f and f.focused and f.gameplay and (stock and f.upright_stock or f.upright_onfoot)
        and (not T.level or f.level==T.level) and (not T.wipeouts or T.bike_cleanup_complete or f.wipeouts==T.wipeouts)
end
-- The game bailed the hidden on-foot rider in the middle of a ride: the game is in front and in play on the same level,
-- nothing is moving the rider and the skater is there to read, but it no longer stands on foot. Its state left 504,
-- it went ragdoll, or its wipeouts counted one. In the user's beta sessions the SDK's Follow lease said
-- revocation=actor_state on the same tick. Every other readiness loss (focus, play, level, a teleport, no skater)
-- keeps the one readiness text it always had.
local function knocked_down(f)
    return T.phase=="following" and type(f)=="table" and f.focused==true and f.gameplay==true
        and T.level~=nil and f.level==T.level and f.teleport_pending==false and f.skater==true and f.watch_valid==true
        and (f.ragdoll_known==true and f.ragdoll==true or finite(f.state) and f.state~=504
            or T.wipeouts~=nil and finite(f.wipeouts) and f.wipeouts~=T.wipeouts)
end
closed_ready=function(f,grounded,stock)
    return base_ready(f,stock) and f.interface_closed and f.game_menu_closed and f.input_allowed
        and (not grounded or f.grounded)
end
local phases={reserved=true,following=true,stopping=true,retained=true,abandoned=true,completed=true}
local reasons={none=true,invalid_owner=true,invalid_kind=true,unavailable=true,busy=true,receipt_capacity=true,context_changed=true,
    focus_changed=true,teleporting=true,motion_owned=true,actor_changed=true,actor_destroyed=true,world_changed=true,
    unsupported_state=true,protection_conflict=true,request_bits_conflict=true,request_write_failed=true,request_restore_failed=true,
    native_refused=true,selector_overridden=true,cancelled=true,expired=true,owner_released=true,native_lifetime_changed=true}
local fields={phase=true,reason=true,park_reason=true,sequence=true,final_revision=true,final_native_epoch=true,returned_revision=true,
    pending=true,in_flight=true,claim_known=true,orphaned=true,park_observed=true,native_retirement_known=true,terminal=true}
local function receipt_copy(row)
    if type(row)~="table" then return nil end
    local n=0;for key in pairs(row) do if not fields[key] then return nil end;n+=1 end
    if n~=14 or not phases[row.phase] or not reasons[row.reason] or not reasons[row.park_reason]
        or not Identity.is_nonzero_u64(row.sequence) or T.sequence and row.sequence~=T.sequence then return nil end
    for _,key in ipairs(receipt_revisions) do if not Identity.is_u64(row[key]) then return nil end end
    if Identity.compare(row.returned_revision,row.final_revision)>0 or (row.final_revision=="0")~=(row.final_native_epoch=="0")
        or not finite(row.in_flight) or row.in_flight<0 or row.in_flight>255 or row.in_flight%1~=0 then return nil end
    for _,key in ipairs(receipt_flags) do
        if type(row[key])~="boolean" then return nil end
    end
    if row.native_retirement_known or row.terminal~=(row.phase=="abandoned" or row.phase=="completed") or type(row.pending)~="table" then return nil end
    local count=0;for key,value in pairs(row.pending) do if key~=1 or value~="body_parked" then return nil end;count+=1 end
    if count>1 then return nil end
    if row.phase=="reserved" and (row.final_revision~="0" or row.park_observed or count~=0) then return nil end
    if row.phase=="abandoned" and (row.final_revision~="0" or row.in_flight~=0 or row.park_observed or count~=0 or T.published_seen) then return nil end
    if row.phase=="completed" and (not row.park_observed or row.in_flight~=0 or count~=0 or row.returned_revision~=row.final_revision) then return nil end
    if T.receipt and (Identity.compare(row.final_revision,T.receipt.final_revision)<0 or
        Identity.compare(row.returned_revision,T.receipt.returned_revision)<0) then return nil end
    local out=copied(row);table.freeze(out.pending);table.freeze(out)
    return out
end
local function release_once()
    if not force_clear() or T.unloaded or T.release_attempted or not T.body or T.follow or T.reserve_unknown or T.handoff_unknown or T.published_seen then return end
    local handoff_without_reserve=T.transferred==true and T.handoff_attempted==true
        and T.handoff_unknown==false and T.reserve_attempted~=true
    if not handoff_without_reserve and not T.reserve_refused
        and not (T.acknowledged and T.terminal and T.terminal.phase=="abandoned") then return end
    T.release_attempted=true
    local r=call("body.release",lookup("world.physics.release"),T.body)
    T.release_accepted=yes(r)
    if T.release_accepted then T.body=nil end
end
local function acknowledge_terminal()
    T.ack_attempted=true
    local r=call("follow.acknowledge",lookup("world.physics.acknowledge_follow"),T.follow)
    T.acknowledged=yes(r)
    if T.acknowledged then
        T.follow=nil
        if T.terminal.phase=="completed" then T.completed_ack=true;T.body=nil else release_once() end
    end
    stop_spawn_when_allowed(T.stop_reason)
    persist(true)
end
local function accept_terminal(dto)
    if T.terminal then return end
    stop_all("native follow terminal receipt observed")
    T.terminal=dto
    if not persist(true) or T.unloaded then return end
    acknowledge_terminal()
end
local function read_follow(force)
    if not T.follow or T.ack_attempted then return false end
    local poll=T.cleanup_expired and CLEANUP_LATE_POLL_MS or FOLLOW_POLL_MS
    if not force and T.follow_read_at and T.now and T.now-T.follow_read_at<poll then return false end
    local stopping=T.stop_latched==true
    -- Past the watchdog the SDK still owes this receipt: its read budget gives way to a slow poll, never to silence.
    if not T.cleanup_expired and not BikeRuntime.follow_read_admitted(T.follow_reads_tick or 0,T.cleanup_reads or 0,stopping) then
        -- Core's own cap stops the ride before the SDK's quota would refuse.
        if not stopping then stop_all("Follow receipt reads for this tick exhausted") end
        return false
    end
    if stopping then T.cleanup_reads=(T.cleanup_reads or 0)+1 else T.follow_reads_tick=(T.follow_reads_tick or 0)+1 end
    T.follow_read_at=T.now
    local r=call("follow.read",lookup("world.physics.read_follow"),T.follow)
    local dto=r[1] and r.n==2 and receipt_copy(r[2]) or nil
    if not dto then T.follow_unknown=true;stop_all("follow receipt unavailable or contradictory");return false end
    T.sequence=T.sequence or dto.sequence;T.receipt=dto
    if dto.phase=="following" or dto.final_revision~="0" then T.published_seen=true end
    if #T.receipts==16 then table.remove(T.receipts,1);T.omitted_receipts+=1 end
    table.insert(T.receipts,copied(dto))
    if dto.orphaned and not dto.terminal then stop_all("native receipt reports orphaned ownership") end
    if dto.phase=="stopping" or dto.phase=="retained" or T.published_seen and dto.phase=="reserved" then
        stop_all("native follow is no longer following")
    end
    if dto.terminal then accept_terminal(dto) end
    return true
end
local function session_following() return session_renewable and T.phase=="following" and T.published_seen==true end
local function lease_live(now) return BikeRuntime.lease_live(now,T.publish_at,T.lease_until,session_following()) end
local function read_lease()
    -- Optional, feature-detected by lookup like the required list: SDKs before
    -- S2 lack it, and without world.physics.follow.renew it raises. Either way
    -- the reserve seed alone bounds the ride; a raise is not retried.
    local report=lookup(LEASE_REPORT)
    if not report or T.lease_report_refused then
        if session_renewable then stop_all("session Follow lease report unavailable") end
        return
    end
    if not T.follow or T.ack_attempted or not BikeRuntime.lease_read_admitted(T.lease_reads_tick or 0) then return end
    T.lease_reads_tick=(T.lease_reads_tick or 0)+1
    local before=clock() -- Before the call, so call time can only shorten the lease.
    if not before then return end
    local r=call("follow.lease",report,T.follow)
    if not r[1] then
        T.lease_report_refused=true;T.lease_report_last="lease report raised; reserve seed only"
        if session_renewable then stop_all("session Follow lease report raised") end
        return
    end
    if r.n~=2 then
        T.lease_report_last=r.n==3 and r[2]==nil and reason(r[3]) and short(r[3]) or "lease report returned malformed results"
        if session_renewable then stop_all("session Follow lease report malformed") end
        return
    end
    -- The report must match the lifetime Core reserved. Only an accepted
    -- renewal moves the deadline later (LUA-12); a report can only shorten it,
    -- which for a fixed lease is all lease_from_report can return anyway.
    local until_ms,renewals,verdict,why=BikeRuntime.lease_from_report(Identity,T.lease_until,T.lease_renewals or "0",
        r[2],before,T.sequence,T.lease_renewable==true,session_renewable)
    T.lease_report_last=why
    if verdict=="stop" then stop_all(why);return end
    if session_renewable and verdict=="ignored" then stop_all("session Follow lease report invalid: "..short(why));return end
    if verdict=="refined" then
        T.lease_until=math.min(until_ms,T.lease_until);T.lease_renewals=renewals;T.lease_reports=(T.lease_reports or 0)+1
    end
end
-- Feature detection that spends nothing: with no arguments, renew_follow is
-- refused by the binding before its quota or the backend, by the missing
-- permission first. Only the arity refusal means the permission is granted;
-- any other answer keeps the fixed lease Core reserved before LUA-12.
local function renewal_available()
    local renew=lookup(RENEW_FOLLOW)
    if not renew then T.lease_renew_last="renew_follow absent; fixed lease";return false end
    local r=call("follow.renew_probe",renew)
    local why=not r[1] and type(r[2])=="string" and r[2] or "renewal probe was not refused"
    if string.find(why,"renew_follow takes",1,true) and not string.find(why,"permission",1,true) then return true end
    T.lease_renew_last="fixed lease: "..short(why)
    return false
end
-- At most once a following tick, after the body read and with that read's
-- epoch, the newest sample this VM holds. Never after a stop, never twice in
-- one tick. The first following tick renews once, so the Host's answer (a
-- refusal, or a lease that cannot be renewed) is known while the 3 s base lease
-- still covers the ride; after that only when less than RENEW_BELOW_MS of
-- Core's lease is left, measured by the clock read just after the body read.
-- A refused or wait answer is handled as before; a wait leaves the lease below
-- the threshold, so the next tick asks again. Returns false only when the tick
-- must not go on (stopped or cancelled).
local function renew_follow_once(sample,generation)
    if not T.lease_renewable or T.lease_renew_off then return true end
    if not current(generation) then return false end
    if (T.lease_renew_calls or 0)>0 and wall(T.now) and wall(T.lease_until)
        and T.lease_until-T.now>=RENEW_BELOW_MS then return true end
    local renew=lookup(RENEW_FOLLOW)
    if not renew or not T.follow or T.ack_attempted or not BikeRuntime.renew_admitted(T.renewals_tick or 0) then return true end
    if typeof(sample.epoch)~="userdata" then T.lease_renew_last="body read carried no epoch";return true end
    T.renewals_tick=(T.renewals_tick or 0)+1
    local before=clock() -- Before the call, so call time can only shorten the lease.
    if not before or not current(generation) then return false end
    -- A lease Core already holds ended is stopped, never renewed.
    if not lease_live(before) then stop_all("ride window or Follow lease ended before renewal");return false end
    T.lease_renew_calls=(T.lease_renew_calls or 0)+1
    local r=call("follow.renew",renew,T.follow,sample.epoch)
    local until_ms,verdict,why=BikeRuntime.renewal_outcome(T.lease_until,before,r,session_renewable)
    T.lease_renew_last=short(why)
    if verdict=="renewed" then T.lease_until=until_ms;T.lease_renew_accepted=(T.lease_renew_accepted or 0)+1
    elseif verdict=="off" then T.lease_renew_off=true
    elseif verdict=="stop" then stop_all("Follow renewal refused: "..short(why));return false end
    local after=clock()
    if not after or not current(generation) then return false end
    if not lease_live(after) then stop_all("ride window or Follow lease ended during renewal");return false end
    return true
end
local source_identity_names={"sequence","source_epoch","context_generation"}
local function same_selected(frame,bound)
    if type(frame)~="table" or frame.input_ok~=true or frame.cleanup_pending or frame.cleanup_unknown
        or frame.lease_handle~=bound.lease_handle or frame.generation~=bound.generation
        or type(frame.sample)~="table" or frame.sample.user~=bound.user then return false end
    for _,name in ipairs(source_identity_names) do if frame.sample[name]~=bound[name] then return false end end
    return true
end
-- One line when a flight ends, for each flight that began with a hop or had trick input (Ride's air_tricks): how
-- long and high it went, the hop, each trick started and how it ended, and why selections came to nothing. It
-- never claims a score: banking is decided at the landing by score_runtime. Building it never raises.
local FLIGHT_LINE_LIMIT=220
local logged_flight
local function flight_number(v,format) return finite(v) and string.format(format,v) or "?" end
local function flight_count(v) return finite(v) and v>=0 and v%1==0 and string.format("%d",v) or "?" end
local function flight_line(f)
    local hop=f.hop=="quick" and "hop R3" or f.hop=="flick" and "hop flick "..flight_number(f.hop_strength,"%.2f") or "no hop"
    -- Slice 2: a hop sent from R3 pressed just before the touch (input.lua hop_early_seconds), and the landing manuals
    -- Input made live on the touchdown; neither is printed when absent, so a slice 1 record prints as before.
    local early=f.hop=="quick" and finite(f.hop_early) and f.hop_early>0
    if early then hop=hop.." early" end
    -- Slice 3: what an early or landing R3 hop got back of the speed the landing had not yet taken out (forces.lua
    -- hop_give_back), and the bike's pitch on the take-off sample when it is 5 degrees or more either way (a hop
    -- astride a step). Neither is printed when absent, under 0.005 m/s or under 5 degrees, so an older record
    -- prints as before.
    local back=f.hop=="quick" and finite(f.hop_give_back) and f.hop_give_back>.005
        and string.format(", back %.2f m/s",f.hop_give_back) or ""
    hop..=back
    local pitched=finite(f.takeoff_pitch) and math.abs(f.takeoff_pitch)>=5
        and string.format("; took off pitched %d deg",math.round(f.takeoff_pitch)) or ""
    local manual=(finite(f.land_manual) and f.land_manual>0 and "; landing manual "..flight_count(f.land_manual) or "")..pitched
    if f.hop=="quick" and finite(f.across) then
        manual..=string.format("; travel %.3f m %s",math.abs(f.across),f.across<0 and "left" or "right")
    end
    if finite(f.spin_degrees) and f.spin_degrees~=0 then
        manual..=string.format("; spin %.1f deg %s",math.abs(f.spin_degrees),f.spin_degrees<0 and "left" or "right")
    end
    if f.flip=="Frontflip" or f.flip=="Backflip" then manual..="; "..f.flip end
    local head=string.format("[BMX] Air %s s, rise %s m, up %s m/s, %s: ",flight_number(f.air,"%.2f"),
        flight_number(f.rise,"%.2f"),flight_number(f.up,"%.2f"),hop)
    local tail="; refused: too_late "..flight_count(f.too_late)..", no_modifier "..flight_count(f.no_modifier)
        ..", unbuilt "..flight_count(f.unbuilt)..", same "..flight_count(f.same)..", busy "..flight_count(f.busy)
        ..", unprimed "..flight_count(f.unprimed)..", invalidated "..flight_count(f.invalidated)
        .."; not started "..flight_count(f.not_started).."; mid-turn touch "..flight_count(f.mid_turn)..manual
    local tricks=type(f.tricks)=="table" and f.tricks or {}
    -- In the adapter's bounded flight list, leave room for the actual
    -- second trick and its catch instead of printing seven empty counters.
    if #tricks>=2 and #tricks<=8 and f.too_late==0 and f.no_modifier==0 and f.unbuilt==0
        and f.same==0 and f.busy==0 and f.unprimed==0 and f.invalidated==0 then
        tail="; refused: none; not started "..flight_count(f.not_started).."; mid-turn touch "..flight_count(f.mid_turn)..manual
    end
    -- Slice 2's words take no room from the tricks: with both, a Barspin caught late after an early hop did not fit
    -- in 220 characters and printed as "+1 more". A slice 1 record keeps its 220.
    local limit=FLIGHT_LINE_LIMIT+(early and #" early" or 0)+#back+#manual
    local room=limit-#head-#tail
    local parts,used={},0
    for i,e in ipairs(tricks) do
        local name=type(e)=="table" and type(e.name)=="string" and e.name or "?"
        -- "late": caught, its re-grip not ended when the wheels touched (trick_adapter.lua).
        local outcome=type(e)=="table" and (e.outcome=="caught" or e.outcome=="done" or e.outcome=="cut") and e.outcome
            or type(e)=="table" and e.outcome=="late" and "caught late" or "?"
        local part=name.." at "..flight_number(type(e)=="table" and e.at,"%.2f").." s "..outcome
        local more=i<#tricks and #(", +"..(#tricks-i).." more") or 0
        if used+(#parts>0 and 2 or 0)+#part+more>room then
            parts[#parts+1]="+"..(#tricks-i+1).." more";break
        end
        parts[#parts+1]=part;used+=(#parts>1 and 2 or 0)+#part
    end
    return (head..(#parts>0 and table.concat(parts,", ") or "no trick")..tail):sub(1,limit)
end
-- Round eighteen: a second line beside the flight line, which keeps its text, for the time to touch from the bike's
-- own path. Ride's landing_rays: the flight's air steps by what the landing rays had (a fresh cast, one carried a
-- serial, refused, unread, or skipped where the serial had no room). The adapter's landing_decided: the air steps each
-- source decided the time left on (trick_adapter.lua touch_left), the air steps on which the path estimate came
-- from a hit that is not a floor, a face met falling or near the top of the arc (face: its own count, the source
-- stays what decided; since amendment 3 a face met rising gives nothing and is not counted) and the step of the first
-- path hit.
-- Nil when the record has neither, as a record from a ride without the rays; a side the record lacks reads 0.
local NO_LANDING=table.freeze({})
-- Round nineteen (R1-S2): a third line beside them, for the rider's body through the flight (rider_body.lua
-- RB.body_line): the peak charge crouch, the tuck, the reach's step against the touch's, the absorb, the largest hip
-- move a tick and the full composes. The body is stepped first with the status's cue (once a serial, so the pose
-- step after it does nothing more), so the record the touch closes is there; none without a body, a cue or a record
-- closed on that very step.
local function body_line(cue,pose)
    if not rider_body or type(cue)~="table" then return nil end
    rider_body:step(cue,type(pose)=="table" and pose.trick_roll or nil,type(pose)=="table" and body_feet(pose) or nil)
    local f=rider_body:flight()
    if type(f)~="table" or f.serial~=cue.serial then return nil end
    return RB.body_line(f)
end
local function landing_line(f)
    local rays,decided=f.landing_rays,f.landing_decided
    if type(rays)~="table" and type(decided)~="table" then return nil end
    rays=type(rays)=="table" and rays or NO_LANDING
    decided=type(decided)=="table" and decided or NO_LANDING
    local function n(t,name) return flight_count(t[name]==nil and 0 or t[name]) end
    local first=decided.first_path_step
    return "[BMX] Landing rays: fresh "..n(rays,"fresh")..", carried "..n(rays,"carried")..", refused "..n(rays,"refused")
        ..", unread "..n(rays,"unread")..", skipped "..n(rays,"skipped").."; decided by flat "..n(decided,"flat")
        ..", path "..n(decided,"path")..", bound "..n(decided,"bound")..", wheel "..n(decided,"wheel")
        .."; face "..n(decided,"face").."; first path hit on step "..(first==nil and "-" or flight_count(first))
end
local function log_flight(view,cue,pose)
    local f=type(view)=="table" and rawget(view,"last_flight") or nil
    if type(f)~="table" or rawequal(f,logged_flight) then return end
    logged_flight=f
    if type(R.log)~="function" then return end
    local ok,line=pcall(flight_line,f)
    if ok and type(line)=="string" then pcall(R.log,line) end
    local done,landing=pcall(landing_line,f)
    if done and type(landing)=="string" then pcall(R.log,landing) end
    local fine,body=pcall(body_line,cue,pose)
    if fine and type(body)=="string" then pcall(R.log,body) end
end
local function remember_ride(row)
    if type(row)~="table" or type(row.force_pending)~="boolean" or type(row.unknown)~="boolean"
        or type(row.stop_requested)~="boolean" or not finite(row.submitted) or row.submitted<0 or row.submitted%1~=0
        or not finite(row.acknowledged) or row.acknowledged<0 or row.acknowledged%1~=0 then
        T.ride_unknown=true;return false
    end
    local ok,detached=pcall(copied,row)
    if not ok then T.ride_unknown=true;return false end
    T.ride_status=detached
    if row.unknown then T.ride_unknown=true end
    pcall(log_flight,rawget(row,"air_tricks"),rawget(row,"presentation_body"),rawget(row,"presentation_pose"))
    return true
end
stop_ride=function(why)
    if not ride then return end
    local r=call("ride.stop",ride.stop,ride,why)
    if not r[1] or r.n~=2 or not remember_ride(r[2]) then T.ride_unknown=true end
end
drain_ride=function()
    if not ride then return end
    local r=call("ride.drain",ride.drain,ride)
    if not r[1] or r.n~=2 or not remember_ride(r[2]) then T.ride_unknown=true end
end
-- An owner check runs before and after each contact batch and the submit
-- (B9). A following tick reads the six readiness facts and Source's three
-- lease reads twice. The first time is at its start: the tick's own facts, and
-- Source's step, which reads the lease and capture state after its renewal.
-- Every check that publishes nothing shares those reads: the checks around a
-- contact batch, which only reads the world. The check immediately before the
-- force submit reads all nine afresh (fresh=true), because Contact, the kernel
-- and the packet ran since the tick began, and focus, the menu or the lease can
-- change in that time. The check after the submit shares those fresh reads. A
-- change between the tick's start and the submit is therefore seen at the
-- submit's check, before any force is published. Every Lua-side test, both
-- clock reads and the Follow read still run in every check (S1b in game: the
-- nine reads, six times a tick, were about 0.56 ms of a 3.7 ms tick).
local tick_facts,tick_authorization
local function current_ride_owner(binding,epoch,read,fresh)
    local owner=binding.owner
    if not current(owner.generation) or ride_binding~=binding or not binding.observing
        or not T.active or T.body~=owner.body or T.follow~=owner.follow or T.input_current~=true
        or T.phase~="following" or not same_selected(selected_source_frame,owner.source)
        or not binding.sample or epoch~=binding.sample.epoch then return false end
    local now=clock()
    if not now or not current(owner.generation) then return false end
    -- S1 declared change: the window or lease ending inside a subordinate step is that end, not a guard change.
    if not lease_live(now) then stop_all("ride window or Follow lease ended during subordinate step");return false end
    local f=not fresh and tick_facts or facts();T.facts=f
    -- The latest facts this tick read; later checks that publish nothing use them.
    tick_facts=f
    if not current(owner.generation) or not closed_ready(f,false) then return false end
    -- A post-call owner check (read=false) keeps every Lua-side check but reuses
    -- this tick's receipt, so each guarded SDK call costs one Follow read (B9).
    if read~=false and (not read_follow(true) or not current(owner.generation)) then return false end
    local receipt=T.receipt
    if not receipt or receipt.phase~="following" or receipt.claim_known~=true or receipt.orphaned
        or receipt.terminal or receipt.park_observed then return false end
    -- Source owns this read-only lease/capture check. It does not publish
    -- another model input or native body sample. All earlier guard callbacks
    -- run first; a post-effect failure still retains the accepted sequence.
    -- Afresh it makes the three lease reads; otherwise Source answers from the
    -- rows its step read this tick, with no SDK call, or the latest answer this
    -- tick for the same binding and frame is used.
    local authorization
    local held=tick_authorization
    if not fresh and held and held.binding==binding and held.frame==selected_source_frame then
        authorization=held.result
    else
        authorization=fresh and call("source.authorize",source.authorize,source,selected_source_frame)
            or call("source.authorize_step",source.authorize,source,selected_source_frame,true)
        tick_authorization={binding=binding,frame=selected_source_frame,result=authorization}
    end
    now=clock() -- Include authorization time in the ride window and lease bound.
    -- S1 declared change: every identity and authorization check first; only then the clock, whose
    -- failure is the window or lease ending (a stop with the window text), never a guard change.
    local held=now~=nil and current(owner.generation) and T.body==owner.body and T.follow==owner.follow
        and T.input_current==true and same_selected(selected_source_frame,owner.source)
        and binding.observing and binding.sample and epoch==binding.sample.epoch
        and authorization[1] and authorization.n==2 and authorization[2]==true
    if held and not lease_live(now) then stop_all("ride window or Follow lease ended during subordinate step");return false end
    return held
end
local transport_labels={submit="ride.submit",receipt="ride.receipt",acknowledge="ride.acknowledge"}
local transport_paths={submit="world.physics.submit",receipt="world.physics.receipt",acknowledge="world.physics.acknowledge"}
local function create_ride(frame)
    if not RIDE_COMPOSITION_QUALIFIED or ride or T.ride_construct_attempted then return end
    T.ride_construct_attempted=true
    local source_key={lease_handle=frame.lease_handle,generation=frame.generation,user=frame.sample.user}
    for _,name in ipairs(source_identity_names) do source_key[name]=frame.sample[name] end
    table.freeze(source_key)
    local owner=table.freeze({body=T.body,follow=T.follow,generation=T.generation,
        source=source_key,incarnation=table.freeze({})})
    local binding={owner=owner}
    ride_binding=binding -- Reserve before constructors/callbacks can reenter.
    local api={}
    local function guard(epoch,fresh)
        if binding.inflight or binding.unknown or not current_ride_owner(binding,epoch,nil,fresh) then
            stop_all("current Core Source/Follow/body/epoch force guard refused")
            return false
        end
        return true
    end
    local function after_call(epoch) return current_ride_owner(binding,epoch,false) end
    api.probe_batch=BikeRuntime.probe_batch_adapter(Identity,guard,
        function() return binding.sample.serial end,
        function(epoch,rays,query_options)
            return call("ride.probe_batch",lookup("world.physics.probe_batch"),owner.body,epoch,rays,query_options)
        end,
        after_call,stop_all,ride_models.contact.CATEGORY_WHEEL_LANE_QUALIFIED)
    -- The check before a force publication always reads afresh (B9); a contact
    -- batch's checks share the tick's reads.
    local function submit_guard(epoch) return guard(epoch,true) end
    local transport=BikeRuntime.force_transaction_adapter(Identity,binding,submit_guard,
        function() return binding.sample and binding.sample.serial end,
        function(operation,body,...)
            return call(transport_labels[operation] or "ride."..operation,
                lookup(transport_paths[operation] or "world.physics."..operation),body,...)
        end,
        after_call,stop_all,
        function() T.ride_unknown=true end)
    api.submit=transport.submit;api.receipt=transport.receipt;api.acknowledge=transport.acknowledge
    -- What the SDK's command inbox holds, for Ride to read once (ride_runtime.lua inbox_depth). Only a runtime
    -- with the two-deep inbox has reskate.world.physics.limits; on one without, Ride gets no limits and keeps to
    -- one pending command. It is not among the calls a mount requires.
    local limits=lookup("world.physics.limits")
    if limits then
        api.limits=function()
            local r=call("ride.limits",limits)
            if not r[1] then error("force limits unavailable",0) end
            return table.unpack(r,2,r.n)
        end
    end
    table.freeze(api)
    -- Ride and its models were bound by prepare_backend from staged modules, so
    -- this first following tick resolves no module.
    local built=call("ride.new",function()
        local settings=type(options)=="table" and options.ride_settings
        return RideRuntime.new(api,ride_models,{body_handle=owner.body,incarnation=owner.incarnation,
            input=RideRuntime.controller_input,
            manual_unassisted=type(settings)=="table" and settings.manual_unassisted==true})
    end)
    if built[1] and built.n==2 and type(built[2])=="table" then ride=built[2] end
    if not ride or not remember_ride(status_of(ride)) then
        T.ride_unknown=true;stop_all("subordinate construction or force ledger unavailable");return
    end
    if not current(owner.generation) then stop_ride("cancelled during subordinate construction") end
end
observe_ride=function(frame,sample,now)
    if not RIDE_COMPOSITION_QUALIFIED then return end
    if not ride then create_ride(frame) end
    if not ride or not ride_binding or T.stop_latched then return end
    -- Freeze this exact same-read sample; both Ride and the visual update use
    -- these userdata/vector values. No extra body read or receipt surrogate.
    if type(sample)~="table" or getmetatable(sample)~=nil or typeof(sample.epoch)~="userdata"
        or not Identity.is_nonzero_u64(sample.serial) or type(sample.rotation)~="table" then
        stop_all("same-read body sample unavailable for subordinate");return
    end
    if not table.isfrozen(sample.rotation) then table.freeze(sample.rotation) end
    if not table.isfrozen(sample) then table.freeze(sample) end
    local binding=ride_binding
    binding.sample=sample;binding.observing=true
    local r=call("ride.observe",ride.observe,ride,frame,sample,
        {now_ms=now,focused=T.facts.focused,menu_open=not T.facts.interface_closed or not T.facts.game_menu_closed,loaded=true})
    binding.observing=false;binding.sample=nil
    if not r[1] or r.n~=2 or not remember_ride(r[2]) then
        T.ride_unknown=true;stop_all("subordinate observation outcome unknown")
    elseif r[2].stop_requested then stop_all("subordinate requested stop") end
end

local function handoff_and_follow()
    local generation=T.generation
    T.handoff_attempted=true;T.handoff_unknown=true
    local h=call("spawn.handoff_follow",spawn.handoff_follow,spawn)
    if h[1] and typeof(h[2])=="userdata" then T.body=h[2];T.transferred=true end
    if not h[1] or h.n~=4 or typeof(h[2])~="userdata" or type(h[3])~="table" or h[4]~=nil then
        if h[1] and h.n==4 and h[2]==nil and h[3]==nil and reason(h[4]) then T.handoff_unknown=false end
        stop_all("spawn handoff refused or unknown");return
    end
    T.handoff_unknown=false
    local at=clock();if not at or not current(generation) then stop_all("cancelled during body handoff");return end
    local v=call("spawn.follow_visual",spawn.follow_visual,spawn,h[3],at)
    if not yes(v) or not clock() or not current(generation) then
        stop_all(BikeRuntime.follow_visual_stop("initial follow visual",v));return
    end
    -- A renewable lease starts from the same three-second floor as the fixed one.
    T.lease_renewable=FOLLOW_RENEWAL_QUALIFIED and renewal_available()
    if session_renewable and not T.lease_renewable then stop_all("session Follow renewal unavailable");return end
    T.reserve_attempted=true;T.reserve_unknown=true;T.reserve_at=T.now
    -- The single lease source starts here, from the clock read before reserve.
    T.lease_until=BikeRuntime.lease_seed(T.reserve_at);T.lease_renewals="0"
    -- The policy pair CE2 ran in game. callback_entry needs explicit owned_body cleanup;
    -- it changes no lease, quota, permission or receipt shape (contrib/plugin-body-follow.md).
    local attachment={offset_from_com=M1_PROVISIONAL_FOLLOW_OFFSET
            -- S1 declared change: R2 cannot lead Follow per tick, so P leads by a fixed 0.035 m along +Z,
            -- the measured two-tick lag (33 ms) at 1.06 m/s; within 5 cm of P from 0 to 2.57 m/s.
            and vector.create(-G.com[1],.95-G.com[2],-.065-G.com[3])
            or vector.create(-G.com[1],-G.com[2],-G.com[3]),root_in_body={0,0,0,1},cleanup="owned_body",motion_policy="callback_entry"}
    if T.lease_renewable then attachment.lifetime=session_renewable and "session_renewable" or "renewable" end
    -- Retain requested geometry only, not a native target or authority proof.
    T.follow_offset_from_com=table.freeze({attachment.offset_from_com.x,attachment.offset_from_com.y,attachment.offset_from_com.z})
    local reserved=call("follow.reserve",lookup("world.physics.reserve_follow"),T.body,attachment)
    -- Adopt any returned userdata BEFORE inspecting why or cancellation.
    if reserved[1] and typeof(reserved[2])=="userdata" then T.follow=reserved[2];T.reserve_unknown=false end
    local after=clock()
    if not T.follow then
        -- Protocol strings can hide a backend reservation whose handle was lost.
        if reserved[1] and reserved.n==3 and reserved[2]==nil and type(reserved[3])=="string"
            and reserved[3]~="none" and reasons[reserved[3]]==true then T.reserve_unknown=false;T.reserve_refused=true end
        stop_all("follow reserve refused or unknown");release_once();return
    end
    if not after or not current(generation) or not T.lease_until or after>=T.lease_until then stop_all("reserve callback cancelled or exceeded native lease");return end
    if reserved.n~=3 or reserved[3]~=nil then
        -- A refused reservation can still return the handle needed for cleanup.
        local why=reserved.n==3 and type(reserved[3])=="string" and reserved[3]~="none" and reasons[reserved[3]]==true
            and ("follow reserve refused: "..reserved[3].."; cleanup still required")
            or "partial or malformed follow reserve; never publish"
        stop_all(why);return
    end
    read_follow(true)
    if not current(generation) or not T.receipt or T.receipt.phase~="reserved" then stop_all("reservation receipt did not qualify publication");return end
    after=clock()
    if not after or not current(generation) or after>=T.lease_until then stop_all("reservation lease elapsed before publish");return end
    T.publish_attempted=true;T.publish_at=after
    local published=call("follow.publish",lookup("world.physics.publish_follow"),T.follow)
    if published[1] and published[2]==true then T.published_seen=true end
    after=clock()
    if not yes(published) or not after or not current(generation) or not lease_live(after) then stop_all("publish refused, cancelled or bounded interval elapsed");return end
    T.phase="following";T.detail="Published one zero-force attachment; sampled alignment is not claimed."
    persist(true)
end

local function cleanup_tick()
    -- A separately requested stock transaction cannot reopen completed bike
    -- history or inherit the old qualification cleanup deadline.
    if T.bike_cleanup_complete then return end
    local previous=T.phase
    follow_stop_once()
    -- Follow cancellation/park is immediate. It never fabricates force ACK;
    -- cleanup capabilities retain the original body after Follow clears T.body.
    drain_ride()
    -- Cleanup has its full watchdog from the stop; Source arm is only the
    -- fallback when no clock had been read when the stop latched.
    local start=T.stop_at or T.effect_at
    if not T.cleanup_expired and T.now and start and T.now-start>=CLEANUP_WATCHDOG_MS then
        T.cleanup_expired=true;T.detail="Cleanup is past its watchdog; still watching what the SDK has left to finish."
    end
    read_follow(false)
    -- The SDK's ACK is a Try-lock, so a refusal means not this tick. Asking again changes nothing it has not finished.
    if T.terminal and T.follow and not T.acknowledged and not T.unloaded and not T.storage_fault
        and (not T.follow_read_at or not T.now or T.now-T.follow_read_at>=FOLLOW_POLL_MS) then
        T.follow_read_at=T.now;acknowledge_terminal()
    end
    release_once()
    stop_spawn_when_allowed(T.stop_reason)
    flush_removals()
    local b=status_of(spawn)
    local body_clear=not spawn and not T.spawn_requested
        or not T.transferred and b and not b.cleanup_unknown and not b.creation_unknown and not b.body
        or T.completed_ack or T.release_accepted
    local follow_clear=not T.follow and not T.reserve_unknown and not T.handoff_unknown
    local removals_clear=not b or not b.visual_remove_requested or visuals_accepted()
    local e=status_of(equipment)
    local equipment_clean=e and not e.retained and (e.phase=="idle" or e.phase=="done")
    if force_clear() and source_clear() and body_clear and follow_clear and removals_clear and equipment_clean
        and not unknown_duty() then
        T.active=false;T.gear_requested=false;T.bike_cleanup_complete=true;T.phase="done"
        T.detail=T.completed_ack and "Completed + ACK; input drained. Stock return requires a separate explicit request."
            or "No published bike authority remains; stock switching is a separate explicit request."
    elseif T.cleanup_expired or unknown_duty() then
        T.phase="retained_unknown"
    end
    if T.phase~=previous then persist(true) end
end
local function valid_slot(slot)
    return finite(slot) and slot>=0 and slot<=3 and slot%1==0
end
local function marker_clear()
    if T.ledger_owned then return true end
    if T.reload_blocked or T.marker_unknown then return false end
    local old=call("storage.get",lookup("storage.get"),KEY)
    if not old[1] or old.n~=2 then
        T.marker_unknown=true;T.phase="blocked";T.detail="Bike marker unreadable; no adoption, rearm or stock pulse."
        return false
    end
    if old[2]~=nil then
        T.reload_blocked=true;T.phase="blocked";T.detail="Prior bike marker retained; no handle adoption, rearm or stock pulse."
        return false
    end
    return true
end
local function begin_equipment(slot,purpose,initial)
    T.gear_purpose=purpose;T.gear_initial=initial;T.gear_expected=initial==100 and 504 or 100
    T.gear_requested=true;T.gear_cancelled=false;T.late_gear_cancel=false;T.gear_arming=true
    local version=T.cancel_version
    local r=call("equipment.request",equipment.request,equipment,slot,T.gear_admission_at)
    T.gear_arming=false
    if not yes(r) or T.cancel_version~=version or T.unloaded or T.gear_cancelled then
        local known_false=r[1] and r.n==3 and r[2]==false and reason(r[3])
        if not known_false or not equipment_clear() then T.gear_unknown=true
        else T.gear_requested=false end
        if purpose=="mount" or T.gear_unknown then stop_all("stock request refused, cancelled or unknown") end
        return false,"Stock request refused, cancelled or unresolved"
    end
    T.phase=purpose=="mount" and "equipment_acquiring" or "stock_switching"
    T.detail=purpose=="mount" and "Board100 to feet504 acquisition; capture waits for matching report ACK and stable target."
        or "Explicit stock toggle armed; close menus and keep the selected controller neutral."
    return true
end
local function equipment_tick()
    if not T.gear_requested or T.gear_cancelled then return end
    local version=T.cancel_version
    local r=call("equipment.update",equipment.update,equipment)
    local e=status_of(equipment)
    if not r[1] or r.n~=2 or type(r[2])~="table" or not e then
        T.gear_unknown=true;stop_all("equipment update unavailable or malformed");return
    end
    if T.cancel_version~=version or T.gear_cancelled or T.unloaded then
        stop_all("equipment callback cancelled");return
    end
    -- Mid-transaction "unresolved" is the model working through a boundary with the pulse handle still held: it goes
    -- on to cancel, read the receipt and acknowledge. Only a transaction that has finished that way is stuck.
    if e.outcome=="unresolved" and (e.phase=="done" or e.phase=="idle") then
        T.gear_unknown=true;stop_all("equipment report cleanup is unresolved");return
    end
    if not e.retained and (e.phase=="done" or e.phase=="idle") then
        if T.gear_purpose=="mount" then
            if e.initial_state~=100 or e.expected_state~=504 or not e.qualified_transition
                or not e.acknowledged or e.unloaded then
                stop_all("board-to-feet transition did not qualify with cleared ACK duty");return
            end
            T.gear_requested=false;T.phase="armed"
            T.detail="Feet504 acquisition complete; waiting for closed-menu neutral source qualification."
            T.ready_since=nil;T.ready_ticks=0;T.ready_last=nil
            persist(true)
        else
            T.gear_requested=false;T.phase=T.used and "done" or "idle"
            T.detail=e.current_transition==true and "Stock target observed; consumption remains unobserved."
                or "Stock request ended without a qualified target; no automatic retry."
        end
    end
end
function object:prepare_backend()
    if T.session_retired then return false end
    if source or spawn then return source~=nil and spawn~=nil end
    if T.unloaded or T.stop_latched or not qualification_only then return false end
    -- Dependencies were staged individually. These require calls are cache hits.
    local Source=require("./lease_source")
    local BikeSpawn=require("./bike_spawn")
    Identity=require("./lease_identity")
    G=require("./bike_geometry")
    -- The facade stages Ride, Contact and every module they require before this
    -- call. Binding them here keeps require off the first following tick, where
    -- create_ride runs. Neither module calls reskate.* when it loads.
    local Ride=require("./ride_runtime")
    local Contact=require("./contact_runtime")
    local ForceStage=require("./force_stage")
    -- S2 declared change: the facade staged bones and mounted_pose; the Poser calls nothing when made.
    MP=require("./mounted_pose");poser=MP.new(pose_api)
    -- Round nineteen: the rider's body. Required here under pcall, not staged by the facade, as board_drop is below:
    -- staged, it took a startup tick of its own and every ride started one tick later (y_button_tests counted it). A
    -- rider_body.lua that does not load leaves rider_body nil, so the rider is today's. The Body calls nothing.
    do
        local loaded,mod,made=pcall(function() local m=require("./rider_body");return m,m.new() end)
        if loaded and type(made)=="table" then RB,rider_body=mod,made else RB,rider_body=nil,nil end
    end
    if session_renewable and type(options.ride_settings)=="table" and options.ride_settings.chase_camera==true
        and type(R.camera)=="table" and type(R.camera.look)=="function" and type(R.camera.held)=="function"
        and type(R.camera.release)=="function" then
        local ok,view=pcall(function() return require("./ride_camera").new(R) end)
        if ok then ride_camera=view
        elseif type(R.log)=="function" then pcall(R.log,"[BMX] Follow camera unavailable "..short(view)) end
    end
    TrickVisual=require("./bike_visual")
    -- S2c declared change: the board drop. Required here under pcall, not staged by the facade: its first
    -- require compiles it in this startup tick (the startup keeps S2b's ticks), and a board_drop.lua that does
    -- not load leaves the ride without the drop (board stays nil; Core's board status says why) rather than
    -- ending the startup. The Dropper calls nothing when made.
    do
        local loaded,mod,made=pcall(function() local m=require("./board_drop");return m,m.new(board_api,{presentation="hide"}) end)
        if loaded and type(made)=="table" then BD,board=mod,made
        else
            T.board_issue=short("board_drop.lua did not load; the board stays in his hand: "..tostring(mod))
            T.board_status=freeze_tree({state="unavailable",presentation="hide",issue=T.board_issue,toss_calls=0,hide_calls=0,clear_calls=0,bones_calls=0})
        end
    end
    if type(Ride)~="table" or type(Ride.new)~="function" or type(Contact)~="table"
        or type(Contact.decode)~="function" or type(ForceStage)~="table" or type(ForceStage.new)~="function" then return false end
    RideRuntime=Ride;ride_models=table.freeze({contact=Contact,force=ForceStage.new()})
    T.ride_modules_bound=true;T.ride_trick_adapter=ride_models.tricks~=nil
    source=Source.new(input_proxy,{setup_ms=15000,capture_ms=4000,cleanup_ms=4000})
    T.source_instances=(T.source_instances or 0)+1
    if BikeSpawn.floor_spawn_qualified()==true and lookup("world.raycast") then
        -- Keep the default proxy unchanged. The private floor query shares
        -- Core's call ledger and cancellation boundary, with one attempt only.
        local floor_query_count=0
        spawn_api.world.raycast=function(...)
            local limit=T.spawn_grade and ((T.spawn_grade.surface=="wheel_support_v2"
                or T.spawn_grade.surface=="long_platform_support_v3") and 7 or 3) or 1
            if T.stop_latched or T.unloaded or floor_query_count>=limit then
                error("spawn floor ray cancelled or already consumed",0)
            end
            floor_query_count+=1
            local generation=T.generation
            local r=call("spawn.world.raycast",lookup("world.raycast"),...)
            if not current(generation) then error("spawn floor ray cancelled during callback",0) end
            if not r[1] then error("spawn floor ray callback failed",0) end
            return table.unpack(r,2,r.n)
        end
    end
    -- The SDK's limits, for Spawn to read once a create whether the runtime offers the "camera" collision preset
    -- (bike_spawn.lua camera_preset). As for Ride, only a runtime that has reskate.world.physics.limits gives Spawn
    -- one, it is not among the calls a mount requires, and a call that raises raises to Spawn, which then asks for
    -- no preset.
    local limits=lookup("world.physics.limits")
    if limits then
        spawn_api.world.physics.limits=function()
            local r=call("spawn.body.limits",limits)
            if not r[1] then error("body limits unavailable",0) end
            return table.unpack(r,2,r.n)
        end
    end
    spawn_api.time={now=function() return T.now end} -- Existing guarded clock cache; no new SDK call.
    create_refusal=BikeSpawn.create_refusal
    spawn=BikeSpawn.new(spawn_api,{session_renewable=session_renewable,parked_bike=parked_bike,tick_cost=tick_cost})
    T.spawn_instances=(T.spawn_instances or 0)+1
    return true
end
function object:status()
    -- All three dependency status methods are local cached reads. Detached
    -- copying strips private epochs/handles and refuses opaque nested values.
    local ok,result=pcall(snapshot)
    if ok then return result end
    return {phase="retained_unknown",detail="Diagnostic copy refused; preserve SDK cleanup duty.",
        mount_enabled=false,qualification_only=qualification_only,bike_authority=true,
        cleanup_pending=true,cleanup_unknown=true,stock_toggle_blocked=true,used=T.used==true,
        unloaded=T.unloaded==true,equipment={phase="unknown",retained=true},storage_key=KEY}
end
function object:request_mount(slot,admitted,grade)
    if not valid_slot(slot) then return false,"Choose an XInput slot from0 to3" end
    -- This branch precedes clock, storage, facts and all other API calls.
    if not qualification_only then return false,"Native bike lifecycle qualification unavailable" end
    if T.busy then
        if T.intent_inflight or T.active or T.gear_requested then stop_all("reentrant mount request") end
        return false,"Bike lifecycle operation already in progress"
    end
    if (T.used and admitted~=T) or mount_attempt_used or T.session_retired or (vm_attempt_used and not (session and session.index>=2)) or T.unloaded or stock_blocked() then return false,session and "Consumed attempt, busy or retained duty prevents admission" or "One attempt per VM; busy or retained duty prevents rearm" end
    mount_attempt_used=true;T.busy=true;T.intent_inflight=true;T.used=true;vm_attempt_used=true;T.slot=slot
    local generation=T.generation
    local clear=marker_clear()
    if clear and current(generation) then
        T.ledger_owned=true;T.phase="armed";T.detail="One explicit zero-force qualification intent; no native acquisition yet."
        clear=persist(true) and current(generation)
    end
    local ok,missing=available()
    local now=clear and ok and clock() or nil
    local observed=now and facts() or nil
    if now then now=clock() end
    local accepted=false
    if not clear or not current(generation) then
        if not T.reload_blocked and not T.marker_unknown then stop_all("mount cancelled before acquisition") end
    elseif not ok then stop_all("Required API unavailable: "..short(missing))
    elseif not now or not base_ready(observed,true) or not observed.grounded
        or admitted==T and not Admission.matches(T.admitted_facts,observed) then
        stop_all("Grounded upright board100 or on-foot504 and focused gameplay required")
    else
        T.arm_at=T.arm_at or now;T.level=observed.level;T.wipeouts=observed.wipeouts
        T.initial_facts=observed;T.facts=observed;T.active=true
        if grade~=nil then
            local ok,accepted,why=pcall(function()
                if not session_renewable or not spawn or type(spawn.set_playable_grade)~="function" then
                    return false,"Closed playable aligned Spawn unavailable"
                end
                return spawn:set_playable_grade(grade)
            end)
            if not ok or accepted~=true then stop_all("playable grade refused: "..short(why or accepted))
            else T.spawn_grade=grade end
        end
        if current(generation) and persist(true) and current(generation) then
            if observed.state==100 then accepted=begin_equipment(slot,"mount",100)
            else T.phase="armed";T.detail="Armed once; close both menus and rest the selected controller: sticks centred, triggers and buttons released.";accepted=true end
        end
    end
    T.intent_inflight=false;T.busy=false
    if not accepted then return false,short(T.detail) end
    return true
end
-- Return captures a NEW current owned-body sample before stop can park it.
-- The old spawn measurement supplies root-height calibration only, never XY.
local function capture_return_position()
    local version,body=T.generation,T.body
    if not qualification_only or not session_renewable or not G or not Identity or not body or not T.follow
        or T.phase~="following" or T.stop_latched or T.unloaded or not T.published_seen
        or not lookup("skater.teleport") then return nil,"Live permissioned Return capture unavailable" end
    local at=clock()
    local f=at and facts() or nil
    if not at or not current(version) or not lease_live(at) or not closed_ready(f,false) then
        return nil,"Current Return context or Follow lease unavailable"
    end
    local authorized=source and selected_source_frame and call("return.source.authorize",source.authorize,source,selected_source_frame)
    if not authorized or not yes(authorized) or not current(version) then return nil,"Current selected Source authorization unavailable" end
    local measured=call("return.body.read",lookup("world.physics.read"),body)
    local now=clock()
    if not now or now-at>100 or not current(version) or T.body~=body or not lease_live(now)
        or not measured[1] or measured.n~=2 or type(measured[2])~="table" then
        return nil,"Fresh live Return body read unavailable"
    end
    local sample=measured[2]
    local function v3(v) return typeof(v)=="vector" and finite(v.x) and finite(v.y) and finite(v.z)
        and math.abs(v.x)<=99900 and math.abs(v.y)<=99900 and math.abs(v.z)<=99900 end
    if typeof(sample.epoch)~="userdata" or not Identity.is_nonzero_u64(sample.serial) or not v3(sample.position)
        or not finite(sample.time) or sample.time<0 or not finite(sample.seconds) or math.abs(sample.seconds-1/60)>1e-7
        or type(sample.rotation)~="table" then return nil,"Malformed current Return measurement" end
    local norm=0
    for i=1,4 do if not finite(sample.rotation[i]) then return nil,"Malformed Return rotation" end;norm+=sample.rotation[i]^2 end
    if math.abs(norm-1)>.001 then return nil,"Unqualified Return rotation" end
    local offset=T.follow_offset_from_com
    local M=require("./force_math") -- already in the mounted module graph
    if not M.vec(offset,10) or not spawn or type(spawn.actor_floor_clearance)~="function" then
        return nil,"Measured actor root height or requested attachment unavailable"
    end
    local height=call("spawn.actor_floor_clearance",spawn.actor_floor_clearance,spawn)
    if not current(version) or not height[1] or height.n~=2 or not finite(height[2]) or height[2]<0 or height[2]>2 then
        return nil,"Measured spawn actor-root clearance unavailable"
    end
    local point=M.add({sample.position.x,sample.position.y,sample.position.z},M.turn(sample.rotation,offset))
    local forward=M.turn(sample.rotation,{0,0,1})
    if not M.vec(point,99900) or forward[1]^2+forward[3]^2<1e-9 then return nil,"Return root basis unavailable" end
    local from=vector.create(point[1],point[2]+.5,point[3])
    local to=vector.create(point[1],point[2]-3,point[3])
    local plan={{from=from,to=to}}
    local lateral=M.mul(M.turn(sample.rotation,{1,0,0}),.6)
    for _,anchor in ipairs({{0,.89,-.305},{0,1.085,-.225},{0,1.40,.135}}) do
        local center=M.add({sample.position.x,sample.position.y,sample.position.z},M.turn(sample.rotation,M.sub(anchor,G.com)))
        local a,b=M.sub(center,lateral),M.add(center,lateral)
        plan[#plan+1]={from=vector.create(a[1],a[2],a[3]),to=vector.create(b[1],b[2],b[3])}
    end
    -- The same qualified camera/contact/category lane and three authored
    -- rider crossings as Ride; never call this universal static/actor proof.
    if not ride_models or not ride_models.contact or ride_models.contact.CATEGORY_WHEEL_LANE_QUALIFIED~=true then
        return nil,"Return qualified ray-support lane unavailable"
    end
    local hit=call("return.floor.batch",lookup("world.physics.probe_batch"),body,sample.epoch,plan,
        {require_contact=true,query_preset="camera",require_named_actor_categories_absent=true})
    now=clock()
    if not now or now-at>100 or not current(version) or T.body~=body or not lease_live(now) then
        return nil,"Return measurement cancelled, stale or expired"
    end
    local batch=hit[2]
    if not hit[1] or hit.n~=2 or type(batch)~="table" or batch.status~="available" or batch.epoch~=sample.epoch
        or batch.budget_exhausted~=false or batch.owned_bodies_excluded~=true or batch.local_actor_excluded~=false
        or batch.requested_query_preset~="camera" or batch.named_actor_categories_absent~=true
        or not finite(batch.native_casts) or batch.native_casts%1~=0 or batch.native_casts<4 or batch.native_casts>8
        or type(batch.rays)~="table" or #batch.rays~=4 then return nil,"Return support batch or exclusions unavailable" end
    for i=2,4 do if type(batch.rays[i])~="table" or batch.rays[i].status~="clear" then return nil,"Return rider crossing not clear" end end
    local row=batch.rays[1]
    if type(row)~="table" or row.status~="hit" or row.normal_available~=true or row.surface_velocity_available~=true
        or row.motion~="measured" or not v3(row.position) or not v3(row.normal) or not v3(row.surface_velocity)
        or not finite(row.fraction) or row.fraction<0 or row.fraction>1 then return nil,"Return measured support unavailable" end
    local ground=row.position
    local normal={row.normal.x,row.normal.y,row.normal.z}
    local velocity={row.surface_velocity.x,row.surface_velocity.y,row.surface_velocity.z}
    -- Existing stationary-floor predicates, not a new collision/filter claim.
    if math.abs(M.length(normal)-1)>.001 or normal[2]<.95 or M.length(velocity)>.0001
        or math.abs(ground.x-point[1])>.025 or math.abs(ground.z-point[3])>.025
        or math.abs(ground.y-(from.y+(to.y-from.y)*row.fraction))>.025
        or ground.y<to.y or ground.y>from.y or point[2]-ground.y>2 or ground.y-point[2]>.02 then
        return nil,"Return support outside unchanged measured floor bounds"
    end
    authorized=call("return.source.authorize",source.authorize,source,selected_source_frame)
    now=clock()
    if not yes(authorized) or not now or now-at>100 or not current(version) or T.body~=body or not lease_live(now) then
        return nil,"Return Source changed during measured support query"
    end
    if ground.y+height[2]>99900 or ground.y+height[2]<-99900 then return nil,"Return root outside bounds" end
    return {schema="measured_return_position_v1",source_serial=sample.serial,source_time=sample.time,captured_ms=now,
        ground=table.freeze({ground.x,ground.y,ground.z}),actor_floor_clearance_m=height[2],
        heading=math.atan2(forward[1],forward[3]),level=T.level,wipeouts=T.wipeouts,
        normal=table.freeze(normal),surface_velocity=table.freeze(velocity),
        source="fresh_live_owned_body_qualified_ray_support_measured_spawn_root_clearance",
        support_scope="qualified_camera_named_categories_owned_exclusions_rider_crossings; universal_static_actor_exclusion_unknown"}
end
function object:request_return()
    if T.session_retired or T.unloaded then return false,"Runtime retired or unloaded" end
    -- A previously stopped fall has no live body to recapture. Keep its existing
    -- cleanup/stock recovery path separate; no position continuity is claimed.
    if T.stop_latched then return self:request_stop("explicit return to skateboard") end
    if T.busy or T.return_capture_attempted then return false,"Return capture already attempted or busy" end
    T.return_capture_attempted=true;T.busy=true;T.intent_inflight=true
    local result=table.pack(pcall(capture_return_position))
    local plan=result[1] and result[2] or nil
    T.return_capture_issue=not plan and short(result[1] and result[3] or "Return capture raised") or nil
    stop_all("explicit return to skateboard") -- always stop; failure never keeps riding
    if plan and finite(T.stop_at) then
        plan.stop_ms=T.stop_at;plan.expires_ms=T.stop_at+CLEANUP_WATCHDOG_MS
        T.return_position_plan=table.freeze(plan)
    end
    T.intent_inflight=false;T.busy=false
    if T.ledger_owned then persist(true) end
    if not T.return_position_plan then return false,T.return_capture_issue or "Return capture unavailable" end
    return true,T.return_position_plan
end
function object:request_stop(why)
    if T.session_retired or T.unloaded then return false,"Runtime is retired or unloaded; SDK retains cleanup" end
    if not T.used and not T.gear_requested and not T.intent_inflight then return true end
    stop_all(reason(why) and why or "explicit Stop")
    if T.ledger_owned then persist(true) end
    return true
end
function object:request_stock_toggle(slot,admitted)
    if T.session_retired then return false,"Retired session" end
    if not valid_slot(slot) then return false,"Choose an XInput slot from0 to3" end
    if stock_blocked() then
        if T.busy and (T.intent_inflight or T.active or T.gear_requested) then stop_all("reentrant stock request") end
        return false,"Bike, input, equipment or retained reload cleanup blocks stock switching"
    end
    -- Latch before marker/facts callbacks, before EquipmentRuntime sets pending.
    T.busy=true;T.intent_inflight=true
    local version=T.cancel_version
    local clear=marker_clear()
    local observed=clear and facts() or nil
    local accepted=false
    if clear and T.cancel_version==version and not T.unloaded and not T.storage_fault and not T.clock_unknown
        and base_ready(observed,true) and observed.grounded
        and (admitted~=T or Admission.matches(T.admitted_facts,observed)) then
        accepted=begin_equipment(slot,"stock",observed.state)
    elseif clear then T.detail="Stock request refused by fresh readiness or cancelled intent." end
    T.intent_inflight=false;T.busy=false
    if not accepted then
        -- A refused or cancelled request is terminal. The next quiescent tick
        -- saves it, after a deferred startup caller has restored its phase.
        T.persist_dirty=true
        return false,short(T.detail)
    end
    return true
end
local function tick(dt)
    -- Core's per-tick Follow counters reset with each Core step, which is not
    -- an SDK tick credential: the SDK's own quota stays authoritative.
    T.follow_reads_tick=0;T.lease_reads_tick=0;T.renewals_tick=0
    selected_source_frame=nil;tick_facts=nil;tick_authorization=nil
    if T.session_retired or T.unloaded or T.phase=="blocked" then return end
    if not T.used and not T.gear_requested or T.phase=="done" and not T.gear_requested then
        -- No tick-end save runs from here, so a throttled snapshot would
        -- otherwise remain the cached ledger for the rest of this VM.
        if T.persist_dirty then persist(true) end
        return
    end
    -- The tick that completes or cancels a stock request leaves the next tick
    -- on the quiescent return above, so that terminal record is saved now.
    local stock_open=T.gear_purpose=="stock" and T.gear_requested==true and not T.gear_cancelled
    local published_now=false
    local now=clock()
    if not finite(dt) or dt<=0 or dt>MAX_TICK_MS or now and T.last_step_at and now<=T.last_step_at then
        stop_all("invalid, stalled or reversed wall tick")
    end
    if now then T.last_step_at=now end
    if T.gear_requested and not T.gear_cancelled then equipment_tick() end
    if T.active and now and not T.stop_latched then
        local f=facts();T.facts=f;tick_facts=f
        if not base_ready(f,T.gear_requested and T.gear_purpose=="mount") then
            -- The facts that failed stay in status().readiness, frozen at this stop, and Entry logs them.
            stop_all(knocked_down(f) and "rider was knocked down" or "fresh sampled upright/focus/context/fall readiness lost")
        elseif T.gear_requested then
            -- Equipment owns its report transaction. No selected source yet.
        elseif not T.source_armed then
            if now-T.arm_at>=60000 then stop_all("mount intent expired before acquisition")
            else
                local ready=closed_ready(f,true)
                local level=f.vertical~=nil and math.abs(f.vertical)<=ARM_LEVEL_MPS
                local nonlevel=ready and f.vertical~=nil and not level
                if nonlevel or ready and T.ready_level_wait_ms then T.ready_level_wait_ms=(T.ready_level_wait_ms or 0)+dt end
                if ready and (not nonlevel or T.ready_level_wait_ms>=ARM_LEVEL_WAIT_MS) then
                    local unread=f.vertical==nil or nonlevel
                    if not T.ready_since then T.ready_since=now;T.ready_last=now;T.ready_ticks=0;T.ready_unread=unread
                    elseif now>T.ready_last then T.ready_ticks+=1;T.ready_last=now;T.ready_unread=T.ready_unread or unread end
                    if now-T.ready_since>=(T.ready_unread and ARM_UNREAD_MS or ARM_READY_MS) and T.ready_ticks>=10 then
                        T.source_armed=true;T.effect_at=now
                        local generation=T.generation
                        local r=call("source.arm",source.arm,source,T.slot,now)
                        if not yes(r) or not current(generation) then stop_all("source Arm refused, cancelled or unknown")
                        else T.phase="capturing" end
                    end
                else T.ready_since=nil;T.ready_ticks=0;T.ready_last=nil end
            end
        elseif not closed_ready(f,T.phase~="following") then stop_all(T.phase=="following" and "ride menu/input gate lost"
            or "fresh menu/input/grounded acquisition gate lost") end
        -- S2 declared change: the 60 s window needs the effect watchdog past it (65 s from source Arm).
        if T.effect_at and now-T.effect_at>=65000 and not session_following() then stop_all("total effect watchdog expired") end
    end
    if T.source_armed and not source_clean() then
        local generation=T.generation
        local allow=not T.stop_latched and closed_ready(T.facts,T.phase~="following")
        T.source_inflight=true;T.input_current=false
        local frame=call("source.step",source.step,source,T.now or 0,{allow_acquire=allow,allow_drive=allow,
            allow_cleanup_reconcile=source_cleanup_open(T.now)})
        T.source_inflight=false
        if T.stop_needs_cleanup then stop_all(T.stop_reason) end
        if frame[1] and frame.n==2 and type(frame[2])=="table" then
            T.source_record=source_record(frame[2])
            if not T.stop_latched and T.input_seen and frame[2].input_ok~=true then stop_all("current selected-stream input permission lost") end
            if not T.stop_latched and (frame[2].cleanup_pending or frame[2].cleanup_unknown
                or frame[2].phase=="complete" or frame[2].phase=="stopping" or frame[2].phase=="draining") then
                stop_all("source stopped or retained cleanup duty")
            end
            if current(generation) and frame[2].input_ok then
                T.input_seen=true;T.input_current=true
                selected_source_frame=frame[2] -- Exact private Source output, never source_record DTO.
                local riding=RIDE_COMPOSITION_QUALIFIED and T.phase=="following" and T.published_seen==true
                if not BikeRuntime.selected_pad_admitted(frame[2],T.slot,riding) then
                    stop_all(riding and "selected riding pad unavailable or malformed" or "selected pad left neutral")
                elseif not T.spawn_requested then
                    T.spawn_requested=true
                    local r=call("spawn.request",spawn.request,spawn)
                    if not yes(r) or not current(generation) then stop_all("one spawn request refused, cancelled or unknown")
                    else T.phase="spawning" end
                end
            end
        else stop_all("source step exception or malformed frame") end
    end
    if not T.stop_latched and T.input_current and T.spawn_requested and not T.handoff_attempted then
        local generation=T.generation
        call("spawn.update",spawn.update,spawn,dt)
        local b=status_of(spawn)
        if not current(generation) then stop_all("cancelled during spawn callback")
        elseif not b or b.cleanup_unknown or b.phase=="closed" or b.phase=="cleanup_unknown" or b.phase=="clock_prepared" then
            -- Spawn's own reason goes with it: the user's session of 2026-11-16 (22:20:32.507) logged only this
            -- prefix, and which of Spawn's stops it was could not be read.
            stop_all("spawn stopped; no retry: "..short(b and b.detail or "status unavailable"))
        elseif b.phase=="spawned" then handoff_and_follow();published_now=true end
    end
    -- The publish tick has already read the reservation receipt; its first
    -- following read, lease report and body read come on the next tick (B9).
    if T.phase=="following" and not T.stop_latched and T.input_current and not published_now then
        now=clock()
        if not lease_live(now) then stop_all("ride window or Follow lease ended")
        else
            local generation=T.generation
            if not read_follow(true) and current(generation) then stop_all("bounded follow receipt unavailable before body read") end
            if current(generation) then read_lease() end
            if current(generation) then
                now=clock()
                if not lease_live(now) then stop_all("ride window or Follow lease ended during receipt or lease read")
                elseif current(generation) then
                    local measured_body=T.body
                    local r=call("body.read",lookup("world.physics.read"),measured_body)
                    now=clock()
                    local observed_ms=now -- The body read bookend, never a later log/pose timestamp.
                    if not lease_live(now) then stop_all("ride window or Follow lease ended during body read")
                    elseif not r[1] or r.n~=2 or type(r[2])~="table" then stop_all("following body observation unavailable")
                    elseif RIDE_COMPOSITION_QUALIFIED and T.body~=measured_body then
                        stop_all("body owner changed during same-read subordinate observation")
                    elseif current(generation) and renew_follow_once(r[2],generation) then
                        now=T.now -- The renewal's own clock reads, if it made any.
                        observe_ride(selected_source_frame,r[2],now)
                        -- The same read, drawn in the pose of Ride's step on it (or its last accepted one).
                        local pose=BikeRuntime.follow_pose(ride and T.ride_status)
                        local v=current(generation) and call("spawn.follow_visual",spawn.follow_visual,spawn,r[2],now,pose) or {false,n=1}
                        now=clock()
                        if not yes(v) or not now or not current(generation) then
                            stop_all(BikeRuntime.follow_visual_stop("follow visual",v))
                        elseif not lease_live(now) then stop_all("ride window or Follow lease ended during visual update")
                        -- S2 declared change: the rider posed on the bike just drawn, in the same pose.
                        elseif poser then pose_tick(r[2],pose,now,BikeRuntime.follow_body(ride and T.ride_status)) end
                        -- With the camera collision preset the bike stops at traffic too (a parked sedan, trial t37),
                        -- but the rider's own collision can still catch on what the bike does not collide with, and
                        -- where limits does not list the preset the bike rolls through cars the rider stops at (t29;
                        -- a runtime that does not know world.physics.collide refuses the manifest). A rider left
                        -- behind has come off: the same stop as a fall, so the ride recovers.
                        if current(generation) then
                            local a=call("skater.get",lookup("skater.get"))
                            local at=a[1] and type(a[2])=="table" and a[2].position or nil
                            local body=r[2].position
                            if typeof(at)=="vector" and typeof(body)=="vector" and vector.magnitude(at-body)>RIDER_OFF_METRES then
                                T.rider_off_steps=(T.rider_off_steps or 0)+1
                                if T.rider_off_steps>=RIDER_OFF_STEPS then stop_all("rider came off the bike") end
                            else T.rider_off_steps=0 end
                        end
                        if ride_camera and current(generation) then
                            local view=ride_camera
                            local ok,why=pcall(view.step,view,measured_body,r[2],
                                BikeRuntime.follow_body(ride and T.ride_status),now,
                                function() return current(generation) and T.body==measured_body end,
                                pose and pose.rider_standing)
                            if not ok and ride_camera==view then
                                ride_camera=nil
                                pcall(view.stop,view,"unavailable "..short(why))
                            end
                        end
                        if mounted_evidence and current(generation) then pcall(emit_mounted_evidence,r[2],observed_ms) end
                    end
                end
            end
        end
    end
    if T.stop_latched and not T.bike_cleanup_complete then cleanup_tick() end
    persist(stock_open and (not T.gear_requested or T.gear_cancelled==true))
end
function object:step(dt_ms)
    if T.busy then
        if T.intent_inflight or T.active or T.gear_requested then stop_all("reentrant lifecycle step") end
        return self:status()
    end
    T.busy=true
    local ok=pcall(tick,dt_ms)
    if not ok then
        T.source_inflight=false
        stop_all("lifecycle exception; no retry")
        persist(true)
    end
    T.busy=false
    return self:status()
end
function object:unload()
    if T.session_retired or T.unloaded then return self:status() end
    T.unloaded=true;T.generation+=1
    if T.used or T.gear_requested or T.intent_inflight then stop_all("unload; SDK retains unresolved native duty") end
    drain_ride()
    pose_stop() -- S2 declared change: and on unload
    if source then call("source.unload",source.unload,source) end
    call("equipment.unload",equipment.unload,equipment)
    if T.used then stop_spawn_when_allowed("unload visual cleanup");persist(true) end
    return self:status()
end
-- These hooks stay inside one facade-owned experimental factory. They never
-- expose or recycle native handles, and default Core.new has no such handoff.
local function cycle_ready(expected,after_attempt,observed_onfoot)
    -- A mount refused before it reserved anything has no Follow, visual, pose or board to account for. That includes
    -- one whose captures the SDK only refused, as a refusal reserves nothing: in loop10 (2026-11-05 00:55) an
    -- authority_lost refusal at the fourth Mount stopped the ride, and every Mount after it said the bike was stuck.
    local untouched=T.reserve_attempted~=true and T.handoff_attempted~=true and T.capture_attempted~=true
    -- Nor has one stopped while its admitted capture still waited for the controller to be at rest, whatever stopped
    -- it: the Source's capture watchdog, a menu, the controller unplugged, readiness or the level lost, a release
    -- inside the capture callback, or a capture cleanup read late. In t24 (2026-11-14) the pad read held from the
    -- 23:58:20.117 status line on, the first capture=waiting_neutral line is 23:58:20.136, and the Mount stopped at 23:58:24.136,
    -- exactly the capture watchdog's 4000 ms with the 15 s setup watchdog not elapsed; the log names no reason, so
    -- the watchdog is inferred from that timing. Its cleanup was complete (capture=complete/cancelled,
    -- lease=revoked/cancelled), and every later Mount in that launch said the bike was stuck. Core asks for
    -- the bike only once the Source permits input, so: no input was ever permitted, no bike was asked for and Spawn
    -- made no create and holds no body, nothing was reserved, handed off or published, the pose never mounted and the
    -- board was never dropped. The Source's own receipts must also show both handed back: the capture complete, out of
    -- debt, not quarantined or orphaned, with no unknown callbacks, no poll in flight and nothing published, and the
    -- lease ended, not orphaned, with its source released, no capture reserved and no poll in flight. A Ride made, or
    -- Spawn's creation or cleanup unknown, is refused above as before (force_clear, stock_blocked). Anything else, or a
    -- cleanup not seen through, stays stuck.
    local capture_only=T.capture_admitted==true and T.input_seen~=true and T.spawn_requested~=true
        and T.reserve_attempted~=true and T.handoff_attempted~=true and T.publish_attempted~=true
        and T.pose_mount_ms==nil and T.board_drop_tried~=true
        and capture_handed_back()
    -- Nor has one whose create the SDK refused with a retry (bike_spawn.lua create_refusal), so the next Mount can ask
    -- again. Its capture is the Source's to clean up and Spawn's visuals must be removed, but no body was made, handed
    -- off or reserved, and the pose never mounted, so the board was never hidden. A restart or level-change refusal
    -- stays final for the chain, as the SDK will refuse the next create the same way.
    local retry=T.creation_retry==true and T.creation_refused==true and T.reserve_attempted~=true
        and T.handoff_attempted~=true and T.pose_mount_ms==nil and T.board_drop_tried~=true
    -- Nor has one whose capture went live and whose bike was asked for, and whose Spawn then closed by itself before
    -- any create: in the user's session of 2026-11-16 (22:20:32.507) the third Mount's Spawn stopped on its first
    -- update, in the tick that asked for the bike ("spawn stopped; no retry", origin=nil, no core=spawning line), the
    -- cleanup finished (capture=complete/cancelled lease=revoked/cancelled), and every later Mount said the bike was
    -- stuck, from this test: capture_only stops at no bike asked for, and retry needs a refused create. What is owed then
    -- is the Source's and Spawn's, and both must show it given back: Spawn asked for once, closed, no create, no body,
    -- nothing unknown, handed off or released, and every visual it asked for removed (spawn_closed_clean); the capture
    -- handed back by the Source's own rule and the lease ended (capture_ended_clean). Nothing was reserved, handed off,
    -- published or transferred, the pose never mounted and the board was never dropped. A create made, unknown or
    -- refused, a removal deferred, refused or unknown, or a Ride made (force_clear, stock_blocked above) keeps the
    -- rules as before, and stays stuck.
    local uncreated=T.capture_admitted==true and T.input_seen==true and T.spawn_requested==true
        and T.reserve_attempted~=true and T.handoff_attempted~=true and T.publish_attempted~=true and T.transferred~=true
        and T.pose_mount_ms==nil and T.board_drop_tried~=true and T.creation_refused~=true
        and T.visual_cleanup_deferred~=true and T.removal_unknown~=true
        and spawn_closed_clean() and capture_ended_clean()
    if not session or not mount_attempt_used or T.session_retired or T.unloaded or T.busy or T.saving
        or T.gear_requested or T.intent_inflight or T.storage_fault or T.clock_unknown
        or not T.ledger_owned or T.reload_blocked or T.marker_unknown or T.phase~="done"
        or T.bike_cleanup_complete~=true or stock_blocked() or not source_clean() or not force_clear()
        or T.follow~=nil or T.body~=nil or not untouched and not capture_only and not uncreated and (not retry and (T.completed_ack~=true or T.acknowledged~=true
        or T.ack_attempted~=true) or not visuals_accepted()) then return false,"Prior lifecycle is not fully clean" end
    local terminal=T.terminal
    if not untouched and not retry and not capture_only and not uncreated and (type(terminal)~="table" or terminal.phase~="completed" or terminal.terminal~=true
        or terminal.park_observed~=true or terminal.in_flight~=0 or type(terminal.pending)~="table" or next(terminal.pending)~=nil
        or terminal.final_revision=="0" or terminal.final_revision~=terminal.returned_revision
        or terminal.sequence~=T.sequence or terminal.orphaned~=false) then return false,"Matched park/Follow ACK required" end
    local pose,board=T.pose_status,T.board_status
    if not untouched and not retry and not capture_only and not uncreated and (type(pose)~="table" or pose.stopped~=true or pose.state~="off" or pose.nil_accepted~=true
        or pose.issue~=nil or type(board)~="table" or board.state~="restored" or board.clear_result~="cleared"
        or board.issue~=nil) then return false,"Pose and board cleanup must be confirmed" end
    local e=status_of(equipment)
    if observed_onfoot then
        if not qualification_only or not session_renewable or expected~=504 or after_attempt~=nil
            or not e or (e.phase~="idle" and e.phase~="done") or e.retained~=false or e.unloaded
            or e.storage_fault or T.gear_unknown or T.gear_cancelled or not finite(e.attempt)
            or e.attempt%1~=0 or e.attempt<0 then return false,"Clean observed-on-foot preparation required" end
        -- This lane requests no equipment switch. Any earlier real request still
        -- owes its own terminal debt and ACK; observing 504 cannot erase that.
        local receipt=e.terminal_receipt
        if receipt~=nil and (type(receipt)~="table" or receipt.terminal~=true or receipt.report_debt~=false
            or receipt.claim_released~=true or receipt.quarantined~=false or receipt.orphaned~=false
            or e.acknowledged~=true) then return false,"Prior equipment terminal debt remains" end
        return true,"observed_onfoot"
    end
    -- A rider who got back on the board themselves after a Return that could not finish has no target to wait
    -- for: the state read in cycle_checkpoint says they are on it. A first ride starts on foot, so a rider who boards
    -- before the mod's switch has made no equipment attempt at all.
    local boarded=expected==100 and not after_attempt and e and (e.phase=="done" or e.phase=="idle") and e.retained==false
        and not e.unloaded and not e.storage_fault
    if not e or not boarded and (e.phase~="done" or e.retained~=false or e.unloaded or e.storage_fault
        or e.storage_accepted~=true or e.acknowledged~=true or e.qualified_transition~=true
        or e.current_transition~=true or e.expected_state~=expected or e.outcome~="target_observed"
        or after_attempt and type(e.attempt)=="number" and e.attempt<=after_attempt)
        or type(e.attempt)~="number" or e.attempt%1~=0 or e.attempt<(boarded and 0 or 1) then return false,"Fresh target and equipment ACK required" end
    local receipt=e.terminal_receipt
    if not boarded and (type(receipt)~="table" or receipt.terminal~=true or receipt.report_debt~=false
        or receipt.claim_released~=true or receipt.quarantined~=false or receipt.orphaned~=false) then
        return false,"Equipment terminal debt remains"
    end
    return true,e.attempt
end
-- What cycle_checkpoint answers when the old ride is proven and the game's answers were read, in the old ride's
-- level, and only the rider is not standing ready: down, in the air, being placed, in the other stock state, not
-- there to read, or with the game not in front or not in play. It is over in a moment, where every other refusal
-- here is not. Entry tells the two apart by this text (mount_gate in bmx_playable_entry.lua), so it changes there too
-- or not at all. In t12 (2026-11-14) a rider run over after a stopped mount pressed Mount lying on the road: the
-- on-foot gate (can_onfoot) read them ragdolled, answered as for a cleanup it could not prove, and the HUD said the
-- bike was stuck and to restart the game.
local RIDER_NOT_READY="Rider is not standing ready"
-- Whether a failed read of the rider is that case. It only names a refusal: what a checkpoint needs is unchanged.
-- Another level stays with the other refusals, as rides do not carry on past a level change in this launch. So does
-- an answer the game did not give, or gave in another shape, with one exception: every answer in its shape and
-- skater.get nil, which is what the SDK answers while the game has no live skater (plugin_api.cpp skater_get), as
-- between one skater and the next. Only nil is that answer: false, a number or a string from skater.get is an answer
-- in another shape. The exception holds in the old ride's level alone, as the rest does. The level's name is read
-- even with no skater, and until the tests pinned this the exception did not look at it: with no skater in another
-- level a Mount was told to stand still, and that the bike was stuck only once the skater was back. read is what
-- facts() noted of that read.
local function rider_not_ready(f,read,expected,version)
    local no_skater=f==nil and read.stage=="shape_contract" and read.skater_nil==true and read.focus_table==true
        and read.allowed_boolean==true and read.menu_open_boolean==true and read.telemetry_table==true
        and read.watch_table==true and read.level_name_valid==true and (not T.level or read.level_name==T.level)
    return (no_skater or type(f)=="table" and (not T.level or f.level==T.level)
            and not (base_ready(f,true) and f.grounded and f.state==expected))
        and T.cancel_version==version and not T.unloaded and not T.session_retired
        and not T.storage_fault and not T.clock_unknown
end
local function cycle_checkpoint(expected,after_attempt,key,retire,observed_onfoot)
    local ok,attempt=cycle_ready(expected,after_attempt,observed_onfoot)
    if not ok then return false,attempt end
    -- Capture the already-clean detached record before the callback-exclusion
    -- latch: stock_blocked truthfully treats busy as blocked during callbacks.
    local got,row=pcall(snapshot)
    if not got then return false,"Terminal snapshot unavailable" end
    T.busy=true
    local version=T.cancel_version
    local now=clock()
    local read={}
    local f=now and facts(read) or nil
    local valid=now and f and base_ready(f,true) and f.grounded and f.state==expected
        and T.cancel_version==version and not T.unloaded and not T.session_retired
    -- At this first read nothing has been stored yet, and a rider who is not standing ready ends the checkpoint
    -- before anything is, so here this is the whole of that refusal. That does not hold for the second read below:
    -- when a record was asked for (archive_onfoot) it is stored between the two, so a rider refused there leaves
    -- that record in storage, with the old ride not retired, and the next archive writes over it.
    local waiting=not valid and now~=nil and rider_not_ready(f,read,expected,version)
    if valid and observed_onfoot then
        row.successor_admission={kind="observed_onfoot",state=504,level=f.level,observed_ms=now,
            equipment_transition_claimed=false}
    end
    if valid and key then
        local fits=BikeRuntime.ledger_bound(row)
        if not fits or fits>LEDGER_LIMIT then
            local encoded=call("json.encode",lookup("json.encode"),row)
            valid=encoded[1] and encoded.n==2 and type(encoded[2])=="string" and #encoded[2]<=LEDGER_LIMIT
        end
        if valid and T.cancel_version==version and not T.unloaded then
            local saved=call("storage.set",lookup("storage.set"),key,row)
            valid=saved[1] and saved.n==1 -- Host cache acceptance only.
            if not valid then T.storage_fault=true end
        else valid=false end
    end
    valid=valid and T.cancel_version==version and not T.unloaded and not T.session_retired
        and not T.storage_fault and not T.clock_unknown
    T.busy=false
    if not valid then return false,waiting and RIDER_NOT_READY or "Cycle archive/readiness changed or storage failed" end
    local still,why=cycle_ready(expected,after_attempt,observed_onfoot)
    if not still then return false,why end
    if observed_onfoot then
        -- Storage callbacks can change the rider. Re-read after them before an
        -- old owner becomes inert; a cached on-foot sample admits nothing.
        T.busy=true
        local reread={}
        local again=clock() and facts(reread) or nil
        local fresh=again and base_ready(again,true) and again.grounded and again.state==504
            and T.cancel_version==version and not T.unloaded and not T.session_retired
        -- A rider who went down or left the ground between the two reads is the same passing refusal. A clock
        -- that gave no answer, a cancel, an unload or a storage failure by then is not, and keeps this read's own
        -- reason (Test/two_cycle_handoff_tests.lua changes each inside the read).
        local left=not fresh and rider_not_ready(again,reread,504,version)
        T.busy=false
        if not fresh then return false,left and RIDER_NOT_READY or "Observed on-foot context changed during checkpoint" end
        local clean,issue=cycle_ready(expected,after_attempt,true)
        if not clean then return false,issue end
    end
    if retire then
        -- No callback follows until this owner is irreversibly inert. Old
        -- step/stop/unload and all its SDK closures can no longer write.
        T.session_retired=true;T.generation+=1;T.cancel_version+=1
    end
    return true,attempt
end
local hooks={
    checkpoint=cycle_checkpoint,
    can_return=function() return cycle_ready(100,nil) end,
    can_onfoot=function() return cycle_checkpoint(504,nil,nil,false,true) end,
    observed_onfoot=function(key,retire) return cycle_checkpoint(504,nil,key,retire,true) end,
    ready=function(after_attempt)
        if T.session_retired or T.unloaded or T.gear_unknown or T.gear_cancelled or T.storage_fault
            or T.clock_unknown or T.startup_closed then return false,"On-foot preparation failed or became uncertain" end
        if T.gear_requested then return false,"pending" end
        return cycle_checkpoint(504,after_attempt,nil,false)
    end,
    initialize=function() return persist(true) end,
}
return table.freeze(object),hooks
end

function BikeRuntime.new(services,options,shared_state)
    return (new_core(services,options,shared_state,nil))
end
local experimental_owner_created=false
function BikeRuntime.experimental_two_cycle_owner()
    if experimental_owner_created or vm_attempt_used then return nil,"VM already has a bike owner or attempt" end
    experimental_owner_created=true
    local made,hooks,failed,return_attempt,epoch=0,nil,false,nil,0
    local owner={}
    -- Stopping a preparation stops that preparation: the old owner stays clean and the next Mount can ask again.
    function owner:abort_preparation() epoch+=1 end
    function owner:first(services,options,state)
        if failed or made~=0 or vm_attempt_used then return nil,"First private session unavailable" end
        made=1
        local object
        object,hooks=new_core(services,options,state,{index=1})
        return object
    end
    function owner:can_archive_return()
        if failed or made<1 then return false,"Next intent unavailable" end
        if type(return_attempt)=="number" then return true end -- A retried step-off is already archived.
        return hooks.can_return()
    end
    function owner:can_archive_onfoot()
        if failed or made<1 then return false,"Next intent unavailable" end
        return hooks.can_onfoot()
    end
    function owner:archive_onfoot()
        if failed or made<1 then return false,"Next intent unavailable" end
        local version=epoch
        local ok,why=hooks.observed_onfoot("bmx_bike_cycle_observed_onfoot_v1",false)
        if not ok or epoch~=version then return false,epoch~=version and "Preparation cancelled" or why end
        return_attempt="observed_onfoot"
        return true
    end
    function owner:archive_return()
        if failed or made<1 then return false,"Next intent already consumed or unavailable" end
        if type(return_attempt)=="number" then return true end -- A retried step-off is already archived.
        -- A refused archive wrote nothing and started nothing; a refused write sets T.storage_fault, which stays refused.
        local version=epoch
        local ok,attempt=hooks.checkpoint(100,nil,"bmx_bike_cycle_1_stock100_v1",false)
        if not ok or epoch~=version then return false,epoch~=version and "Preparation cancelled" or attempt end
        return_attempt=attempt
        return true
    end
    function owner:ready()
        if failed or made<1 or not return_attempt then return false,"Next preparation is unavailable" end
        local version=epoch
        local ok,why
        if return_attempt=="observed_onfoot" then ok,why=hooks.observed_onfoot(nil,false)
        else ok,why=hooks.ready(return_attempt) end
        if failed or epoch~=version then return false,"Preparation cancelled" end
        return ok,why
    end
    function owner:successor(services,options,state)
        if failed or made<1 or not return_attempt then return nil,"No private successor available" end
        local version=epoch
        local ok,why
        if return_attempt=="observed_onfoot" then ok,why=hooks.observed_onfoot("bmx_bike_cycle_observed_onfoot_v1",true)
        else ok,why=hooks.checkpoint(504,return_attempt,"bmx_bike_cycle_1_onfoot504_v1",true) end
        if not ok then return nil,why end -- Refused before retiring: this owner is still clean and can ask again.
        failed=true;made+=1
        state.ledger_owned=true
        local object,next_hooks=new_core(services,options,state,{index=made})
        -- Replace the active marker only after both old snapshots were saved
        -- and old callbacks are inert, before any successor actuator exists.
        if not next_hooks.initialize() or epoch~=version then return nil,"Successor active marker failed or intent cancelled" end
        -- The successor owns the next cycle in turn.
        hooks,return_attempt,failed=next_hooks,nil,false
        return object
    end
    return table.freeze(owner)
end
return table.freeze(BikeRuntime)

end
