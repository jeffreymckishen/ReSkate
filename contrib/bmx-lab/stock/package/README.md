# BMX

Ride San Vansterdam on a BMX. Pump through banks, hold a manual, hop off a curb and link a crankflip into a one-footer. The left stick controls how far you spin. Let go to slow down or push the other way to counter the turn.

**Requires ReSkate with skater follow and traffic collisions.** This version targets [ReSkate main at e9391084](https://github.com/Dingo-Shenanigans/ReSkate/commit/e939108455e135c45138947133f49345204caea1) on Windows with offline Skate build 20260929. The December 5 and December 9 builds lack required APIs. Check your build before installing.

## Getting on the bike

1. Close the game. Enable one copy of BMX in ReSkate. Disable older BMX installs and BMX_Prototype.
2. For a manual install, extract the ZIP into `Mods/BMX`. Keep `reskate-plugin.json`, `plugin`, `layout.toc`, `Win32` and the hidden `.reskate-studio-patch` together at the top level of that folder.
3. Launch offline, review the BMX permission prompt and press **B** to leave the hub. Use the first Xbox-compatible controller. Stand still with room for the bike.
4. On the skateboard, tap **Y** once and release the controls. Skate steps off the board, then BMX mounts when the rider is standing on foot. If you are already walking, **hold LB and tap A** to mount.
5. Press **Y**, **F8** or **LB + RB + R3** to dismount on foot. Press **Y** again for the skateboard, or **LB + A** to get back on the bike.

Open **Insert > Plugins > BMX** before mounting to change bike mode, assisted balance or the optional follow camera. With bike mode off, mount on foot using **LB + A** and dismount with **F8** or **LB + RB + R3**. Opening the menu ends a ride.

## Changes in 0.2.41

- Braking after a high jump onto a steep bank now holds a straighter line with the stick centered. This covers straight drops and half turns that land rolling backward.
- The rider briefly absorbs the sideways pull when the rear wheel touches down first after a half turn, reducing wobble as the front wheel comes down.

## Changes in 0.2.40

- The leading tire now checks the face of low, overhanging ledges when rolling forward or backward. When you roll backward, the bike keeps checking behind you as it slows to a stop.

## Changes in 0.2.39

- Rolling backward off a steep bank onto uneven pavement feels smoother. The rear tire rebounds more gradually while the front wheel comes down.

## Changes in 0.2.38

- When you roll backward down a steep ramp, the rear wheel can reach the pavement before the front lifts off the slope. The front wheel also settles sooner on slower exits after you release the brakes.

## Changes in 0.2.37

- Landing sideways from a high jump onto a steep ramp feels steadier when you steer out of the slide. The front tire absorbs the impact a little longer while the rear tire drops toward the same slope.

## Changes in 0.2.36

- The rider leans forward as the rear wheel settles after a high jump onto an uphill bank. This helps prevent a dismount on steep landings.

- The first tire absorbs more of the impact when you land sideways on a bank steeper than 30 degrees after a high jump. This helps keep the tire from bouncing clear before the second one lands.
- When you roll backward from a steep bank onto the street, the front wheel follows the transition down sooner.

## Changes in 0.2.35

- After a high landing, rolling backward off a steep bank onto the street compresses the rear tire less and brings the front wheel down sooner.
- A drop at the bottom of the ramp still leaves the bike airborne until the tires touch down.

## Changes in 0.2.34

- When you land facing uphill and steer while rolling backward, the front tire now regains grip more smoothly.
- Release the stick during that slide and the bars return to center sooner, reducing the extra turn down the slope.

## Changes in 0.2.33

- Keep steering through a sideways landing on a steep ramp. The tires now regain grip more gradually as you slide.
- When rolling backward after a high drop, the bike leans with the turn it makes. The first wheel absorbs more of the impact while you steer.

## Changes in 0.2.32

- On high jumps with a quarter turn, the bike can now slow its descent before the wheels cross the near edge of a bank. Both wheels need a clear path onto the same slope.
- Small steering corrections during touchdown keep the bike stable while you steer out of the slide.

## Changes in 0.2.31

- Landing a quarter turn facing downhill now takes less room to stop on a steep bank. Hold **B** with the left stick centered. The brakes stay engaged while the tires slide sideways, then ease as you steer.
- A smoother transition onto level ground helps the leading wheel settle before the other wheel lifts. If the ramp ends above the street, the wheels can leave the surface briefly as you roll off the edge.

## Changes in 0.2.30

- Hold **B** with the left stick centered to stop on a steep ramp after a high jump. Once both wheels are down, the rider shifts uphill and uses more brake on the downhill wheel. This works facing up or down the ramp.
- Release **B** to roll again. You can brake a second time after the landing settles. Steering eases the extra braking so you can turn.

## Changes in 0.2.29

- The first tire absorbs more of the impact when you land sideways on a bank after a high jump. That helps it stay on the ramp while the second wheel comes down.
- When you land facing uphill and brake while rolling backward, the rider leans toward the bars to keep the front tire loaded. Keep the stick centered to hold your line or steer to turn. Steep hills can still pull you backward.

## Changes in 0.2.28

- On high jumps onto a raised ramp, the rider can absorb the drop even if the wheels first see the top of the ramp late in the descent.
- After a quarter turn over a deep drop, the first tire can slide across the slope while the other tire comes down. The rider resists tipping and unwanted turns under braking. You can still steer through the slide. A sideways skid can lose the combo.

## Changes in 0.2.27

- A high 180 onto a bank is easier to ride out backwards. Center the stick and brake to slow down without turning downhill. You can also coast in fakie, steer through the stop, or pedal back the other way.

## Changes in 0.2.26

- After a full spin over a high drop, the bike uses the direction you land to steady itself on a bank. Center the stick before touchdown to reduce extra turning as you brake and pedal away. You can still land slightly short or long of a full turn.

## Changes in 0.2.25

- The bike now checks for thinner posts between the bar ends. It also brakes sooner when control updates skip a frame and holds an angled wall more consistently while sliding along it.

## Changes in 0.2.24

- Keep caught tricks when the rear tire briefly touches the level takeoff ledge on the way down. You can add another trick once both wheels clear the edge. The combo still needs a stable landing.

## Changes in 0.2.23

- The rider catches a nose dive earlier when a jump barely clears a ledge or the rear tire brushes the lip. Both wheels must clear the deck first. Steering, manuals and deliberate rotations keep priority.

## Changes in 0.2.22

- Barspins, tailwhips and other tricks now work through the middle of a high drop. The bike checks both tyre paths as you leave the edge, even while the rear wheel is still above the deck.

## Changes in 0.2.21

- Frontflips and backflips keep a steady rotation when a ramp comes into view. An interrupted flip no longer earns full points.
- Brushing a ramp with the front wheel on the way up no longer costs you a completed flip after a clean landing.

## Changes in 0.2.20

- Braking after a small uphill turn on a banked landing now makes it easier to pedal away along your line. Move the stick to take over steering immediately.

## Changes in 0.2.19

- After a high jump and a small midair turn, releasing the stick lets the tires resist downhill slip on a bank. This reduces sideways lean on touchdown and helps a clean barspin count. Larger spins and held steering keep their existing handling.

## Changes in 0.2.18

- Braking after a nose manual on a steep bank now lets the front tire compress as the rear comes down. Reversing the bars at moderate speed carries the bike less far across the slope with balance assist off.

## Changes in 0.2.17

- With manual balance assist off, reversing a nose manual across a bank keeps the front tire planted more reliably. A lighter initial push helps the rear wheel come down under braking.

## Changes in 0.2.16

- Nose manuals with balance assist off track straighter across a bank, including after a high jump. Use the left stick to turn and the right stick to balance on the front wheel.

## Changes in 0.2.15

- Assisted rear manuals track straighter across banks. Move the left stick to steer. Braking while you turn uphill eases the front wheel back onto the ramp.

## Changes in 0.2.14

- Assisted nose manuals hold a straighter line across banks. Steering still works, and releasing the stick mid-turn keeps the bike balanced as the rear tire comes down.

## Changes in 0.2.13

- Holding the pedal against a stationary barrier no longer nudges the front tire into it on each tiny rebound. You can still roll back or hop and turn away.

## Changes in 0.2.12

- A fresh right-stick flick can now curve through the forward diagonal into a side trick. You still need to reset a held stick or move deliberately to another trick.
- You can link a quick second hop while the tires are scrubbing off a short slide. Land on both wheels, hop again, then ride out the final landing to score the combo.

## Changes in 0.2.11

- Fixed a wheel getting stuck under flat pavement after an impact. At low speed, the bike checks for solid ground above a buried hub and lets the tire spring push it back out. The extra check cannot award a landing or trigger another hop.

## Changes in 0.2.10

- Improved high jumps onto raised ramps. When the leading wheel reaches the lip first, the bike can start slowing its fall once the flight path confirms the same surface ahead. You still need enough speed to clear the gap.

## Changes in 0.2.9

- Fixed a lost score when landing a trick after a high jump. The bike can now detect the ground far below without interrupting the combo. The trick still needs a confirmed catch and a stable landing.

## Changes in 0.2.8

- After a sideways spin on flat ground, the rider resists the initial roll while both tires have grip. Steering, manuals and new hops take priority.
- A controlled skid can take up to 0.6 seconds to settle if both tires slow the bike enough. A fast slide, hard impact or unstable landing can still cost the combo.
- Start a barspin up to two frames earlier as your hand returns from a one-hander. The bars wait for your hand to come back before turning.
- The upper left keeps the last three trick names together across quick hops. It also shows manuals and explains common missed landings.

## Changes in 0.2.7

- A full frontflip or backflip earns 30 base points on the BMX display. Combine it with a barspin or tailwhip for a higher multiplier. The points count once you land.
- Queue another hop just before touchdown to link tricks. A brief, controlled two-wheel touch carries the combo into the next jump. Let the tires settle on the last landing to bank up to 16 tricks per combo.
- After a quarter turn, the bike has a moment to grip or come to a controlled stop. A continuing sideways slide or crash can still lose the combo.
- Look in the upper left for trick names, direction and linked moves. The score line shows the points and multiplier. BMX scoring stays local to the mod.

## Changes in 0.2.6

- Skate tracks the rider's fall separately from the BMX. On a long drop, BMX briefly releases the rider from the bike, matches the rider's horizontal speed to the bike and slows the rider's descent once before touchdown. The bike keeps its momentum.
- This uses the `skater.control` permission. It leaves trainer settings and No Bail alone. Both wheel sensors must agree on a stationary landing surface. An obstacle, a bad angle or an interrupted attachment can still end the ride.

## Changes in 0.2.4

- On high drops the bike slows earlier when both wheels see a common stationary landing surface. Ordinary bunny hops keep their arc.
- With the sticks centered, the rider can correct an unexpected forward or backward pitch during a long descent after a level takeoff. A hit can still knock the rider off.

## Changes in 0.2.3

- Hard drops get a longer landing cushion when both wheels see the same stationary surface. Normal hops keep their original arc.
- On banked landings with the sticks centered, the tires resist the sideways slide that could tip the bike over.
- Grounded collision checks now cover axle-height barriers and narrow posts between the handlebars. Moderate bumps against low barriers slow the bike with less bounce. Hard impacts can still cause a fall.

## Changes in 0.2.2

- If another mode is using the controller, BMX leaves it in control and explains how to mount again. A refused request costs no bike slot. Stop manual flight before mounting, or use **Follow Me** to film your ride.

## Changes in 0.2.1

- A caught air trick can now score when you land into a controlled manual or nose manual. Hold the balance through touchdown. A momentary wheel bounce does not qualify.
- The eight BMX mesh parts stay non-solid when parked as well as while riding. The bike uses its own physics body during a ride. The FPV Drone model is optional.

## Riding

| Move | Controls |
| --- | --- |
| Pedal / brake | A / B |
| Steer | Left stick |
| Bunny hop | Click the right stick (R3), or pull it fully back and flick forward |
| Side hop | Hold LT for left or RT for right past halfway, then click R3 with the stick centered on flat ground |
| Manual / nose manual | Roll forward and hold the right stick partway back / forward. Center it to set the wheel down |
| Spin | Move the left stick sideways at takeoff or in the air. Try 40% for a small turn or 70% for about 90° on a full flat hop |
| Backflip / frontflip | Pull the left stick straight back / push straight forward as you click R3. Hold briefly |
| Double-peg grind or stall | Land both pegs on one side along a rail or ledge. Brake with B or hop off with R3 |

Assisted balance starts on. Turn it off to balance with your own weight shifts. On flat ground, start at about 56% travel, watch the angle, then adjust in small steps. Keep holding through a bump. To change wheels during a hop, pass through center and push the other way before you land.

## Air tricks

Release R3 after the hop. Use the right stick for these moves. Push it at least two thirds of the way out, then ease it below halfway to prepare another trick.

| Trick | Input |
| --- | --- |
| Barspin | LB or RB + down |
| Crankflip | LT + RT + down |
| Tailwhip | LT + RT + sideways |
| One-hander | One bumper + sideways |
| One-footer | One trigger + sideways |
| Invert | LB + RB + sideways |
| No-hander | LB + RB + down |

**Try a combo.** Start a crankflip just after takeoff. Ease off both triggers, then flick sideways with one bumper about a third of a second after the hop. The rider catches the pedals before lifting a hand. A late flick may leave too little time to finish before landing.

## Compatibility

BMX uses public ReSkate plugin APIs. The package includes the bike and the Luau plugin. It does not include a game executable, runtime DLL, installer or player profile.

If the loader reports an unknown permission such as `world.physics.collide`, install a compatible ReSkate build. If the bike waits for the controller, close the menu, stand still on foot and release both sticks, triggers and buttons before trying again. Offline play only.

The [FPV Drone model pack](https://thunderstore.io/c/reskate/p/zeex64/ReSkate_FPV_Drone/) (zeex64, 1.0.0) can stay enabled. Both models were visible together in an offline test. The **FPV Drone** flight plugin by neekgate (2.1.0) can also stay enabled.

To film a ride, leave BMX's follow camera off, select **Insert > Plugins > FPV Drone > Fly > Follow Me**, close the menu, then mount. To pilot the drone yourself, dismount first and select **Start Flying**. When you finish, select **Stop Flying**, close the menu and press **LB + A** on foot. Manual flight and riding each need the controller.

Double-peg contact is experimental. Steep transitions and sideways landings can still cause a fall. Thin obstacles and objects without a collision surface may still be missed. The follow camera starts off. It may return to the standard view if the path behind the rider is obstructed.

## Credits

- [BMX (Free) by Ermakov](https://sketchfab.com/3d-models/bmx-free-547a95dab9dd4f598237f7ab2885443d), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Lightened, rescaled, split into eight moving parts, retextured and converted for the mod. Pedal faces were subdivided.
- [FPV Drone by PinaPipe](https://sketchfab.com/3d-models/fpv-drone-92152c31ec9a4a87b2a0478bd114d293), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The native package uses the ReSkate Studio template structure with bike-specific identities and textures.

See `BMX-NATIVE.txt` and `CREDITS.md` for the asset details. The ReSkate code license is in `LICENSE`. This is an unofficial community mod.
