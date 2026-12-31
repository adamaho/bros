# Known-pose occupancy mapping

`bros.mapping.Mapper` integrates `sensor_msgs/msg/LaserScan` into an axis-aligned
`nav_msgs/msg/OccupancyGrid`. Configure the fixed frame, lower-left corner,
resolution, dimensions and load time with `Mapper.new`. For each scan, call
`mapper.integrate(scan, pose)` with the pose of the **scan's sensor frame** in
that fixed frame at `scan.header.stamp`: `SensorPose { x, y, yaw }`, in meters
and radians, with positive yaw turning counterclockwise about +Z.
`mapper.snapshot()` returns an independent copy of the grid; its frame and
origin are fixed, its header stamp is the last accepted scan stamp (initially
the load time), and its `map_load_time` is the original load time.

## Evidence and boundaries

- Cells are row-major: `-1` unknown, `0` free, `100` occupied.
- A finite return in the inclusive sensor range marks its endpoint occupied
  if it lands in the grid. The observed segment from `range_min` up to the
  endpoint clears the cells it passes through. The beam does not carve its
  blind zone or behind the return.
- Positive infinity is a no-return observation: clear from `range_min` up to
  `range_max`, without an occupied endpoint. Use this convention only when
  positive infinity means no obstacle in the measured interval. NaN, negative
  infinity and finite samples outside the sensor range supply no evidence.
- Rays are clipped to the map, including when the sensor is outside. Clipping
  does not create hits. Cell ownership is half-open, including the lower grid
  edges and excluding the upper edges. Clearing requires a positive-length
  crossing; corner-only contacts and numerical slivers do not clear cells.
- Within a scan a hit wins over free evidence in the same cell, regardless of
  beam order. Across scans the latest observation in call order wins, so a new
  unobstructed beam can clear an old hit. Unseen cells keep their previous
  states. Repeating the same scan at the same pose is idempotent.

## Limits

The grid allows up to 1,024 cells on each axis and 65,536 total. A scan allows
up to 4,096 beams; each ray visits at most `width + height` cells and uses
constant work outside the map. Temporary storage is bounded by the beam count.
To preserve cell-scale precision, the sensor offset and maximum range are
limited to 67,108,864 cells and the grid origin must be representable at the
requested resolution. The map has a fixed size and does not recenter.

Scans require finite angle metadata within one turn of zero and finite range
limits with `0 <= range_min < range_max`. The beam angles must form a single
sweep consistent with `angle_max` to float32 rounding tolerance, using a
nonzero increment for multiple beams. Empty scans supply no evidence.
Invalid grid configuration, scan geometry, pose or work limits return a
`MappingError`; rejected scans leave both cells and timestamps unchanged.

This is known-pose mapping, with no localization, SLAM, TF lookup, motion
compensation, or probabilistic confidence model. The caller resolves frame
transforms and uses one planar sensor pose per scan; scan timing offsets and
intensities are unused. The mapper takes no simulator state. The simulator's
room and demo obstacle appear only in tests that exercise scan integration and
verify the reconstructed surfaces and an unobserved region behind the
obstacle.
