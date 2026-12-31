# Explore the Burger simulator with live scans

From the workspace root:

```sh
blood run burger_explore.main
blood run burger_explore.main -- --wheel-pose
blood run burger_explore.main -- --drift-benchmark
blood run burger_explore.main -- --drift-benchmark --compare-imu
blood run burger_explore.main -- --drift-benchmark --imu-sensitivity
blood run burger_explore.main -- --drift-benchmark --imu-calibration
blood run burger_explore.main -- --drift-benchmark --imu-calibration-stress
blood run burger_explore.main -- --drift-benchmark --imu-calibration-stress-feedback
blood test examples/burger_explore
```

This runs the Burger drive, lidar, known-pose `Mapper`, and `plan_frontier`
in one Blood process. It uses no ROS nodes, network, display, or simulator
occupancy map. A small obstacle casts a lidar shadow in the square room.
The drive's true pose generates the lidar returns in both modes. The default
also uses that pose to place scans in the map. With `--wheel-pose`, the mapper
uses only the pose estimated by `WheelOdometry` from simulated joint positions.
It rejects scans unless their timestamps exactly match the wheel estimate.
Wheel mode takes a stationary startup tick to get an estimate before the first
scan; that tick is excluded from the reported motion count. Planning and
steering use wheel odometry in both modes. The physical simulator checks room
and obstacle collisions independently.

The mapper starts unknown. The fixture assumes a surveyed clear disk of
radius 0.17 m around the stationary spawn at `(0, 0)`. Only unknown cells
wholly inside that disk are seeded free, only on planning copies. The
example never seeds a new blind zone at the robot's current position or
overwrites measured occupancy. Reported free and occupied areas count raw
mapper cells after the first scan and after exploration, excluding the
planning seed.

The 0.10 m Burger base has a 0.12 m lidar blind zone. The example plans
with a 0.13 m radius, explicitly checks the disk of radius 0.121 m plus
the commanded travel distance before every tick, and refuses motion if
that disk touches unknown space, an occupied cell, or the grid boundary.
This covers the first move to a snapped waypoint and bounds the entire
swept blind zone on straight translation. These are grid checks for this
noiseless fixture, where a too-close hit would otherwise be indistinguishable
from a no-return beam. They are not a hardware safety guarantee.

The controller turns in place or drives straight, rescans at reached
waypoints after motion, and faces the frontier's observation direction at
the final waypoint. A successful run reaches a frontier, moves away from
the spawn, and observes increases in both free and occupied area. The run
is bounded by three routes and 1,200 motion ticks of 20 ms. It sends a final
zero-velocity tick and checks zero twist, including when exploration fails.

Measured in the ideal simulator fixture:

| Mapping pose | Observed free cells | Observed occupied cells | Frontiers reached | Scans | Motion ticks | Final twist |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Simulator truth (default) | 6,119 → 6,258 | 297 → 303 | 1 | 11 | 316 | Zero |
| Wheel odometry | 6,119 → 6,258 | 297 → 303 | 1 | 11 | 316 | Zero |

Both modes completed with the same coverage in this no-slip fixture. The tests
also make the encoder-derived pose disagree with simulator truth and verify that
the mapped obstacle follows the encoder-derived pose. A stale-pose test verifies
that rejection leaves the map and scan count unchanged.

## Offline wheel drift benchmark

`--drift-benchmark` runs wheel-only mapping, planning, and steering three
times in the same scene, with the same spawn pose, startup scan, planning
seed, limits, and safety checks. It scales the simulated encoder positions
fed to odometry by `(1.00, 1.00)`, `(1.01, 0.99)`, and `(0.99, 1.01)` in
left/right order. The drive and lidar simulation are unmodified.

After each run stops, the benchmark compares the last estimated pose to the
simulator pose: Euclidean position error and absolute yaw error wrapped to
the shortest angle. It also replays that run's exact scans into a fresh
mapper at the true scan poses. This holds what the lidar saw constant
within each comparison. The map score for each class (free and occupied)
is intersection over union: the number of cells assigned to that class
in both maps divided by the number assigned to it in either map. The raw
mapper snapshots exclude the planning seed; shared unknown space earns
no credit. The oracle map and true poses used for scoring do not feed
mapping, planning, steering, or the map-based motion guard.

