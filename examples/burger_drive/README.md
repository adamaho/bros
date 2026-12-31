# Burger odometry drive

Run this example only with `burger_udp` in a fresh Docker container with
`--network none`. Both binaries are pure Blood and need no ROS runtime. The
controller uses DDS domain 0 and loopback slots 0 (controller) and 1
(simulator). With `--multi-peer`, `/burger` supports the controller on slot 0
and an optional observer on slot 2.

From the workspace root on Linux:

```sh
mkdir -p .blood
blood build burger_udp.main -o .blood/burger
blood build burger_drive.main -o .blood/burger_drive

# Dry run: report the first valid /odom pose, without advertising /cmd_vel.
docker run --rm --network none \
  -v "$PWD/.blood/burger:/burger:ro" \
  -v "$PWD/.blood/burger_drive:/burger_drive:ro" \
  ubuntu:26.04 sh -ec '/burger --multi-peer & sim=$!; /burger_drive; wait "$sim"'

# Simulation: drive forward using live /odom feedback, then stop.
docker run --rm --network none \
  -v "$PWD/.blood/burger:/burger:ro" \
  -v "$PWD/.blood/burger_drive:/burger_drive:ro" \
  ubuntu:26.04 sh -ec '/burger --multi-peer & sim=$!; /burger_drive --simulate; wait "$sim"'

# Simulation: turn left 90 degrees in place using live /odom feedback, then stop.
docker run --rm --network none \
  -v "$PWD/.blood/burger:/burger:ro" \
  -v "$PWD/.blood/burger_drive:/burger_drive:ro" \
  ubuntu:26.04 sh -ec '/burger --multi-peer & sim=$!; /burger_drive --simulate --turn-left; wait "$sim"'
```

In the dry run the simulator stays at its initial pose. With `--simulate`,
the controller waits for fresh, advancing `/odom` and `/clock`, and sends
`TwistStamped` on `/cmd_vel` with forward speed capped at 0.1 m/s. It slows
near 0.3 m and sends zero once the XY displacement from the first observed
pose reaches that distance. A small overshoot is possible between samples.
With `--simulate --turn-left`, it sends only positive yaw velocity, capped at
0.6 rad/s. It slows near 90 degrees and stops once the accumulated leftward yaw
reaches the goal. This mode requires a finite, nonzero `/odom` quaternion
with a usable horizontal heading and accounts for yaw wrapping at ±π.
Unusable feedback means a zero command: `/odom` must have the `odom` and
`base_footprint` frames and finite XY coordinates, and both streams must
have valid timestamps and advance within the 150 ms watchdog. Each stream
needs two samples with increasing timestamps at startup and after expiring. The
controller stops and returns a failure status if the goal is not observed
within eight seconds.
