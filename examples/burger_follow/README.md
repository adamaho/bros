# Follow a planned Burger route over UDP

Build the two executables from the workspace root into the same directory:

```sh
blood build burger_udp.main -o .blood/burger_udp
blood build burger_follow.main -o .blood/burger_follow
```

Run both in one isolated Linux Docker container, with only loopback and
no access to a physical robot. Start the simulator first to exercise the
retained `/map`:

```sh
docker run --rm --network none -v "$PWD/.blood:/demo:ro" ubuntu:26.04 \
  sh -ec '/demo/burger_udp --multi-peer --map --obstacle & sim=$!
    sleep 0.4
    /demo/burger_follow --simulate
    wait "$sim"'
```

Without `--simulate`, `burger_follow` checks the map, advancing clock and
odometry, and plans the route without creating a command publisher. The
example uses DDS loopback slot 0 with simulator peer slot 1. It accepts
only the simulator's single retained room map with the obstacle at column
45, row 41. The controller uses `bros.navigation.plan`, checks the exact
start and goal connectors, and shortcuts only across clear straight
segments. It rotates in place or translates using bounded velocities,
rechecking clearance from the measured pose before commanding motion.

An invalid sample, lost feedback (150 ms), unsafe segment, or timeout
while following triggers repeated zero commands. Success requires reaching
`(0.50, 0)` in `odom` within 0.015 m, facing +X within 0.05 rad, and
observing stationary odometry with zero twist for at least 100 ms of
advancing simulator time.