| Encoder error (left/right) | Outcome | Ticks | Scans | Position error | Yaw error | Free IoU | Occupied IoU |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 0% / 0% | Completed | 316 | 11 | < 10⁻¹² m | < 10⁻¹² rad | 1.000 | 1.000 |
| +1% / −1% | `TickLimit` | 1200 | 10 | 14.03 mm | 0.06252 rad | 0.948 | 0.338 |
| −1% / +1% | `UnsafeMotion` | 267 | 5 | 2.24 mm | 0.02821 rad | 0.975 | 0.518 |

`UnsafeMotion` means the estimated map did not provide clearance for the
next tick. All three cases stopped at zero twist. The benchmark reports
partial scores for failed exploration and runs the remaining cases; it
returns nonzero if any case failed or did not finish at zero twist, as in
the run shown above.

### Optional IMU comparison

Add `--compare-imu` to run each ±1% case again with gyro-corrected odometry,
listed immediately after its wheel-only counterpart. They use the same
exploration checks, stop behavior, and scoring. Each estimator drives its own
trajectory, so the map score uses its own scans replayed at their true poses.
The wheel-only failures still count toward the command's exit status.

The simulator emits one ideal IMU reading after each 20 ms step. Its Z-axis
is aligned with the drive's yaw axis, and its angular velocity is the
constant rate for the just-ended interval, without bias, noise, or latency.
The gyro reading must have the same timestamp as the wheel reading; a
missing, mismatched, or nonfinite reading stops the run. From the fixed
odometry origin, the estimator integrates that rate into heading. Gyro
heading alone left both biased cases at `TickLimit`: during the final
in-place turn, unequal encoder scales made the wheel mean report forward
or backward travel. Once the estimated position moved outside the waypoint
tolerance, the controller steered back toward the waypoint instead of
finishing the turn to face the frontier.

This controller either pivots in place or drives straight. For a nonzero
gyro turn, the estimator predicts opposite wheel distances of magnitude
`half the wheel separation × absolute turn angle`. If each signed wheel
increment is within 2% of its prediction, the estimator keeps the gyro
turn and sets forward travel for that interval to zero. The 2% band
allows the fixture's small encoder errors and rounding. Otherwise the
estimator projects the signed wheel mean along the gyro arc as before,
so translation can still drift. This rule assumes synchronized,
low-noise, no-slip motion and can mistake a sufficiently tight moving arc
for a pivot; it is opt-in for the stop-turn-go example. It uses neither
commands, IMU orientation or acceleration, simulator poses, nor encoder
calibration factors to correct the estimate.

| Encoder error (left/right) | IMU comparison outcome | Ticks | Scans | Position error | Yaw error | Free IoU | Occupied IoU |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| +1% / −1% | Completed | 316 | 11 | < 10⁻¹² m | < 10⁻¹² rad | 1.000 | 1.000 |
| −1% / +1% | Completed | 316 | 11 | < 10⁻¹² m | < 10⁻¹² rad | 1.000 | 1.000 |

Both corrected runs reached one frontier, increased free and occupied
coverage, and stopped at zero twist. In this fixture the opposite scale
errors cancel in the wheel mean during straight travel.

### Optional IMU sensitivity benchmark

`--drift-benchmark --imu-sensitivity` runs three gyro profiles for each of the
same ±1% encoder scale pairs: ideal, constant +0.01 rad/s bias, and the same
bias plus one uniform draw in [−0.02, +0.02) rad/s per sample. The noise
generator resets to seed 541 for every run, so the noisy profiles receive
the same sequence indexed by tick, including the stationary startup sample.
Only the IMU's Z angular velocity is perturbed. Timestamps, encoder error,
simulated motion, room geometry, and the lidar model are unchanged.

All profiles use the same estimator and controller settings. The physical
collision guard, mapped-clearance guard, motion tick bound, and final stop
stay active. Each trial reports its outcome, final pose error, and free and
occupied IoU against its own scan replay after the stop, even when the
exploration ends early. Simulator truth used for scoring does not feed back
into the estimator or controller. The command runs all trials and exits
nonzero if any trial fails or does not stop at zero twist.

