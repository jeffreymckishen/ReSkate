-- Public selected-stream input contract. A fresh step proves observed XInput facts,
-- not rider/body authority, physical controller identity, or native consumption.
local Identity = require("./lease_identity")
local Source = {}
Source.__index = Source
Source.__metatable = "locked"
-- Each instance's private state, in a holder the instance keeps through its own metatable. Luau's weak keys are not
-- ephemerons: a weak-key table still marks its values, and a state reaches its own instance (its api leads back to the
-- Core that holds this Source), so with weak keys alone every Source ever made stayed, each with the whole Core of its
-- cycle (in the game loop2 stopped at 64 MB after its fourth ride). Weak both ways, the table keeps
-- nothing, and a state lives exactly as long as its instance.
local states = setmetatable({}, {__mode = "kv"})
local HOLDER = {}
local MAX_SAFE = 9007199254740991
local methods = {"lease", "lease_read", "lease_renew", "lease_state", "lease_release", "lease_acknowledge",
    "lease_capture", "lease_capture_state", "lease_release_capture", "lease_acknowledge_capture"}
local buttons = {"up", "down", "left", "right", "start", "back", "left_stick", "right_stick",
    "lb", "rb", "a", "b", "x", "y"}
local button_bits = {0x0001,0x0002,0x0004,0x0008,0x0010,0x0020,0x0040,0x0080,
    0x0100,0x0200,0x1000,0x2000,0x4000,0x8000}
local axes = {"left_x", "left_y", "right_x", "right_y", "left_trigger", "right_trigger"}
local sample_fields = {"user", "sequence", "source_epoch", "context_generation", "observation_serial", "observed_ms", "packet"}
local lease_fields = {"transport", "source_identity", "physical_device_identity", "mode", "native_consumption",
    "status", "reason", "user", "sequence", "source_epoch", "context_generation", "requested_ms",
    "expires_ms", "observed_ms", "last_observation", "renewals", "source_released", "capture_reserved", "orphaned",
    "polls_in_flight"}
local capture_fields = {"transport", "source_identity", "physical_device_identity", "mode", "native_consumption",
    "debt", "phase", "reason", "quarantined", "user", "sequence", "source_epoch", "context_generation", "generation", "revision",
    "expires_ms", "publications", "neutral_releases", "polls_in_flight", "callbacks_unknown", "orphaned"}
local lease_nonzero_fields = {"requested_ms", "expires_ms"}
local lease_counter_fields = {"observed_ms", "last_observation", "renewals"}
local capture_nonzero_fields = {"generation", "revision", "expires_ms"}
local lease_statuses = {warming=true, active=true, released=true, revoked=true, expired=true}
-- An idle stock runtime starts observing on request. A cached report may be
-- absent, stale, or still tagged with the default slot until the next poll.
local warmup_reasons = {source_unavailable=true, source_stale=true, invalid_source=true, busy=true}
local capture_phases = {waiting_neutral=1, capturing=2, releasing=3, complete=4}
local lease_reasons = {none=true, unavailable=true, busy=true, invalid_owner=true, invalid_source=true, wrong_thread=true,
    client_not_ready=true, source_unavailable=true, source_changed=true, source_stale=true, context_changed=true,
    focus_lost=true, gameplay_inactive=true, menu_open=true, interference=true, deadline=true, stale_epoch=true,
    capacity=true, sequence_exhausted=true, cancelled=true}
local capture_reasons = {none=true, unavailable=true, invalid_key=true, busy=true, exhausted=true, source_changed=true,
    source_stale=true, clock_regressed=true, authority_lost=true, context_changed=true, deadline=true, focus_lost=true,
    gameplay_inactive=true, menu_open=true, paused=true, interference=true, cancelled=true, publication_unconfirmed=true}

local function finite(n) return type(n) == "number" and n == n and math.abs(n) < math.huge end
local function integer(n, low, high) return finite(n) and n >= low and n <= high and math.floor(n) == n end
local function detail(value) return string.sub(tostring(value or "unavailable"), 1, 200) end
local function copy_fields(row, fields)
    local result = {}
    for _, name in ipairs(fields) do result[name] = row[name] end
    return result
end
local function api_ready(s)
    if type(s.api) ~= "table" then return false end
    for _, name in ipairs(methods) do if type(s.api[name]) ~= "function" then return false end end
    return true
