# Burger simulator grid planning

`bros.navigation.plan(grid, start, goal, footprint_radius)` accepts a
`nav_msgs/msg/OccupancyGrid`, two `geometry_msgs/msg/PoseStamped` endpoints,
and a circular footprint radius in meters. It returns a `nav_msgs/msg/Path`
or a `PlanError`. For the ideal Burger room from `bros.sim.room_map`, use
endpoints in `odom` and a radius of `0.1` m, matching the simulated drive's
wall clearance. A radius of zero uses point occupancy.

`bros.navigation.plan_with_tolerance(grid, start, goal, footprint_radius,
tolerance)` has the same validation and path format. If the in-bounds goal
or its snapped center is blocked and tolerance is finite and positive, the
same bounded search finds the nearest reachable, footprint-clear center
within tolerance. Distance is measured in meters in the grid's world XY
plane, from the original goal position to the center as returned in the
Path. Ties favor the lowest row-major cell index. If no center qualifies,
the planner returns `GoalBlocked`. A clear but disconnected goal still
returns `NoPath`. Nonpositive or nonfinite tolerance uses strict planning.

- Both endpoints must already be in the grid's nonempty frame. No TF lookup
  or time synchronization is performed. The Path and all waypoints copy the
  grid header, including its stamp.
- The grid must have positive dimensions and finite positive resolution,
  and its row-major data length must match its dimensions. Only `0` is
  traversable; `-1` is unknown and `1`–`100` are occupied. Other values are
  invalid for this simulator planner.
- The grid origin is the lower corner of cell `(0, 0)`. It can translate
  and rotate about Z, using a unit yaw quaternion (tolerance `1e-6` on
  unit squared norm and on roll/pitch quaternion components). Endpoints
  must be finite planar poses at the origin's elevation within `1e-6` m.
  After the inverse transform, a grid coordinate within the floating-point
  tolerance of an integer is treated as that integer for bounds and cell
  lookup. Each world axis gets a tolerance of `8 × f64 epsilon` times the
  larger absolute coordinate of the endpoint or origin on that axis. These
  tolerances are projected onto each grid axis using the absolute rotation
  coefficients, divided by resolution, and clamped to `[8 × f64 epsilon,
  1e-8]` cells. The map bounds are half-open:
  lower edges are included, upper edges are excluded, and a point on an
  internal boundary belongs to the higher-index cell. Coordinates beyond
  the tolerance are used as computed. The Path includes both cell centers
  (one pose if both endpoints occupy the same cell). Output poses have
  identity orientation; input headings are not planning constraints.
- A positive-radius disk may not touch blocked cell squares or the grid
  exterior. This is checked at the unsnapped input positions and the grid centers.
  The planner finds the fewest steps through those centers, resolving ties
  by checking neighbors in grid order `+X`, `+Y`, `-X`, `-Y`.
- The map limit is 65,536 cells; each cell is processed at most once by the
  search. At most 8,000,000 candidate cell-square checks are budgeted for
  clearance. Exceeding either bound returns `PlanError.Limit`.

This is an in-process, static-map planner for the simulator. It does not
produce trajectories or validate motion between the exact input poses
and their snapped cell centers. It is not a controller, ROS node, Nav2
replacement, or hardware navigation feature.