| Encoder error (left/right) | Gyro profile | Outcome | Ticks | Scans | Position error | Yaw error | Free IoU | Occupied IoU |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| +1% / −1% | Ideal | Completed | 316 | 11 | < 10⁻¹² m | 0 rad | 1.000000 | 1.000000 |
| +1% / −1% | Bias only | `TickLimit` | 1200 | 1 | 0.18752 mm | 0.24020 rad | 0.999673 | 0.993289 |
| +1% / −1% | Bias + noise | `TickLimit` | 1200 | 1 | 0.14935 mm | 0.23664 rad | 1.000000 | 1.000000 |
| −1% / +1% | Ideal | Completed | 316 | 11 | < 10⁻¹² m | 0 rad | 1.000000 | 1.000000 |
| −1% / +1% | Bias only | `TickLimit` | 1200 | 1 | 0.18752 mm | 0.24020 rad | 0.999673 | 0.993289 |
| −1% / +1% | Bias + noise | `TickLimit` | 1200 | 1 | 0.14939 mm | 0.23664 rad | 1.000000 | 1.000000 |

The ideal profiles reached one frontier each. The perturbed profiles kept
correcting their heading: the turn controller requires heading error within
10⁻⁸ rad before driving straight. They reached no frontier and mapped only
the startup scan. The perfect noisy-run IoU describes agreement on that
one scan; it does not imply successful exploration. All six trials stopped
at zero twist, and the command exited 1.

### Optional stationary IMU calibration benchmark

`--drift-benchmark --imu-calibration` compares raw and calibrated runs for each
of the same three gyro profiles and both encoder scale pairs. The calibrated
runs take 128 synchronized gyro and encoder readings over 2.56 s with zero
commands and unchanged wheel positions. The mean Z gyro rate estimates bias;
the full observed rate span supplies an empirical noise band. The first scan
is taken after calibration without integrating the stationary gyro readings
into the starting heading. Warmup samples use an independent random stream;
raw and calibrated runs receive the same noise draw at each motion tick
(seed 541, after the original startup draw).

While exploring, the estimator subtracts the measured bias. When the wheel
increments indicate nearly equal straight travel, it zeros yaw rates inside
the noise band. When they indicate a pivot, it can use the wheel yaw if it
differs from the debiased gyro rate by at most that band. Other motion keeps
the debiased gyro rate. This uses the example's stop-turn-go assumption and
the existing 2% per-wheel pivot check; it does not change the controller or
either clearance guard. A measured band does not guarantee a bound on future
noise, and sufficiently shallow turns may be indistinguishable from noise.
The estimator receives neither simulator pose nor the injected bias or noise
parameters.

The comparison reports actual integrated scans, cell coverage, final pose
error, same-scan map IoU, and zero twist after the stop for every trial.
It exits nonzero if any trial cannot be reported or stops with nonzero twist,
or if any calibrated trial fails to complete.

With either encoder scale pair, all calibrated profiles reached one frontier
in 316 motion ticks with 11 scans. Free coverage grew from 6,119 to 6,258
cells; occupied coverage grew from 297 to 303. Final position and yaw errors
were below 1.1 × 10⁻¹⁵ m and 4.9 × 10⁻¹⁵ rad, respectively, and both map
IoUs were 1.0. The opposing scale errors cancel in the wheel mean during
straight travel and in the wheel difference during pivots in this fixture.

The raw ideal profiles also completed. The four raw perturbed profiles hit
`TickLimit` at 1,200 ticks with no frontiers and only the startup scan, so
neither coverage count grew. Bias-only yaw error was 0.24020 rad; biased,
noisy yaw error was 0.23664 rad. All 12 trials stopped at zero twist.

### Non-cancelling encoder stress and translation feedback

`--imu-calibration-stress` keeps the original comparison: raw gyro, stationary
bias subtraction, and wheel-assisted yaw, all with the original controller. The
left/right encoder errors are +1.5% / −0.5% and −1.5% / +0.5%, with motion noise
seeds 137, 541, and 1729 for each pair. All other fixture settings are the same
as in the stationary calibration benchmark. Only the wheel-assisted cases have
to complete for this command to return zero.

The encoder means are 1.005 and 0.995 times the actual travel on a straight.
The original controller commands the entire remaining waypoint distance in
the last tick. With the higher encoder mean, the estimated pose crosses the
waypoint and the next bearing points back by about π radians. A small distance
error therefore triggers a large turn and repeated approach attempts. The lower
encoder mean undershoots instead, so the straight approach converges without
turning back. A regression test isolates this behavior at a single waypoint.

