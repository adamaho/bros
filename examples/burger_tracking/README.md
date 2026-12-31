# Burger scan tracking

This example compares biased wheel odometry with the same odometry corrected
by `bros.localization.refine` against a known map.

## Offline run

The default runs in one process without ROS nodes or transport.

From the workspace root:

```sh
blood build burger_tracking.main -o .blood/burger_tracking
.blood/burger_tracking
blood test examples/burger_tracking/tracking_tests.blood
```

The Burger drives at 0.18 m/s in a 4 m × 4 m room with two asymmetric
obstacle cells and a 5 cm occupancy grid. It advances in 20 ms ticks: straight
for 2 s, turning at +0.85 rad/s for 4 s, and turning at −0.25 rad/s for 4 s.
A 360-ray scan is taken every 200 ms. Scans 21–23 have no returns to exercise
prediction during a dropout and recovery afterward.

Both estimates start from the same approximate `map` pose (0.14 m, −0.11 m,
−0.10 rad). Simulated wheel positions are scaled by 0.96 on the left and
1.04 on the right before wheel odometry integrates them. At each scan, the
relative odometry transform since the last scan is applied to each tracker's
own pose. The baseline stops there. The refined tracker uses the predicted
pose as its scan-matching prior and carries an accepted correction into the
next prediction. After a rejected fit, it carries the prediction forward.
The simulator's true pose is used only to generate sensor data and score the
estimates. `base_scan` and the wheel odometry base have the same planar pose
in the simulator; their vertical offset is irrelevant to this test.

## Results

Example output from a native build, rounded. Each metric includes all 50
scans, including rejections. XY is Euclidean position error; yaw is the
absolute shortest angular difference.

| Estimate | XY RMS / max / final (m) | Yaw RMS / max / final (rad) |
| --- | ---: | ---: |
| Biased wheel odometry | 0.2934 / 0.6168 / 0.6168 | 0.4431 / 0.8000 / 0.8000 |
| Scan refined | 0.0067 / 0.0199 / 0.0037 | 0.0095 / 0.0515 / 0.0025 |

47 fits were accepted and 3 rejected for insufficient observations, with
tracking recovering on scan 24. The example reports mean and maximum
monotonic duration of prediction and refinement (including rejected calls;
excluding scan generation and odometry). These timings depend on the build,
machine, and load; the test checks repeatable errors and fit decisions
independently of timing.

## Live moving run

Run `--live` only in a fresh Docker container with `--network none`.
The three Blood binaries use DDS domain 0 and loopback peer slots 0
(`burger_drive`), 1 (`burger_udp`), and 2 (`burger_tracking`). Only the existing
[`burger_drive --simulate`](../burger_drive/README.md) controller sends commands.

```sh
mkdir -p .blood/tracking-live
blood build burger_tracking.main -o .blood/tracking-live/burger_tracking
blood build burger_udp.main -o .blood/tracking-live/burger_udp
blood build burger_drive.main -o .blood/tracking-live/burger_drive

docker run --rm --network none \
  -v "$PWD/.blood/tracking-live:/demo:ro" \
  ubuntu:26.04 sh -ec '
    /demo/burger_tracking --live & tracker=$!
    /demo/burger_udp --map --multi-peer & sim=$!
    sleep 0.5
    /demo/burger_drive --simulate & drive=$!
    wait "$tracker"
    wait "$drive"
    wait "$sim"
  '
```

The tracker starts with the same approximate pose as the offline run, in the
simulator map's `odom` frame. It must receive its first `/joint_states` sample
before the wheels move. The same encoder scales apply to the incoming joint
positions, and therefore to their increments. The tracker takes one
transient-local `/map` and integrates wheel measurements up to each `/scan`
timestamp. If joint stamps pass a scan without an exact sample, it skips that
scan. Refinement uses the scan and the wheel prediction; rejected fits carry
the prediction forward.

The tracking run is bounded to 30 estimates and an eight-second observation
window, with bounded DDS queues, one pending scan and at most 50 oracle
samples. At scoring time every estimate must have an exact `/odom` timestamp;
there is no interpolation. The simulator's `/odom` is used only to score
those completed estimates and verify at least 0.20 m of displacement. Success
requires lower RMS in both XY and wrapped yaw, including any rejected fits.
Without `--map` on the simulator the tracker exits nonzero at its deadline
and reports `retained /map=false`.

In one isolated run, all 30 fits were accepted at exact stamps from 0.4 to
6.2 simulated seconds. The Burger moved 0.300 m before stopping. XY RMS fell
from 182.1 mm to 4.3 mm, and wrapped yaw RMS fell from 56.3 mrad to 2.3 mrad.
Omitting `--map` in a second moving run produced the expected timeout with
zero fits even though all three stamped topics were received.

## Limits

- The room and obstacles are static, the map is exact for this scene, and the
  lidar is instantaneous and noiseless outside the scripted dropout. Real
  scans add noise, moving objects, motion distortion, and extrinsic and
  timing errors.
- Refinement searches locally (±0.40 m per grid axis and ±0.24 rad in yaw).
  A longer outage or worse initial prior can leave that window; ambiguous
  geometry can reject a fit or yield an incorrect one. This example provides
  no global relocalization or covariance estimates.
- The live run is specific to the Burger simulator's frames, wheel names,
  unwrapped positions, and 20 ms joint and 200 ms scan cadence. Loss can
  reduce the number of exact matches and cause timeout; missing intermediate
  joint updates merge the increments between the remaining samples. The
  tracker does not handle clock resets, wheel wraps, or a changing map.
- These runs exercise two simulated paths and one encoder bias. They do not
  establish real-robot accuracy or a real-time deadline.
