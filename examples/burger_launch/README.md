# Supervised Burger simulation

`burger_launch` starts `burger_udp --multi-peer` and `burger_drive` as
separate supervised processes. It accepts two explicit executable paths
(absolute or relative paths containing `/`) and passes them directly to
Blood's process API. The controller runs in dry-run mode unless you pass
`--simulate` after the executable paths. Append `--turn-left` to turn
in place instead of driving forward.

Run each mode on Linux in a fresh `ubuntu:26.04` container with
`--network none`. The programs use DDS domain 0 and communicate over the
container's loopback interface. No ROS installation or physical robot is
needed.

From the workspace root:

```sh
mkdir -p .blood/burger_launch
blood build burger_launch.main -o .blood/burger_launch/burger_launch
blood build burger_udp.main -o .blood/burger_launch/burger_udp
blood build burger_drive.main -o .blood/burger_launch/burger_drive

# Read odometry without publishing velocity commands.
docker run --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" \
  ubuntu:26.04 /demo/burger_launch /demo/burger_udp /demo/burger_drive

# Drive the isolated simulator about 0.30 m and stop.
docker run --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" \
  ubuntu:26.04 /demo/burger_launch /demo/burger_udp /demo/burger_drive --simulate

# Turn left by 90 degrees using odometry feedback.
docker run --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" \
  ubuntu:26.04 /demo/burger_launch /demo/burger_udp /demo/burger_drive --simulate --turn-left
```

The dry run reports valid `/odom` and the simulator finishes at `x=0`.
With `--simulate`, the controller reports that it reached the target and
sent zero velocity. The simulator finishes near `x=0.30 m` at rest.
With `--simulate --turn-left`, expect zero XY displacement, yaw near
1.571 radians and zero final velocity.

The launcher succeeds only after both children exit with code zero. It
reports spawn errors, failed child exits, or a 15-second timeout as failures,
and stops and reaps any remaining children. Child output is inherited.