`--imu-calibration-stress-feedback` repeats the six wheel-assisted cases with
translation feedback. At each waypoint it measures the last straight tick's
odometry speed divided by its commanded speed. The next speed target divides
by that ratio when it exceeds one; before the first straight sample it commands
at most half the remaining distance per tick. This estimates the response seen
by the controller using commands and wheel odometry, without calibrating the
odometry against simulator truth or looking up the injected sensor errors.
It uses the same distance and heading tolerances, speed caps, clearance checks,
collision guard, and 1,200-tick limit. At a given pose it never requests a
longer straight step than the original controller.

All three motion noise seeds gave the same results within each row:

| Left/right error | Wheel-assisted controller | Outcome | Ticks | Scans | Position error | Yaw error | Free IoU | Occupied IoU |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| +1.5% / −0.5% | Original | `TickLimit` | 1200 | 8 | 1.147 mm | 0.007394 rad | 0.9990 | 0.9803 |
| +1.5% / −0.5% | Translation feedback | Completed | 340 | 11 | 1.003 mm | 0.007815 rad | 0.9952 | 0.9060 |
| −1.5% / +0.5% | Original | Completed | 383 | 11 | 1.002 mm | 0.007893 rad | 0.9947 | 0.8972 |
| −1.5% / +0.5% | Translation feedback | Completed | 383 | 11 | 1.002 mm | 0.007893 rad | 0.9947 | 0.8972 |

The recovered runs reached one frontier and increased free coverage from
6,119 to 6,255 cells and occupied coverage from 297 to 306 cells. Their map
scores include three scans the stalled runs never reached; each score uses
the true-pose replay of that run's own scans. Raw and bias-subtraction-only
controls hit `TickLimit` in every case. All runs stopped at zero twist. The
original stress command exited 1; the feedback command exited 0.

### Held-out translation feedback

```sh
blood run burger_explore.main -- --drift-benchmark --imu-calibration-held-out
```

Both controllers use wheel-assisted yaw. The benchmark crosses four new
left/right encoder scale pairs with two obstacle placements and independent
stationary calibration seeds 101, 2027, and 8191. The motion noise seed is
fixed at 541 to isolate startup-noise effects. The original obstacle spans
x = [0.19, 0.22] and y = [−0.02, 0.02] m; the moved obstacle spans
x = [−0.36, −0.33] and y = [0.24, 0.28] m. Both are outside the 0.17 m
surveyed spawn pad. The experiment uses the controller and safety thresholds
from the original stress comparison without tuning on these cases.

| Left/right error | Original placement: original / feedback completed | Moved obstacle: original / feedback completed |
| --- | ---: | ---: |
| +0.5% / +1.5% | 0/3 / 3/3 | 0/3 / 0/3 |
| −0.5% / −1.5% | 2/3 / 2/3 | 0/3 / 0/3 |
| +3.0% / −1.0% | 0/3 / 3/3 | 0/3 / 0/3 |
| −1.0% / +3.0% | 0/3 / 3/3 | 0/3 / 0/3 |

With the original placement, feedback recovered all nine positive-mean
cases: the original controller reached the 1,200-tick limit with only the
startup scan, while feedback reached one frontier in 375–657 ticks with 11
scans. For −0.5% / −1.5%, both controllers reached the tick limit with 10
scans at stationary seed 8191; the other two seeds completed in 657 and
959 ticks. With the moved obstacle, all 12 feedback trials stopped at
`UnsafeMotion` after 265–338 ticks and 16 scans with no frontiers reached.
`UnsafeMotion` is the estimated map's motion-clearance check rejecting a step
before the drive executes it. The original controller had nine `TickLimit`
and three `UnsafeMotion` outcomes on this placement. No trial reported
`CollisionVeto`. All 48 trials ended with zero simulated forward speed and
yaw rate. The benchmark exits 1 because some feedback runs did not complete.

Completion does not imply accurate mapping: even the completed feedback runs
had occupied-cell IoU of 0.346–0.933 against their own true-pose scan replays.
These are deterministic trials in one simulated room with a single obstacle,
constant wheel scale errors, one motion noise stream, and three startup noise
streams. They measure neither general exploration reliability nor physical
stopping or collision clearance on hardware.

