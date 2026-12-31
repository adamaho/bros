# ROS 2 Lyrical baseline

## Static transform delivery to a late subscriber

The comparison uses the stock Lyrical C++ `tf2_ros/static_transform_publisher`
executable and the Blood `static_transform_publisher --discover-peers` at
`41da227`. Each publishes one reliable, transient-local `/tf_static` sample
with KeepLast(1). Both use the same node name and `map` → `lidar` transform:
translation `(1.25, -2, 3)` m and quaternion `(0.5, 0.5, 0.5, 0.5)` in
`x, y, z, w` order. The stock executable is unmodified; its Fast DDS
profile sets only the participant ID so both publishers use slot 1.

Every trial starts a fresh publisher in a fresh Linux Docker container
with `--network none`, then starts the same Blood subscriber after the
hold. The original batches use 20 pairs, stock first on odd pairs and
Blood first on even pairs. The hold rises from 1.000 to 1.475 s in 25 ms steps to
sample different discovery phases, is identical within each pair, and is
excluded from the measurement. The subscriber uses domain 0, local slot 2,
and a reliable, transient-local KeepLast(100) typed subscription. It
requests a 1 ms sleep after an empty take. In the directed-discovery
configuration, it sends both unicast SPDP to publisher slot 1 and
loopback multicast SPDP so the Blood publisher can discover it. The
slot fixes the discovery address; participant and endpoint matching
still happen on the wire. The multicast-only configuration starts with
no known peer slot and requires a multicast SPDP announcement for initial
peer admission.

The monotonic clock starts immediately before the first discovery poll,
after local socket and subscription setup. It stops after the first decoded
sample passes verification: exactly one transform, matching frame IDs and
all seven transform components, with a positive message stamp older than
subscriber discovery. The elapsed time includes participant and endpoint
discovery, retained delivery, decoding, verification, polling and
scheduling. The original subscriber deadline is 5 s and the watchdog
is 10 s; setup, bad samples, and early publisher exits also count as failed
trials. Separate controls confirmed that the directed subscriber timed
out with no publisher and rejected a publisher sending the wrong
translation.

The batches ran on 2026-12-31 on a shared Intel Core i7-7700K, Linux
7.0.0-48-generic (x86-64). Every container used logical CPU 3; CPU 7 is
its SMT sibling. The stock image contains tf2_ros 0.45.12, rclcpp 32.0.7,
rmw_fastrtps_cpp 9.4.12, Fast DDS 3.6.3 and Fast CDR 2.3.8. Blood release
builds used 0.0.28 (`de7e0ab5`, store `b6a0044a`) and `BLOOD_JOBS=1`.

### Directed discovery

Both publishers delivered a verified retained transform in all 20
trials. Blood's latency was lower in every pair. Latencies are in
milliseconds, with nearest-rank percentiles.

| Publisher | Verified | Timeouts | Other failures | Min | p50 | p95 | Max |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Stock Lyrical C++ | 20/20 | 0 | 0 | 3,006.328 | 3,007.087 | 3,009.024 | 3,011.628 |
| Blood `--discover-peers` | 20/20 | 0 | 0 | 273.060 | 277.395 | 281.734 | 282.296 |

Every verified sample was stamped 0.964–1.484 s before subscriber
discovery. Trial-start host one-minute load ranged from 4.15 to 5.82.

### Multicast-only discovery

Stock C++ verified 0/20 transforms: all 20 trials hit the subscriber's
5 s deadline. Blood verified 20/20, with a minimum of 524.967 ms,
nearest-rank p50 of 530.761 ms, p95 of 535.297 ms, and maximum of
536.977 ms. Every verified sample was stamped 1.019–1.483 s before
subscriber discovery. There were no other trial failures. Trial-start
host one-minute load ranged from 4.02 to 10.32.

This batch used the multicast-only version of the subscriber before
directed discovery was added. The runner was edited during the batch,
which broke the final summary after all 40 trials had logged their
individual exit statuses. The counts above use those statuses.

Original per-trial elapsed milliseconds, in pair order. Stock values
are elapsed times at explicit subscriber timeout, not delivery times.

| Pair | Stock timeout (ms) | Blood verified (ms) |
| ---: | ---: | ---: |
| 1 | 5,000.227 | 536.977 |
| 2 | 5,000.571 | 534.874 |
| 3 | 5,000.561 | 534.630 |
| 4 | 5,000.817 | 534.564 |
| 5 | 5,000.735 | 530.508 |
| 6 | 5,000.845 | 534.186 |
| 7 | 5,000.213 | 526.194 |
| 8 | 5,000.705 | 529.788 |
| 9 | 5,000.502 | 531.701 |
| 10 | 5,000.015 | 534.586 |
| 11 | 5,000.863 | 525.835 |
| 12 | 5,000.343 | 534.366 |
| 13 | 5,001.001 | 535.297 |
| 14 | 5,000.321 | 525.520 |
| 15 | 5,000.071 | 532.221 |
| 16 | 5,000.578 | 524.967 |
| 17 | 5,000.628 | 529.027 |
| 18 | 5,000.992 | 530.565 |
| 19 | 5,000.369 | 530.761 |
| 20 | 5,000.812 | 526.284 |

### 12 s multicast follow-up

Four fresh pairs used the same multicast-only discovery, an extended
12 s subscriber deadline, and a 17 s watchdog. Both publishers
verified 4/4 transforms, with zero subscriber timeouts, watchdog
timeouts, or other failures. All four stock deliveries arrived after
the original 5 s deadline. Host one-minute load at trial start ranged
from 4.12 to 5.64.

| Pair | First | Hold (s) | Stock verified (ms) | Blood verified (ms) |
| ---: | --- | ---: | ---: | ---: |
| 1 | Stock | 1.000 | 5,537.459 | 275.507 |
| 2 | Blood | 1.125 | 5,396.848 | 527.938 |
| 3 | Stock | 1.250 | 5,279.460 | 275.704 |
| 4 | Blood | 1.375 | 5,150.762 | 530.493 |

One fresh stock multicast-only control with the 5 s deadline printed
`subscriber_timeout` at 5,000.221 ms and returned status 3. A separate
control with a forced 1 s watchdog returned status 124 after the
watchdog reported sending `TERM`.

### Packet timing

The passive Blood capture tool recorded one additional fresh trial per
configuration below. Its timing mode uses the SPDP route and flags
inspection from `3954fcf`. These runs are separate from the latency
batches. Packet times are userspace observations on the same monotonic
clock as the subscriber, in milliseconds since its first discovery poll.

| First observed event | Stock multicast-only | Stock directed | Blood multicast-only |
| --- | ---: | ---: | ---: |
| Publisher's unicast participant announcement to reader | 0.436 | 0.400 | 0.979 |
| Reader's `/tf_static` subscription announcement | 2,515.205 | 0.648 | 1.258 |
| Publisher's `/tf_static` publication announcement | 3,101.900 | 100.823 | 0.995 |
| Publisher's first user DATA to reader port 7415 | 5,521.115 | 3,006.847 | 274.454 |
| Reader verified the retained transform | 5,521.518 | 3,007.064 | 274.651 |

Stock answered the multicast-only reader immediately by unicast. The
reader starts without a known peer slot and admits peers from multicast;
the first stock multicast announcement after discovery start appeared
at 2,514.856 ms, followed by the reader's subscription announcement.
Stock's first user DATA arrived about 3.006 s after that subscription
announcement. Directed discovery let the reader announce its subscription
immediately, with a similar wait of about 3.006 s from that announcement
to stock DATA. The capture locates the two delays on the wire; it does
not identify the Fast DDS timer or internal state responsible for the
latter delay.

### Limits

These are end-to-end results for one transform and a Blood reader on
isolated loopback. They include the different discovery, replay and
scheduling behavior of the two publishers and the shared subscriber's
polling delay. The Blood publisher requests a 10 ms sleep between
polls; the stock publisher uses its normal ROS executor and Fast DDS.
The results do not isolate a publish call, predict a physical
network or a stock subscriber, or establish worst-case latency. CPU
affinity pins the trial to one logical CPU without reserving the core.
The batches ran sequentially under different host load, so changes
between batches do not isolate the effect of directed SPDP.

### Reproduce the late-subscriber trials

From the workspace root with Blood 0.0.28, build the publisher and
subscriber. Build the passive capture tool for the packet observations.

```sh
export BLOOD_JOBS=1
mkdir -p .blood/tfbench
blood build static_transform_publisher.main -o .blood/tfbench/publisher
blood build static_transform_publisher.retained_benchmark.main -o .blood/tfbench/subscriber
blood build participant_message_capture.main -o .blood/tfbench/capture
```

Define these Docker orchestration functions in a Bash shell. All
measurement and sample verification are in the Blood subscriber.