end
local function invoke(s, name, ...)
    local fn = type(s.api) == "table" and s.api[name] or nil
    if type(fn) ~= "function" then return false, nil, name .. " unavailable" end
    local generation = s.generation
    local ok, value, why = pcall(fn, ...)
    if not ok then return false, nil, name .. " error: " .. detail(value) end
    if generation ~= s.generation then return false, value, "source invalidated during " .. name end
    return true, value, why
end
local function bound_matches(s, row)
    local key = s.bound
    return row.user == s.user and Identity.is_nonzero_u64(row.sequence) and
        Identity.is_nonzero_u64(row.source_epoch) and Identity.is_nonzero_u64(row.context_generation) and
        (not key or (row.sequence == key.sequence and row.source_epoch == key.source_epoch and
            row.context_generation == key.context_generation))
end
local function bind(s, row)
    if not s.bound then
        s.bound = {sequence=row.sequence, source_epoch=row.source_epoch, context_generation=row.context_generation}
    end
end
local function observer(row)
    return type(row) == "table" and getmetatable(row) == nil and row.transport == "xinput" and row.source_identity == "observed_stream" and
        row.physical_device_identity == "unobserved" and row.mode == "observe" and
        row.native_consumption == "unobserved"
end
local function pad_copy(row)
    if type(row) ~= "table" or not integer(row.buttons, 0, 0xffff) then return nil end
    local result, pressed = {playstation=false}, {}
    -- Only the plugin's action view is normalized. The whole SDK sample and its
    -- opaque epoch stay private and unchanged for renewal/capture admission.
    for _, name in ipairs(axes) do
        local value = row[name]
        local trigger = name == "left_trigger" or name == "right_trigger"
        if not integer(value, trigger and 0 or -32768, trigger and 255 or 32767) then return nil end
        result[name] = trigger and value / 255 or value / (value < 0 and 32768 or 32767)
    end
    for index, name in ipairs(buttons) do
        pressed[name] = bit32.band(row.buttons, button_bits[index]) ~= 0
    end
    result.buttons = table.freeze(pressed)
    return table.freeze(result)
end
local function pad_equal(a, b)
    for _, name in ipairs(axes) do if a[name] ~= b[name] then return false end end
    for _, name in ipairs(buttons) do if a.buttons[name] ~= b.buttons[name] then return false end end
    return a.playstation == b.playstation
end
local function pressed(pad)
    for _, name in ipairs(buttons) do if pad.buttons[name] then return true end end
    return false
end
local function zero(pad)
    for _, name in ipairs(axes) do if pad[name] ~= 0 then return false end end
    return not pressed(pad)
end
-- The SDK's rest fact (its XInput thresholds, which this mod does not copy).
-- Only checks that need no threshold are made here: a pressed button is never
-- neutral, an exact-zero pad always is. Missing SDK facts refuse the source.
local function neutral_copy(value, pad, raw)
    if type(value) ~= "boolean" or (value and raw.buttons ~= 0) or
        (not value and raw.buttons == 0 and zero(pad)) then return false end
    return true, value
end
local function terminal(status) return status == "released" or status == "revoked" or status == "expired" end
-- check_only (authorize): the same checks, answering with the checked row
-- itself rather than a frozen copy, which authorize only reads and drops.
local function sample_copy(s, row, check_only)
    if not observer(row) or not bound_matches(s, row) or type(row.epoch) ~= "userdata" or
        not Identity.is_nonzero_u64(row.observation_serial) or not Identity.is_nonzero_u64(row.observed_ms) or
        not integer(row.packet, 0, 4294967295) then return nil, "invalid source sample" end
    local pad = pad_copy(row.pad)
    if not pad then return nil, "invalid original pad" end
    local valid, neutral = neutral_copy(row.neutral, pad, row.pad)
    if not valid then return nil, "invalid neutral fact" end
    -- Compared with the fields the copy takes, before it is made.
    local previous = s.sample
    if previous then
        local serial = Identity.compare(row.observation_serial, previous.observation_serial)
        if serial < 0 or Identity.compare(row.observed_ms, previous.observed_ms) < 0 then
            return nil, "source observation regressed"
        end
        if serial == 0 and (row.observed_ms ~= previous.observed_ms or row.packet ~= previous.packet or
            neutral ~= previous.neutral or not pad_equal(pad, previous.pad) or
            row.pad.buttons ~= s.issued_sample.pad.buttons) then
            return nil, "changed duplicate observation"
        end
    end
    if check_only then return row end
    local result = copy_fields(row, sample_fields)
    result.pad, result.neutral = pad, neutral
    return table.freeze(result)