### Replan when new scans invalidate the route

```sh
blood run burger_explore.main -- --drift-benchmark --imu-calibration-held-out --replan
```

This adds a third controller to each paired trial. After a waypoint scan it
checks the remaining waypoints against the updated map. A blocked route uses
one of the three available route attempts. Replanning starts from the latest
estimated odometry, with the same cumulative 1,200-tick limit, per-tick
clearance check and simulator collision guard. All controllers must stop.
With `--replan`, only the replanning controller must complete every trial for
the command to exit successfully. Without it, translation feedback must do so.

Replanning completed 11 of 12 trials with the original obstacle and 5 of
12 with the moved obstacle. Seven moved-obstacle trials hit the tick limit.
Reaching a frontier alone does not count as completion: the map must also gain
both free and occupied cells. All 72 runs ended at zero twist. The command
exited 1 because some replanning trials remained incomplete.

The route trace counts ticks turning toward a waypoint before the first
translation, translating, realigning after translation has begun, and facing
the frontier observation direction. Waypoint totals include the starting
cell center. The counts below sum across all routes in each failed run;
`*` marks a route invalidated by a scan.

| Placement | Left/right error | Stationary seed | Waypoints by route | Turn | Translate | Realign | Face |
| --- | --- | ---: | --- | ---: | ---: | ---: | ---: |
| Original | −0.5% / −1.5% | 8191 | 10/11 | 194 | 144 | 847 | 15 |
| Moved | +0.5% / +1.5% | 101 | 3/17*, 65/65, 13/20 | 167 | 945 | 56 | 32 |
| Moved | −1.0% / +3.0% | 101 | 3/17*, 64/64, 11/20 | 157 | 915 | 92 | 36 |
| Moved | +0.5% / +1.5% | 2027 | 3/17*, 64/64, 18/19 | 133 | 989 | 47 | 31 |
| Moved | +3.0% / −1.0% | 2027 | 3/17*, 63/64 | 81 | 792 | 267 | 60 |
| Moved | −1.0% / +3.0% | 2027 | 3/17*, 64/64, 15/18 | 119 | 957 | 89 | 35 |
| Moved | +0.5% / +1.5% | 8191 | 3/17*, 64/64, 15/18 | 137 | 965 | 64 | 34 |
| Moved | −1.0% / +3.0% | 8191 | 3/17*, 64/64, 15/18 | 126 | 957 | 82 | 35 |

Two failures ended 0.154 mm and 0.091 mm from their final waypoint. Tiny
errors can send the original controller back into realignment: it aims
alternately at the waypoint position and the required final heading, using
the same `1e-8` tolerance for meters and radians. The other six failures
spent 915–989 ticks on translation (76–82% of the budget). They all reached
one frontier with 6,384–6,396 free cells (up from 6,159), but only 190–245
occupied cells (down from 298), forcing a third route. At the limit they
still had 1–9 waypoints to finish, including the active waypoint.

### Experimental waypoint deadbands

```sh
blood run burger_explore.main -- --drift-benchmark --imu-calibration-held-out --replan --waypoint-deadbands
```

This adds a fourth controller to each paired trial. It accepts estimated
position within 0.25 mm and estimated heading within 1 mrad while keeping
the translation feedback and stop-turn-go control. Scans use the measured
pose without snapping it to the waypoint. The tick budget, speed limits,
map clearance checks, simulator collision guard, and coverage gate are
the same. All runs must report and stop; only the added controller must
complete every trial for this command to return success.

| Placement | Replanning | Replanning with deadbands |
| --- | ---: | ---: |
| Original | 11/12 | 12/12 |
| Moved | 5/12 | 3/12 |
| Total | 16/24 | 15/24 |

The original-placement timeout recovered in 325 ticks. Nine other
original-placement cases were faster; two +3% / −1% cases became slower
(657 and 656 ticks both rose to 987). On the moved obstacle, the three
completions were faster (439–441 down to 320–326 ticks), but the +3% / −1%
cases at seeds 101 and 8191 regressed from completion to `TickLimit`.
The first route invalidated at a different waypoint, and the replacement
grew from 36 waypoints to 66 and 63, respectively. Neither replacement
frontier satisfied occupied-cell growth. The pre-existing moved-obstacle
timeout 0.091 mm from a waypoint was not recovered; the deadbands produced
a different route, again timing out during final-waypoint corrections.
All 96 runs stopped at zero twist, none reported a collision veto, and the
command exited 1. The deadbands are an experiment: less time spent on
corrections did not reliably improve end-to-end completion.