```bash
run_tf_trial() {
  local publisher=$1 hold=$2 watchdog=$3 capture=$4 rc=0
  shift 4
  local image=ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5
  mkdir -p .blood/tfbench/captures
  docker run --init --rm --pull=never --network none --cpuset-cpus="${BENCHMARK_CPU:-3}" \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -v "$PWD/.blood/tfbench:/bench:ro" \
    -v "$PWD/.blood/tfbench/captures:/captures" "$image" bash -ec '
      publisher=$1 hold=$2 watchdog=$3 capture=$4
      shift 4
      pid= capture_pid=
      cleanup() {
        for child in "$pid" "$capture_pid"; do
          if [[ -n $child ]]; then
            kill -KILL "$child" 2>/dev/null || :
            wait "$child" 2>/dev/null || :
          fi
        done
      }
      trap cleanup EXIT
      if [[ -n $capture ]]; then
        capture_log="/captures/$capture"
        /bench/capture --discovery-timing > "$capture_log" &
        capture_pid=$!
        for attempt in {1..40}; do
          if grep -qx ready "$capture_log"; then break; fi
          kill -0 "$capture_pid"
          sleep 0.025
        done
        grep -qx ready "$capture_log"
      fi
      args=(--frame-id map --child-frame-id lidar --x 1.25 --y -2 --z 3
            --qx 0.5 --qy 0.5 --qz 0.5 --qw 0.5
            --ros-args -r __node:=static_transform_publisher)
      if [[ $publisher == stock ]]; then
        cat > /tmp/slot.xml <<\XML
<dds xmlns="http://www.eprosima.com/XMLSchemas/fastRTPS_Profiles">
  <profiles>
    <participant profile_name="benchmark_slot" is_default_profile="true">
      <rtps><participantID>1</participantID></rtps>
    </participant>
  </profiles>
</dds>
XML
        FASTDDS_DEFAULT_PROFILES_FILE=/tmp/slot.xml \
          /opt/ros/lyrical/lib/tf2_ros/static_transform_publisher "${args[@]}" &
      else
        /bench/publisher --discover-peers "${args[@]}" &
      fi
      pid=$!
      sleep "$hold"
      if ! kill -0 "$pid" || ! grep -q ":1CF4 " /proc/net/udp || ! grep -q ":1CF5 " /proc/net/udp; then
        echo publisher_setup_failed >&2
        exit 1
      fi
      rc=0
      timeout --verbose --kill-after=2s "${watchdog}s" /bench/subscriber "$@" || rc=$?
      if ! kill -0 "$pid"; then
        echo publisher_exited_during_trial >&2
        exit 1
      fi
      exit "$rc"
    ' trial "$publisher" "$hold" "$watchdog" "$capture" "$@" || rc=$?
  case $rc in
    0) echo 'trial_exit 0 verified' ;;
    3) echo 'trial_exit 3 subscriber_timeout' ;;
    124) echo 'trial_exit 124 watchdog_timeout' ;;
    137) echo 'trial_exit 137 killed (check watchdog diagnostics)' ;;
    *) printf 'trial_exit %d failure\n' "$rc" ;;
  esac
  return "$rc"
}

run_tf_pairs() {
  local count=$1 step=$2 watchdog=$3 pair hold publisher load failures=0
  local -a order
  shift 3
  for ((pair=1; pair<=count; pair++)); do
    printf -v hold '1.%03d' "$(((pair - 1) * step))"
    order=(stock blood)
    if ((pair % 2 == 0)); then order=(blood stock); fi
    for publisher in "${order[@]}"; do
      read -r load _ < /proc/loadavg
      printf 'trial %d %s hold=%s host_load1=%s\n' "$pair" "$publisher" "$hold" "$load"
      run_tf_trial "$publisher" "$hold" "$watchdog" "" "$@" || failures=$((failures + 1))
    done
  done
  printf 'failed_trials %d\n' "$failures"
  ((failures == 0))
}
```

Use the following commands for the original workloads and the separate
12 s and packet diagnostics. A batch returns nonzero if any trial fails;
it still runs all requested trials.

```bash
run_tf_pairs 20 25 10
run_tf_pairs 20 25 10 --multicast-only
run_tf_pairs 4 125 17 --multicast-only --deadline-12s

run_tf_trial stock 1.000 17 stock-multicast.log --multicast-only --deadline-12s
run_tf_trial stock 1.000 17 stock-directed.log --deadline-12s
run_tf_trial blood 1.000 17 blood-multicast.log --multicast-only --deadline-12s

# Explicit subscriber timeout and forced watchdog controls.
run_tf_trial stock 1.000 10 "" --multicast-only
run_tf_trial stock 1.000 1 "" --multicast-only --deadline-12s
```

The commands default to logical CPU 3 (`BENCHMARK_CPU` overrides it) and
expect the pinned Lyrical image locally. A `verified` line contains
elapsed time, sample age at discovery, and the discovery start on the
monotonic clock, all in nanoseconds. `subscriber_timeout` returns status
3 from Blood; status 124 comes from the outer `timeout` watchdog.
Packet logs in `.blood/tfbench/captures` use the same monotonic clock.
The columns are clock nanoseconds, record kind, source GUID prefix, UDP
source port, destination IPv4 bytes in hex, UDP destination port, RTPS
DATA flags, and writer entity ID. Capturing requires `CAP_NET_RAW`.

## TF2 LookupTransform action round trips

One persistent Blood client per trial sent 200 measured requests after
readiness and warmup. All 1,600 measured calls across four pairs returned
the expected transform. With the default 10 ms client polling interval,
both servers had a median near 20.4 ms. The Blood server had a higher
99th percentile in every pair.

| Server | Trial p50 range | Trial p99 range |
| --- | ---: | ---: |
| Lyrical C++ `tf2_ros/buffer_server` | 20.354–20.448 ms | 21.121–22.647 ms |
| Blood `buffer_server` | 20.372–20.399 ms | 30.587–30.791 ms |

These timings include action traffic, polling and scheduling on a shared
host after discovery. The Blood server also requested a 10 ms sleep
between polls. See the [trial results and commands](examples/buffer_server/README.md)
for CPU contention, fixture differences and timing boundaries.

