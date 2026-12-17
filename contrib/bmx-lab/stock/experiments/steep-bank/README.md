# Steep-bank contact experiment

This is the unreleased 0.2.42 candidate. Only simulation results are available for this change. Keep it separate from the verified 0.2.41 package until the same high drops have been compared in game.

On steep banks a ray can hit downhill from the wheel hub. As the bike rolls, the hit point can move away from the bank even while the tire remains compressed. The patch estimates clearance velocity at the hub when measured geometry agrees with the wheel radius. The shared braking adjustment requires two aligned, stationary contacts and excludes manuals.

## Compare with 0.2.41

Use the [Luau test runner](../../README.md#run-the-offline-tests). Run these commands from the repository root in a clean checkout. The first regression run exercises the published baseline and is expected to reproduce a support gap. The patch touches only `package/plugin/forces.lua`.

```powershell
$stock = 'contrib/bmx-lab/stock'
$patch = "$stock/experiments/steep-bank/forces.patch"
python "$stock/tests/drop_turn.py" "$stock/package" --steep
git apply --check $patch
git apply $patch
python "$stock/tests/drop_turn.py" "$stock/package" --steep
python "$stock/tests/drop_turn.py" "$stock/package" --sweep
python "$stock/tests/drop_turn.py" "$stock/package" --exit
git apply --reverse $patch
```

The regression suite checks braking, steering, inconsistent wheel measurements and moving surfaces. The sweep records 180 simulated drops across four bank angles. Inspect its support and steering measurements before drawing conclusions about a ride.
