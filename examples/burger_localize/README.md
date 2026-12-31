# Burger localization observer

`burger_localize` refines one supplied planar lidar pose using the
simulator's retained `/map` and a live `/scan`. Supply a deliberately
perturbed estimate in meters and radians with `--prior X_M Y_M YAW_RAD`.
The stationary simulator starts at `(0, 0, 0)` in `odom`. Use
`--map --obstacle --multi-peer` so the scan and ground-truth map include
the same obstacle and the simulator can discover this observer.

The prior is a pose of `base_scan` in `odom` at the scan's first-ray stamp.
The observer uses [`bros.localization.refine`](../../localization/README.md)
with that prior, the retained map and the scan. Only afterward does it
compare the two estimates with `/odom` at the exact same ROS header
stamp. The static map's stamp is independent of the live stamps.
Simulation odometry reports `odom -> base_footprint`; the Burger scanner
has the same planar origin and yaw as `base_footprint`. The oracle must
report zero twist. No pose, map, or velocity commands are published by
the observer.

The observer uses loopback slot 2 on domain 0 and subscribes to the
simulator at slot 1. DDS keeps one reliable transient-local map, one
best-effort scan, and up to 16 reliable odometry messages. The observer
holds one map, one pending scan, one fit, and up to 16 odometry poses for
the exact-stamp comparison. It exits with status 1 on a validation
failure or if it has no matching input within six seconds. Success
requires both errors to decrease and finish at or below 0.03 m and
0.025 rad; invalid command-line arguments exit with status 2.

## Run in an isolated container

From the workspace root on Linux:

```sh
mkdir -p .blood/burger_localize
blood build burger_udp.main -o .blood/burger_localize/burger_udp
blood build burger_localize.main -o .blood/burger_localize/burger_localize

docker run --rm --network none \
  -v "$PWD/.blood/burger_localize:/demo:ro" ubuntu:26.04 sh -ec '
    /demo/burger_udp --map --obstacle --multi-peer &
    sim=$!
    trap "kill $sim 2>/dev/null || true" EXIT
    sleep 1
    /demo/burger_localize --prior 0.26 -0.17 0.16
    wait "$sim"
  '
```

Starting the observer late exercises the one-time map's transient-local
replay. There is no velocity publisher in the container. The success line
reports the exact shared stamp, the before-and-after XY error, and the
before-and-after absolute yaw error. With the prior above, the isolated
run measured XY error of 310.6 → 5.6 mm and absolute yaw error of
160.0 → 2.5 mrad.

To exercise missing-map failure with live scan and odometry, omit `--map`
while keeping the obstacle:

```sh
docker run --rm --network none \
  -v "$PWD/.blood/burger_localize:/demo:ro" ubuntu:26.04 sh -ec '
    /demo/burger_udp --obstacle --multi-peer &
    sim=$!
    trap "kill $sim 2>/dev/null || true" EXIT
    sleep 1
    status=0
    timeout 8s /demo/burger_localize --prior 0.26 -0.17 0.16 || status=$?
    test "$status" -eq 1
    wait "$sim"
  '
```

Expect `received /map=false /scan=true /odom=true` in the timeout
diagnostic. Run `blood test examples/burger_localize` for focused tests.
