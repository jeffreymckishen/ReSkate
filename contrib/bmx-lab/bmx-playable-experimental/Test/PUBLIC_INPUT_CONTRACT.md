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
callback drain, unknown callbacks, source loss and watchdog expiry. Confirmed
same-stream raw handback and successful capture/passive acknowledgements discharge
ownership; a waiting capture that wrote nothing may cancel without a handback.

This capture API covers a selected XInput stream, including a controller mapped to
XInput by Steam Input. It does not capture a native PlayStation HID stream. The
release's controller preflight and user documentation must retain that limit.

## Required verification

The final full matrix passed **52 suites, 897 cases and 199,820 assertions**.
The required Python `-I` runner rebuilt wrappers from the updated source, after
a host check that Skate and the ReSkate launcher were absent. The matrix's
byte pins and expected counts were then refreshed from that successful run.
This is offline plugin validation; integrated runtime and controller checks remain.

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
suites cover disconnected/held streams beyond the release boundary and caller
watchdogs, irreversible unknown callback duty, actual handback and ACK ordering.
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
