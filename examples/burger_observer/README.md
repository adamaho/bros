# Burger telemetry observer

`burger_observer` is a standalone, read-only Blood participant for the
isolated Burger simulation. It uses DDS domain 0, loopback slot 2, and
simulator peer slot 1. `burger_launch` starts `burger_udp --multi-peer`
on slot 1 and `burger_drive` on slot 0. The observer does not advertise
`/cmd_vel` or send velocity commands.

The observer polls `/clock`, `/odom`, `/scan`, `/tf`, `/imu`, and
`/joint_states` together. It requires at least two distinct, advancing
stamps on each stream at the expected simulation cadence and at least
one payload stamp shared by all six. Streams may start at different
times or miss samples. It also checks the 360-beam `base_scan` geometry
and range values. To succeed, it must see nonzero odometry twist,
followed by a zero-twist interval containing two `/clock` samples at
least 200 ms apart. Invalid telemetry or a 12-second timeout exits with
status 1; a launcher dry run does not produce the required motion.

Pass `--verify-wheels` to also derive odometry from live wheel positions
in `/joint_states` and compare planar pose and twist with `/odom` at
identical payload stamps. The observer buffers at most 32 pending samples
from each stream. It aligns the poses at the first comparable stamp and
realigns after a gap in joint stamps, since the published twist describes
a single tick. This mode requires verified motion and a verified stopped
sample at least 200 ms into the zero-twist interval.

Combine `--discover-peers --verify-wheels` for dynamic discovery without
the retained `/map` check. In the [supervised late-motion run](../burger_launch/README.md#discover-the-simulator-during-motion),
the launcher supplies `--after-stamp-file PATH`, which contains the first
moving simulation tick in nanoseconds. Every observed stream must have
timestamps strictly newer than that tick.

Start `burger_observer --verify-detour` before motion. Run the simulator
with `burger_udp --multi-peer --map --obstacle` and the controller with
`burger_follow --simulate`. This includes the wheel checks. The first
`/odom` sample must be stationary within 0.015 m of the origin facing +X.
During the run, consecutive 20 ms
odometry samples must show the Burger footprint clearing obstacle cell
(45, 41); a missing sample after motion begins fails verification.
After motion, zero twist is accepted only within 0.015 m of (0.50, 0)
and 0.05 rad of yaw zero. The observer requires 200 ms of consecutive
stopped samples there.

For the supervised service-planned detour, `burger_launch` supplies
`--ready-file PATH` along with `--verify-detour`. The observer creates this
file once it has checked a stationary `/odom` baseline near the origin
and compared a matching wheel-derived pose and twist after alignment.
The launcher waits for this signal before starting the follower.
Standalone `--verify-detour` needs no readiness file.

From the workspace root on Linux:

```sh
mkdir -p .blood/observer
blood build burger_observer.main -o .blood/observer/burger_observer
blood build burger_launch.main -o .blood/observer/burger_launch
blood build burger_udp.main -o .blood/observer/burger_udp
blood build burger_drive.main -o .blood/observer/burger_drive
blood build burger_follow.main -o .blood/observer/burger_follow
blood build plan_server.main -o .blood/observer/plan_server

docker run --rm --network none \
  -v "$PWD/.blood/observer:/demo:ro" ubuntu:26.04 \
  /demo/burger_launch /demo/burger_udp /demo/burger_follow /demo/plan_server \
  --plan-service --simulate --verify-detour /demo/burger_observer

run_observer() {
    docker run --rm --network none \
      -e OBSERVER_FLAG="${OBSERVER_FLAG:-}" \
      -v "$PWD/.blood/observer/burger_launch:/burger_launch:ro" \
      -v "$PWD/.blood/observer/burger_udp:/burger_udp:ro" \
      -v "$PWD/.blood/observer/burger_drive:/burger_drive:ro" \
      -v "$PWD/.blood/observer/burger_observer:/burger_observer:ro" \
      ubuntu:26.04 sh -ec '
        /burger_observer ${OBSERVER_FLAG:+"$OBSERVER_FLAG"} & observer=$!
        /burger_launch /burger_udp /burger_drive "$@"
        wait "$observer"
      ' sh "$@"
}

run_observer --simulate
run_observer --simulate --turn-left
OBSERVER_FLAG=--verify-wheels run_observer --simulate
OBSERVER_FLAG=--verify-wheels run_observer --simulate --turn-left
```

Each run uses a fresh container and returns success only when both the
launcher and the observer succeed. Expect the simulator to finish near
0.30 m forward or 1.57 rad left, respectively, with zero final velocity.

Run the observer's focused tests with `blood test examples/burger_observer`.
