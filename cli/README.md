# `bros` CLI

Build from the workspace root:

```sh
mkdir -p .blood
blood build bros_cli.main -o .blood/bros
```

```sh
.blood/bros topic echo /chatter std_msgs/msg/String --once
.blood/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --rate 10 --times 50
```

Both commands accept `--qos-reliability best_effort`. This is also the
default; the transport uses volatile, best-effort KeepLast QoS. The CLI
supports only `std_msgs/msg/String` and fully qualified topic names. It
uses UDPv4 loopback, with DDS participant slot 1 for `bros` and slot 0 for
its peer. Run only one `bros` CLI per domain. `ROS_DOMAIN_ID` must be a
decimal integer in `0`–`232` and defaults to `0` when unset. Socket
availability depends on the host.

`echo --once` prints one YAML document (`data:` with a double-quoted
string, followed by `---`) and exits. It exits 1 after 10 seconds without
a sample. `pub` requires a positive `--times` and accepts an integer
`--rate` from 1 to 1000 Hz (default 1). The publication schedule may span
at most 60 seconds. `pub` exits silently on success after making that
many publish calls. Discovery advances on each call, and volatile
samples sent before matching can be dropped. A successful exit does
not confirm delivery; check the subscriber. Usage errors exit 2;
transport, message, and I/O errors exit 1.

## Run an installed executable

```sh
.blood/bros run PACKAGE EXECUTABLE [args...]
```

`run` looks up the package in `AMENT_PREFIX_PATH` and starts its executable
from `lib/PACKAGE`. It passes every remaining argument verbatim, including
`--ros-args`, and inherits stdin, stdout and stderr. The CLI does not initialize
ROS networking and returns the child's exit code (or `128 + signal`).

## Inspect an MCAP bag

```sh
.blood/bros bag info recording.mcap
```

`bag info` runs offline and ignores `ROS_DOMAIN_ID`. It reports the total
message count, the earliest and latest message log times as Unix
nanoseconds, and the elapsed duration in nanoseconds. It lists each
topic and schema type with a message count, combining channels that
share both. Channels without a schema are shown as `<unknown>`. An
empty bag has no start or end time and a duration of zero.

The command reads one regular MCAP file up to 64 MiB into memory. It
supports direct records, uncompressed chunks and Zstandard chunks.
Zstandard output is limited to 64 MiB per chunk and 256 MiB across the
file. LZ4 remains unsupported. Malformed records detected by
the MCAP reader, unsupported compression, file errors, and summaries that
would exceed 4 MiB exit 1 without printing a summary. The reader does not
verify CRCs or indexes.

## Play selected topics from an MCAP bag

```sh
.blood/bros bag play recording.mcap --topics /clock /odom /scan
```

`bag play` uses the same bounded MCAP reader as `bag info`. It requires
at least one fully qualified topic name after `--topics` and publishes
only those topics. Before creating publishers it checks topic presence,
schema names and CDR encapsulation. It forwards serialized message bodies
without decoding them. Playback preserves the selected messages'
log-time spacing and uses reliable, volatile KeepLast QoS (depth 10).
It uses the same loopback and `ROS_DOMAIN_ID` settings as `topic pub`,
polling for discovery for two seconds before playback and for repairs
for half a second afterward. Start the subscriber before playback;
success does not confirm delivery.

## Message argument

Pass a single-line flow mapping with exactly one unquoted `data` key:

- Plain strings start with an ASCII letter and continue with ASCII
  letters, digits, spaces, `_`, `.`, or `-`. Put whitespace after `:`;
  surrounding whitespace is ignored. Quote `true`, `false`, `null`,
  `yes`, `no`, `on`, and `off` (in any case) to send them as strings.
- Double-quoted strings use JSON string syntax. Use these for empty
  strings, Unicode, punctuation, or escapes, e.g. `'{data: "héllo,\nworld"}'`.
  NUL is invalid in ROS string data.
- Other YAML forms (including single quotes, block mappings, extra
  keys, collections, comments, tags, and aliases) are unsupported.

## Stock ROS 2 Lyrical interop

Start a fresh container with `--network none` for each direction:

```sh
docker run --rm -it --network none \
  -e ROS_DOMAIN_ID=37 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/bros:/bros:ro" ros:lyrical-ros-base bash
```

Stock ROS publisher → `bros topic echo`, inside the first container:

```sh
timeout 15s ros2 topic pub /chatter std_msgs/msg/String '{data: from ROS}' \
  --rate 10 --qos-reliability best_effort >/dev/null &
peer=$!
/bros topic echo /chatter std_msgs/msg/String --once
kill "$peer" 2>/dev/null || true
```

Expect `data: "from ROS"` followed by `---`.

`bros topic pub` → stock ROS subscriber, inside the second container:

```sh
timeout 15s ros2 topic echo /chatter std_msgs/msg/String --once --no-daemon \
  --qos-reliability best_effort &
peer=$!
/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --rate 10 --times 50
wait "$peer"
```

Expect `data: hello` followed by `---` from the stock subscriber.
