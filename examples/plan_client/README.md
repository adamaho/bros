# ROS 2 GetPlan client probe

This fixed Blood probe calls `/make_plan` (`nav_msgs/srv/GetPlan`) on DDS
domain 0. It uses loopback slots 13 and 14 locally and expects a Blood
server on slots 1 and 2, serving the simulator room in `odom` with a
0.1 m footprint radius.

Build both Blood programs from the repository root. Run them in the same
isolated container so the probe can only reach the simulation server:

```sh
mkdir -p .blood
blood build plan_client.main -o .blood/plan-client
blood build plan_server.main -o .blood/plan-server
docker run --init --rm --network none \
  -v "$PWD/.blood/plan-client:/client:ro" \
  -v "$PWD/.blood/plan-server:/server:ro" \
  ubuntu:26.04 sh -ec '/server --blood-peer & /client'
```

The probe checks three requests from `(0.125, 0.125)`:

1. A route to `(0.625, 0.375)` reaches that cell center.
2. The wall-adjacent goal `(1.975, 0.125)` returns an empty path with zero tolerance.
3. The same goal with `0.2` m tolerance returns a route ending within `0.2` m
   of the requested goal.

Both nonempty routes must start at the requested center and consist of
5 cm cardinal steps in `odom` with footprint clearance from the room walls.
Each request has a five-second deadline shared by discovery, sending, and
waiting for a reply. The probe reports failures with a nonzero exit status.

The local validation tests do not require a running server:

```sh
blood test examples/plan_client/main_tests.blood
```