end
local function lease_copy(s, row, check_only)
    if not observer(row) or not bound_matches(s, row) or not lease_statuses[row.status] or
        not lease_reasons[row.reason] or not integer(row.polls_in_flight, 0, 128) or
        type(row.source_released) ~= "boolean" or type(row.capture_reserved) ~= "boolean" or
        type(row.orphaned) ~= "boolean" then return nil end
    for _, name in ipairs(lease_nonzero_fields) do
        if not Identity.is_nonzero_u64(row[name]) then return nil end
    end
    for _, name in ipairs(lease_counter_fields) do
        if not Identity.is_u64(row[name]) then return nil end
    end
    local ended = terminal(row.status)
    if (ended and (row.reason == "none" or row.source_released ~= (row.polls_in_flight == 0 and not row.capture_reserved))) or
        (not ended and (row.source_released or row.orphaned or row.reason ~= "none")) or
        (row.capture_reserved and not (s.capture_admitted or s.capture_uncertain)) or
        Identity.compare(row.expires_ms, row.requested_ms) <= 0 then return nil end
    if row.last_observation == "0" then
        if row.observed_ms ~= "0" or row.status == "active" then return nil end
    elseif row.observed_ms == "0" or Identity.compare(row.observed_ms, row.requested_ms) < 0 then return nil end
    if row.status == "active" and Identity.compare(row.observed_ms, row.expires_ms) >= 0 then return nil end
    local previous = s.lease_state
    if previous and (row.requested_ms ~= previous.requested_ms or
        Identity.compare(row.expires_ms, previous.expires_ms) < 0 or
        Identity.compare(row.renewals, previous.renewals) < 0 or
        Identity.compare(row.last_observation, previous.last_observation) < 0 or
        Identity.compare(row.observed_ms, previous.observed_ms) < 0 or
        (terminal(previous.status) and not ended)) then return nil end
    if check_only then return row end
    return table.freeze(copy_fields(row, lease_fields))
end
local function capture_copy(s, row, check_only)
    if type(row) ~= "table" or getmetatable(row) ~= nil or not bound_matches(s, row) or not capture_phases[row.phase] or
        not capture_reasons[row.reason] or row.transport ~= "xinput" or row.source_identity ~= "observed_stream" or
        row.physical_device_identity ~= "unobserved" or row.mode ~= "capture" or row.native_consumption ~= "unobserved" or
        type(row.debt) ~= "boolean" or type(row.quarantined) ~= "boolean" or type(row.orphaned) ~= "boolean" or
        type(row.callbacks_unknown) ~= "boolean" or not integer(row.polls_in_flight, 0, 128) then return nil end
    for _, name in ipairs(capture_nonzero_fields) do
        if not Identity.is_nonzero_u64(row[name]) then return nil end
    end
    if not Identity.is_u64(row.publications) or not Identity.is_u64(row.neutral_releases) or
        Identity.compare(row.neutral_releases, row.publications) > 0 then return nil end
    if row.callbacks_unknown and (row.phase ~= "releasing" or not row.debt or not row.quarantined) then return nil end
    if row.phase == "waiting_neutral" and (row.debt or row.publications ~= "0" or
        row.neutral_releases ~= "0" or row.quarantined or row.orphaned) then return nil end
    if row.phase == "capturing" and (not row.debt or row.publications == "0" or row.quarantined or row.orphaned) then return nil end
    if row.phase == "releasing" and not row.debt then return nil end
    if row.phase == "complete" and row.debt then return nil end
    local previous = s.capture_state
    if previous then
        local generation = Identity.compare(row.generation, previous.generation)
        local revision = Identity.compare(row.revision, previous.revision)
        -- Stop and neutral handoff advance generation. An older in-flight poll
        -- can reopen a complete retained key before acknowledgement succeeds.
        local reopened = previous.phase == "complete" and row.phase == "releasing" and generation > 0 and revision > 0
        if generation < 0 or revision < 0 or
            (capture_phases[row.phase] < capture_phases[previous.phase] and not reopened) or
            (previous.callbacks_unknown and not row.callbacks_unknown) or (previous.orphaned and not row.orphaned) or
            Identity.compare(row.expires_ms, previous.expires_ms) < 0 or
            Identity.compare(row.publications, previous.publications) < 0 or
            Identity.compare(row.neutral_releases, previous.neutral_releases) < 0 then return nil end
    end
    if check_only then return row end
    return table.freeze(copy_fields(row, capture_fields))
