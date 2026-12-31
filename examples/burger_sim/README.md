# Burger simulation sensor benchmark

From the repository root, build and run the benchmark in release mode:

```sh
mkdir -p .blood
blood build burger_sim.sensor_benchmark.main -o .blood/burger-sensor-benchmark
.blood/burger-sensor-benchmark
```

The three synthetic cases measure handoff for prebuilt `LaserScan` and `Image`
messages. The **Burger pipeline** case generates 4,096 fresh 360-beam scans per
path per trial. Both paths start the same simulated Burger at rest and step it
around a 0.4 m radius circle in the square room, taking one scan every 200 ms of
simulated time. Each scan is published and immediately taken by a single
consumer, which projects it to XYZ `PointCloud2` in `base_scan`.

Before timing, the benchmark checks the complete CDR bytes of every cloud from
both paths against direct projection of the corresponding input scan. In each
timed run it requires a successful take for every publish, checks the cloud
checksum against the reference, and checks that both queues are empty at the
end. The checksum consumes the stamp, width and selected XYZ payload bytes.

The timed window includes drive motion, ray casting, scan allocation, handoff,
projection, checksum and destruction of the per-scan buffers. The Node/Memory
path includes `LaserScan` CDR encoding and decoding. Endpoint and queue setup
and teardown, exact cloud CDR checks, and reporting are outside the timed
window. Each of the six paired trials reverses which path runs first relative
to the preceding pair.

## Burger pipeline results

Blood 0.0.28 (`de7e0ab5`), release build, Linux 7.0.0-48-generic on an Intel
Core i7-7700K, pinned with `taskset -c 5`. Times are medians and min–max ranges
of six trial means. Allocations and allocated bytes per scan were identical
across trials for each path.

| Handoff | Median µs/scan | Trial range (µs/scan) | Allocs/scan | Allocated B/scan |
| --- | ---: | ---: | ---: | ---: |
| SensorQueue | 24.56 | 24.19–28.37 | 3 | 6,006.52 |
| Node/Memory | 24.97 | 24.75–33.68 | 6 | 10,638.52 |

SensorQueue saved three allocations and 4,632 allocated bytes per scan
(44%). It was faster in five of six pairs, but the median time differed by
only 0.40 µs (1.6%) and trial ranges overlapped. The handoff-only cases isolate
costs that are a small part of the full scan and projection workload.

A second build pinned to logical CPU 1 reproduced the allocation counts and
byte savings. Across six more pairs, SensorQueue averaged 23.66–24.02 µs
per scan and Node/Memory averaged 24.08–24.44 µs. All twelve trial checksums
matched. The original CPU 5 trials show why the small timing difference
should be interpreted cautiously.

## Square-room scan optimization

The same benchmark compares `8d2b622` (general segment raycasting for the
square room) with `room_scan` projecting each shared corner once per beam.
Both versions test the four walls in the same order, using the same segment
intersection and sensor range filter. The timings include scan production,
handoff and point-cloud projection.

Build `burger_sim.sensor_benchmark.main` at each revision with Blood 0.0.28
(`de7e0ab5`, store `b6a0044a`), `BLOOD_JOBS=1`, and distinct output paths.
Run the two executables in four pairs, reversing which revision runs first
in alternating pairs. The reported comparison was pinned to logical CPU 3
on a shared Intel Core i7-7700K running Linux 7.0.0-48-generic.

Each cell gives the baseline / optimized median of six trial means, in
µs/scan. The last row is the median of the four run medians.

| Pair | SensorQueue | Node/Memory |
| --- | ---: | ---: |
| 1 | 23.86 / 20.89 | 24.42 / 21.11 |
| 2 | 24.66 / 21.03 | 24.96 / 21.52 |
| 3 | 24.33 / 23.50 | 24.65 / 21.70 |
| 4 | 29.01 / 26.92 | 31.36 / 27.46 |
| Median | 24.49 / 22.27 | 24.81 / 21.61 |

The optimized version was faster in every pair on both paths, with median
reductions of 9.1% for SensorQueue and 12.9% for Node/Memory. Host timing
varied across pairs. Allocation sizes and counts matched the previous
results, and all runs passed the benchmark's cloud CDR and checksum checks
with the same checksum (`1678131202488555`).

The [differential tests](../../sim/lidar_tests.blood) compare complete
`LaserScan` CDR with general raycasting at 3,983 poses, including the moving
Burger trajectory, points on and outside the walls, corners, nearly parallel
rays, blind-zone and sensor range boundaries, an `f32` rounding midpoint, and
large or non-finite coordinates and headings.

## Limits

This is a same-thread, one-reader, immediate-take comparison. It omits wall-clock
pacing, DDS/networking, executor scheduling, backpressure, fan-out and publishing
the output cloud. Allocation figures are cumulative Blood runtime allocations
on the calling thread, not peak memory or process-wide measurements. The smoke
example still uses Node/Memory by default (`--local-scan` is opt-in).
