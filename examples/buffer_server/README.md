# Blood-to-Blood TF2 lookup

Build both examples from the repository root and run them in the same
network-isolated container. This uses DDS over loopback in domain 0 and
requires no ROS runtime.

```sh
mkdir -p .blood
blood build buffer_server.main -o .blood/buffer-server
blood build lookup_client.main -o .blood/lookup-client
docker run --rm --network none \
  -v "$PWD/.blood/buffer-server:/buffer-server:ro" \
  -v "$PWD/.blood/lookup-client:/lookup-client:ro" \
  ubuntu:26.04 sh -ec '
    /buffer-server --blood-peer &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT
    /lookup-client --blood-peer --cancel-test
  '
```

Expect `identity lookup: succeeded`, `unknown frame: LOOKUP_ERROR`,
`expired lookup: aborted`, and `queued lookup: canceled`. Omit `--cancel-test`
to skip the cancellation check. Omit `--blood-peer` when running either
binary against a stock ROS 2 peer instead.

To send a goal with `bros` instead of the example client, build the CLI
with `blood build bros_cli.main -o .blood/bros` and mount it in the same
network-isolated container as `/bros`. With `/buffer-server --blood-peer`
running, request the sample static transform:

```sh
/bros action send_goal /tf2_buffer_server tf2_msgs/action/LookupTransform \
  '{target_frame: map, source_frame: odom}' --blood-peer
```

Expect `SUCCEEDED`, `error: 0`, and translation `(1.0, 2.0, 3.0)`.

### Matched LookupTransform round-trip benchmark

The same release Blood executable drives both the stock Lyrical C++
`tf2_ros/buffer_server` and this Blood server, each in a fresh
`--network none` container. The Blood benchmark driver launches the
server inside the container and keeps one action client open throughout.
For stock, it starts the unmodified `static_transform_publisher` after
action service discovery; Blood preloads the same static transform.

Each round trip sends a fresh UUID in `SendGoal`, checks acceptance, and
gets the correlated terminal result via `GetResult`. Both peers receive
a simple latest-time lookup of `map` from `odom`, with zero TF wait during
warmup and measurement. The client verifies `SUCCEEDED`, `NO_ERROR` and
an empty error string, frame IDs `map` and `odom`, zero transform stamp,
translation `(1, 2, 3)` and identity rotation on every response.

The readiness phase matches all three action services (15 s discovery
budget), then verifies one untimed lookup (5 s TF wait, 7 s round-trip
budget) so the stock listener has time to receive `/tf_static`. Stock
may warn about a missing frame while the publisher starts. Ten verified
warmup calls follow, then 200 measured calls. Warmup and
measurement use a 5 s combined deadline per round trip. The monotonic
timer starts just before encoding `SendGoal` and stops after decoding the
terminal result. UUID generation, fixture setup, discovery, validation
and reporting are outside that window. Measurement reports min, nearest-rank
p50/p95/p99, and max in microseconds from verified replies. Each batch
reports verified, failed and skipped counts; the first failure stops the
trial with a nonzero exit status, and any partial distribution contains
only the verified prefix.

This is one outstanding goal at a time with no deliberate delay between
calls. The Blood server's `--benchmark` raises retained-goal capacity
from 16 to 256 to fit the trial without admission rejections; result
retention stays at 5 s. The server and client request 10 ms polling
sleeps by default. Both modes use the same synchronous client code,
domain 0, local slots 9–14, and reliable service history depth 1. The
client routes to stock's single participant or to the Blood server's
paired service slots. Stock also
has a separate ROS participant for the static publisher. This compares
complete action paths, including scheduling, DDS, and service polling.
It does not measure BufferCore in isolation, concurrent clients or
throughput at saturation, a physical network, dynamic TF, or cold-start
latency.

Build from the repository root and run the two commands as a pair.
Repeat with reversed order within alternating pairs. Use the same
available logical CPU for both peers; `3` is the affinity used below.

```sh
export BLOOD_JOBS=1 TMPDIR="$PWD/.blood/tmp"
mkdir -p "$TMPDIR"
blood build buffer_server.main -o .blood/buffer-server
blood build lookup_client.main -o .blood/lookup-client
image=ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5
docker pull "$image"

docker run --init --rm --pull=never --network none --cpuset-cpus=3 \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/lookup-client:/lookup-client:ro" \
  -v "$PWD/.blood/buffer-server:/buffer-server:ro" \
  "$image" /lookup-client --benchmark-stock

docker run --init --rm --pull=never --network none --cpuset-cpus=3 \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/lookup-client:/lookup-client:ro" \
  -v "$PWD/.blood/buffer-server:/buffer-server:ro" \
  "$image" /lookup-client --benchmark-blood
```

#### Observed results

Runs on 2026-12-31 used release builds from Blood 0.0.28 (`de7e0ab5`,
store `b6a0044a`) on an Intel Core i7-7700K, Linux 7.0.0-48-generic
(x86-64). The pinned image provides tf2_ros 0.45.12, rclcpp 32.0.7,
rmw_fastrtps_cpp 9.4.12, Fast DDS 3.6.3, and Fast CDR 2.3.8.
Both modes used the same `lookup-client` executable (SHA-256
`bc02af501d306b7784553b02e9a9775791772cbb9ac2223316452f1d06b9b8bd`).

