# Explore the Burger simulator with live scans

From the workspace root:

```sh
blood run burger_explore.main
blood run burger_explore.main -- --wheel-pose
blood run burger_explore.main -- --drift-benchmark
blood run burger_explore.main -- --drift-benchmark --compare-imu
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
odometry origin, the estimator integrates that rate into heading. It still
takes the signed forward distance from the mean of the two wheel increments
and projects it along the arc defined by the gyro turn. Encoder errors can
therefore still affect translation, including false travel during a turn.
The estimator uses neither the IMU's orientation or accelerometer nor
simulator poses or encoder calibration factors to correct the estimate.

| Encoder error (left/right) | IMU comparison outcome | Ticks | Scans | Position error | Yaw error | Free IoU | Occupied IoU |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| +1% / −1% | `TickLimit` | 1200 | 10 | 1.56 mm | < 10⁻¹² rad | 1.000 | 1.000 |
| −1% / +1% | `TickLimit` | 1200 | 10 | 0.00284 mm | < 10⁻¹² rad | 1.000 | 1.000 |

The ideal gyro improved pose and map scores for both encoder biases.
Neither corrected run completed exploration, and both stopped at zero
twist.