end
local function frame(s, permitted, fresh)
    return table.freeze({input_ok=permitted == true, phase=s.phase, reason=s.reason,
        new_observation=fresh == true, generation=s.generation, lease_handle=s.handle,
        lease_state=s.lease_state, capture_state=s.capture_state, sample=s.sample,
        cleanup_pending=s.request_uncertain == true or (s.handle ~= nil and
            (s.phase == "stopping" or s.phase == "draining" or s.phase == "cleanup_unknown")),
        cleanup_unknown=s.phase == "cleanup_unknown"})
end
local function invalidate(s)
    s.input_ok = false
    s.authorization_frame = nil
    if s.generation < MAX_SAFE then s.generation += 1 end
end
local function release(s)
    if not s.handle then return end
    -- Set each attempt flag before a callback can inspect or reenter the source.
    if (s.capture_admitted or s.capture_uncertain) and not s.capture_release_requested then
        s.capture_release_requested = true
        local called, accepted = invoke(s, "lease_release_capture", s.handle)
        s.capture_release_accepted = called and accepted == true
    end
    if not s.lease_release_requested then
        s.lease_release_requested = true
        local called, accepted = invoke(s, "lease_release", s.handle)
        s.lease_release_accepted = called and accepted == true
    end
end
local function stop(s, reason)
    if s.phase ~= "stopping" and s.phase ~= "draining" and s.phase ~= "cleanup_unknown" and
        (s.phase ~= "complete" or s.handle ~= nil) then
        invalidate(s) -- Revoke permission before any API callback.
        s.phase, s.reason, s.cleanup_at = "stopping", detail(reason or "stopped"), s.last_now
    else s.input_ok = false end
    release(s)
    if not s.handle then
        s.phase = s.request_uncertain and "cleanup_unknown" or "complete"
    end
end
local function drain(s, now, reconcile)
    s.input_ok = false
    local retained_unknown = s.phase == "cleanup_unknown"
    if s.phase == "complete" or retained_unknown and not reconcile then return end
    if not s.handle then s.phase = s.request_uncertain and "cleanup_unknown" or "complete"; return end
    -- A late observation does not erase the local timeout. Only both native
    -- acknowledgements below can resolve its retained duty.
    if not retained_unknown then s.phase = "draining" end
    if (s.capture_admitted or s.capture_uncertain) and not s.capture_acknowledged then
        local called, row, why = invoke(s, "lease_capture_state", s.handle)
        local checked = called and capture_copy(s, row) or nil
        if checked then
            s.capture_state = checked
            if checked.phase == "capturing" then s.capture_seen = true end
            -- A menu or a timeout cannot discharge native debt. A capture
            -- that wrote output needs the actual confirmed handback;
            -- cancelling a waiting capture is the separate no-output case.
            local handed_back = not checked.quarantined and
                (checked.publications == "0" or checked.neutral_releases ~= "0")
            -- The SDK closes a release whose stream is over (the controller
            -- unplugged, or one in the slot again) without a handback, as no
            -- later report can be that stream's. It says so in the receipt:
            -- complete and out of debt but still quarantined, reason
            -- source_changed, no neutral release counted. No other complete
            -- receipt is quarantined. A capture still releasing on a live
            -- stream, however long, keeps its debt and is not this.
            local stream_ended = checked.quarantined and checked.reason == "source_changed"
            if checked.phase == "complete" and not checked.debt and
                not checked.callbacks_unknown and checked.polls_in_flight == 0 and
                (handed_back or stream_ended) then
                local ack_called, accepted = invoke(s, "lease_acknowledge_capture", s.handle)
                if ack_called and accepted == true then s.capture_acknowledged = true end
            end
        else s.reason = "capture cleanup unobserved: " .. detail(why) end
        if not s.capture_acknowledged then
            if now - s.cleanup_at >= s.options.cleanup_ms then s.phase = "cleanup_unknown" end
            return
        end
    end
    local called, row, why = invoke(s, "lease_state", s.handle)
    local checked = called and lease_copy(s, row) or nil
    if checked then
        bind(s, checked)
        s.lease_state = checked
        if terminal(checked.status) and checked.source_released and not checked.capture_reserved and checked.polls_in_flight == 0 then
            local ack_called, accepted = invoke(s, "lease_acknowledge", s.handle)
            if ack_called and accepted == true then
                s.handle, s.issued_sample = nil, nil
                s.phase = "complete"
                return
            end
        end
    else s.reason = "lease cleanup unobserved: " .. detail(why) end
    if now - s.cleanup_at >= s.options.cleanup_ms then s.phase = "cleanup_unknown" end
