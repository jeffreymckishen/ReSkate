# Bounded controller report pulses

`reskate.input.pulse` requests one short XInput button report. It is a general
transport API; mappings and checks that a requested action actually happened
belong in the plugin. It neither selects an equipment mode nor reports native
input consumption or semantic completion.

## Permission and calls

Declare `input.control` in `reskate-plugin.json`. The ordinary `input`,
`input.lease`, `input.capture` and `input.write` permissions do not grant this
capability. All four calls refuse in the server/authority phase before reaching
the backend.

```lua
local handle, why = reskate.input.pulse(0, "a")
if handle then
    local receipt = reskate.input.pulse_state(handle)
    -- Cancel stops future assertions. Cleanup may still be pending.
    local cancelled = reskate.input.pulse_cancel(handle)
    -- Only a terminal record without output debt or an actor claim can be removed.
    local removed = reskate.input.pulse_acknowledge(handle)
end
```

The first argument is an integral XInput slot from 0 to 3. It names an observed
stream, not a physical controller. The second is one canonical button name:
`up`, `down`, `left`, `right`, `back`, `left_stick`, `right_stick`, `lb`, `rb`,
`a`, `b`, `x` or `y`; one corresponding numeric bit is also accepted. Start
(Options) cannot be synthesized. Reserved bits, chords, fractions, numeric
strings, unknown names, embedded NULs and extra arguments refuse. There are no
axis/trigger writes, fake connections or fallback transports.

Handles are opaque userdata tied to one VM instance. A reload cannot adopt an
old VM's handle. Dropping userdata is not a cleanup operation. Starts share the
VM's existing four-control-attempts-per-second budget. The service separately
limits starts to four in any rolling second, one unresolved active request
process-wide and eight retained receipts. Reads/cancel/acknowledgement are not
starts.

## Admission and publication

An explicitly requested pulse needs a fresh successful outer GetState,
GetStateEx or front-wrapper observation of the selected slot, a verified client
thread/context, foreground gameplay and a freshly observed closed native menu.
A native actor claim and an opt-in qualified step clock are acquired before any
assertion. Other actor writers and unresolved output owners cannot be bypassed.

The pulse waits for four advancing native observations spanning at least 100 ms
with the physical controller at rest. Rest uses XInput's circular stick dead
zones and trigger threshold; that small physical noise is preserved. One button
is asserted for at most 200 ms, within the original 1000 ms request deadline. Source
and native-clock samples must be no more than 100 ms old. The deadline is never
extended by waiting or a provider refusal.

Only specifically identified opening owner/profile Try-lock contention may
discard an untouched warmup sample. It publishes nothing, records no fabricated
actor/clock success and resets the full dwell. Other refusals, any prior output
candidate/debt, or a missed original deadline stop the request. `warmup_deferrals`
counts those discarded samples, not successful publications.

The source/capture broker and pulse service use the same publication gate. All
native inspections and UI/provider reads happen outside it; the original,
filters, Lua and plugins never run inside it. Revision checks detect even an
interfering writer that changes from A to B and back to A, including during the
original call before its later filter-stage stamp. A selected original that
began before reservation must drain before a new pulse can be admitted. Any
other selected original still in flight also prevents a pulse assertion or
release witness at the final output boundary. The fixed transport
leaf copies exactly one `XINPUT_STATE` and preserves any extended trailing bytes.

An owned pulse blocks capture and pad-replacement admission until both its
output duty and native actor claim are resolved. Existing capture, replacement
or uncertain broker state blocks pulse admission. Passive leases can still
observe qualified original reports; they grant no pulse authority.

## Menus remain accessible

Pulse publication requires a verified client observation that the native menu
was closed less than 100 ms ago, and a closed ReSkate interface. An open, unknown
or stale native-menu observation refuses output. Input threads do not observe
every native menu change instantaneously between client samples.
Physical Start/Options bypasses pulse output immediately, including during an
active synthetic press. Existing capture/write paths also preserve the real
menu button and Escape. Menu entry remains available even before the next client
observation; pending cleanup cannot withhold the menu's physical input.

Menu/focus loss stops further assertions. Retained cleanup debt is bookkeeping,
not authority to withhold a menu's physical input. Returning to a later clean,
neutral, same-stream report can complete output handback. A disconnected or
replacement stream cannot pay a previous stream's debt.

## Receipts and cleanup

`pulse_state` returns `status`, `reason`, `terminal`, user/button and the decimal
strings `sequence`, `source_epoch`, `requested_ms`, `expires_ms`, `observed_ms`,
`press_candidates`, `press_publications`, `neutral_publications`,
`warmup_deferrals`, `original_failures` and `contentions`. Decimal strings keep
64-bit values exact. Source epochs identify SDK observations, not device GUIDs.

The Boolean fields `report_debt`, `claim_released`, `actor_retired`, `orphaned`
and `quarantined` distinguish retained work. An optional `original_result` is
present only with `original_result_known`. `transport` is `xinput`,
`source_identity` is `observed_stream`, and `publication_scope` is
`process_outer_xinput_buffer`. `consumption` and `semantic_completion` remain
`unobserved`. No native address, actor identity tuple or physical device ID is
exposed.

A candidate is not a publication. An uncertain or partial write retains report
debt. Before confirming exact raw handback, a partial write first needs a later
fully confirmed packet history. Handback restores the original packet domain;
retired requests do not keep rewriting normal input. Client-phase actor
retirement additionally waits for its exact calls to drain. Terminal status
alone is not acknowledgement authority.

Cancellation/unload prevents future assertions but preserves unresolved duty.
An orphan cannot be adopted by another VM. Uncertain stream or callback debt
cannot be acknowledged merely because the deadline passed; there is no
force-clear API.

The immutable first rejection contains `first_rejection_mask` and
`first_rejection_stage` (`none`, `service_plan`, `core_plan`, `prepublish`,
`tick_ready`, `tick_deadline` or `publication`). The mask records failed original,
output, source, transport, interference, key, raw-equality, clock, continuity,
actor, focus, gameplay, menu, gap, deadline and physical-activity checks. Zero
and `none` can accompany explicit cancellation; they do not prove availability.

Eight `first_actor_*` Booleans and four phase/reason enum strings distinguish
attempted, successful, refused and skipped observations. A skipped clock probe
is not a failed clock probe. Later positive observations and cleanup never
replace the first decision. These fields are diagnostics, not stronger action
or consumption receipts.

## Validation boundary

`input_pulse` checks the portable policy. `game_input_pulse_*` links the actual
pulse and source services against constructed actor/environment/transport
leaves to exercise menu loss/staleness, protected Start, interlocks, in-flight
publication, partial-write debt, provider refusal and quotas. The separately
linked `input_pulse_transport` checks the fixed production SEH copy against
owned buffers and inaccessible/crossing pages. Plugin Host tests check consent,
argument/receipt validation, owner isolation, client-only access and unload.

Those checks do not qualify real wrapper discovery, physical controller routes,
menu navigation, native step/provider behavior or action completion. Those need
separate in-game trials on the single supported 20260929 build.
