# Offline Burger scan tracking

This example compares biased wheel odometry with the same odometry corrected
by `bros.localization.refine` against a known map. Everything runs in one
process without ROS nodes, transport, or velocity publishers.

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
monotonic duration per `refine` call (including rejected calls; excluding scan
generation and odometry). These timings depend on the build, machine, and
load; the test checks repeatable errors and fit decisions independently of
timing.

## Limits

- The room and obstacles are static, the map is exact for this scene, and the
  lidar is instantaneous and noiseless outside the scripted dropout. Real
  scans add noise, moving objects, motion distortion, and extrinsic and
  timing errors.
- Refinement searches locally (±0.40 m per grid axis and ±0.24 rad in yaw).
  A longer outage or worse initial prior can leave that window; ambiguous
  geometry can reject a fit or yield an incorrect one. This example provides
  no global relocalization or covariance estimates.
- These results exercise one scripted path and one encoder bias. They do not
  establish live accuracy or a real-time deadline.
