# ROS 2 Lyrical baseline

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

## Blood and stock C++ GetParameters servers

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