All eight trials completed in the order shown. All 8 readiness checks,
80 warmup calls, and 1,600 measured calls were verified, with zero failed
or skipped calls. Each row summarizes 200 measured round trips.

| Pair | Server | Min (ms) | p50 (ms) | p95 (ms) | p99 (ms) | Max (ms) |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 1 | Stock C++ | 10.453 | 20.435 | 20.923 | 21.578 | 22.964 |
| 1 | Blood | 20.320 | 20.399 | 22.647 | 30.697 | 32.315 |
| 2 | Blood | 20.311 | 20.398 | 23.518 | 30.587 | 30.883 |
| 2 | Stock C++ | 10.443 | 20.448 | 20.687 | 22.647 | 26.105 |
| 3 | Stock C++ | 10.397 | 20.411 | 20.646 | 21.121 | 22.209 |
| 3 | Blood | 20.262 | 20.372 | 23.310 | 30.667 | 31.759 |
| 4 | Blood | 20.273 | 20.380 | 22.215 | 30.791 | 30.873 |
| 4 | Stock C++ | 10.308 | 20.354 | 20.521 | 22.280 | 23.676 |

Median latency was about 20.4 ms for both. Blood's p99 was 30.587–30.791 ms
versus stock's 21.121–22.647 ms in these runs. The polling intervals are
large relative to those differences, and the runs do not isolate polling
from scheduler or server cost. The containers were pinned to logical CPU 3
without reserving it. The host's one-minute load at trial starts was
6.86–8.72, and seven start snapshots showed a runnable Blood toolchain
process on CPU 3 or its SMT sibling, CPU 7. These are shared-host loopback
results under that load.

#### Polling sensitivity

In either benchmark mode, `--client-poll-1ms` requests 1 ms sleeps in
the client's synchronous service waits. In `--benchmark-blood`,
`--server-poll-1ms` separately requests 1 ms sleeps between Blood server
iterations. Omitting a flag keeps that side at 10 ms. The startup
discovery loop still sleeps for 10 ms and is outside measured RTT.
Stock runs the unmodified C++ server and accepts only the client flag.
Outside the benchmark both Blood programs keep their 10 ms sleeps.

Use the same binaries and image for all six conditions. The following
commands assume cgroup v2 for the whole-trial CPU readings.
Choose an available logical CPU and update both CPU IDs in the load
snapshot to match it and its SMT sibling.

```sh
export BLOOD_JOBS=1 TMPDIR=/home/adam/github.com/adamaho/bros/.blood/tmp
mkdir -p "$TMPDIR" .blood || exit 1
flock "$TMPDIR/full-native.lock" sh -ec '
  blood check
  blood lint
  blood test tf/lookup_client_tests.blood examples/lookup_client/benchmark_tests.blood
  blood build buffer_server.main -o .blood/buffer-server
  blood build lookup_client.main -o .blood/lookup-client
' || exit 1
image=ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5
docker pull "$image" || exit 1

trial() {
  printf '\n%s\n' "$*"
  cat /proc/loadavg
  ps -eLo psr=,stat=,comm= | awk '($1 == 3 || $1 == 7) && $2 ~ /^R/'
  docker run --init --rm --pull=never --network none --cpuset-cpus=3 \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -v "$PWD/.blood/lookup-client:/lookup-client:ro" \
    -v "$PWD/.blood/buffer-server:/buffer-server:ro" \
    "$image" sh -ec '
      read -r start _ </proc/uptime
      read -r _ cpu_start </sys/fs/cgroup/cpu.stat
      /lookup-client "$@"
      read -r _ cpu_end </sys/fs/cgroup/cpu.stat
      read -r end _ </proc/uptime
      awk -v s="$start" -v e="$end" -v cpu="$((cpu_end - cpu_start))" \
        "BEGIN {printf \"trial wall_s=%.2f cpu_ms=%.3f\n\", e - s, cpu / 1000}"
    ' sh "$@"
}

# Each condition appears once in each block and once at each position.
block=0
for order in 'A B F C E D' 'B C A D F E' 'C D B E A F' \
             'D E C F B A' 'E F D A C B' 'F A E B D C'; do
  block=$((block + 1))
  printf '\nBlock %s\n' "$block"
  for cell in $order; do
    case "$cell" in
      A) trial --benchmark-stock ;;
      B) trial --benchmark-stock --client-poll-1ms ;;
      C) trial --benchmark-blood ;;
      D) trial --benchmark-blood --client-poll-1ms ;;
      E) trial --benchmark-blood --server-poll-1ms ;;
      F) trial --benchmark-blood --client-poll-1ms --server-poll-1ms ;;
    esac || exit 1
  done
done
```

