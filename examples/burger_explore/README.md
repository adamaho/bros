# Explore the Burger simulator with live scans

From the workspace root:

```sh
blood run burger_explore.main
blood run burger_explore.main -- --wheel-pose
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