end
local function clock(s, now)
    if not finite(now) or now < 0 or now > MAX_SAFE or (s.last_now and now < s.last_now) then return false end
    s.last_now = now
    return true
end
local function option_values(options)
    if options ~= nil and type(options) ~= "table" then return nil end
    local result = {setup_ms=15000, capture_ms=4000, cleanup_ms=4000}
    for name, default in pairs(result) do
        local value = options and options[name]
        if value == nil then value = default end
        if not integer(value, 1, 60000) then return nil end
        result[name] = value
    end
    local warmup = options and options.observation_warmup_ms
    if warmup == nil then warmup = 0 end
    if not integer(warmup, 0, 500) then return nil end
    result.observation_warmup_ms = warmup
    return table.freeze(result)
end

function Source.new(input_api, options)
    -- Construction and require are inert, even when a native API is unavailable.
    -- Luau refuses freeze on an already protected metatable. Keep this new
    -- metatable private until the instance is frozen, then protect both.
    local holder = {s={api=input_api, options=option_values(options), phase="idle", reason="not armed", generation=0}}
    local instance_metatable = {__index=Source, [HOLDER]=holder}
    local object = setmetatable({}, instance_metatable)
    states[object] = holder
    table.freeze(object)
    instance_metatable.__metatable = "locked"
    table.freeze(instance_metatable)
    return object
end

function Source:arm(user, now_ms)
    local s = states[self].s
    if s.busy then return false, "source operation in progress" end
    if s.phase ~= "idle" and s.phase ~= "complete" then return false, "source session unresolved" end
    if s.handle or s.request_uncertain then return false, "source cleanup unresolved" end
    if not integer(user, 0, 3) then return false, "select numeric XInput slot 0..3" end
    if not s.options then return false, "invalid watchdog options" end
    if not api_ready(s) then return false, "ten-method input lease API unavailable" end
    if s.generation >= MAX_SAFE - 1 then return false, "local generation exhausted" end
    if not clock(s, now_ms) then return false, "invalid or regressed caller clock" end
    local replacement = {api=s.api, options=s.options, phase="armed", reason="waiting for acquisition gate",
        generation=s.generation + 1, user=user, arm_at=now_ms, last_now=now_ms}
    states[self].s = replacement
    return true
end

function Source:status()
    -- A cached status is diagnostic, not another guard-bearing native step.
    return frame(states[self].s, false, false)
end

function Source:stop(reason)
    local s = states[self].s
    local busy = s.busy
    s.busy = true
    stop(s, reason)
    s.busy = busy
    return frame(s, false, false)
end

function Source:unload()
    return Source.stop(self, "unload requested; VM-close native cleanup remains authoritative")
end

