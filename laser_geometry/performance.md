# Laser projection allocations

The projector reserves exactly the active field count. For the payload it
counts usable beams in the first 2,048 entries, then reserves space only for
those points. This bounds the initial request at 80 KiB (2,048 × 40 bytes)
even for a large scan, and a sparse prefix pays only for its hits. Points
past that prefix use normal buffer growth.

## Measurement

The comparison uses the unchanged
[XYZ and all-channel benchmarks](../BENCHMARKS.md#blood-laser-projection)
introduced in `73d041b`. They measure projection and the lifetime of the
returned cloud, excluding fixture creation, layout validation, serialization
and transport.

The baseline was a separate detached checkout at `73d041b`. Both checkouts
used Blood 0.0.28 (`de7e0ab5`, `-O3` benchmarks) on a shared Intel Core i7-7700K
with Linux 7.0.0-48-generic (x86-64), pinned to logical CPU 3. For each
benchmark file, four consecutive pairs alternated execution order:
before/after, after/before, before/after, after/before. Each invocation
collected 15 samples per case with a 200 ms warmup target and a 600 ms
total measurement target.

The table reports the median and min–max of the four run medians. Heap bytes
are cumulative allocation traffic per projection. These runs cover the two
synthetic scan sizes; they do not measure the cost of growth beyond the
reserved prefix.

| Projection | Revision | Beams | Median (µs) | Run median range (µs) | Allocs/projection | Heap bytes/projection |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| XYZ | `73d041b` | 360 | 5.52 | 5.19–8.11 | 8 | 8,384 |
| XYZ | Optimized | 360 | 5.68 | 5.05–7.77 | 2 | 4,240 |
| XYZ | `73d041b` | 1,080 | 17.76 | 16.42–23.66 | 10 | 32,976 |
| XYZ | Optimized | 1,080 | 20.82 | 16.10–23.87 | 2 | 10,944 |
| All channels | `73d041b` | 360 | 10.53 | 7.05–11.49 | 12 | 34,144 |
| All channels | Optimized | 360 | 10.74 | 7.02–10.90 | 2 | 11,328 |
| All channels | `73d041b` | 1,080 | 32.52 | 19.74–36.82 | 13 | 66,920 |
| All channels | Optimized | 1,080 | 31.59 | 20.14–31.81 | 2 | 32,928 |

Allocation counts and bytes were identical across the four runs of each
case. Preallocation reduced the count from 8–13 to 2 and cumulative heap
bytes by 49–67%. Median time rose 17.2% for 1,080-beam XYZ; the other medians
changed by less than 3%. Before and after run ranges overlapped in every
case.

## Reproduce

Run from the optimized checkout with `before` pointing to an unused path:

```sh
(
set -e
current=$PWD
before="$current/../bros-laser-allocation-before"
export BLOOD_JOBS=1 TMPDIR="$current/.blood/tmp"
mkdir -p "$TMPDIR"
git worktree add --detach "$before" 73d041b

run_bench() (
  cd "$1"
  taskset -c 3 blood --json bench "$2" --samples 15 --warmup-ms 200 --min-ms 600
)
for target in laser_geometry/project_laser_bench_tests.blood \
              laser_geometry/project_laser_with_options_bench_tests.blood; do
  for checkout in "$before" "$current" "$current" "$before" \
                  "$before" "$current" "$current" "$before"; do
    run_bench "$checkout" "$target"
  done
done
)
```

## Single-pass reservation experiment

The candidate reserves `min(beam_count, 2048) * point_step` bytes on the
first usable hit. An empty result still requires no payload allocation.
The field reservation and packed layouts are the same as at `baf5362`.

The up-front reservation depends on the scan length once any hit survives.
For scans of at least 2,048 beams, one surviving hit requests 24 KiB for XYZ
or 80 KiB with all channels, even though the payload is only 12 or 40 bytes.
The returned buffer retains that capacity. At `baf5362`, one hit in the
counted prefix requests just one point's worth of capacity before allocator
rounding. A hit outside the prefix grows the buffer normally on append.

The same CPU pinning, toolchain, fixtures, alternating pair order and
sampling settings were used against a separate `baf5362` checkout. Both
implementations used two allocations per projection in every measured case.
Times are medians of four run medians, with their ranges in parentheses.

| Projection | Beams | `baf5362` time (µs) | Single-pass time (µs) | `baf5362` heap bytes | Single-pass heap bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| XYZ | 360 | 5.00 (4.97–5.03) | 4.94 (4.93–5.68) | 4,240 | 4,464 |
| XYZ | 1,080 | 14.81 (14.78–15.78) | 14.63 (14.49–16.08) | 10,944 | 13,104 |
| All channels | 360 | 6.81 (6.74–8.22) | 6.49 (6.43–10.39) | 11,328 | 14,928 |
| All channels | 1,080 | 19.84 (19.74–19.87) | 19.26 (19.02–19.82) | 32,928 | 43,728 |

The single-pass median was 1.1–4.6% lower, with three of four pairs faster
in each case. The timing ranges overlapped in all four comparisons, so
the speedup is uncertain. Cumulative heap bytes rose 5–33% on these
fixtures. We kept the bounded prefix count to avoid reserving up to
80 KiB for one hit in a sparse scan.
