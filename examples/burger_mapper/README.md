# Burger known-pose occupancy mapper

`burger_mapper` pairs each 360-beam `/scan` in `base_scan` with an `/odom`
sample at the exact same ROS timestamp, in `odom` with child frame
`base_footprint`. The Burger URDF places the scanner directly above the base
with no relative rotation, so the scanner's XY position and yaw come straight
from odometry. The mapper waits for either arrival order, retaining at most
five unmatched scans and 32 unmatched poses. When a queue fills it evicts its
oldest arrival. A scan older than or equal to the last integrated stamp does
not update the map.

The node publishes a reliable, transient-local `/map` (`nav_msgs/msg/OccupancyGrid`,
KeepLast 1) with 83×83 cells at 5 cm resolution and origin
`(-2.075, -2.075)` in `odom`. The grid starts unknown; only lidar evidence
updates it. This is known-pose mapping: no pose estimation, loop closure,
simulator map subscription, or velocity commands. The node exits with status
1 if it cannot build a map in five seconds. Otherwise it stays up for 20
seconds total, serving its last map even after the simulator exits.

Build from the workspace root:

```sh
mkdir -p .blood
blood build burger_udp.main -o .blood/burger_udp
blood build burger_mapper.main -o .blood/burger_mapper
blood test examples/burger_mapper/mapping_node_tests.blood
```

Run the simulator, mapper, and a stock ROS 2 Lyrical observer on domain 0
in a fresh loopback-only container. The simulator uses slot 1, the mapper
uses slot 2 with configured peers 1 and 0, and stock Fast DDS uses slot 0.
Leave out `--map` on the simulator. Start the observer only after the
simulator exits, so the sample it receives must come from retained history:

```sh
docker run --init --rm --pull never --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -e ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST \
  -v "$PWD/.blood/burger_udp:/burger_udp:ro" \
  -v "$PWD/.blood/burger_mapper:/burger_mapper:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
/burger_mapper & mapper=$!
trap 'kill "$mapper" 2>/dev/null || true' EXIT
timeout 12s /burger_udp --multi-peer --obstacle
timeout 8s ros2 topic echo --no-daemon --once --timeout 6 \
  --qos-reliability reliable --qos-durability transient_local --qos-depth 1 \
  /map nav_msgs/msg/OccupancyGrid \
  --field header --field info --field 'data.[3448]' --field 'data.[3537]' >/tmp/map.txt
grep -Fx 'frame_id: odom' /tmp/map.txt
grep -E '^  (sec|nanosec): [1-9][0-9]*$' /tmp/map.txt
test "$(grep -E '^-?[0-9]+$' /tmp/map.txt)" = "$(printf '100\n-1\n')"
wait "$mapper"
SH
```

Expect frame `odom` and a nonzero scan stamp. The cell at column 45, row 41
(index 3448) is occupied (`100`), and the shadow at column 51, row 42
(index 3537) is unknown (`-1`). The focused Blood tests check these values
from scan and odometry inputs and exercise frame rejection, exact matching,
both arrival orders, and bounded queues.

For dynamic discovery on Linux, start `burger_udp --discover-peers --obstacle`,
then start `burger_mapper --discover-peers` while the simulator is running.
The mapper keeps slot 2 but discovers peers over loopback multicast instead
of configuring slots 1 and 0. Keep Docker's `--network none` and omit
`ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST` so stock Fast DDS announces over
multicast. Run the same `ros2 topic echo` after the simulator exits to read
the retained map.
