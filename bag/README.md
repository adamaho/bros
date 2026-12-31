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
   emitted in append order. The writer retains definitions and statistics,
   not the payloads.
4. Call `Writer.finish(move writer)` to write the trailer and return the
   complete byte count. The sink owner handles any flush or close. Discard the
   partial file on `Error.SinkFailure`, which includes the underlying I/O error.

`Limits.default()` allows 4 MiB of encoded definitions (counted once), 64 MiB
per CDR payload and a 1 GiB complete file. The writer reserves room for the
trailer up front. An append rejected for an unknown channel or size limit
leaves the writer usable. For callers who already have all messages in memory,
`bros.bag.writer.write` returns the whole file as a byte vector.

The ROS 2 profile uses `ros2msg` schemas, `cdr` channels, and an empty offered
QoS sequence. The file includes a summary with schema and channel definitions
and per-channel counts. Playback scans uncompressed records in file order.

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
