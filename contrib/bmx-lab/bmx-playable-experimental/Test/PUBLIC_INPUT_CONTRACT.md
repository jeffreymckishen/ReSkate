# Public input contract migration

The playable package's `lease_source.lua` targets the public selected-stream API from
`codex/pr398-refreshed-20261108` at `b6ee4f9d` (PR456). The migration is plugin code;
it does not install or integrate that SDK revision into the private BMX runtime.

The action mapper still receives normalized sticks/triggers and named buttons. Only
this internal view is converted. Renewal and capture receive the whole unchanged
issued SDK sample, including its opaque epoch and original integer Pad. The Source
validates the public `native_consumption`, `debt`, `polls_in_flight`,
`callbacks_unknown`, `orphaned`, `capture_reserved` and `source_released` facts.
Private DTO fields and epoch-only method calls are not a fallback.

The SDK's `neutral` fact is mandatory. Native menu/overlay revocation stops driving
and invalidates the previous action frame. Closing a menu does not resume or acquire
a replacement source. Cleanup retains the original handle through held controls,
callback drain, unknown callbacks, a failed service, a controller whose loss the SDK
has not seen, and watchdog expiry. Confirmed same-stream raw handback and successful
capture/passive acknowledgements discharge ownership; a waiting capture that wrote
nothing may cancel without a handback.

A stream the SDK has seen end is the one other discharge. When a game poll of the
slot reports a connection change, the slot gets another stream identity and the old
one is never issued again, so no report can be the old stream's handback. A runtime
with `Capture::source_ended` (branch `feature/capture-stream-ended`, `8eb8cb00`) then
closes the releasing capture once every callback is known and none bound to it is
still out, and its receipt says what was not seen: `phase="complete"`, `debt=false`,
`quarantined=true`, `reason="source_changed"`, `publications` and `neutral_releases`
unchanged. The Source acknowledges exactly that receipt, with `callbacks_unknown=false`
and `polls_in_flight=0`. It reads `lease_capture_state` first, because the ACK call
does not bring the receipt up to date by itself. Quarantine without completion, a
quarantined completion with any other reason, and a published completion with
neither quarantine nor a neutral release stay retained, as before. A controller the
game does not poll while its slot is empty keeps its stream identity: that capture
stays releasing and in debt until the same stream hands back. On a runtime without
the change (`40e0ee8b` and earlier) the receipt never appears, and an unplugged
controller keeps the handle until the game closes.

