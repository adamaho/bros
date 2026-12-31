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
from 16 to 256 to fit the trial without admission rejections; the 5 s
result retention and 10 ms requested server polling sleep stay the same.
The client uses the same synchronous code with a 10 ms requested sleep
while waiting for replies, domain 0, local slots 9–14, and reliable
service history depth 1 in both modes. It routes to stock's single
participant or to the Blood server's paired service slots. Stock also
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
