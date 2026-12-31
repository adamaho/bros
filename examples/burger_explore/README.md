# Explore the Burger simulator with live scans

From the workspace root:

```sh
blood run burger_explore.main
blood run burger_explore.main -- --wheel-pose
blood run burger_explore.main -- --drift-benchmark
blood run burger_explore.main -- --drift-benchmark --compare-imu
blood run burger_explore.main -- --drift-benchmark --imu-sensitivity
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