### Deadbands only at the final waypoint

```sh
blood run burger_explore.main -- --drift-benchmark --imu-calibration-held-out --replan --final-waypoint-deadbands
```

This adds a fourth controller to each trial. It uses the 0.25 mm position and
1 mrad heading deadbands only at the final waypoint of each route. Intermediate
waypoints retain the `--replan` tolerances. The controller uses estimated
odometry, and scans use that pose without snapping to a waypoint. Motion limits,
map clearance checks, the simulator collision guard, the cumulative 1,200-tick
limit, the three-route budget, and the map growth requirement are unchanged.

The table shows motion ticks as `--replan → --final-waypoint-deadbands` for
all 24 trials, grouped by left/right wheel scale error. Numbers are
completions; `limit` means `TickLimit` at 1,200 ticks.

| Obstacle placement | Stationary seed | +0.5% / +1.5% | −0.5% / −1.5% | +3.0% / −1.0% | −1.0% / +3.0% |
| --- | ---: | ---: | ---: | ---: | ---: |
| Original | 101 | 386 → 349 | 657 → 386 | 656 → 618 | 379 → 382 |
| Original | 2027 | 386 → 349 | 959 → 384 | 657 → 615 | 375 → 352 |
| Original | 8191 | 386 → 349 | limit → 384 | 656 → 613 | 375 → 352 |
| Moved | 101 | limit → limit | 441 → 434 | 535 → 533 | limit → limit |
| Moved | 2027 | limit → limit | 439 → 432 | limit → limit | limit → limit |
| Moved | 8191 | limit → limit | 439 → 432 | 534 → 533 | limit → limit |

Completion improved from 11/12 to 12/12 with the original obstacle and stayed
at 5/12 with the moved obstacle, for 16/24 → 17/24 overall. The original
0.154 mm stall recovered in 384 ticks. The moved-obstacle 0.091 mm stall still
timed out, ending 0.181 mm from its final waypoint with 0.697 rad left to turn.
The other six moved-obstacle timeouts remained. All 96 runs ended at zero twist
and none reported a collision veto. The command still exits 1 because the
added controller did not finish every trial. These deterministic room trials
do not establish hardware clearance or exploration reliability in other maps.

### Six additional calibration seeds

For a separate validation run, the only change to the benchmark above was
replacing `HELD_OUT_STATIONARY_SEEDS` in `drift.blood` with `[u64; 6]` values
`[1103, 4001, 7331, 16001, 32003, 65537]`. Motion seed 541, encoder profiles,
obstacle placements, controller settings and safety limits stayed fixed.

| Placement | Replanning | Final-waypoint deadbands |
| --- | ---: | ---: |
| Original | 23/24 | 24/24 |
| Moved | 10/24 | 10/24 |

The additional completion took 384 ticks with seed 1103 and left/right
encoder errors of −0.5%/−1.5%. Of the 33 cases both completed, the
final-waypoint controller used fewer ticks in 31 and more in two. Both
timed out at 1,200 ticks in the remaining 14 cases, all with the moved
obstacle. The benchmark exited 1. All 192 runs including the two other
controllers stopped at zero twist. Varying calibration alone gave little
evidence of improvement for the moved obstacle.

### Experimental shortcuts on long routes

```sh
blood run burger_explore.main -- --drift-benchmark --imu-calibration-held-out --replan --final-waypoint-deadbands --route-shortcuts
blood run burger_explore.main -- --drift-benchmark --imu-calibration-held-out --replan --final-waypoint-deadbands --route-shortcuts --additional-seeds
```

Each command compares shortcuts with final-waypoint deadbands on the same
cases. The shortcut controller follows short routes normally, so it still
scans at each reached waypoint on the initial moved-obstacle route. It only
tries to skip waypoints if the planned cardinal travel alone would take at
least half of the 1,200-tick budget at maximum speed (2.64 m). It picks the
furthest remaining waypoint whose 0.13 m swept disk fits in known free
space from the current estimated odometry position. Overlapping, enlarged
disks certify the whole straight segment, including between samples. If no
shortcut passes, the controller takes the next planned waypoint.

