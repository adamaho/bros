# Burger telemetry observer

`burger_observer` is a standalone, read-only Blood participant for the
isolated Burger simulation. It uses DDS domain 0, loopback slot 2, and
simulator peer slot 1. `burger_launch` starts `burger_udp --multi-peer`
on slot 1 and `burger_drive` on slot 0. The observer does not advertise
`/cmd_vel` or send velocity commands.

The observer polls `/clock`, `/odom`, `/scan`, `/tf`, `/imu`, and
`/joint_states` together. It checks that stamps advance on each stream
at the expected simulation cadence and that all six streams share at
least one payload stamp. Streams may start at different times or miss
samples. It also checks the 360-beam `base_scan` geometry and range
values. To succeed, it must see nonzero odometry twist, followed by
zero-twist samples spanning at least 200 ms of advancing odometry and
simulation clock time. Invalid telemetry or a 12-second timeout exits
with status 1; a launcher dry run does not produce the required motion.

From the workspace root on Linux:

```sh
mkdir -p .blood/observer
blood build burger_observer.main -o .blood/observer/burger_observer
blood build burger_launch.main -o .blood/observer/burger_launch
blood build burger_udp.main -o .blood/observer/burger_udp
blood build burger_drive.main -o .blood/observer/burger_drive

run_observer() {
    docker run --rm --network none \
      -v "$PWD/.blood/observer/burger_launch:/burger_launch:ro" \
      -v "$PWD/.blood/observer/burger_udp:/burger_udp:ro" \
      -v "$PWD/.blood/observer/burger_drive:/burger_drive:ro" \
      -v "$PWD/.blood/observer/burger_observer:/burger_observer:ro" \
      ubuntu:26.04 sh -ec '
        /burger_observer & observer=$!
        /burger_launch /burger_udp /burger_drive "$@"
        wait "$observer"
      ' sh "$@"
}

run_observer --simulate
run_observer --simulate --turn-left
```

Each run uses a fresh container and returns success only when both the
launcher and the observer succeed. Expect the simulator to finish near
0.30 m forward or 1.57 rad left, respectively, with zero final velocity.

Run the observer's focused tests with `blood test examples/burger_observer`.
