# ROS 2 GetPlan server

For the [live Burger follower](../burger_follow/README.md#request-a-path-from-a-separate-blood-process),
use `plan_server --follower` on its own. This mode enables the obstacle,
uses a 0.12 m planning radius to leave tracking clearance, and serves
from slots 3 and 4 to client slots 13 and 14. This leaves slots 0–2
available for the controller, simulator and observer.

This example serves `nav_msgs/srv/GetPlan` on `/make_plan` for 30 seconds.
It uses the simulated room map, a 0.10 m circular footprint radius, and
the [grid planner](../../navigation/README.md). Send planar poses in `odom`
with unit yaw quaternions (`orientation: {w: 1.0}` for zero yaw).
The Path and its cell-center waypoints use the map's `odom` frame and
zero timestamp. The room is empty by default. Pass `--obstacle` to add the
same occupied cell as `burger_udp --obstacle`.

Tolerance must be finite and nonnegative. The server first tries the
requested goal. If the goal is inside the grid but blocked and tolerance is
positive, the server tries the nearest reachable, footprint-clear cell
center within that Euclidean distance (meters) of the requested position.
Invalid poses, blocked starts, out-of-bounds endpoints, and unsuccessful
planning return an empty `odom` Path. Malformed serialized requests are discarded.

The default and `--blood-peer` modes use loopback slots 1 and 2 on domain 0.
By default the server expects stock Fast DDS on slot 0. With `--blood-peer`,
it receives from slot 13 and replies to slot 14. Open a Blood `SerializedClient` with domain 0,
local slot 13, and peer slots 1 and 2. The [Blood client probe](../plan_client/README.md)
checks an exact route, a blocked goal, and a goal reached within tolerance.

Build and test from the repository root:

```sh
mkdir -p .blood
blood build plan_server.main -o .blood/plan-server
blood test examples/plan_server/server_tests.blood
```

Run the server and stock ROS 2 Lyrical client in the same isolated
container. The goal at `x: 1.975` is inside the room but too close to the
wall for the robot. Tolerance `0.11` m reaches the center at `x ≈ 1.875`;
`0.05` m is too small and returns `poses=[]`:

```sh
docker run --init --rm --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/plan-server:/plan-server:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
/plan-server &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
call() {
  timeout 12s ros2 service call --timeout 10 /make_plan nav_msgs/srv/GetPlan \
    "{start: {header: {frame_id: odom}, pose: {position: {x: 1.825, y: 0.025}, orientation: {w: 1.0}}}, goal: {header: {frame_id: odom}, pose: {position: {x: $1, y: 0.025}, orientation: {w: 1.0}}}, tolerance: $2}"
}
call 1.875 0.0 > /tmp/get-plan-exact.txt
grep "GetPlan_Response.*frame_id='odom'.*Point(x=1\.875" /tmp/get-plan-exact.txt
call 1.975 0.11 > /tmp/get-plan-tolerant.txt
grep "GetPlan_Response.*frame_id='odom'.*Point(x=1\.875" /tmp/get-plan-tolerant.txt
call 1.975 0.05 > /tmp/get-plan-blocked.txt
grep "GetPlan_Response.*frame_id='odom'.*poses=\[\]" /tmp/get-plan-blocked.txt
SH
```

To request the obstacle detour with stock ROS 2, start `/plan-server --obstacle`
in the same container and call:

```sh
ros2 service call --timeout 10 /make_plan nav_msgs/srv/GetPlan \
  '{start: {header: {frame_id: odom}, pose: {position: {x: 0.0, y: 0.0}, orientation: {w: 1.0}}}, goal: {header: {frame_id: odom}, pose: {position: {x: 0.50, y: 0.0}, orientation: {w: 1.0}}}, tolerance: 0.0}'
```

The path detours around the occupied cell and returns the start and goal
cell centers as waypoints. The [Blood obstacle probe](../plan_client/README.md)
also checks the short connectors from the exact poses to those centers.

## Concurrent stock ROS 2 and Blood CLI callers

On Linux, `--discover-peers` advertises `/make_plan` under `/plan_server`
on slot 1 in DDS domain 0. It uses multicast discovery for up to eight
loopback clients, each with its request writer and reply reader on one
participant. It accepts `--obstacle` and is a separate mode from
`--blood-peer`, `--multi-client`, and `--follower`.

Use `--introspection` to enable discovery and publish metadata-only events
on `/make_plan/_service_event`. It can be combined with `--discover-peers`
and `--obstacle`; the configured modes do not accept it. Discovery alone
does not advertise the event topic.

To observe events, add `--introspection` to the server command and start
`ros2 service echo /make_plan nav_msgs/srv/GetPlan` in the same container
before either client. For each successful call, match `REQUEST_RECEIVED`
and `RESPONSE_SENT` by both `client_gid` and `sequence_number`. The event's
`request` and `response` arrays are empty; the caller still receives its
planned path.

Build the Blood CLI with `blood build bros_cli.main -o .blood/bros`. Run
both clients in the same isolated container. The stock caller makes a
near-wall request while the Blood caller requests an obstacle detour.
The script checks the last waypoint of each reply and checks that the
detour leaves the starting row. These are planning calls only; they
send no velocity commands.

```sh
docker run --init --rm --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/plan-server:/plan-server:ro" -v "$PWD/.blood/bros:/bros:ro" \
  ros:lyrical-ros-base timeout 20 bash -se <<'SH'
set -o pipefail
/plan-server --discover-peers --obstacle &
server=$!
trap 'kill "$server" ${stock:-} 2>/dev/null || true' EXIT
request() {
  printf '{start: {header: {frame_id: odom}, pose: {position: {x: %s, y: 0.025}, orientation: {w: 1.0}}}, goal: {header: {frame_id: odom}, pose: {position: {x: %s, y: 0.025}, orientation: {w: 1.0}}}, tolerance: %s}' "$@"
}
ros2 service call --timeout 10 /make_plan nav_msgs/srv/GetPlan \
  "$(request 1.825 1.975 0.11)" >/tmp/get-plan-stock.txt &
stock=$!
/bros service call /make_plan nav_msgs/srv/GetPlan --discover-peers --timeout 10 \
  "$(request 0.025 0.525 0.0)" >/tmp/get-plan-blood.txt
wait "$stock"
unset stock
sed -n "/GetPlan_Response.*frame_id='odom'/s/.*Point(x=//p" /tmp/get-plan-stock.txt |
  grep -E '^1\.875[0-9]*, y=0\.02[45][0-9]*,'
grep -E "GetPlan_Response.*frame_id='odom'.*y=-?0\.[1-9][0-9]*," /tmp/get-plan-blood.txt |
  sed 's/.*Point(x=//' | grep -E '^0\.525[0-9]*, y=0\.02[45][0-9]*,'
SH
```

## Two concurrent stock ROS 2 callers

`--multi-client` runs `/plan_server` on one DDS participant (slot 2, domain 0)
and serves two single-participant Fast DDS callers on slots 0 and 1. Add
`--obstacle` to use the demo obstacle with the same 0.10 m footprint.

Run both stock Lyrical callers in one isolated container. Each repeats
its request so both participants stay active while their replies are
checked. One path reaches a goal near the wall within tolerance at `x ≈ 1.875`.
The other detours around the obstacle to `x ≈ 0.525`, leaving the starting row.
After the calls, `node info` uses a freed caller slot to check the service
under `/plan_server`.

```sh
docker run --init --rm --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp -e PYTHONUNBUFFERED=1 \
  -v "$PWD/.blood/plan-server:/plan-server:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
/plan-server --multi-client --obstacle &
server=$!
trap 'kill "$server" ${wall:-} ${detour:-} 2>/dev/null || true' EXIT
call() {
  exec ros2 service call --rate 2 --timeout 10 /make_plan nav_msgs/srv/GetPlan \
    "{start: {header: {frame_id: odom}, pose: {position: {x: $1, y: 0.025}, orientation: {w: 1.0}}}, goal: {header: {frame_id: odom}, pose: {position: {x: $2, y: 0.025}, orientation: {w: 1.0}}}, tolerance: $3}"
}
call 1.825 1.975 0.11 > /tmp/get-plan-wall.txt 2>&1 &
wall=$!
call 0.025 0.525 0.0 > /tmp/get-plan-detour.txt 2>&1 &
detour=$!
wall_path="GetPlan_Response.*frame_id='odom'.*Point\(x=1\.875[0-9]*,"
detour_path="GetPlan_Response.*frame_id='odom'.*y=-?0\.[1-9][0-9]*,.*Point\(x=0\.525[0-9]*,"
for attempt in $(seq 1 120); do
  kill -0 "$wall" "$detour"
  wall_replies=$(grep -Ec "$wall_path" /tmp/get-plan-wall.txt || true)
  detour_replies=$(grep -Ec "$detour_path" /tmp/get-plan-detour.txt || true)
  if [[ $wall_replies -ge 3 && $detour_replies -ge 3 ]]; then
    break
  fi
  sleep 0.1
done
printf 'Wall replies: %s; detour replies: %s\n' "$wall_replies" "$detour_replies"
[[ $wall_replies -ge 3 && $detour_replies -ge 3 ]]
kill -0 "$wall" "$detour"
kill "$wall" "$detour"
wait "$wall" "$detour" 2>/dev/null || true
unset wall detour
ros2 node info /plan_server --no-daemon --spin-time 3 > /tmp/plan-server-info.txt
cat /tmp/plan-server-info.txt
sed -n '/Service Servers:/,/Service Clients:/p' /tmp/plan-server-info.txt |
  grep -E '^[[:space:]]+/make_plan: nav_msgs/srv/GetPlan$'
SH
```