Scans at reached waypoints revalidate the remaining route before further
motion. The per-tick swept blind-zone check, simulator collision guard,
final heading requirement, map growth gate, and tick and route limits
still apply. The simulator's true pose and obstacles are not inputs to
the shortcut check.

| Cases | Obstacle placement | Final-waypoint deadbands | With long-route shortcuts |
| --- | --- | ---: | ---: |
| Original three seeds | Original | 12/12 | 12/12 |
| Original three seeds | Moved | 5/12 | 7/12 |
| Additional six seeds | Original | 24/24 | 24/24 |
| Additional six seeds | Moved | 10/24 | 13/24 |

No completed case regressed. The five recoveries skipped 62–67 waypoints
on the long replacement route, then reached a second frontier and passed
the map growth gate in 982–1,178 ticks. Fewer stops left more time for that
second frontier. Different scan locations also changed the map and the
next route. Four other moved-obstacle timeouts became `UnsafeMotion`: a new
scan invalidated their third and last route before further motion. All 360
runs, including controls,
ended at zero twist, and neither of the two compared controllers reported a
collision veto or a drive error. Both commands still exit 1 because some
trials remain incomplete.

Applying the same shortcut check to every route instead dropped the
moved-obstacle scan counts to 2–4 on the original three seeds. It traded four
recoveries for four regressions there and eight recoveries for nine
regressions on the additional seeds. Applying it only after a frontier had
already failed the growth check saved some time but recovered no completions
in either set. Neither variant was retained.

### Motion noise sensitivity

In a separate run, we varied only the motion seed passed to
`report_calibration` inside `imu_calibration_held_out_benchmark`. For
each seed below, the first `--route-shortcuts` command used the original
stationary seeds (101, 2027, 8191), both placements and four encoder
profiles. No controller tuning changed.

| Motion seed | Original, both controllers | Moved, final deadbands | Moved, shortcuts |
| ---: | ---: | ---: | ---: |
| 271 | 12/12 | 3/12 | 6/12 |
| 9871 | 12/12 | 6/12 | 10/12 |
| 65539 | 12/12 | 3/12 | 8/12 |

Shortcuts recovered 12 timeouts in 912–1,054 ticks and preserved all 48
previous completions with identical tick counts. Of the 12 remaining
failures, ten exhausted the tick budget and two stopped when scans
invalidated the third route. The benchmark exited 1. All 360 runs,
including controls, ended at zero twist without a collision veto or drive
error. These trials vary sensor noise within the same two room layouts.

### Short routes after moving the obstacle

We shifted the moved obstacle's Y interval `[0.24, 0.28]` m by −0.10,
−0.05, +0.05 and +0.10 m, keeping X at `[−0.36, −0.33]` m. Each
placement used the four encoder profiles, stationary seeds 101, 2027 and
8191, and motion seed 541. The longest planned route was 1.00 m, below
the 2.64 m threshold. No waypoints were skipped. These cases check that
enabling shortcuts preserves short routes.

Both controllers completed 45/48 cases with identical motion ticks, scans
and outcomes in every pair. All three failures occurred at −0.10 m. A
scan invalidated the first route, then replanning reported `NoFrontier`
once and `StartBlocked` twice. Translation feedback without replanning
completed 48/48. All 240 runs including controls ended at zero twist
without a reported collision veto or drive error.

Repeating the same comparison at Y offsets of −10, −5, +5 and +10 mm
gave 47/48 completions for each controller. The longest route was 1.55 m.
Again, no waypoints were skipped and all 48 paired reports agreed. At
−10 mm, stationary seed 101 and left/right encoder errors of −1%/+3%,
both controllers stopped after 117 ticks with `NoFrontier`. All 240 runs
ended at zero twist without a reported collision veto or drive error.

### Horizontal obstacle shifts

With Y restored to `[0.24, 0.28]` m, we shifted X by −50, −25, +25 and
+50 mm under the same settings. Shortcuts improved completion from 46/48
to 47/48. Only two cases skipped waypoints, both at −25 mm with encoder
errors of −1%/+3%. Both had previously timed out. Seed 2027 skipped 56
waypoints and finished in 674 ticks. Seed 101 skipped 57 and stopped at
737 ticks when a scan invalidated the third route (`UnsafeMotion`).
The other 46 pairs had identical reports. All 240 runs ended at zero
twist without a reported collision veto or drive error.

