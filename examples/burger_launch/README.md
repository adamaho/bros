# Supervised Burger simulation

`burger_launch` starts `burger_udp --multi-peer` and `burger_drive` as
separate supervised processes. It accepts explicit executable paths
(absolute or relative paths containing `/`) and passes them directly to
Blood's process API. The controller runs in dry-run mode unless you pass
`--simulate` after the executable paths. Append `--turn-left` to turn
in place instead of driving forward.

For a stationary sensor check, pass the [scene probe](../burger_scene/README.md)
as the second executable and append `--scene`. This starts the simulator
with the obstacle, map and point cloud enabled. The probe checks the scan,
map, odometry and cloud together. This mode rejects `--simulate`.

To request the detour from `/make_plan`, pass `burger_follow`, a third
executable path for `plan_server`, and `--plan-service`. The launcher
starts the simulator with the obstacle map, runs `plan_server --follower`,
and runs `burger_follow --plan-service`. It defaults to a dry run: the
follower validates the service response without sending velocity commands.
With `--simulate`, you can add `--verify-detour /path/to/burger_observer`.
The launcher starts that observer with `--verify-detour` and waits up to
two seconds for a readiness file in a private directory created for that
run. The observer writes it after validating stationary odometry and
matching it against the wheel-derived pose and twist. If readiness never
arrives or the observer exits first, the launcher fails without starting
the follower. The readiness directory is removed on exit.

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
blood build burger_scene.main -o .blood/burger_launch/burger_scene
blood build burger_follow.main -o .blood/burger_launch/burger_follow
blood build plan_server.main -o .blood/burger_launch/plan_server
blood build burger_observer.main -o .blood/burger_launch/burger_observer

# Drive the service-planned detour and independently verify clearance and stop.
# Omit both --simulate and --verify-detour /demo/burger_observer for a dry run.
docker run --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" \
  ubuntu:26.04 /demo/burger_launch /demo/burger_udp /demo/burger_follow \
  /demo/plan_server --plan-service --simulate --verify-detour /demo/burger_observer

# Plan the detour locally and drive to (0.50 m, 0).
# Omit --simulate to validate the map and plan without sending commands.
docker run --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" \
  ubuntu:26.04 /demo/burger_launch /demo/burger_udp /demo/burger_follow --detour --simulate

# Check the stationary scene without a controller.
docker run --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" \
  ubuntu:26.04 /demo/burger_launch /demo/burger_udp /demo/burger_scene --scene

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

The launcher succeeds after the simulator, controller, and any observer
exit with code zero. In service mode it then stops and reaps a still-running
planner, so there is no need to wait for the planner's 30-second run.
Spawn errors, failed child exits (including the planner), and a 15-second
timeout cause failure and stop and reap the remaining children. Child
output is inherited.

## Discover a simulated Burger from a late observer

`--discover-telemetry` starts `burger_udp` alone and waits until it has
published its one-time transient-local `/map` before starting
`burger_observer`. Both processes enable loopback multicast SPDP in domain
0 and start with empty peer lists. Slots 1 and 2 identify their own
listening ports; each learns the other participant through DDS discovery.
The simulated Burger remains stationary.

```sh
mkdir -p .blood/burger_launch
blood build burger_launch.main -o .blood/burger_launch/burger_launch
blood build burger_udp.main -o .blood/burger_launch/burger_udp
blood build burger_observer.main -o .blood/burger_launch/burger_observer
docker run --init --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" \
  ubuntu:26.04 /demo/burger_launch /demo/burger_udp /demo/burger_observer --discover-telemetry
```

The observer checks the retained room map and advancing timestamps on
`/clock`, `/odom`, `/scan`, `/tf`, `/imu`, and `/joint_states`, including a
timestamp common to all six. It reports success only after both checks
pass; the launcher exits nonzero if either process fails.

## Discover the simulator during motion

`--discover-motion --simulate` starts the controller and the dynamic
`burger_udp --discover-peers` simulator. The controller uses fixed DDS
slots 0 (local) and 1 (simulator). It announces its participant through
loopback multicast SPDP so the simulator can find it; `/cmd_vel` is still
matched and sent only to the configured simulator peer.

The simulator writes the payload timestamp of its first moving tick to a
readiness file. Only then does the launcher start the read-only
`burger_observer --discover-peers --verify-wheels` on slot 2 with no
preconfigured peers. The observer requires each of its six live streams to
start after that timestamp and to advance, with a timestamp shared by all
six. It compares wheel-derived pose and twist against `/odom` at matching
timestamps during motion and again at least 200 ms into the stop. All
three processes must succeed.

Run from the workspace root:

```sh
export BLOOD_JOBS=1 TMPDIR=/home/adam/github.com/adamaho/bros/.blood/tmp
mkdir -p .blood/late-motion
blood build burger_launch.main -o .blood/late-motion/burger_launch
blood build burger_udp.main -o .blood/late-motion/burger_udp
blood build burger_drive.main -o .blood/late-motion/burger_drive
blood build burger_observer.main -o .blood/late-motion/burger_observer

docker run --init --rm --pull never --network none \
  -v "$PWD/.blood/late-motion:/demo:ro" ubuntu:26.04 \
  /demo/burger_launch /demo/burger_udp /demo/burger_drive /demo/burger_observer \
  --discover-motion --simulate

docker run --init --rm --pull never --network none \
  -v "$PWD/.blood/late-motion:/demo:ro" ubuntu:26.04 \
  /demo/burger_launch /demo/burger_udp /demo/burger_drive /demo/burger_observer \
  --discover-motion --simulate --turn-left
```

In the isolated runs, the simulator stopped at `x = 0.300060 m` going
straight and `yaw = 1.570899 rad` turning left. The observer compared
wheel-derived pose and twist at 144 and 147 matching stamps, respectively.
Sample counts vary with discovery timing.

## Observe the turn from a third DDS participant

After building the three programs above, add the Blood CLI. The driver
uses slot 0 and the simulator uses slot 1. Each one-shot observer uses
slot 2 and releases it before the next call.

```sh
blood build bros_cli.main -o .blood/burger_launch/bros
docker run --init --rm --network none \
  -v "$PWD/.blood/burger_launch:/demo:ro" ubuntu:26.04 bash -ec '
    cd /demo
    ./burger_launch ./burger_udp ./burger_drive --simulate --turn-left &
    launcher=$!
    observe() {
      ./bros topic echo /odom nav_msgs/msg/Odometry --once \
        --local-slot 2 --peer-slot 1 --field twist.twist.angular.z
    }
    sleep 1
    observe
    sleep 4
    observe
    wait "$launcher"
  '
```

The first reading should be positive during the turn, up to 0.6 rad/s.
The second should be zero after the turn. Each call reads a single
sample, so the exact values depend on startup and discovery timing.