Each p99 is the 198th of 200 verified RTTs in that trial. The six trial
p99s per condition show run-to-run variation without pooling samples.
The requested sleeps are relative waits; actual poll spacing also
includes work in each loop and scheduler wake-up delay. A single RTT
contains separate SendGoal and GetResult waits, so its tail can include
extra sleep intervals on either leg.

`cpu_ms` is the cgroup's aggregate user plus system time from immediately
before the driver starts until it exits, including the server and, for
stock, the static publisher. This window includes discovery, readiness
and warmup. Faster trials also spend less wall time maintaining DDS
endpoints. These readings describe CPU cost for each finite trial; they
do not isolate per-lookup CPU cost, idle use, or CPU demand at a matched
request rate.

The 2026-12-31 sweep used release builds from Blood 0.0.28 (`de7e0ab5`, store
`b6a0044a`), with the same ROS packages and i7-7700K / Linux
7.0.0-48-generic host as the baseline above. The client SHA-256 was
`a89c594223dfaa314e9e63d56a3858c59412ccf839906e9c5aca0068ea05c618`;
the Blood server SHA-256 was
`8942c7c68b5cc1f53b6c1a695ccb90b41679aa2160ced6e1038fd2121fe287e3`.

All 36 trials matched all three services and verified all 36 readiness
checks, 360 warmups, and 7,200 measured lookups. No calls failed or were
skipped. RTTs below are in milliseconds; each p99 column is one block.

| Cell | Server | Client / server sleep (ms) | p50 range | p99 1 | p99 2 | p99 3 | p99 4 | p99 5 | p99 6 |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A | Stock C++ | 10 / stock | 20.350–20.427 | 22.806 | 20.557 | 23.235 | 23.218 | 21.288 | 21.053 |
| B | Stock C++ | 1 / stock | 2.240–2.587 | 4.402 | 2.617 | 2.679 | 5.163 | 2.393 | 3.159 |
| C | Blood | 10 / 10 | 20.333–20.396 | 30.697 | 30.647 | 30.822 | 30.596 | 30.602 | 30.418 |
| D | Blood | 1 / 10 | 20.721–20.983 | 21.567 | 21.432 | 21.556 | 21.549 | 21.438 | 21.441 |
| E | Blood | 10 / 1 | 20.313–20.418 | 20.974 | 20.697 | 21.354 | 20.769 | 20.913 | 20.445 |
| F | Blood | 1 / 1 | 2.243–2.443 | 3.633 | 3.995 | 3.969 | 3.902 | 3.518 | 3.658 |

With Blood, speeding either side alone cut p99 by about 9–10 ms, but
p50 stayed near 20 ms. Speeding both brought Blood's p99 to 3.518–3.995 ms.
With the same 1 ms client, stock's p99 was 2.393–5.163 ms: the ranges
overlap and stock was faster in four of the six blocks. With both Blood
intervals at their 10 ms defaults, Blood's p99 exceeded stock's in every
block (C vs A). Keeping the 10 ms client and changing only the Blood server
to 1 ms yielded a lower p99 than stock in five of six blocks (E vs A).

| Cell | Whole-trial wall (s) | Whole-trial CPU (ms) | Average share of one logical CPU |
| --- | ---: | ---: | ---: |
| A | 4.31–4.59 | 249–360 | 5.7–7.9% |
| B | 1.06–1.14 | 204–347 | 18.9–32.7% |
| C | 4.37–4.43 | 142–223 | 3.3–5.0% |
| D | 4.36–4.43 | 185–382 | 4.2–8.6% |
| E | 4.31–4.34 | 485–969 | 11.2–22.3% |
| F | 0.56–0.63 | 129–211 | 23.1–33.5% |

With the 10 ms client, faster server polling raised total CPU time in
every block at comparable trial wall time. With both at 1 ms, Blood
took a larger average share of the logical CPU while finishing the fixed
sample count much sooner. This does not establish a CPU cost at equal
offered load.

Docker 29.1.3 pinned all container processes to logical CPU 3 without
reserving it; CPU 7 was its SMT sibling. Host one-minute load at trial
starts ranged from 3.30 to 5.45, and 22 of 36 snapshots contained a
runnable `blood` thread on CPU 3 or 7. These are point-in-time load
observations; they do not account for scheduling during an individual
request. Stock and Blood also have different endpoint layouts, and
stock includes a separate publisher process. The sweep measures the
sensitivity of these matched action paths on shared-host loopback.

### CLI acceptance-timeout regression

The probe runs the built `bros` CLI against a Blood peer that receives the
goal but withholds its acceptance response. It checks for exit 0 and the
acceptance-timeout message, with no result or cancel request.

```sh
mkdir -p .blood
blood build bros_cli.main -o .blood/bros
blood build buffer_server.acceptance_timeout_probe.main -o .blood/acceptance-timeout-probe
docker run --rm --init --network none \
  -v "$PWD/.blood/bros:/bros:ro" \
  -v "$PWD/.blood/acceptance-timeout-probe:/acceptance-timeout-probe:ro" \
  ubuntu:26.04 /acceptance-timeout-probe /bros
```