### What a completed route measures

Completion means the robot reached a previously selected target, achieved
the requested heading and increased both free and occupied cell counts.
Scans along the route can reveal the unknown cells that made the target
a frontier in the first place.

We checked the target on the current planning grid immediately before
the final approach of each successful run in the two `--route-shortcuts`
commands (72 paired cases, motion seed 541). Starting the frontier planner
at that target would return a one-pose route if the footprint cleared the
map and a cardinal ray reached unknown space within five cells through
free space. No target still qualified at this point.

| Controller | Completions | Both growth thresholds met before final approach | Final scan observed previously unknown cells |
| --- | ---: | ---: | ---: |
| Final waypoint deadbands | 51 | 51 | 29 |
| With shortcuts | 56 | 54 | 33 |

The scanner covers 360°, so a final scan can still reveal cells outside
those four rays. In two shortcut runs the final scan supplied the occupied
cell growth needed to complete. Net growth also includes reclassifying
known cells. These counts alone cannot establish map accuracy.

### Rejected experiment: replacing a target as soon as it loses frontier status

After each intermediate scan we abandoned a clear route if its target
no longer qualified on the estimated grid. Each abandoned route counted
toward the same three-route limit. We kept the 1,200-tick budget, motion
guards, shortcuts and sensor seeds fixed across the 72 pairs above.

| Metric | Existing shortcuts | Replace stale targets |
| --- | ---: | ---: |
| Completed runs | 56/72 | 18/72 |
| Mean initially unknown cells known at stop | 192.6 | 169.1 |
| Mean occupied-cell IoU | 0.6259 | 0.6091 |
| Mean free-cell IoU | 0.9781 | 0.9819 |

All 18 new completions still targeted a frontier before the final approach,
but the policy abandoned 152 routes, lost 38 completions and recovered none.
Coverage uses the unknown cells after the first scan. IoU compares each
run against a replay of its own scans at true poses, so higher free-cell IoU
can coexist with lower coverage. All 144 runs ended at zero twist without
a collision veto or drive error. We kept the existing controller.

### Rejected experiment: correcting each pose against the first scan

We replayed ten exploration recordings twice, with identical scans and
odometry. One replay integrated scans at the odometry poses. The other used
`bros.localization.refine` against a frozen copy of the first scan's grid,
with the surveyed spawn pad added only to that reference. It carried each
accepted correction forward using relative odometry. Both replays used
simulator poses only for scoring. The corrections never steered the robot.

For each of the two obstacle placements above, we recorded one clean run
and four noisy runs using the held-out encoder error pairs, stationary
seed 101 and motion seed 541. Position RMS error increased in **all ten**
replays. Occupied-cell IoU fell in eight. Even with clean odometry, the
matcher introduced 15.2 mm RMS position error on the original layout and
21.5 mm on the shifted layout. Occupied-cell IoU fell from 1.000 to 0.623
and 0.333 respectively.

Yaw RMS error improved in all four noisy shifted runs, but only two of
those runs improved occupied-cell IoU. We kept full-pose correction out
of the controller. The shifted clean capture ended with `NoGrowth`; all
ten captures stopped at zero twist.

We also tried keeping the matcher's heading while discarding its X/Y
estimate. We repeated the ten recordings and added twelve shifted-obstacle
recordings with motion seeds 271, 9871 and 65539. These used the same four
noisy encoder profiles and stationary calibration seed 101. The table gives
unweighted means across recordings, including seven incomplete runs.

| Recordings | Replay | Yaw RMS (mrad) | Occupied-cell IoU |
| --- | --- | ---: | ---: |
| Original ten | Odometry | 12.49 | 0.6663 |
| Original ten | Heading correction | 12.72 | 0.5422 |
| Additional twelve | Odometry | 21.28 | 0.5752 |
| Additional twelve | Heading correction | 11.70 | 0.6230 |

Heading correction reduced yaw error in ten of the twelve additional
recordings and improved occupied-cell IoU in six. In the two clean controls,
occupied-cell IoU fell from 1.000 to 0.380 and 0.467. We kept this variant
offline too. Changing the motion seed within one layout leaves performance
in other rooms unknown.
