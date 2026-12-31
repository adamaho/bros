# Local scan-to-map refinement

`bros.localization.refine(grid, scan, estimate)` takes a known
`nav_msgs/msg/OccupancyGrid`, a `sensor_msgs/msg/LaserScan`, and a
`StampedSensorPose`. The estimate is the XY position and yaw of the scan's
sensor frame in the grid's fixed frame. The result is a refined sensor pose
with the same frame IDs and time; yaw is in `[-π, π)`. Resolve the sensor
extrinsics and obtain an approximate pose before calling.

The estimate's fixed and sensor frame IDs must be distinct and match the
grid and scan respectively. Its stamp must exactly match the scan's first-ray stamp.
The grid header stamp and map load time must be well-formed, but do not
have to match the scan: this is a known, static map. Grid origins may have
planar rotation. Cells `0..25` are free, `65..100` are occupied, and all
other valid values are treated as unobserved. Laser intensities and
nonpositive, nonfinite, or out-of-range returns are ignored.

The matcher compares measured ranges with the distances to the first occupied
cell reached through observed free space. Leaving the map, reaching unobserved
space first, or disagreeing by more than the residual cap incurs the full
penalty. This makes it harder for a few good matches or an unobserved area
to look like a good pose. Acceptance requires at least two thirds of the
sampled ranges to match within `max(0.07 m, 1.5 cells)`. The ambiguity
check compares fits separated from the winner by at least 0.10 m on either
grid axis or 0.12 rad in yaw (less a `1e-9` floating-point allowance in each
unit). It rejects if the alternative's clipped range RMSE is no more than
`max(0.01 m, 0.25 cells)` above the winner's. A winning fit on the search
boundary is also rejected.

## Work limits and limitations

- The window is ±0.40 m on each grid axis and ±0.24 rad about the supplied
  yaw. A fixed coarse lattice and three half-step refinements give a final
  sampling step of 0.0125 m and 0.0075 rad.
- The matcher accepts at most 256 × 256 map cells and 4,096 input ranges.
  It needs at least 12 usable returns and deterministically samples at most
  72; at least one sampled direction must be 20° away from the first.
  There are at most 912 candidate evaluations, each walking at most
  `width + height` cells per sampled ray. Large advertised ranges cannot
  extend traversal beyond the map.
- This is local refinement. If the true pose is outside the window, an
  incorrect interior minimum can still pass. The ambiguity check is sampled
  and can miss alternatives between samples, below the separation thresholds,
  or outside the window. No covariance is estimated.
- The 2D scan is treated as instantaneous at the first-ray stamp. Motion
  during the sweep, tilt, a stale prior, dynamic obstacles, and map
  discretization can degrade or invalidate the fit.
- The function has no simulator, clock, subscription, or motion dependency.
  Only the tests use poses known in advance to generate scans and measure
  pose error.

## Synthetic validation

All four successful cases inject deterministic range jitter (up to 15 mm),
missing returns, and occasional 220 mm outliers. Errors are measured against
the pose used to generate the scan.

| Scene | XY error before → after | Absolute yaw error before → after |
| --- | ---: | ---: |
| Burger room with obstacle, start 1 | 308.1 → 5.0 mm | 170.0 → 5.0 mrad |
| Burger room with obstacle, start 2 | 339.4 → 3.5 mm | 180.0 → 0.0 mrad |
| Burger room with obstacle, start 3 | 292.1 → 9.0 mm | 153.2 → 4.3 mrad |
| Rotated and translated notched room, clockwise scan | 283.2 → 4.6 mm | 145.0 → 2.5 mrad |

Rejection tests cover a single visible wall, identical chambers 10 cm apart,
sparse or narrowly concentrated returns, unknown map evidence, a fit clipped
by the search window, and malformed or oversized inputs. Run
`blood test localization/refine_tests.blood --show-output` to reproduce the
measurements.