A separate [polling experiment](examples/buffer_server/README.md#polling-sensitivity)
verified 7,200 calls across 36 trials. Reducing the Blood client and server
polling intervals from 10 ms to 1 ms reduced the Blood p99 range from
30.418–30.822 ms to 3.518–3.995 ms. With the same 1 ms client, stock C++
measured 2.393–5.163 ms and had a lower p99 in four of six blocks. Faster
polling used a larger average share of one CPU during the shorter trials.
The defaults remain at 10 ms.

## Single Loopback subscriber wakeups

`WaitSet.wait_loopback_subscription` is an opt-in wait for a single
subscription in the primary slot of `dds.Loopback`. It uses Blood's
`std.sys.Poll` for early discovery and user socket wakeups, then runs the
normal readiness scan. Other slots and unavailable pollers use the
regular sleep path.

For repeated waits on the same reader, install `LoopbackWait.Reuse(set, id)`
inside the corresponding `dds.Loopback` scope and call `LoopbackWait.wait`.
The layer registers lazily on a nonzero wait and closes any cached poller
at scope exit. Each wait still checks the subscription ID and computes
its own deadline.

Both socket paths keep the 1 ms backstop. `Poll.wait` can be interrupted by
its ambient Blood task scope, but the ROS context owns a separately
cancellable `CancelSource` and `Poll.wait` has no argument for that
source. Guard triggers also use a separate readiness flag. DDS needs
progress without incoming traffic for discovery retransmissions and
peer expiry; socket readiness alone cannot drive those operations.

The comparison used a fresh Ubuntu 26.04 container per trial, pinned to
logical CPU 3 of an Intel i7-7700K. Each block ran all three modes and
rotated their order. Each trial used the same two tasks and best-effort
UDP endpoints; the writer sent 3,000 measured messages with a requested
2 ms interval, and the reader verified their order. Latency runs from
immediately before publish to wait readiness. CPU time is process-wide
user plus system time, including setup, warmup, and teardown.

All 54,000 samples in the six measured blocks arrived in order. These
trials preceded the task-scope cancellation fix. Values below are medians
across trials, with the trial range in parentheses.

| Wait mode | p50 (µs) | p99 (µs) | CPU time (s) |
| --- | ---: | ---: | ---: |
| 1 ms sleep polling | 546 (535–550) | 1113 (1103–1201) | 0.456 (0.429–0.559) |
| UDP poller opened per wait | 87 (58–121) | 167 (119–198) | 0.524 (0.399–0.691) |
| UDP poller and events reused | 71 (56–114) | 154 (127–282) | 0.446 (0.401–0.660) |

Reuse cut median CPU time by 15% compared with per-wait polling and took
less CPU time in five of six blocks. An initial six-block comparison
against the original per-wait implementation also favored reuse in five
blocks. Both socket modes reduced latency compared with sleep polling;
reuse had the highest socket-mode p99 in one final trial.

```sh
export TMPDIR="$PWD/.blood/tmp" BLOOD_JOBS=1
mkdir -p "$TMPDIR"
blood build udp_latency.main -o "$TMPDIR/udp-latency-wait"
for mode in poll events reuse events reuse poll reuse poll events \
    reuse events poll poll reuse events events poll reuse; do
  printf '%s\n' "$mode"
  docker run --init --pull never --network none --cpuset-cpus 3 --rm \
    -v "$TMPDIR/udp-latency-wait:/wake:ro" ubuntu:26.04 bash -ec '
      TIMEFORMAT="real=%R user=%U sys=%S"
      time timeout -k 2s 25s /wake --wait-"$1"
    ' trial "$mode" || break
done
```

### Follow-up after task-scope cancellation handling

At `0f27e92`, all 54,000 samples arrived in order in a second six-block
comparison. The same three modes ran as separate processes in one isolated
Ubuntu 26.04 container pinned to CPU 3, using all six permutations in this
order: `reuse events poll`, `events poll reuse`, `poll reuse events`,
`poll events reuse`, `reuse poll events`, `events reuse poll`.

| Wait mode | Median trial p99 (µs) | Trial p99 range (µs) | Median process CPU (ms) |
| --- | ---: | ---: | ---: |
| 1 ms sleep polling | 1,118.4 | 1,092.5–1,199.9 | 465.5 |
| UDP poller opened per wait | 193.7 | 162.4–295.0 | 640.5 |
| UDP poller and events reused | 165.4 | 121.2–352.3 | 595.0 |

Reuse again reduced median p99 latency relative to sleep polling, but
consumed 28% more median CPU time. It used less CPU than opening a poller
per wait in three of six blocks. The CPU advantage varied across runs;
these measurements do not isolate the cost of the cancellation fix.

## Streaming MCAP Zstd on a Burger recording

Use the [stock Burger recording procedure](README.md#check-a-stock-recording-of-the-simulated-room)
to obtain the input MCAP. The benchmark rewrites the same messages, in file
order, using a 256 KiB chunk limit in both modes. It builds ROS 2 schemas for
the Burger topics and compares every message's channel, sequence, timestamps
and CDR bytes after reading each output back.

```sh
export TMPDIR="$PWD/.blood/tmp" BLOOD_JOBS=1
mkdir -p "$TMPDIR"
run=$(mktemp -d "$TMPDIR/mcap-bench.XXXXXX")
blood build bag_writer_probe.benchmark.main -o "$run/bag-writer-benchmark"
taskset -c 3 "$run/bag-writer-benchmark" "$capture/burger.mcap" "$run/bags" \
  | tee "$run/timings.log"
```

Each mode overwrites one file 50 times per batch, with six batches and
alternating mode order. The benchmark verifies the final write and reports
average nanoseconds per write for each batch.
This measures open/truncate through close on the `TMPDIR` filesystem,
excluding input parsing and output verification; it includes the effect of
writing fewer bytes.

On CPU 3 of an Intel Core i7-7700K with `TMPDIR` on ext4, the input was a
Lyrical capture with 2,390 messages on ten topics (SHA-256
`bf5c7f9ce0e8fbd446e83e917499f1c603c217c5f744dc051b65e88f90de020f`).
Both outputs had four chunks. The native run produced:

| Mode | File bytes | Median per file | Range across batch means |
| --- | ---: | ---: | ---: |
| Uncompressed | 1,007,673 | 25.84 ms | 12.95–53.83 ms |
| Zstd | 102,240 | 6.31 ms | 1.63–8.69 ms |

Zstd reduced the file size by 89.9%. Stock Lyrical rosbag2 0.33.5
reported 2,390 messages in the Zstd file and published `/scan` and `/odom`
in a `--network none` container using `ros2 bag play --message-order received`.
The measured wall times depend on the filesystem and host load.

## Burger exploration under encoder and gyro errors

```sh
blood run burger_explore.main -- --drift-benchmark --imu-calibration-stress
```

This [offline Burger simulation](examples/burger_explore/README.md) uses a
fixed stationary calibration sequence and varies motion noise across seeds
137, 541 and 1729. Opposing wheel scale errors have different magnitudes,
so the errors no longer cancel during straight motion.

| Estimator | Encoder errors (left/right) | Completed | Scans per run | Change in free / occupied cells |
| --- | --- | ---: | ---: | ---: |
| Raw gyro | Both profiles | 0/6 | 1 | 0 / 0 |
| Gyro with measured bias subtracted | Both profiles | 0/6 | 1 | 0 / 0 |
| Wheel-assisted | +1.5% / −0.5% | 0/3 | 8 | +140 / +5 |
| Wheel-assisted | −1.5% / +0.5% | 3/3 | 11 | +135 / +10 |

All 18 trials stopped at zero twist. The command exits 1 because three
wheel-assisted trials hit the 1,200-tick limit. Each map is compared with
its own scans replayed at true poses. A run with only the startup scan can
score perfect map overlap without exploring any new cells.

The [translation feedback comparison](examples/burger_explore/README.md#non-cancelling-encoder-stress-and-translation-feedback)
uses `--imu-calibration-stress-feedback` in place of `--imu-calibration-stress`.
The controller estimates the ratio of measured to commanded straight-line
speed and reduces the final approach speed to avoid overshooting a waypoint.
All six wheel-assisted runs reached one frontier within the same tick budget.
The previously stalled profile finished in 340 ticks; the other took 383.
These trials vary gyro noise in one room with two fixed encoder profiles.

In the [held-out trials](examples/burger_explore/README.md#held-out-translation-feedback),
replanning completed 16 of 24 cases. A separate experiment ranked the same
breadth-first routes by travel time, including turns at 2.84 rad/s and
translation at 0.22 m/s. It also completed 16 of 24 cases. All 48 runs
stopped at zero twist. Only one trace changed: with the moved obstacle,
+0.5% / +1.5% encoder errors and seed 101, the replacement route took 914
ticks instead of 943. Both trials still reached the 1,200-tick limit.
Occupied-cell IoU fell from 0.552 to 0.422 against each run's own true-pose
replay. The selector added computation without improving completion, so the
planner retains its original frontier selection.

## Blood laser projection

`blood bench` measures one projection and the lifetime of its returned
`PointCloud2`, including a byte read into a checksum. Fixture creation and
validation of the header, field layout and packed points happen before the
timed loop. The synthetic scans span one turn and repeat a 12-beam pattern:
one infinite range, one below minimum, one at 4 m and nine between 2 and
2.75 m. At 360 and 1,080 beams, XYZ retains 300 and 900 points respectively
(12 bytes/point). The options benchmark uses a 4 m exclusive cutoff and
requests intensity, index, distance, timestamp and viewpoint. It retains
270 and 810 points (40 bytes/point).

The XYZ comparison copies the same benchmark file into the `c6376d0`
checkout, before the channel-options change (`8eb381e`, integrated as
`d4c0edd`). At `a55cb01`, XYZ delegates to the shared projector introduced
in `1e0748c`. The channel runs measure `a55cb01` only. These are in-process
Blood measurements on synthetic scans; they exclude serialization and
transport.

Both checkouts used Blood 0.0.28 (`de7e0ab5`, `-O3` benchmarks) on a shared
Intel Core i7-7700K with Linux 7.0.0-48-generic (x86-64), pinned to logical
CPU 3. Four consecutive XYZ pairs alternated which revision ran first:
before/current, current/before, before/current, current/before. Four
channel runs followed. Each invocation collected 15 samples per case
with a 200 ms warmup target and a 600 ms total measurement target.

The table reports the median and min–max of the four run medians.
Allocation counts and cumulative heap bytes per projection were identical
across the four runs of each case.

| Projection | Revision | Beams | Median (µs) | Run median range (µs) | Allocs/projection | Heap bytes/projection |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| XYZ | `c6376d0` | 360 | 5.10 | 5.05–5.25 | 8 | 8,384 |
| XYZ | `a55cb01` | 360 | 5.11 | 5.06–8.03 | 8 | 8,384 |
| XYZ | `c6376d0` | 1,080 | 15.30 | 14.89–16.09 | 10 | 32,976 |
| XYZ | `a55cb01` | 1,080 | 15.39 | 14.96–22.49 | 10 | 32,976 |
| All channels | `a55cb01` | 360 | 7.29 | 7.11–11.89 | 12 | 34,144 |
| All channels | `a55cb01` | 1,080 | 20.01 | 19.78–33.19 | 13 | 66,920 |

XYZ allocation counts and heap bytes matched between revisions at both
sizes. XYZ timing medians differed by less than 1% at both sizes, within
the observed run-to-run variation.

### Reproduce the laser projection runs

From the repository root, use two detached worktrees and the benchmark
files from `e45c17c`. Run the benchmarks sequentially:

```sh
(
set -e
current="$PWD/../bros-laser-current"
before="$PWD/../bros-laser-before"
xyz=laser_geometry/project_laser_bench_tests.blood
channels=laser_geometry/project_laser_with_options_bench_tests.blood
export BLOOD_JOBS=1 TMPDIR="$PWD/.blood/tmp"
mkdir -p "$TMPDIR"
git worktree add --detach "$before" c6376d0
git worktree add --detach "$current" a55cb01
git show "e45c17c:$xyz" > "$current/$xyz"
git show "e45c17c:$channels" > "$current/$channels"
cp "$current/$xyz" "$before/$xyz"

run_bench() (
  cd "$1"
  taskset -c 3 blood --json bench "$2" --samples 15 --warmup-ms 200 --min-ms 600
)
for checkout in "$before" "$current" "$current" "$before" \
                "$before" "$current" "$current" "$before"; do
  run_bench "$checkout" "$xyz"
done
for run in 1 2 3 4; do
  run_bench "$current" "$channels"
done
)
```

## Split and owned Blood GetParameters clients against stock C++

The default `parameter_loopback --client blood_parameters --benchmark`
uses separate request and reply DDS sessions at local slots 1 and 2.
Adding `--owned-client` uses `SerializedClient.open_owned` with both
endpoints and a ROS graph writer on one participant at local slot 1.
Both connect to the stock C++ participant at slot 0, with reliable DDS
history depth 10. `--owned-client` is a benchmark option for the stock
peer; `--blood-peer` and `--owned-peer` continue to select server routing
for the default split client.

Both modes finish discovery, make 10 warmup calls, then time 1,000 calls
with one request outstanding. Timing starts before request encoding and
ends after correlated reply decoding and boolean type validation. Each
mode requests a 100 µs sleep after an empty reply poll. `--expect-true`
also checks that every warmup and measured reply contains
`use_sim_time=true`, outside the timing window.

All eight trials passed validation on all 10 warmup and 1,000 measured
calls (8,080 replies total). The table shows per-trial nearest-rank
percentiles in execution order.

| Pair | Client | Completed | p50 (µs) | p95 (µs) | p99 (µs) |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | Split | 1,000 | 174.896 | 198.945 | 210.552 |
| 1 | Owned | 1,000 | 177.412 | 210.275 | 223.367 |
| 2 | Owned | 1,000 | 176.742 | 209.838 | 247.075 |
| 2 | Split | 1,000 | 175.786 | 207.465 | 235.992 |
| 3 | Split | 1,000 | 175.341 | 206.145 | 229.199 |
| 3 | Owned | 1,000 | 176.455 | 178.863 | 209.733 |
| 4 | Owned | 1,000 | 176.453 | 177.908 | 208.929 |
| 4 | Split | 1,000 | 175.050 | 185.891 | 210.056 |

Split p50 was 0.956–2.516 µs lower in these four pairs. Owned p95 and p99
were higher in pairs 1–2 and lower in pairs 3–4. These loopback timings
include client polling and scheduling and compare two complete client
paths. They cannot isolate the cost of participant count or graph
publication, and they do not measure concurrent calls or a physical
network.

The runs took place on 2026-12-31 on a shared Intel Core i7-7700K running
Linux 7.0.0-48-generic (x86-64). Each fresh `--network none` container was
pinned to logical CPU 3 without reserving it; CPU 7 shares its physical
core. The batch held the shared native-build lock, but a Blood process
appeared in every trial-start snapshot, including one runnable on CPU 3.
One-minute host load ranged from 2.61 to 2.67 at trial starts. The release
executable was built with `BLOOD_JOBS=1`, Blood 0.0.28 (`de7e0ab5`, store
`b6a0044a`), and had SHA-256
`7d5f7d7154a309b73c9e95e086afb76cb19d2a90b214027c47382fa4d0e7cfd8`.
The pinned Lyrical image uses tf2_ros 0.45.12, rclcpp 32.0.7,
rmw_fastrtps_cpp 9.4.12, Fast DDS 3.6.3, and Fast CDR 2.3.8.

### Reproduce the client comparison

From the workspace root, build `parameter_loopback.main` with Blood 0.0.28:

```sh
export BLOOD_JOBS=1
mkdir -p .blood
blood build parameter_loopback.main -o .blood/parameters
```

Use a fresh container per trial, keeping the stock node, DDS domain, and
CPU affinity fixed. Alternate which client runs first within each pair:

```sh
(
set -e
image=ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5
for client in split owned owned split split owned owned split; do
  docker run --init --rm --pull=never --network none --cpuset-cpus=3 \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -v "$PWD/.blood/parameters:/parameters:ro" \
    "$image" bash -ec '
      /opt/ros/lyrical/lib/tf2_ros/static_transform_publisher \
        --frame-id map --child-frame-id odom --ros-args \
        -r __node:=blood_parameters -p use_sim_time:=true &
      pid=$!
      trap "kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true" EXIT
      client_args=(--client blood_parameters --benchmark)
      if [[ $1 == owned ]]; then client_args+=(--owned-client); fi
      /parameters "${client_args[@]}" --expect-true
      kill -0 "$pid"
    ' benchmark "$client"
done
)
```

## Single-service Blood GetParameters servers and stock C++

The same `parameter_loopback` executable serves one `GetParameters` service
in two modes: `SerializedServer.open` (split request and reply participants)
and `SerializedServer.open_owned` (one participant with both endpoints and a
ROS graph writer). Both modes use DDS history depth 10 and the same request
decoder, `Node.handle_get_parameters` lookup, response encoder, correlated
send, and requested 100 µs sleep after each server poll. Both answer
`/blood_parameters/get_parameters` with `use_sim_time=true`. The stock C++
baseline is the same stock node and executor as in the paired measurements
below; only its `GetParameters` service is exercised.

The client and timing window are unchanged from the paired measurements:
discovery, 10 warmup calls, 1,000 measured calls one at a time from request
encoding through correlated reply decoding and boolean type validation.
The client requests a 100 µs sleep after an empty reply poll and validates
that the value is `true` outside the timing window. Only the DDS slots
vary. The Blood client uses local slots 13/14 for split and owned servers;
it targets server slots 1/2 for split and slot 1 for both legs for owned.
For the stock server it uses local slots 1/2 and targets slot 0.

All nine trials completed 10 warmup calls and 1,000 measured calls.
Rows show per-trial nearest-rank percentiles in execution order.

| Round | Server | Completed | p50 (µs) | p95 (µs) | p99 (µs) |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | Split | 1,000 | 172.182 | 309.965 | 319.424 |
| 1 | Owned | 1,000 | 189.945 | 312.171 | 319.563 |
| 1 | Stock C++ | 1,000 | 175.713 | 433.321 | 511.252 |
| 2 | Owned | 1,000 | 215.538 | 227.753 | 323.458 |
| 2 | Stock C++ | 1,000 | 175.347 | 207.708 | 258.561 |
| 2 | Split | 1,000 | 172.470 | 306.952 | 312.910 |
| 3 | Stock C++ | 1,000 | 175.642 | 297.726 | 506.280 |
| 3 | Split | 1,000 | 172.778 | 308.804 | 313.156 |
| 3 | Owned | 1,000 | 180.877 | 313.883 | 318.070 |

Split had the lowest p50 in every round. The median of the three trial
p50s was 172.470 µs for split, 189.945 µs for owned, and 175.642 µs for
stock C++. Owned p95 was lower than split in round 2 and higher in rounds
1 and 3. Stock p99 varied from 258.561 to 511.252 µs.

The runs took place on 2026-12-31 on a shared Intel Core i7-7700K running
Linux 7.0.0-48-generic (x86-64). Each trial used a fresh `--network none`
container on logical CPU 3, pinned but not reserved; CPU 7 shares its
physical core. Host one-minute load at trial starts ranged from 2.09 to
2.28. The trial batch held the shared native-build lock; no Blood or
Clang process appeared in the trial-start snapshots. Other host activity
could still compete for CPU time. Blood 0.0.28 (`de7e0ab5`, store
`b6a0044a`) built the release executable with `BLOOD_JOBS=1`.
Its SHA-256 was `989b1dd8f76646d6df3487f58b7e7c97116350197702e29928849472fe34b2c6`.
The Lyrical image contains tf2_ros 0.45.12, rclcpp 32.0.7,
rmw_fastrtps_cpp 9.4.12, Fast DDS 3.6.3, and Fast CDR 2.3.8.

These are end-to-end loopback latencies. The requested sleeps can mask
differences shorter than a polling interval, and the stock executor wakes
differently. The runs do not isolate the cost of using one participant or
publishing graph information, and they do not measure concurrent clients
or a physical network.

### Reproduce the single-service comparison

From the workspace root, build `parameter_loopback.main` with Blood 0.0.28:

```sh
export BLOOD_JOBS=1
mkdir -p .blood
blood build parameter_loopback.main -o .blood/parameters
```

Use fresh containers for each run. Each server configuration runs once
in each trial position across the three rounds.

```sh
(
set -e
image=ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5
for server in split owned stock owned stock split stock split owned; do
  docker run --init --rm --pull=never --network none --cpuset-cpus=3 \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -v "$PWD/.blood/parameters:/parameters:ro" \
    "$image" bash -ec '
      client_args=(--client blood_parameters --benchmark)
      case $1 in
        split)
          /parameters --server blood_parameters --benchmark --split &
          client_args+=(--blood-peer)
          ;;
        owned)
          /parameters --server blood_parameters --benchmark --owned &
          client_args+=(--owned-peer)
          ;;
        stock)
          /opt/ros/lyrical/lib/tf2_ros/static_transform_publisher \
            --frame-id map --child-frame-id odom --ros-args \
            -r __node:=blood_parameters -p use_sim_time:=true &
          ;;
      esac
      pid=$!
      trap "kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true" EXIT
      /parameters "${client_args[@]}" --expect-true
      kill -0 "$pid"
    ' benchmark "$server"
done
)
```

## Six-service Blood and stock C++ GetParameters servers

Both servers answer `/blood_parameters/get_parameters` with `use_sim_time`
set to `true`. The same Blood client executable sends one request at a time
over reliable DDS. On each fresh run it discovers the server, completes
10 warmup calls, then measures 1,000 calls. Timing starts before request
encoding and ends after correlated response decoding and boolean type
validation. With `--expect-true`, the client also rejects `false` on every
warmup and measured reply, outside the timing window. Plain `--benchmark`
accepts either boolean value. For both servers the client requests a 100 µs
sleep after an empty reply poll. The Blood server uses the standard six-service
`ParameterServer` and requests a 100 µs sleep between polls in benchmark
mode; the stock C++ server runs its normal executor. The client's
`--blood-peer` option changes only DDS routing: local request/reply slots
13/14 talk to server slots 1/2, instead of local slots 1/2 talking to the
single stock participant at slot 0.

All six runs completed 1,000 measured calls after their 10 warmups.
The table shows per-run nearest-rank percentiles in microseconds, in execution
order within each pair.

| Pair | Server | Completed | p50 (µs) | p95 (µs) | p99 (µs) |
| --- | --- | ---: | ---: | ---: | ---: |
| 1 | Blood | 1,000 | 171.191 | 309.837 | 311.875 |
| 1 | Stock C++ | 1,000 | 179.545 | 204.735 | 239.079 |
| 2 | Stock C++ | 1,000 | 174.769 | 186.675 | 213.738 |
| 2 | Blood | 1,000 | 171.659 | 308.343 | 316.272 |
| 3 | Blood | 1,000 | 171.575 | 308.917 | 313.773 |
| 3 | Stock C++ | 1,000 | 174.444 | 185.648 | 209.078 |

The median of the three p50s was close: 171.575 µs for Blood and
174.769 µs for stock C++. Stock C++ had lower p95 and p99 in all three
pairs.

This is an end-to-end round-trip comparison for two server configurations.
It includes loopback transport, DDS, serialization, and scheduling. The
client sleep can hide differences below its effective polling gap, and the
Blood server's polling and the stock executor's wakeups contribute
differently. It does not isolate handler cost or predict performance with
concurrent requests or a physical network.

The host was a shared Intel Core i7-7700K running Linux 7.0.0-48-generic
(x86-64). Both processes were pinned to logical CPU 3 for every run. The
Lyrical image contained tf2_ros 0.45.12, rclcpp 32.0.7, rmw_fastrtps_cpp
9.4.12, Fast DDS 3.6.3, and Fast CDR 2.3.8.

### Reproduce the paired run

From the workspace root with Blood 0.0.28, build both executables in order:

```sh
export BLOOD_JOBS=1
mkdir -p .blood
blood build parameter_loopback.main -o .blood/parameters
blood build parameter_server.main -o .blood/parameter-server
```

Run the six trials in fresh containers. The stock node is launched directly
from the Lyrical image. DDS uses domain 0, and both processes share the
container's loopback interface. CPU 3 was available on the measurement host.

```sh
(
set -e
image=ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5
for server in blood stock stock blood blood stock; do
  docker run --init --rm --network none --cpuset-cpus=3 \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -v "$PWD/.blood/parameters:/parameters:ro" \
    -v "$PWD/.blood/parameter-server:/parameter-server:ro" \
    "$image" bash -ec '
      client_args=(--client blood_parameters --benchmark)
      if [[ $1 == blood ]]; then
        /parameter-server --benchmark &
        client_args+=(--blood-peer)
      else
        /opt/ros/lyrical/lib/tf2_ros/static_transform_publisher \
          --frame-id map --child-frame-id odom --ros-args \
          -r __node:=blood_parameters -p use_sim_time:=true &
      fi
      pid=$!
      trap "kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true" EXIT
      /parameters "${client_args[@]}" --expect-true
    ' benchmark "$server"
done
)
```

### Six-service tail-latency follow-up

At `5a4a6d3`, the same workload on logical CPU 2 showed a larger, noisier
gap than the original CPU 3 run. Four alternating pairs gave Blood p99s
of 374, 417, 733 and 490 µs against stock p99s of 251, 237, 206 and
202 µs. The default benchmark server spent 189–230 ms of container CPU
in the half-second after the client exited, versus 3–4 ms for stock.

A diagnostic Blood build timed complete six-service sweeps before the
100 µs sleep. In three trials, median sweep time was 81–113 µs with no
reply and 113–192 µs with a reply. These are elapsed times that include
all DDS work in a sweep and any preemption. A sweep probes up to four UDP
sockets per service even when all six are idle. The likely main source of
the gap is fixed sleep plus the cost of sweeping the split services:
their reply can miss the client's first wake and cost a second client poll
interval. The sweep times do not isolate the handler or a particular syscall.

Two changes address those costs:

- Each split serialized server allocates its two DDS sessions together at
  open time. They stay in place as the linear transport owner moves through
  polling and send paths. With the original sleep in an instrumented A/B,
  this lowered median no-reply sweep time in all seven pairs across CPUs
  1 and 2. It adds one allocation per split server at open; dispatch order,
  request/response bounds and DDS policy do not change.
- `--benchmark --socket-wait` on Linux waits for UDP activity using all 24
  sockets and a 10 ms fallback for DDS timers, queued work and replies that
  need retrying. It still advances all six services in the same order and
  handles at most one request or reply retry per service per sweep. The
  edge-triggered watches avoid repeatedly waking on the same datagram when
  DDS backpressure leaves it unread. The standalone server and the plain
  `--benchmark` keep their existing wait policies.

Shortening the sleep to 20 µs alone gave p99s of 323–381 µs in three
diagnostic trials, with 283–319 ms of CPU in the half-second idle window.
Socket readiness with the original 100 µs periodic fallback gave p99s
of 180–349 µs but still spent 206–228 ms of idle CPU in three trials with
edge-triggered watches. Neither setting was retained.

#### Alternating comparison

Each configuration ran once per round, with order varied across six rounds.
All 24 trials completed 10 warmups and 1,000 timed, validated calls. Every
trial used a fresh `--network none` container pinned to CPU 2 and the same
Blood release client built at `5a4a6d3`. The client still sleeps 100 µs
after an empty reply poll. The stock executable and image are the unmodified
Lyrical pair above. Builds used Blood 0.0.28 (`de7e0ab5`, store `b6a0044a`).

Values are medians of per-trial results; the p99 column also shows its range.
CPU is the container's cgroup `usage_usec` delta, expressed in milliseconds.
The first window includes startup and discovery through client exit; the
second starts at client exit and includes a 0.5 s sleep with the server alive.
The first window is total CPU for the workload, including discovery, rather
than per-call or server-only CPU.

| Server | p50 (µs) | p95 (µs) | p99 (µs; range) | CPU through client exit (ms) | CPU in idle window (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blood before | 347 | 439 | 597 (336–1,712) | 232.6 | 222.4 |
| Blood, boxed sessions, same sleep | 294 | 346 | 393 (364–2,771) | 171.9 | 189.6 |
| Blood, boxed sessions and socket wait | 184 | 189 | 199 (189–697) | 160.9 | 13.8 |
| Stock C++ | 188 | 228 | 334 (189–424) | 190.9 | 4.6 |

Boxed sessions with the original sleep improved p99 in four of six rounds
and had the slowest single trial. Socket wait reduced idle CPU in all six
rounds and p99 in five of six versus boxed sessions with the same sleep.
Socket wait had lower p99 than stock in four rounds; its worst trial was
slower than every stock trial in this batch. A preliminary six-round run
produced median p99s of
1,644, 465, 236 and 377 µs in table order. The host was shared and the core
was pinned, not reserved. These trials do not establish a quiet-host
advantage over stock or cover concurrent clients.

To reproduce, build the client and baseline server from `5a4a6d3` and the
updated server from this change. Use the paired runner above with CPU 2,
bind-mount both server binaries, and run the following order, where `before`
and `boxed` both pass plain `--benchmark` to their respective binaries,
and `ready` passes `--benchmark --socket-wait` to `boxed`:

```text
before boxed ready stock
boxed ready stock before
ready stock before boxed
stock before boxed ready
before stock ready boxed
ready boxed before stock
```

Read `usage_usec` from `/sys/fs/cgroup/cpu.stat` in the container just before
starting the server, just after client exit, and again after `sleep 0.5`.
Subtract consecutive readings for the two CPU columns.

## Stock C++ client feasibility for GetParameters

The comparisons above use a Blood client. A matched run with a stock C++
client would use the same client against each server and time repeated
`GetParameters(["use_sim_time"])` calls after discovery and warmup, with one
outstanding request and a verified `true` reply.

In the pinned Lyrical `ros-base` image, a `docker run --pull=never --network
none` check found rclcpp 32.0.7, the `GetParameters` interface, and enabled
tracing. `ros2 pkg executables` found no C++ service-client benchmark, and
`ros2 pkg prefix` found no `demo_nodes_cpp`, `example_interfaces`,
`performance_test_fixture`, `test_msgs`, or `test_tracetools`. The installed
`ros2 service call` supports repeated calls but uses `rclpy`.

The upstream `performance_test_fixture` package supplies benchmark support.
The [rclcpp benchmarks](https://github.com/ros2/rclcpp/tree/53681ba39c7c0bd2f889108bad85793c0ab39828/rclcpp/test/benchmark)
create their own servers: `benchmark_client` uses `test_msgs/srv/Empty`,
and `benchmark_parameter_client` points its client at the node it starts.
The `demo_nodes_cpp` parameter demos target their own nodes, while its
AddTwoInts clients use a different interface. The `test_tracetools`
`test_service_ping` executable sends one `std_srvs/srv/Empty` request per
process. Installing those packages would not supply the required workload.

No matched stock-client trials were run. The missing piece is a reusable
stock C++ client that can target an external `GetParameters` service and
issue the same verified request repeatedly; timing CLI launches or
substituting a different service would not measure this comparison.

## Historical GetParameters round trips to a stock C++ node

In the [isolated parameter example](README.md#exchange-a-parameter-service-request),
start the stock `static_transform_publisher` and run
`/parameters --client stock_parameters --benchmark`. Each fresh container
uses `rmw_fastrtps_cpp` and one outstanding `use_sim_time` request at a time.
After discovery and ten warmups, the Blood client times 1,000 calls from
request encoding through correlated response decoding. The client requests
a 100 µs sleep after an empty poll. The executable reports nearest-rank
percentiles in nanoseconds; the table converts them to microseconds.

| Round | Completed | p50 (µs) | p95 (µs) | p99 (µs) |
| --- | ---: | ---: | ---: | ---: |
| 1 | 1,000 | 172.891 | 177.790 | 183.884 |
| 2 | 1,000 | 169.733 | 171.517 | 175.546 |
| 3 | 1,000 | 185.230 | 443.386 | 472.725 |

These measurements include both endpoints, loopback DDS traffic, polling
and scheduling. The third round shows substantial variation in the tail.
A stock C++ client under the same workload is still needed to compare
client implementations.

## Default DDS source timestamps on typed UDP loopback

The unchanged `udp_latency.main` benchmark compared
`5b4eff4b46cfb812a02332faae445da5ae48e109` (before) with
`1e36ac5858ba3c9a157791d01ff56d9e2ab6ec92` (after, including the
out-of-range wall-clock fallback). The latter adds RTPS `INFO_TS` to
ordinary topic publications with default infinite lifespan. The benchmark
measures elapsed time on a monotonic clock independently of RTPS timestamps.

Both revisions were built once, sequentially, with `blood build` (release
by default), Blood 0.0.28 (`de7e0ab5`, store `b6a0044a`) and `BLOOD_JOBS=1`.
The executable SHA-256 hashes were
`3483bdd7ad640584e8c920f78502c55840cf8c4b006f471b04265361ce0af9e8`
(before) and
`97a2d0019a726b3328a63bcbed43d497b52f538b1eadf0b7c5410a798b394b05`
(after).

Each invocation ran both serialized sizes in a fresh `ubuntu:26.04`
container (`ubuntu@sha256:f144425ff09be612d6d9ad965196e9cdc23dae1f42110a8a11a3e9a8198759f7`),
with `--network none --cpuset-cpus=3` on a shared Intel Core i7-7700K
(x86-64, Linux 7.0.0-48-generic) on 2026-12-31. Four paired rounds ran
best effort then reliable; each QoS ran before/after in rounds 1 and 3 and
after/before in rounds 2 and 4. The
[typed UDP procedure](#blood-typed-udp-loopback) uses depth 5, eight received
warmups, and 1,000 measured sends per size.

Each latency cell shows the run's nearest-rank p50 / p95 / p99 in µs.

| Round | QoS | Serialized bytes | Before received | After received | Before latency (µs) | After latency (µs) |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 1 | Best effort | 16 | 1,000/1,000 | 1,000/1,000 | 103.926 / 177.869 / 189.481 | 103.587 / 180.064 / 848.319 |
| 1 | Best effort | 4,096 | 1,000/1,000 | 1,000/1,000 | 112.318 / 179.565 / 555.663 | 106.192 / 179.628 / 239.964 |
| 1 | Reliable | 16 | 1,000/1,000 | 1,000/1,000 | 102.658 / 172.839 / 178.368 | 100.351 / 177.902 / 194.162 |
| 1 | Reliable | 4,096 | 1,000/1,000 | 1,000/1,000 | 108.737 / 177.504 / 190.020 | 99.467 / 176.584 / 186.730 |
| 2 | Best effort | 16 | 1,000/1,000 | 1,000/1,000 | 90.641 / 168.617 / 180.330 | 129.428 / 190.357 / 962.886 |
| 2 | Best effort | 4,096 | 1,000/1,000 | 1,000/1,000 | 113.303 / 218.397 / 239.766 | 117.621 / 180.670 / 188.470 |
| 2 | Reliable | 16 | 1,000/1,000 | 1,000/1,000 | 90.581 / 170.877 / 177.875 | 90.092 / 172.368 / 177.119 |
| 2 | Reliable | 4,096 | 1,000/1,000 | 1,000/1,000 | 91.986 / 173.519 / 185.709 | 93.476 / 171.335 / 184.161 |
| 3 | Best effort | 16 | 1,000/1,000 | 1,000/1,000 | 91.236 / 170.542 / 178.080 | 91.507 / 170.723 / 176.865 |
| 3 | Best effort | 4,096 | 1,000/1,000 | 1,000/1,000 | 94.070 / 171.388 / 182.139 | 95.568 / 171.570 / 176.441 |
| 3 | Reliable | 16 | 1,000/1,000 | 1,000/1,000 | 95.498 / 171.417 / 187.207 | 109.243 / 178.773 / 189.749 |
| 3 | Reliable | 4,096 | 1,000/1,000 | 1,000/1,000 | 98.656 / 175.246 / 184.931 | 102.513 / 176.029 / 200.749 |
| 4 | Best effort | 16 | 1,000/1,000 | 1,000/1,000 | 103.874 / 176.126 / 186.170 | 95.847 / 174.054 / 181.541 |
| 4 | Best effort | 4,096 | 1,000/1,000 | 1,000/1,000 | 105.309 / 177.070 / 257.413 | 103.942 / 174.066 / 183.568 |
| 4 | Reliable | 16 | 1,000/1,000 | 1,000/1,000 | 110.341 / 177.672 / 194.804 | 106.871 / 206.942 / 351.909 |
| 4 | Reliable | 4,096 | 1,000/1,000 | 1,000/1,000 | 107.902 / 180.769 / 189.299 | 107.426 / 176.211 / 186.684 |

Both revisions received all 16,000 measured samples. The p50 ordering
changed between rounds for each configuration. At 16 bytes, best-effort
p99 was higher after the change in rounds 1 and 2 and lower in rounds 3
and 4. In all four rounds, reliable 16-byte p95 rose and best-effort
4,096-byte p99 fell.

Other Blood validation jobs were present at trial starts, and other Blood
builds were observed at the start of both executions in the last reliable
pair. CPU affinity limited the benchmark to one logical CPU without
reserving it. Median inter-poll gaps ranged from 162.305 to 175.317 µs
across the measurements. These end-to-end loopback timings include polling
and scheduling; they do not isolate the cost of generating or carrying
`INFO_TS`.

To repeat, build `udp_latency.main` in each detached checkout using
`blood build udp_latency.main -o "$binary"` with a distinct absolute
output path per revision. Run this command in the order above, adding
`--reliable` after `/udp-latency` for the reliable pairs:

```sh
docker run --init --rm --pull=never --network none --cpuset-cpus=3 \
  -v "$binary:/udp-latency:ro" ubuntu:26.04 /udp-latency
```

## Matched loopback QoS measurements

Three paired rounds used the same [typed UDP procedure](#blood-typed-udp-loopback)
and volatile KeepLast depth 5, running best effort first each round. The
benchmark was built from `93be635` plus the `--reliable` benchmark change
(`718092e` in the measurement checkout). Values are medians of three
per-run percentiles in microseconds. The last column measures time between
poll starts.

| QoS | Serialized bytes | Received | p50 | p95 | p99 | Poll gap p50 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Best effort | 16 | 3,000/3,000 | 131.5 | 265.4 | 303.4 | 163.7 |
| Reliable | 16 | 3,000/3,000 | 170.2 | 296.9 | 336.9 | 178.0 |
| Best effort | 4,096 | 3,000/3,000 | 144.3 | 295.7 | 335.8 | 160.0 |
| Reliable | 4,096 | 3,000/3,000 | 122.6 | 201.6 | 260.7 | 159.7 |

The shared host was also running builds and interoperability checks.
The 16-byte best-effort median varied from 109.8 to 168.1 µs across
rounds. The ordering changed with message size, so these runs do not
isolate the cost of reliability. No packets were deliberately dropped
in these timing runs. See the [repair tests](dds/repair_integration_tests.blood)
for intentional loss.

## Typed UDP loopback at `8ad6e6a`

See the [typed UDP procedure](#blood-typed-udp-loopback) for reproduction
instructions and timing boundaries.

Three runs on the shared host, with 1,000 measured sends per size per run,
requested a 2 ms sleep between sends and a 100 µs sleep after empty polls.
The receiver allowed 500 ms to drain after the last send. Columns show the
median of the three per-run percentiles in microseconds.

| Serialized bytes | Received | p50 | p95 | p99 | p99 range |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 16 | 3,000/3,000 | 115.3 | 214.9 | 1,918.4 | 1,697.5–2,090.6 |
| 4,096 | 3,000/3,000 | 119.5 | 354.9 | 2,249.5 | 2,017.4–2,279.7 |

Median observed gaps between polls ranged from 159.6 to 162.4 µs across
the six measurements. No loss was observed at this pacing. These results
do not establish a delivery guarantee, a real-time deadline, or a comparison
with a stock ROS network path.

## Historical String measurements

At `6b00813`, the specialized Blood String codec was faster on small
messages than direct Fast CDR on this machine. At 4,096 bytes, fresh
decode times were close. These results compare specific implementations
and APIs. They do not establish a general language speedup.

## Rerun at `e428fbb`

Blood 0.0.28, logical CPU 3, three runs with the command below. The table
shows the median of the three run medians and their full range in ns/op.
The first run was consistently slower on this shared host. All three runs
are included. Allocation counts were identical across runs.

| Operation | Bytes | Median (range) | Allocations/op |
| --- | ---: | ---: | ---: |
| String encode, fresh | 16 | 23.8 (23.1–45.7) | 1 |
| String encode, reused | 16 | 13.4 (13.3–24.1) | 0 |
| String decode, fresh | 16 | 11.1 (11.1–15.7) | 0 |
| String encode, fresh | 4,096 | 115.2 (115.1–232.2) | 1 |
| String encode, reused | 4,096 | 75.6 (73.9–134.5) | 0 |
| String decode, fresh | 4,096 | 107.0 (105.3–198.8) | 1 |
| Typed nodes, memory | 16 | 102.9 (98.5–199.6) | 2 |
| Typed nodes, memory | 4,096 | 302.4 (299.1–563.9) | 3 |

String sizes are input bytes. Typed node sizes are serialized bytes, with one
publisher and one subscriber. The spread is too wide to infer a small change
in performance. None of these rows measures network latency.

The same external Lyrical C++ harness and image described below ran three
times **after** the Blood runs, with the same CPU affinity. Median ns/op:

| String operation | Input bytes | Direct Fast CDR | rclcpp Serialization |
| --- | ---: | ---: | ---: |
| Encode, fresh | 16 | 48.1 | 801.3 |
| Encode, reused | 16 | 39.8 | 756.4 |
| Decode, fresh | 16 | 53.0 | 821.9 |
| Decode, reused | 16 | 44.0 | 894.8 |
| Encode, fresh | 4,096 | 124.4 | 956.3 |
| Encode, reused | 4,096 | 86.4 | 832.3 |
| Decode, fresh | 4,096 | 109.2 | 889.5 |
| Decode, reused | 4,096 | 75.2 | 841.7 |

The separate rclcpp publish/take path measured 3,364 ns at 16 serialized
bytes and 3,441 ns at 4,096. It uses Fast DDS; the Blood memory timings
above cannot establish a middleware speedup.

## Robotics messages at `2f69a4d`

Fresh Blood CDR1 operations, measured with the same CPU and sampling flags
as above using `blood bench message_bench_tests.blood`. The benchmarks ran
on `52be034`, the isolated benchmark commit before integration. Each checks
a fixture before timing. No stock C++ timing was collected for these types.

| Operation | Wire bytes | Median ns/op (run range) | Allocations/op |
| --- | ---: | ---: | ---: |
| Twist encode | 52 | 77.7 (77.1–78.4) | 1 |
| Twist decode | 52 | 55.9 (51.9–57.0) | 0 |
| LaserScan encode | 4,384 | 8,084.6 (7,865.3–9,573.3) | 8 |
| LaserScan decode | 4,384 | 282.9 (273.8–378.6) | 1 |

The scan contains 1,080 ranges, including infinite values for missing
returns, and no intensities. These timings exclude discovery and delivery.

### LaserScan encoder comparison

Three further rounds alternated the original encoder (`18327cd`) and the
preallocated encoder (`2285c82`, integrated as `ad945ff`) on CPU 3 with
`-k laser_scan_1080` and the same sampling flags. The benchmark and fixture
were unchanged. Each row gives the median of three run medians.

| Encoder | ns/op (run range) | Allocations/op | Heap bytes/op |
| --- | ---: | ---: | ---: |
| Original | 3,551.3 (3,546.7–3,675.5) | 8 | 16,384 |
| Preallocated | 204.9 (203.4–238.0) | 1 | 4,392 |

Preallocating the complete message and writing float bits into a contiguous
span gave a 17.3× speedup for this encoder in the paired runs. The original
timing also varied substantially between sessions on the shared host. Use
the paired baseline for this comparison. The decoder was unchanged.

### Little-endian decoding across the CDR reader change

The benchmark sources are byte-for-byte identical at `dcf4aab` and
`5b09c78`. In [`message_bench_tests.blood`](message_bench_tests.blood),
`bench_decode_twist` decodes six `f64` scalars (52 wire bytes), and
`bench_decode_laser_scan_1080` decodes a header, seven `f32` scalars,
1,080 `f32` ranges and an empty intensity sequence (4,384 wire bytes).
Both call `Message.decode` with little-endian CDR1 fixtures, validate
their decoded values before timing, then sample the result into a
checksum per iteration. The timed loop includes the lifetime of the
fresh result. Both decoders still use the little-endian-only `Reader.new`
at `5b09c78`; the cursor now supports opt-in byte order and LaserScan
uses its shared bulk `f32` reader.

[`codec_bench_tests.blood`](codec_bench_tests.blood) provides two reference
cases: 16 and 4,096 bytes of ASCII text (25 and 4,105 wire bytes).
They time the unchanged specialized `decode_string`, which does not
use the CDR reader, and consume the decoded length and first byte.

On 2026-12-31 both revisions ran with Blood 0.0.28 (`de7e0ab5`, store
`b6a0044a`, native `-O3`) on a shared Intel Core i7-7700K, Linux
7.0.0-48-generic (x86-64). All invocations were pinned to logical CPU 3
(SMT sibling CPU 7). After one short priming run per checkout, four
sequential pairs alternated which revision went first. Each measured
invocation collected 15 samples per case with a 200 ms warmup target
and a 600 ms total measurement target.

Timing cells show the before / after run medians in ns/op. The last two
columns report Blood's allocation counters per operation, identical in all
eight measured runs for each case.

| Decode | Pair 1 | Pair 2 | Pair 3 | Pair 4 | Median of run medians | Allocs/op | Heap bytes/op |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| LaserScan, 1,080 ranges | 147.43 / 167.92 | 246.96 / 168.91 | 153.49 / 163.46 | 142.59 / 161.56 | 150.46 / 165.69 | 1 | 4,328 |
| Twist | 27.64 / 30.24 | 40.98 / 55.54 | 27.54 / 54.51 | 27.45 / 30.27 | 27.59 / 42.39 | 0 | 0 |
| String, 16 text bytes | 13.02 / 12.80 | 21.55 / 12.50 | 14.46 / 19.58 | 12.24 / 12.40 | 13.74 / 12.65 | 0 | 0 |
| String, 4,096 text bytes | 189.19 / 157.17 | 181.88 / 117.54 | 114.56 / 187.11 | 108.49 / 122.38 | 148.22 / 139.77 | 1 | 4,104 |

LaserScan was 6.5–13.9% slower at `5b09c78` in three pairs and 31.6%
faster in pair 2, which had the slowest baseline. Twist was slower in
all four pairs, by 9.4–97.9%. Both unchanged String cases varied
substantially across runs.

Affinity did not reserve the core. One-minute host load at the eight
invocation starts ranged from 4.18 to 5.93. Other Blood processes
were visible at all eight starts, including runnable processes on CPU 3
or CPU 7. Start/end `/proc/stat` counters showed CPU 7 was 23–51% busy
over the full invocations, including compilation; these measurements
do not identify when contention occurred within the timed samples.

These in-process timings compare complete revisions. The CDR cursor
and LaserScan's sequence reader changed together, the revisions contain
other changes, and the shared host introduces noise. The data do not
isolate the cost of endian handling. They cover little-endian decode
only, with no encoding or transport.

To reproduce from the repository root with the two detached worktrees
at the revisions above:

```sh
(
set -e
before="$PWD/../worktrees/bros-bench394"
after="$PWD/../worktrees/bros-bench395"
export BLOOD_JOBS=1 TMPDIR="$PWD/.blood/tmp"
mkdir -p "$TMPDIR"

run_bench() (
  cd "$1"
  shift
  taskset -c 3 blood --frozen --json bench \
    message_bench_tests.blood codec_bench_tests.blood -k decode "$@"
)
for checkout in "$before" "$after"; do
  run_bench "$checkout" --samples 3 --warmup-ms 50 --min-ms 100
done
for checkout in "$before" "$after" "$after" "$before" \
                "$before" "$after" "$after" "$before"; do
  run_bench "$checkout" --samples 15 --warmup-ms 200 --min-ms 600
done
)
```

## String codec at `6b00813`

Median nanoseconds per operation, lower is better. Sizes are ASCII input
bytes before the nine bytes of CDR1 overhead.

| Operation | Input bytes | bros | Direct Fast CDR | rclcpp Serialization |
| --- | ---: | ---: | ---: | ---: |
| Encode, fresh | 16 | 23.0 | 48.5 | 846.5 |
| Encode, reused | 16 | 13.6 | 39.9 | 771.5 |
| Decode, fresh | 16 | 11.0 | 53.9 | 813.1 |
| Decode, reused | 16 | — | 44.0 | 778.5 |
| Encode, fresh | 4,096 | 115.1 | 126.4 | 947.5 |
| Encode, reused | 4,096 | 73.7 | 87.2 | 835.0 |
| Decode, fresh | 4,096 | 105.9 | 109.0 | 893.2 |
| Decode, reused | 4,096 | — | 75.3 | 850.9 |

Inputs repeat `0123456789abcdef`. The harnesses check little-endian CDR1
bytes and decoded text outside timing, then consume lengths and a byte
from each result. Fresh encoding includes allocating exact-sized output.
Fresh C++ decoding starts with a default-constructed destination. Reuse
starts with a warmed destination. Blood's `encode_string_into` recorded
zero heap allocations per iteration at both sizes. C++ allocations were
not instrumented. Blood currently only offers owned, fresh String decode.

Fast CDR constructs `FastBuffer` and `Cdr` per operation. The `rclcpp`
column uses `rclcpp::Serialization<std_msgs::msg::String>` through RMW.
Blood has a specialized codec with explicit UTF-8 and embedded-NUL checks.
Storage, validation, and dispatch differ. The direct codec comparison
is the closer one.

## One publisher and one subscriber

These are **different delivery paths**. Treat each as its own baseline.
Times are nanoseconds for one publish and one successful take. Serialized
sizes include the nine bytes of overhead.

| Path | 16 bytes | 4,096 bytes |
| --- | ---: | ---: |
| bros typed nodes, `Transport.Memory` | 100.2 | 292.3 |
| rclcpp nodes, `rmw_fastrtps_cpp` | 3,020.3 | 3,434.2 |

Both use one process, depth 10, and a drained queue each iteration.
The C++ run disabled rclcpp intra-process communication and called
`Subscription::take` without an executor. Fast DDS may still optimize
same-process delivery. Polling retries were included but none occurred.
Blood uses a local queue with no DDS reliability or discovery work.
Neither row measures network latency, worst-case behavior or robot control
loop deadlines.

### Blood typed UDP loopback

Run `blood run --release udp_latency.main` from the workspace root for
best-effort or `blood run --release udp_latency.main -- --reliable` for
reliable delivery. Add `--smoke` after `--` (with either mode) to try eight
sends at each size before collecting a full run.

Two concurrent Blood nodes in one process communicate over IPv4 UDP loopback
with volatile KeepLast QoS at depth 5 in both modes. The benchmark verifies
16 and 4,096 serialized CDR String bytes before sending, excluding RTPS and
UDP headers. Each size gets its own discovery and eight received warmup
samples. The sender then publishes 1,000 numbered messages with a requested
2 ms sleep between publishes. Each size has a 15 s overall deadline,
including a 5 s limit for discovery and warmup.

Latency spans immediately before typed `publish` to immediately after
successful typed `take`, using the same monotonic clock on both tasks.
The output reports nearest-rank p50/p95/p99 in microseconds over unique
received samples, and how many sends were missing after a 500 ms receive
window following the final send. In reliable mode both endpoints keep
polling through that window to allow repair. The output also reports empty
`take` calls and observed start-to-start polling gaps between warmup
completion and sender completion. During measurement, only an empty `take`
requests a 100 µs sleep.

These are application delivery measurements, including serialization,
deserialization, DDS work, task scheduling and polling. The sockets use the
host's loopback interface, so the results do not measure physical network
latency or establish a comparison with the in-memory or rclcpp paths above.

## Measurement conditions

- Intel Core i7-7700K, Linux x86-64, logical CPU 3. Three rounds, C++ then
  Blood in each. Each cell is the median of three run medians, each based on
  15 timed batches after 100 ms warmup. Batch calibration differs between
  harnesses. The host was shared: for example, fresh 16-byte rclcpp encode
  run medians ranged from 813 to 1,236 ns.
- Blood 0.0.28 on the host:
  `taskset -c 3 blood bench --samples 15 --warmup-ms 100 --min-ms 300 --save local`.
- External C++20 harness, GCC 15.2.0 `-O3`, approximately 20 ms per batch.
  ROS Lyrical `ros-base` container, `--network none --cpuset-cpus=3`,
  image `ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5`.
  rclcpp 32.0.7, rmw_fastrtps_cpp 9.4.12, Fast DDS 3.6.3, Fast CDR 2.3.8.
  The C++ harness is external to the Blood repository; `blood bench`
  reproduces only the Blood side.

## Local sensor publish and take

The local sensor benchmark compares `bros.local.SensorQueue<M>` with a typed
publisher and subscription on two
`Node`s using `Transport.Memory`. Both paths use the depth-five KeepLast
setting from `QoS.sensor_data()` (best effort and volatile on the typed
endpoints). The fixtures are LaserScan messages with 360 or 1,080 ranges
and an equal number of intensities, and a 640×480 packed RGB8 Image with
921,600 pixel bytes. The corresponding complete CDR sizes are 2,944,
8,704, and 921,668 bytes.

Before timing each fixture, the runner sends seven distinct samples without
taking. It checks the local drop flags, encodes the five retained samples
from each path, compares their complete CDR bytes with the corresponding
source fixtures in FIFO order, and checks both queues are empty.

Each timed batch starts with freshly constructed, owned messages in a
bounded vector. Both paths consume the vector; `SensorQueue` takes ownership
of each input and `Node` borrows it for publish, so the producer releases its
input in the same iteration. The loop publishes once, immediately takes
once, and checksums the received timestamp and selected payload elements.
The checksum is compared with the source checksum after every batch and
printed for each trial. The timer includes draining the vector, the
publish/take calls, the sampled checksum and message destruction. Endpoint
setup, message construction, source checksums, full CDR checks, and output
are outside the timer. Allocation counts and allocated bytes are deltas of
Blood's per-thread runtime counters over each batch, excluding fixture
construction and preallocation.

Each path ran six trials, alternating which ran first. Each scan trial
processed 200 batches of 128 samples (25,600 publish/take pairs); each image
trial processed 64 batches of 16 (1,024 pairs).

The native release run on 2026-12-31 used Blood 0.0.28 (`de7e0ab5`, store
`b6a0044a`) on a shared Intel Core i7-7700K, Linux 7.0.0-48-generic
(x86-64), without CPU pinning. Trial times are the sum of the batch times
divided by the number of pairs. Allocations and allocated bytes per pair
were constant across all trials for each fixture and path.

| Fixture | Path | Median ns/pair (trial range) | Allocations/pair | Allocated bytes/pair |
| --- | --- | ---: | ---: | ---: |
| LaserScan, 360 ranges | SensorQueue | 105.47 (69.53–106.66) | 0 | 0 |
| LaserScan, 360 ranges | Node/Memory | 865.45 (863.20–867.07) | 4 | 9,248 |
| LaserScan, 1,080 ranges | SensorQueue | 106.35 (92.24–116.94) | 0 | 0 |
| LaserScan, 1,080 ranges | Node/Memory | 1,701.09 (1,330.93–1,969.00) | 4 | 26,080 |
| Image, 640×480 RGB8 | SensorQueue | 364.50 (332.23–473.93) | 0 | 0 |
| Image, 640×480 RGB8 | Node/Memory | 179,220.15 (174,919.88–196,282.75) | 5 | 2,892,076 |

| Fixture | Path | Trial means, ns/pair in trial order |
| --- | --- | --- |
| LaserScan, 360 ranges | SensorQueue | 106.51, 106.66, 105.51, 69.53, 105.44, 105.29 |
| LaserScan, 360 ranges | Node/Memory | 867.07, 866.02, 866.18, 863.20, 864.88, 864.71 |
| LaserScan, 1,080 ranges | SensorQueue | 108.68, 92.24, 92.61, 116.94, 105.57, 107.14 |
| LaserScan, 1,080 ranges | Node/Memory | 1,605.04, 1,399.80, 1,330.93, 1,969.00, 1,877.43, 1,797.13 |
| Image, 640×480 RGB8 | SensorQueue | 351.25, 379.36, 377.75, 344.91, 332.23, 473.93 |
| Image, 640×480 RGB8 | Node/Memory | 178,821.11, 174,919.88, 196,282.75, 177,243.49, 179,619.19, 189,938.12 |

Both paths printed the same checksum in every trial: `55999139401216`
for 360 ranges, `56000537939456` for 1,080 ranges, and `915456` for the image.

Run the integrated benchmark from the repository root:

```sh
export TMPDIR="$PWD/.blood/tmp" BLOOD_JOBS=1
mkdir -p "$TMPDIR"
blood run --release burger_sim.sensor_benchmark.main
```

The detached measurement run used the same runner at the pre-integration
entry point `bros.local.benchmark.main`.

This is a same-thread, single-reader comparison of complete local delivery
paths. The typed path includes CDR encoding and decoding, endpoint matching
and mutex-protected access to the in-memory transport. The timed queue has
at most one unread sample; the depth-five overflow check is untimed. These
results do not measure concurrent delivery, fan-out, DDS or network
latency, or end-to-end sensor production.

The [moving Burger benchmark](examples/burger_sim/README.md) includes
ray casting and point-cloud projection. In that workload, transferring
ownership halved allocations per scan from six to three. The timing
ranges overlapped.

## First matching graph node lookup

The in-memory benchmark compares the linear GID search at `f6fee50` with
the sorted stack index. It measures both first-node endpoint collection and
the public publisher names-and-types query, which also validates the name
and groups the typed results. The cache contains publishers, subscriptions,
and service readers/writers, with some publisher metadata lacking a
decodable type. At 8×512 endpoints, there are 64 advertised nodes and 256
references per participant. The 2×32 case with 256 references also models
a node snapshot arriving before most endpoint metadata.

Run the same test source with the cache code from each revision. To run
the base, copy `graph/cache_first_query_bench_tests.blood` from the
indexed revision into a checkout of `7beaaaf` (the integrated version of
`f6fee50`). Run three times per revision, keeping each log. Each run
warms each case once before emitting five batches. No sockets are used.

```sh
export TMPDIR="$PWD/.blood/tmp" BLOOD_JOBS=1 BROS_GRAPH_BENCH=1
mkdir -p "$TMPDIR"
for run in 1 2 3; do
  BLOOD_NO_VERDICT_CACHE=1 taskset -c 5 blood --frozen test --release --engine native \
    --timeout 90 --show-output -k 'benchmark first graph node membership' \
    >"graph-query-$(git rev-parse --short HEAD)-$run.log" 2>&1 || exit 1
done
```

The `graph-bench` rows give participant count, endpoints per participant,
reference count (`0` means missing node), whether the public listing ran,
batch number, iterations, elapsed ns, heap allocations, heap bytes, and
the accumulated result count. Divide elapsed time and allocation counters
by iterations for per-query results.

The results are medians of 15 batch means per case, on logical CPU 5 of a
shared Intel Core i7-7700K, Linux 7.0.0-48-generic, Blood 0.0.28
(`de7e0ab5`, store `b6a0044a`). Times are µs/query, base → indexed.
Allocation counts, bytes, and result counts matched in every batch; the
table shows the common per-query allocation counts.

| Participants × endpoints | References | First-node endpoints | Public names/types | Allocations (endpoints / names) |
| --- | ---: | ---: | ---: | ---: |
| 2×32 | 1 | 0.227 → 0.255 | 0.401 → 0.424 | 2 / 9 |
| 2×32 | 8 | 0.570 → 0.644 | 1.150 → 1.227 | 9 / 22 |
| 2×32 | 16 | 0.926 → 1.003 | 2.256 → 2.318 | 17 / 42 |
| 2×32 | 256 | 0.920 → 1.017 | 2.218 → 2.324 | 17 / 42 |
| 4×128 | 16 | 4.026 → 2.689 | 5.423 → 4.062 | 3 / 29 |
| 4×128 | 32 | 6.193 → 3.226 | 8.602 → 5.679 | 18 / 45 |
| 4×128 | 64 | 8.232 → 3.876 | 13.093 → 8.882 | 33 / 60 |
| 8×512 | missing | 0.663 → 0.612 | 0.685 → 0.644 | 0 / 0 |
| 8×512 | 1 | 8.718 → 9.171 | 9.293 → 9.527 | 1 / 8 |
| 8×512 | 8 | 13.602 → 15.063 | 14.354 → 16.049 | 2 / 15 |
| 8×512 | 16 | 20.097 → 14.035 | 21.543 → 15.577 | 3 / 28 |
| 8×512 | 32 | 30.843 → 15.286 | 33.125 → 18.054 | 19 / 46 |
| 8×512 | 64 | 49.300 → 16.992 | 55.908 → 23.378 | 35 / 62 |
| 8×512 | 256 | 109.560 → 21.775 | 129.273 → 44.907 | 122 / 149 |

The index is used from 16 references and 128 cached endpoints. It cut
first-node lookup time by 30–80% in the indexed cases. Short and sparse
cases still scan the reference list; some of these controls were slower,
by up to 1.7 µs. A second implementation with separate endpoint loops
had a similar short-list cost. Neither implementation adds heap allocations.
