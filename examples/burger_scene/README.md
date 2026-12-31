# Burger scene probe

`burger_scene` is a read-only Blood DDS participant on domain 0, loopback
slot 2, with the Burger simulator as peer slot 1. It never publishes
`/cmd_vel`. It checks the retained time-zero `/map`, including the walls
and the occupied cell at column 45,
row 41. At the first shared live payload stamp it checks that `/odom`
reports the initial stopped pose, all 360 `/scan` ranges agree with the
map geometry, and all 360 packed XYZ `/points` match their scan beams.
It keeps at most one pending sample per live stream alongside the
subscriptions' bounded histories and exits with status 1 on a mismatch
or after a six-second timeout.

From the workspace root on Linux:

```sh
mkdir -p .blood/burger_scene
blood build burger_udp.main -o .blood/burger_scene/burger_udp
blood build burger_scene.main -o .blood/burger_scene/burger_scene

docker run --rm --network none \
  -v "$PWD/.blood/burger_scene:/demo:ro" \
  ubuntu:26.04 sh -ec '
    /demo/burger_udp --multi-peer --map --obstacle --points &
    sim=$!
    trap "kill $sim 2>/dev/null || true" EXIT
    sleep 1
    /demo/burger_scene
    wait "$sim"
  '
```

The delayed probe joins after the simulator's one map publication, so
receiving the map exercises transient-local replay. A successful run
reports the shared live stamp, the obstacle return near 0.20 m (beam 8),
and the wall return at 2 m (beam 0).

Run the focused tests with `blood test examples/burger_scene`.
