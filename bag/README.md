# Writing a ROS 2 MCAP file

`bros.bag.writer.Writer` writes a standalone `.mcap` file to an injected
`bros.bag.writer.Sink`:

1. Provide a sink layer. Its `write_all` method appends the supplied bytes.
   `Sink.Stdout` is available for writing to stdout. Start the sink at offset
   zero and keep it dedicated to the same writer through `finish`.
2. Open the writer with the schemas, channels, and limits for the file. Give
   each schema its ROS 2 type name and `.msg` definition, with dependency
   definitions for nested types. Each channel references a schema and gives
   the ROS topic name.
3. Append each `bros.bag.mcap.Message` with its channel ID, timestamps in
   nanoseconds, and serialized CDR (including encapsulation). Messages are
   emitted in append order. `Writer.open` retains definitions and statistics
   without buffering the payloads.
4. Call `Writer.finish(move writer)` to write the trailer and return the
   complete byte count. The sink owner handles any flush or close. Discard the
   partial file on `Error.SinkFailure`, which includes the underlying I/O error.

`Limits.default()` allows 4 MiB of encoded definitions (counted once), 64 MiB
per CDR payload and a 1 GiB complete file. The writer reserves room for the
trailer up front. An append rejected for an unknown channel or size limit
leaves the writer usable. For callers who already have all messages in memory,
`bros.bag.writer.write` returns the whole file as a byte vector.

The ROS 2 profile uses `ros2msg` schemas and `cdr` channels. The offered QoS
sequence defaults to empty; `Channel.offered_qos_profiles` can supply recorded
offers. The file includes a summary with schema and channel definitions and
per-channel counts.

## Indexed playback

Use `Writer.open_indexed(schemas, channels, limits, max_chunk_bytes)` with the
same sink, `append`, and `finish` calls. This writes uncompressed chunks in
append order and adds Message Index and Chunk Index records, so stock ROS 2
can play the messages in receive (`log_time_ns`) order.

Set `max_chunk_bytes` to a value from 31 through `u32.MAX`. It counts the
31-byte MCAP Message framing plus the CDR bytes of each message in the
chunk. The writer starts a new chunk before exceeding the bound and returns
`Error.MessageLimit` if a single encoded Message cannot fit. It buffers one
chunk and its message indexes, plus the chunk indexes for the summary.
`max_file_bytes` includes all pending chunks and indexes.

Use `Writer.open_indexed_with_compression(schemas, channels, limits,
max_chunk_bytes, .Zstd)` to compress chunks with Blood's Zstandard encoder.
The writer uses one temporary frame buffer and codec workspace per chunk. It
stores a Zstandard frame and an uncompressed-record CRC when the frame saves
space after including both compression tags and stays within the reader's
64 MiB per-chunk and 256 MiB cumulative decompression limits; otherwise it
writes the original chunk. Message offsets still refer to the decoded records.
The file limit uses the uncompressed layout, so compression does not increase
how much data the writer accepts. `finish` returns the actual bytes written.

## Check stock Lyrical interoperability

From the repository root, generate a standalone bag with a String and a Clock
sample using [the Blood probe](../examples/bag_writer_probe/main.blood):

```sh
mkdir -p .blood
blood build bag_writer_probe.main -o .blood/bag-writer-probe
.blood/bag-writer-probe > .blood/writer-probe.mcap
docker run --rm --init --pull never --network none \
  -v "$PWD/.blood/writer-probe.mcap:/probe.mcap:ro" \
  ros:lyrical-ros-base bash -ec '
    export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
    info=$(ros2 bag info /probe.mcap)
    printf "%s\n" "$info"
    grep -Eq "^Messages:[[:space:]]+2$" <<<"$info"
    grep -Fq "Topic: /mcap_string | Type: std_msgs/msg/String | Count: 1" <<<"$info"
    grep -Fq "Topic: /clock | Type: rosgraph_msgs/msg/Clock | Count: 1" <<<"$info"
    ros2 topic echo /mcap_string std_msgs/msg/String --no-daemon --once --timeout 15 >/tmp/string &
    string_pid=$!
    ros2 topic echo /clock rosgraph_msgs/msg/Clock --no-daemon --once --timeout 15 >/tmp/clock &
    clock_pid=$!
    ros2 bag play /probe.mcap --delay 3 --disable-keyboard-controls --progress-bar-update-rate 0
    wait "$string_pid"
    wait "$clock_pid"
    grep -Fx "data: blood mcap" /tmp/string
    grep -Fx "  sec: 42" /tmp/clock
    grep -Fx "  nanosec: 123000000" /tmp/clock
  '
```

`ros2 bag info` should report two messages, one on `/mcap_string`
(`std_msgs/msg/String`) and one on `/clock` (`rosgraph_msgs/msg/Clock`).

To check receive order across chunks, generate the indexed variant and use
the same Blood probe as a subscriber:

```sh
.blood/bag-writer-probe --indexed > .blood/writer-probe-indexed.mcap
docker run --rm --init --pull never --network none \
  -v "$PWD/.blood/writer-probe-indexed.mcap:/probe.mcap:ro" \
  -v "$PWD/.blood/bag-writer-probe:/probe:ro" \
  ros:lyrical-ros-base bash -ec '
    set -o pipefail
    export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
    ros2 bag info /probe.mcap 2>&1 | tee /tmp/info
    grep -Eq "^Messages:[[:space:]]+4$" /tmp/info
    grep -Fq "Topic: /mcap_string | Type: std_msgs/msg/String | Count: 3" /tmp/info
    grep -Fq "Topic: /clock | Type: rosgraph_msgs/msg/Clock | Count: 1" /tmp/info
    /probe --observe >/tmp/received &
    observer_pid=$!
    ros2 bag play /probe.mcap --message-order received --delay 3 \
      --disable-keyboard-controls --progress-bar-update-rate 0 2>&1 | tee /tmp/play
    wait "$observer_pid"
    if grep -qi "no message index" /tmp/info /tmp/play; then exit 1; fi
    diff -u <(printf "early\nmiddle\nlate\n") /tmp/received
  '
```

The probe's `--playback-qos` mode writes one reliable, transient-local sample
each on `/map` and `/tf_static` at the start, with best-effort `/scan` samples
at the start and 14 seconds later. Play all three topics to leave time for
late subscribers to receive the durable samples during playback.
