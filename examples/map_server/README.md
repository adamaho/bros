# ROS 2 GetMap server

This Blood example serves `nav_msgs/srv/GetMap` on `/map` for 30 seconds.
It returns the simulator's static 82×82 room map in `odom`, with 5 cm cells,
zero simulation timestamps, a free interior, and a one-cell occupied border
by default. `--obstacle` marks column 45, row 41 occupied, matching
`burger_udp --obstacle`. It can be combined with `--blood-peer`.
It uses DDS domain 0 and loopback slots 1 and 2; the stock Fast DDS caller
uses slot 0. With `--blood-peer`, the server instead accepts requests
from a Blood `SerializedClient` on slot 13 and sends replies to slot 14.
Open that client with domain 0, local slot 13 and peer slots 1 and 2.

With `--owned`, `SerializedServer.open_owned` places the request reader,
reply writer and graph writer on one participant in slot 1. The stock
caller or observer uses slot 0. In the isolated container below, start
`/map-server --owned` and run `ros2 node info /map_server --no-daemon`
to see `/map: nav_msgs/srv/GetMap` under Service Servers. This mode accepts
`--obstacle` and excludes `--blood-peer`, which expects two server slots.

With `--discover-peers`, the server uses a single participant on slot 1
and discovers up to eight loopback peers in domain 0. Each client's request
writer and reply reader must share a participant. Start `map-server --discover-peers`
in an isolated Linux container and run
`bros service call /map nav_msgs/srv/GetMap --discover-peers` in the same container. Leave
multicast discovery enabled. Choose only one of `--owned`, `--blood-peer`
and `--discover-peers`.

`--introspection` enables peer discovery and publishes metadata on
`/map/_service_event`. It works with `--obstacle` and excludes `--owned`
and `--blood-peer`. The server leaves the event publisher disabled by default.

To observe events in the concurrent test below, add `--introspection` to
the server command and start this observer before either client:

```sh
ros2 service echo /map nav_msgs/srv/GetMap &
observer=$!
ros2 topic info /map/_service_event --spin-time 2 --no-daemon
```

Check for one publisher and one subscription before sending requests.
After both replies, stop the observer with `kill "$observer"`. Stock
Lyrical reported `REQUEST_RECEIVED` and `RESPONSE_SENT` for each client.
Both clients used sequence number 1, so pair the events using both the
16-byte `client_gid` and `sequence_number`. The `request` and `response`
arrays are empty in metadata-only mode. The service reply still contains
the complete grid.

Build from the repository root:

```sh
mkdir -p .blood
blood build map_server.main -o .blood/map-server
```

To compare concurrent clients, also build `blood build bros_cli.main -o .blood/bros`.
In the Lyrical test below both clients returned the same 21,293-byte response
line. Both grids contained 6,724 cells with value `100` at index 3407.

```sh
docker run --init --rm --network none -i \
  -v "$PWD/.blood/map-server:/map-server:ro" -v "$PWD/.blood/bros:/bros:ro" \
  ros:lyrical-ros-base timeout 20 bash -se <<'SH'
/map-server --discover-peers --obstacle &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
ros2 service call --timeout 10 /map nav_msgs/srv/GetMap '{}' >/tmp/stock &
client=$!
/bros service call /map nav_msgs/srv/GetMap --discover-peers >/tmp/blood
wait "$client"
for file in /tmp/stock /tmp/blood; do
  grep GetMap_Response "$file" >"$file.response"
  sed -E 's/.*data=\[//;s/\].*//' "$file.response" |
    awk -F', ' 'NF != 6724 || $3408 != 100 { exit 1 }'
done
cmp /tmp/stock.response /tmp/blood.response
SH
```

Run the server and a stock ROS 2 Lyrical client in the same isolated container:

```sh
docker run --init --rm --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/map-server:/map-server:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
set -o pipefail
/map-server &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
timeout 12s ros2 service call --timeout 10 /map nav_msgs/srv/GetMap '{}' >/tmp/get-map.txt
grep "GetMap_Response.*frame_id='odom'.*width=82, height=82" /tmp/get-map.txt |
  sed 's/data=\[.*/data=[…]))/'
SH
```

The response has an origin of `(-2.05, -2.05, 0.0)` and 6,724 row-major
cells: `100` on the border and `0` in the interior except for the optional
obstacle. Run the Blood codec and
map tests with:

```sh
blood test nav_msgs/get_map_tests.blood nav_msgs/occupancy_grid_tests.blood sim/map_tests.blood
```
