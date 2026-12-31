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
writer and reply reader must share a participant. Start `map-server
--discover-peers` in an isolated Linux container and run `bros service call
/map nav_msgs/srv/GetMap --discover-peers` in the same container. Leave
multicast discovery enabled. Choose only one of `--owned`, `--blood-peer`
and `--discover-peers`.

Build from the repository root:

```sh
mkdir -p .blood
blood build map_server.main -o .blood/map-server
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
