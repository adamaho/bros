# Follow a planned Burger route offline

From the workspace root:

```sh
blood run --release burger_route.main
```

The example adds one occupied cell to `bros.sim.room_map` between the
Burger's start at `(0, 0)` and its goal at `(0.50, 0)` in `odom`.
`bros.navigation.plan` routes around it with a 0.10 m circular footprint.
The controller follows the cell centers, then continues to the exact
goal and faces +X. Two Blood nodes exchange `/odom` and bounded
`geometry_msgs/msg/TwistStamped` commands on `/cmd_vel` over
`Transport.Memory`, at 20 ms simulated intervals.

The virtual cell is a planning obstacle only. It is not added to the
simulator's physical room or lidar model, and the example does not use
sensor data to detect it. The example checks the complete planned segments
against the inflated cell, including both links between exact endpoints
and snapped centers. Each simulated command is either straight motion
or an in-place turn, so the same continuous check covers every actual
step before it is applied. The simulated drive separately handles walls.

On completion or failure, the controller sends zero and checks the next
odometry sample for unchanged pose and zero twist. If stop delivery
fails, the in-process drive is stopped locally and the run fails. Success
also requires the final pose to match the exact goal. No ROS installation,
network, or physical robot is required.