-- This observation checks current selected-stream permission, not model input.
-- It neither renews nor adopts a newer report. The exact step result is a private
-- publication token; copying its public fields cannot create another token.
-- With from_step, the same checks run on the rows that step read (its sample,
-- and the lease and capture states it read after renewing), and no SDK call is
-- made: Core uses that for checks that publish nothing, and reads afresh
-- before it publishes a force.
function Source:authorize(selected, from_step)
    local s = states[self].s
    local function current()
        return states[self].s == s and s.authorization_frame == selected and s.input_ok == true
            and s.phase == "capturing" and s.capture_admitted == true and s.capture_seen == true
            and s.handle ~= nil and selected.lease_handle == s.handle
            and selected.generation == s.generation and selected.input_ok == true
            and selected.sample == s.sample and selected.capture_state == s.capture_state
            and not s.request_uncertain and not s.capture_uncertain
    end
    if s.busy or type(selected) ~= "table" or not current() then
        return false, "selected Source publication is not current"
    end
    local stepped = from_step == true
    if stepped and selected.lease_state ~= s.lease_state then
        return false, "selected Source publication is not current"
    end
    s.busy = true
    local function refuse(why)
        s.busy = false
        return false, why
    end
    local sample, lease, capture
    if stepped then sample = s.sample else
        local called, raw = invoke(s, "lease_read", s.handle)
        sample = called and current() and sample_copy(s, raw, true) or nil
    end
    if not sample then return refuse("fresh selected input unavailable") end
    if stepped then lease = s.lease_state else
        local state_called, lease_row = invoke(s, "lease_state", s.handle)
        lease = state_called and current() and lease_copy(s, lease_row, true) or nil
    end
    if not lease or lease.status ~= "active" or lease.orphaned or lease.source_released
        or not lease.capture_reserved or Identity.compare(lease.last_observation, sample.observation_serial) < 0
        or Identity.compare(lease.observed_ms, sample.observed_ms) < 0 then
        return refuse("fresh selected lease authority unavailable")
    end
    if stepped then capture = s.capture_state else
        local capture_called, capture_row = invoke(s, "lease_capture_state", s.handle)
        capture = capture_called and current() and capture_copy(s, capture_row, true) or nil
    end
    -- Publications may increase within this capture. A new generation means
    -- revoke/reopen, even if the same retained lease key is still readable.
    if not capture or capture.phase ~= "capturing" or capture.quarantined or not capture.debt or capture.callbacks_unknown
        or capture.generation ~= selected.capture_state.generation or not current() then
        return refuse("fresh selected capture authority unavailable")
    end
    s.busy = false
    return true
end