After that completion the lifecycle reaches `done` with no controller present. The
switch back to the skateboard is an input pulse, which the SDK refuses as
`source_unavailable` while the slot is empty, so the Return gives up after its five
attempts and leaves the rider on foot with a finished ride that Mount reopens. The
Entry's lifecycle log line carries the receipts it last read, as `capture=<phase>/<reason>
capture_debt= capture_quarantined= lease=<status>/<reason>`, so a trial can see them.

This capture API covers a selected XInput stream, including a controller mapped to
XInput by Steam Input. It does not capture a native PlayStation HID stream. The
release's controller preflight and user documentation must retain that limit.

## Required verification

The final full matrix passed **52 suites, 897 cases and 199,820 assertions**.
The required Python `-I` runner rebuilt wrappers from the updated source, after
a host check that Skate and the ReSkate launcher were absent. The matrix's
byte pins and expected counts were then refreshed from that successful run.
This is offline plugin validation; integrated runtime and controller checks remain.

With the stream-ended completion the full matrix passed **53 suites, 949 cases and
203,565 assertions**, once before the pins were refreshed and twice after, with
identical counts each time and the same host check before every run. Scratch copies
of `lease_source.lua` with the new condition weakened were each failed by
`lease_source_previous_tests`: any quarantined completion accepted, the reason
accepted without quarantine, a counted callback ignored, a still-releasing capture
accepted, and no stream-ended branch at all. The receipts in these suites are
constructed from the SDK change's source and its native tests. The unplug itself has
not been repeated in the game on a runtime with the change.

The public fixture inventory includes `lease_source_previous_tests.lua`,
`source_cleanup_reconcile_tests.lua`, `remount_chain_fixture.lua` and
`two_cycle_fixture.lua`. `y_button_tests.lua` also simulates a consumer of the
shared remount capture receipt; that consumer reads the public phase.
Pulse and Follow fixtures retain their separate contracts.

The focused two-cycle run changed from 6/16 passing to 16/16 after migrating the
missed shared `two_cycle_fixture.lua`. Existing assertion counts remained equal
to the plan for all sixteen suites. Evidence is in
`E:\RESKATE DEV\release-prep\bmx-playable-20261109-01\input-public-cycle-before.json`
and `input-public-cycle-after-01.json`, with their counts files. These isolated
results do not replace the final complete matrix or live qualification.

The public retention contract also exposed a Return-policy defect: Entry counted
its 45-second upright budget using a stale state while cleanup waited for a held
stick during a fall. Entry now refreshes only its budget/prompt observation before
that gate, counts ordinary time across two switchable observations, and retains
the independent 180-second hard limit. Confirmed cleanup and a second fresh state
read still precede stock input or other effects.

Focused checks after that fix passed: remount routes 44 cases/296 assertions,
Y button 46/7273, playable Entry 24/1366, and two-cycle Entry 58/2813. Their evidence
files are `input-public-chain-<suite>-02.json` and `.counts` in the same evidence
directory. The remount cases retain the upright held-control timeout and prove
65-second down/unknown-state recovery, original-stream handback, and the
180-second unknown-state ceiling without stock input or discarded capture debt.
The final full-matrix result above includes all of these fixes.

After staging the updated plugin and Test files together into the root-owned flat
test directory, run the existing Luau runner against:

```powershell
& $Runner $FlatRoot lease_source_previous_tests
& $Runner $FlatRoot source_cleanup_reconcile_tests
& $Runner $FlatRoot remount_routes_tests
```

The first suite checks each named raw button, signed stick endpoints and near-zero
signs, proportional trigger endpoints, frozen whole-sample proofs, malformed/missing
public facts, reserved button bits, menu revocation, no automatic resume, retained
debt, unknown callbacks and no-output cancellation. Lifecycle diagnostics preserve
unknown facts separately from a zero known callback count. The cleanup/remount
suites cover held streams and unseen controller losses beyond the release boundary
and caller watchdogs, irreversible unknown callback duty, actual handback and ACK
ordering. They also cover the stream-ended completion: through the Source, the real
Core and the whole Entry chain it finishes cleanup and a later Mount rides on a new
lease, while an original still out, unknown callbacks, a failed service and each
one-fact change to that receipt stay retained.
The result regression carries an actual completed Source frame through Core's
diagnostic shape, `lifecycle`, `cleanup_checks` and the verdict, then removes or
corrupts each required public cleanup fact. No obsolete passive debt alias is
needed to report clean handback, and missing callback/release facts cannot pass.

The complete playable matrix was run because the shared remount fixture also
feeds its other suites. The integrated SDK must also run its public input lease/capture host
fixtures, `input_lease_source_*`, `input_capture_source_*`, `pad_hide_menu` and
`scripted_pad`, and build the Windows Release runtime with `/W4 /WX`.

Live qualification remains separate: mount/ride/return/remount on the selected
controller, open native settings with physical Start and keyboard Escape during
capture, use every settings navigation control, close the menu while a stick is
held, release it and confirm clean handback before another explicit mount. Repeat
for Insert, focus loss, disconnect/reconnect and plugin unload. Constructed Lua
receipts do not prove physical menu operation or native gameplay consumption.

## Separate SDK prerequisite

The package still requires `input.control` and `input.pulse`, `pulse_state`,
`pulse_cancel`, `pulse_acknowledge` for the equipment transaction. They are absent
from both upstream/main and PR456. The existing private implementation is rooted
at `d2627ed6` and subsequently refined through `036c871b`, `875521a8`, `c59440c2`,
`762f4da7`, `12dd7d3e` and `4e847690`; it currently shares the private native
lease/capture owner in `Extension/Skater/native_input_pulse.cpp`.

Root must provide one integrated general pulse capability with the public capture
owner's interference, publication and menu boundary. A second independently writing
controller owner, unbounded `input.write` imitation or fabricated completion receipt
does not satisfy that prerequisite. Pulse DTOs and pulse policy were not changed by
this plugin migration. Admission and session activation literals remain false.