local function advance(s, now_ms, gates)
    s.input_ok = false
    -- Core alone opts into read/ACK reconciliation within its original cleanup
    -- window. Other callers keep the terminal local watchdog behavior.
    local reconcile = type(gates) == "table" and gates.allow_cleanup_reconcile == true
        and s.phase == "cleanup_unknown" and s.handle ~= nil and s.lease_release_requested == true
        and (not (s.capture_admitted or s.capture_uncertain) or s.capture_release_requested == true)
    if s.phase == "idle" or s.phase == "complete" or s.phase == "cleanup_unknown" and not reconcile then
        return frame(s, false, false)
    end
    if not clock(s, now_ms) then
        stop(s, "invalid or regressed caller clock")
        if s.handle or s.request_uncertain then s.phase = "cleanup_unknown" end
        return frame(s, false, false)
    end
    if s.phase == "stopping" or s.phase == "draining" or reconcile then
        drain(s, now_ms, reconcile); return frame(s, false, false)
    end
    if not api_ready(s) then stop(s, "input lease API unavailable"); return frame(s, false, false) end
    local acquire = type(gates) == "table" and gates.allow_acquire == true
    local drive = type(gates) == "table" and gates.allow_drive == true
    if s.was_active and not drive then stop(s, "caller authority lost"); return frame(s, false, false) end
    if not s.was_active and now_ms - s.arm_at >= s.options.setup_ms then
        stop(s, "setup watchdog expired"); return frame(s, false, false)
    end
    if s.capture_at and not s.capture_seen and now_ms - s.capture_at >= s.options.capture_ms then
        stop(s, "capture watchdog expired"); return frame(s, false, false)
    end
    if s.phase == "armed" then
        if s.observation_at then
            if not acquire or now_ms - s.observation_at >= s.options.observation_warmup_ms then
                stop(s, "input observation ended: " .. s.reason)
                return frame(s, false, false)
            end
            if s.request_at == now_ms then return frame(s, false, false) end
        end
        if not acquire then return frame(s, false, false) end
        local called, handle, why = invoke(s, "lease", s.user)
        -- A fixture callback can stop during acquisition. Retain even a late
        -- returned real handle so the invalidated operation still requests release.
        if type(handle) == "userdata" then s.handle = handle end
        if not called or (handle ~= nil and type(handle) ~= "userdata") then
            s.request_uncertain = type(handle) ~= "userdata"
            stop(s, "lease request outcome unknown: " .. detail(why))
            return frame(s, false, false)
        end
        if not handle then
            -- Only a known refusal before a lease exists may wait for the next
            -- tick. The SDK allows one request per tick, including refusals.
            if s.options.observation_warmup_ms > 0 and warmup_reasons[why] then
                s.observation_at, s.request_at = s.observation_at or now_ms, now_ms
                s.reason = "waiting for XInput poll: " .. why
            else stop(s, "lease refused: " .. detail(why)) end
            return frame(s, false, false)
        end
        s.handle, s.phase, s.reason = handle, "warming", "waiting for post-cookie original input"
    end

    -- Native read checks freshness and guards. Caller wall time is never joined
    -- with observed_ms; body advancement is deliberately absent from this API.
    local called, raw, why = invoke(s, "lease_read", s.handle)
    if not called then stop(s, "input read error: " .. detail(why)); return frame(s, false, false) end
    if raw == nil then
        local state_called, row = invoke(s, "lease_state", s.handle)
        local checked = state_called and lease_copy(s, row) or nil
        if checked then bind(s, checked); s.lease_state = checked end
        -- The first poll can arrive between a warming read and its state
        -- query. Wait for an issued sample rather than treating status as one.
        if checked and not s.sample and not s.capture_admitted and
            (checked.status == "warming" or (checked.status == "active" and why == "unavailable")) then
            return frame(s, false, false)
        end
        stop(s, "fresh input unavailable: " .. detail(why)); return frame(s, false, false)
    end
    local sample, invalid = sample_copy(s, raw)
    if not sample then stop(s, invalid); return frame(s, false, false) end
    local fresh = not s.sample or sample.observation_serial ~= s.sample.observation_serial
    bind(s, sample)
    s.sample, s.issued_sample = sample, raw -- The whole issued SDK sample stays private.
    if fresh then
        local renewed, accepted, reason = invoke(s, "lease_renew", s.handle, s.issued_sample)
        if not renewed or accepted ~= true then stop(s, "input renewal refused: " .. detail(reason)); return frame(s, false, false) end
        s.renewed_serial = sample.observation_serial
    end
    local state_called, lease_row, state_why = invoke(s, "lease_state", s.handle)
    local lease_state = state_called and lease_copy(s, lease_row) or nil
    if not lease_state or lease_state.status ~= "active" or lease_state.orphaned or
        Identity.compare(lease_state.last_observation, sample.observation_serial) < 0 or
        Identity.compare(lease_state.observed_ms, sample.observed_ms) < 0 then
        stop(s, "active lease unavailable: " .. detail(state_why)); return frame(s, false, false)
    end
    s.lease_state = lease_state
    if not s.capture_admitted then
        if not acquire or s.capture_attempt_serial == sample.observation_serial then return frame(s, false, fresh) end
        s.capture_attempt_serial = sample.observation_serial
        s.capture_at = s.capture_at or now_ms
        local capture_called, admitted, capture_why = invoke(s, "lease_capture", s.handle, s.issued_sample)
        if not capture_called or (admitted ~= true and admitted ~= false) then
            s.capture_uncertain = true
            stop(s, "capture admission outcome unknown: " .. detail(capture_why)); return frame(s, false, false)
        end
        if not admitted then s.reason = "capture admission refused: " .. detail(capture_why); return frame(s, false, fresh) end
        s.capture_admitted, s.phase, s.reason = true, "waiting_neutral", "waiting for a later neutral original report"
    end
    local capture_called, capture_row, capture_why = invoke(s, "lease_capture_state", s.handle)
    local checked_capture = capture_called and capture_copy(s, capture_row) or nil
    if not checked_capture then stop(s, "capture state unavailable: " .. detail(capture_why)); return frame(s, false, false) end
    s.capture_state = checked_capture
    if checked_capture.quarantined or (checked_capture.phase ~= "waiting_neutral" and checked_capture.phase ~= "capturing") then
        stop(s, "capture authority lost: " .. checked_capture.reason); return frame(s, false, false)
    end
    if checked_capture.phase == "waiting_neutral" or not lease_state.capture_reserved then
        -- A neutral report can complete capture during the request itself.
        -- The sample and lease state above still predate that capture.
        if s.was_active then stop(s, "capture regressed") end
        return frame(s, false, fresh)
    end
    s.capture_seen, s.phase = true, "capturing"
    if not drive then s.reason = "waiting for caller drive gate"; return frame(s, false, fresh) end
    s.was_active, s.input_ok, s.reason = true, true, "current selected-stream input admitted"
    return frame(s, true, fresh)
end

function Source:step(now_ms, gates)
    local s = states[self].s
    if s.busy then return frame(s, false, false) end
    s.busy = true
    s.authorization_frame = nil
    local result = advance(s, now_ms, gates)
    if result.input_ok then s.authorization_frame = result end
    s.busy = false
    return result
end

return table.freeze(Source)
