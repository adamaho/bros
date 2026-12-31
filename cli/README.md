# `bros` CLI

Build from the workspace root:

```sh
mkdir -p .blood
blood build bros_cli.main -o .blood/bros
```

```sh
.blood/bros topic echo /chatter --once
.blood/bros topic echo /chatter std_msgs/msg/String --raw --once
.blood/bros topic echo /odom --once --field pose.pose.position.x
.blood/bros topic echo /odom --field pose.pose.position.x --timeout 5
.blood/bros topic echo /cmd_vel geometry_msgs/msg/TwistStamped --once --field twist.angular.z
.blood/bros topic echo /scan sensor_msgs/msg/LaserScan --once --no-arr --peer-slot 1
.blood/bros topic echo /scan sensor_msgs/msg/LaserScan --once --field 'ranges.[0]' --peer-slot 1
.blood/bros topic echo /map --discover-peers --once --field info.width
.blood/bros topic echo /map --discover-peers --once --field 'data.[3407]' --local-slot 10
.blood/bros topic echo /clock rosgraph_msgs/msg/Clock --once --field clock.nanosec --peer-slot 1
.blood/bros topic echo /joint_states sensor_msgs/msg/JointState --once --field 'position.[0]' --peer-slot 1
.blood/bros topic echo /joint_states sensor_msgs/msg/JointState --once --no-arr --peer-slot 1
.blood/bros topic echo /imu --discover-peers --once --timeout 4 --field angular_velocity.z
.blood/bros topic echo /imu sensor_msgs/msg/Imu --discover-peers --once --timeout 4 --field 'orientation_covariance.[0]'
.blood/bros topic echo /points --discover-peers --once --timeout 4 --field 'fields.[0].name'
.blood/bros topic echo /points sensor_msgs/msg/PointCloud2 --discover-peers --once --timeout 4 --no-arr
.blood/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --rate 10 --times 50
```

Both commands accept
`std_msgs/msg/String`, `geometry_msgs/msg/Twist`, and
`geometry_msgs/msg/TwistStamped`. `echo` also accepts
`nav_msgs/msg/Odometry`, `nav_msgs/msg/OccupancyGrid`, `sensor_msgs/msg/LaserScan`,
`rosgraph_msgs/msg/Clock`, `sensor_msgs/msg/JointState`, `sensor_msgs/msg/Imu`,
`sensor_msgs/msg/PointCloud2`, and the
[standard scalar messages](#publish-standard-scalar-messages). `pub` also
accepts these scalars and requires a
fully qualified topic name and an explicit type. `echo` can infer any of its
supported types from a configured peer or discovered peers. With the type omitted, `echo`
also accepts relative names and initially allows up to two seconds to check for
competing types. With `--discover-peers`, formatted echo keeps looking if the
topic is still absent. It gives a late type up to two seconds to settle, using
at most half the remaining `--timeout` budget so there is time to receive a
sample (10 seconds total by default). It exits 1
if no type is discovered, the type is unsupported, or endpoints advertise
multiple types. Pass an explicit type with a fully qualified name to skip type
discovery or select a type on an ambiguous topic.

`--discover-peers` learns peer slots from loopback multicast. For stock Fast DDS
using `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST`, discovery is unicast-only; use
explicit slots, for example `bros topic echo /chatter --once --peer-slot 0 --local-slot 1`
when the publisher is on slot 0.

`echo --raw --once` accepts explicit or discovered ROS message types without
requiring Blood message bindings. It prints the received serialized bytes,
including the CDR encapsulation and any received padding, using Lyrical's
`b'...'` representation followed by `---` on its own line. Like stock
Lyrical, raw echo prints the entire sample even with `--truncate-length` (`-l`)
or `--full-length` (`-f`). `--raw` cannot be combined with `--field` or
`--no-arr`.

By default, `pub` uses reliable, volatile KeepLast QoS with depth 10,
matching Lyrical. To request the earlier publisher behavior, pass
`--qos-reliability best_effort --qos-depth 5`. Explicit-type `echo` uses
volatile, best-effort KeepLast QoS with depth 5. Inferred-type `echo` requests reliable delivery
and transient-local durability only when all discovered publishers offer
the respective policy. Passing any QoS flag to inferred-type `echo` selects
the same defaults and overrides as explicit-type `echo`:

- `--qos-reliability reliable|best_effort`
- `--qos-durability volatile|transient_local`
- `--qos-depth DEPTH`: positive decimal integer up to 2,147,483,647
  (up to 1,000 for a reliable publisher).
- `--qos-liveliness system_default|automatic|manual_by_topic`: Blood's
  system default is `automatic`. ROS's `unknown` and `best_available` are
  unsupported.
- `--qos-liveliness-lease-duration-seconds SECONDS`: finite, nonnegative
  seconds below 2,147,483,648 after floating-point parsing, truncated to
  whole nanoseconds. For example, `2147483647.999999999` rounds up to the
  excluded limit. A value that converts to zero keeps the profile default
  (an infinite lease).

These CLI flags affect DDS endpoint negotiation only. The CLI does not
assert liveliness or enforce lease expiry.

By default, these two commands use UDPv4 loopback with one DDS peer.
`ROS_DOMAIN_ID` must be a decimal integer in `0`–`232` and defaults to `0`
when unset. `--peer-slot`
defaults to `0`; `--local-slot` defaults to `1` unless the peer slot is `1`,
in which case it defaults to `0`. Both slots must be distinct nonnegative
decimal integers whose DDS ports fit the domain. Choose an unused local slot.

`echo --once` prints one sample followed by `---` and exits. String
output is a `data:` mapping with a double-quoted string. For the full
unquoted value, use `--field data` with an explicit or inferred String
type. This preserves embedded newlines. Odometry output
includes the full message and both covariance arrays. To print just one
Odometry value, supply one `--field PATH`: `pose.pose.position.x`,
`pose.pose.position.y`, `pose.pose.position.z`, `twist.twist.linear.x`,
or `twist.twist.angular.z`. Twist output includes both vectors; TwistStamped
output also includes the header. Use `--field` with `linear.x`, `linear.y`,
`linear.z`, `angular.x`, `angular.y`, or `angular.z` for Twist, adding the
`twist.` prefix for TwistStamped. Clock supports `clock.sec` and `clock.nanosec`.

Use `--truncate-length N` (`-l N`) to limit each array to its first N elements
in typed YAML output, with a separate `'...'` item if more elements follow.
Strings are limited to N Unicode characters plus `...` if shortened. Zero is
valid. `--full-length` (`-f`) overrides the limit regardless of flag order.
Without either option, the existing 128-element and 128-character limits
apply, except that String `data` and Odometry `child_frame_id` remain unbounded.
On types that support `--no-arr`, it prints array summaries using the original
size even when a limit is set.

Directly selected scalars and sequences bypass truncation and `--no-arr`;
selected submessages use the YAML limit. For LaserScan,
select a scalar such as `range_min`, an element such as `ranges.[0]`, or a
sequence such as `ranges` or `intensities` (printed in full as `array('f', [...])`).
For PointCloud2, `fields.[0].name` selects the first field's name and
`data.[0]` reads the first unsigned byte. Explicitly selecting `data` or
`fields` prints the entire sequence; `fields.[0]` prints YAML for the first
PointField, so the limit still applies to its name.

For Imu, select quaternion or vector components such as `orientation.w`
and `linear_acceleration.x`. The three covariance arrays use zero-based
indexes from 0 through 8. Use `--no-arr` to show their type and length
in place of their values.

For JointState, select `header.stamp.sec`, `header.stamp.nanosec`,
`header.frame_id`, or an element of `name`, `position`, `velocity`, or `effort`
using zero-based `.[index]` syntax. An out-of-range index exits 1.

`--timeout SECONDS` (also `--timeout=SECONDS`) accepts positive finite seconds up
to 60, including fractions and scientific notation. Durations are truncated to
whole nanoseconds; a positive value below one nanosecond expires immediately.
Zero, negative, nonfinite, malformed, and above-limit values are usage errors
(exit 2). With `--once`,
echo stops at the first sample or at the deadline. With `--timeout` alone, echo
prints samples until the deadline. For a known type, reaching the explicit
deadline exits 0 and prints nothing if no sample arrived. If type inference
finds no type, echo warns and exits 1.

The timeout is one monotonic budget for both discovery and receiving samples.
Type inference spends up to two seconds checking for competing types. Supply
an explicit type when the timeout is two seconds or less so that time remains
for receiving samples. Lyrical starts its timer after type lookup.
Without `--timeout`, `bros` still requires `--once` and exits 1 if no sample
arrives within the existing 10-second budget.

On Linux, pass `--discover-peers` to receive from DDS
publishers that announce on loopback multicast, including publishers that
start while echo is running. This mode defaults to local slot `9`, accepts
`--local-slot`, and cannot be combined with `--peer-slot`.
Without an explicit type, `echo` checks publisher and subscriber types
during the initial discovery window. Only publishers influence QoS.
The same participant continues discovering peers while receiving samples
of the selected type.

```sh
.blood/bros topic echo /chatter std_msgs/msg/String --discover-peers --timeout 15
.blood/bros topic echo /scan --discover-peers --field header.frame_id --once --timeout 5
```

`topic pub --discover-peers` and `topic echo --discover-peers`
both announce and listen on Linux loopback multicast. Use different local
slots for processes on the same host (default 9). Neither needs a peer
slot. The publisher keeps discovering while waiting and between writes.
For example, start the `/chatter` echo above, then run:

```sh
.blood/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --discover-peers --local-slot 3 --once
```

The dynamic publisher accepts waits for up to 32 send-ready subscriptions
across up to eight peers. A successful wait does not confirm delivery.

Full JointState output quotes joint names.

`pub --once` (`-1`) writes one sample and exits. Use `--times N` for multiple
writes; it requires a positive count and cannot be combined with `--once`.
Put publish options after the topic, message type, and optional YAML payload.
`--rate` accepts integer rates from 1 to 1000 Hz (default 1), and a publication
schedule may span at most 60 seconds. The default publisher QoS matches Lyrical:
reliable, volatile, keep-last depth 10, with automatic liveliness and an
infinite lease.

By default `--once` waits for one compatible DDS subscription before writing.
Use `-w N` (`--wait-matching-subscriptions N`) to set the minimum for either
mode, or `-w 0` to start without waiting. Counts are for matching endpoints of
the configured loopback peer participant once it acknowledges the publisher's
DDS announcement. The wait defaults to 10 seconds;
`--max-wait-time-secs SECONDS` accepts positive decimal seconds from 1 ns to
60 seconds. A deadline alone implies a minimum of one match and cannot be
combined with `-w 0`. A match timeout exits 1 and writes no samples. Matching
does not confirm delivery.

Stock Lyrical waits indefinitely unless given a deadline and defaults to one
match for `--times` as well as `--once`. For compatibility with existing
`bros` usage, `--times` with neither wait option starts immediately for
best effort and polls for discovery for two seconds for reliable QoS,
without requiring a match. Both QoS modes poll between writes.

`--keep-alive SECONDS` keeps the publisher available after its last write
for discovery and reliable repairs. It accepts decimal seconds from 0 to 60.
Zero exits immediately after writing. For example, to give a late reader
three seconds to discover a retained message:

```sh
.blood/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --once -w 0 \
  --discover-peers --qos-durability transient_local --keep-alive 3
```

Without this option, reliable publishers poll for acknowledgments and repairs
for half a second; best-effort publishers exit directly. Stock defaults to a 0.1 second
keep-alive and prints reports; `bros` is silent on success. A reliable
transient-local publisher can replay retained samples to a matching late
reader while it is alive; best effort only sends live samples. Usage errors
exit 2; transport, message, and I/O errors exit 1.

To exchange a sample between two `bros` processes, run both in the same
loopback environment and give them reciprocal slots:

```sh
.blood/bros topic echo /chatter std_msgs/msg/String --once \
  --qos-reliability reliable --qos-durability transient_local \
  --local-slot 2 --peer-slot 3 &
reader=$!
.blood/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --once \
  --qos-reliability reliable --qos-durability transient_local \
  --local-slot 3 --peer-slot 2
wait "$reader"
```

### Check String streaming with three readers

Run these commands together in an isolated Lyrical container with the
Blood CLI mounted at `/bros`. The stock reader, the explicit Blood reader
and the Blood reader that infers the type each use a different participant.
The publisher waits for all three before sending four messages.

```sh
set -e
ros2 topic echo /chatter std_msgs/msg/String --no-daemon --qos-reliability reliable \
  --timeout 8 --field data >/tmp/stock &
stock=$!
/bros topic echo /chatter std_msgs/msg/String --local-slot 7 --discover-peers \
  --timeout 8 --field data >/tmp/explicit &
explicit=$!
/bros topic echo /chatter --local-slot 8 --discover-peers \
  --timeout 8 --field data >/tmp/inferred &
inferred=$!
/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --discover-peers \
  -w 3 --max-wait-time-secs 5 --times 4 --rate 5 --keep-alive 1
wait "$stock"
wait "$explicit"
wait "$inferred"
test "$(grep -cx hello /tmp/stock)" = 4
cmp /tmp/stock /tmp/explicit
cmp /tmp/stock /tmp/inferred
```

## Publish standard scalar messages

Under `std_msgs/msg/`, `pub` supports `Bool`, `Byte`, `Char`, `Empty`,
`Float32`, `Float64`, `Int8`, `Int16`, `Int32`, `Int64`, `UInt8`, `UInt16`,
`UInt32`, and `UInt64`. These types also accept the stock `std_msgs/TYPE`
spelling.

Pass one YAML mapping (flow or block) with a `data` field. `Empty` takes only
an empty mapping. For these types, `{}` or an omitted YAML argument uses the
ROS defaults (`false` or zero where applicable).

- `Bool` takes a YAML boolean. Integers take YAML integers within the named
  width and sign. `Char` takes an integer in `0`–`255`.
- `Byte` takes a one-element sequence with an integer in `0`–`255`, or a
  `!!binary` value that decodes to exactly one byte.
- Floats take YAML numbers or explicit `.inf`, `-.inf`, and `.nan`. A
  decimal value outside the finite range is rejected.

Input is limited to one document of at most 4096 bytes. Unknown or
duplicate fields, anchors and aliases, and explicit tags other than
`Byte`'s `!!binary` are rejected. Quoted strings are not converted to
numbers or booleans.

```sh
.blood/bros topic pub /probe/ready std_msgs/msg/Bool '{data: true}' --times 1 --qos-reliability reliable
.blood/bros topic pub /probe/byte std_msgs/msg/Byte '{data: [255]}' --times 1 --qos-reliability reliable
.blood/bros topic pub /probe/count std_msgs/msg/UInt64 '{data: 18446744073709551615}' --times 1 --qos-reliability reliable
.blood/bros topic pub /probe/tick std_msgs/msg/Empty --times 1 --qos-reliability reliable
```

## Publish Twist messages

Pass one YAML mapping as the message argument. A `Twist` has `linear` and
`angular` mappings with finite numeric `x`, `y`, and `z` fields. A `TwistStamped`
has a `twist` mapping and a `header`. Set the header with one of:

- `header: {stamp: {sec: 12, nanosec: 345}, frame_id: probe}` for a fixed stamp.
  `sec` is a signed 32-bit integer; `nanosec` is in `0`–`999999999`.
- `header: {stamp: now, frame_id: probe}` to set the stamp from wall time at
  each write.
- `header: auto` to set the stamp from wall time at each write and leave
  `frame_id` empty.

Omitted fields keep their ROS defaults (zero numbers and empty strings).
Flow and block mappings are accepted in a single document up to 4096 bytes;
unknown or duplicate fields, aliases, anchors, and explicit YAML tags are rejected.

To check with stock ROS 2 Lyrical, run the publisher and echo peer in the
same fresh Docker container with `--network none`. This keeps DDS on the
container's private loopback. Use the probe topics below and keep the
container disconnected from robots and the host network.

```sh
docker run --rm --init -it --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/bros:/bros:ro" ros:lyrical-ros-base bash
```

Inside the container:

```sh
ros2 topic echo /probe/twist geometry_msgs/msg/Twist --once --no-daemon --timeout 10 \
  --qos-reliability reliable &
reader=$!
/bros topic pub /probe/twist geometry_msgs/msg/Twist \
  '{linear: {x: 0.25}, angular: {z: -0.5}}' --times 1 --qos-reliability reliable
wait "$reader"

ros2 topic echo /probe/twist_stamped geometry_msgs/msg/TwistStamped --once --no-daemon --timeout 10 \
  --qos-reliability reliable &
reader=$!
/bros topic pub /probe/twist_stamped geometry_msgs/msg/TwistStamped \
  '{header: {stamp: now, frame_id: probe}, twist: {linear: {x: 0.25}}}' \
  --times 1 --qos-reliability reliable
wait "$reader"
```

## List topics

```sh
.blood/bros topic list
.blood/bros topic list -t --include-hidden-topics --peer-slot 0 --peer-slot 1
.blood/bros topic find sensor_msgs/msg/LaserScan --peer-slot 1
.blood/bros topic find geometry_msgs/msg/TwistStamped --peer-slot 1 -c
```

`topic find TYPE` lists each matching topic once in lexical order, including
subscription-only topics. The type must match exactly. Use `-c` or
`--count-topics` for the count and `--include-hidden-topics` to include
hidden names.

`topic list` discovers remote DDS publications and subscriptions, including
topics that have only subscribers. It prints one fully qualified topic name
per line in lexical order. `-t` (`--show-types`) appends the sorted distinct
types in brackets, for example `/odom [nav_msgs/msg/Odometry]`.
`-c` (`--count-topics`) prints only the number of distinct visible topic
names, even with `-t`.
`--include-hidden-topics` includes topics with any component starting with
`_`. DDS built-in topics, ROS graph announcements, and service request and
reply channels are excluded.

The command uses the same loopback discovery window and `ROS_DOMAIN_ID`,
`--spin-time`, `--peer-slot`, and `--local-slot` settings as [node list](#list-nodes).
Start the peers first. An empty result prints nothing in list mode or `0`
in count mode and exits 0.
Invalid arguments exit 2; transport and output errors exit 1.
If a participant advertises more than 256 topic publications or more than
256 topic subscriptions at once, the command reports the limit and exits 1.

To verify the list against the Blood Burger simulator, run both binaries
in an isolated container:

```sh
blood build burger_udp.main -o .blood/burger_udp
docker run --rm --network none \
  -v "$PWD/.blood/burger_udp:/burger:ro" -v "$PWD/.blood/bros:/bros:ro" \
  ubuntu:26.04 sh -ec '
    /burger & sim=$!
    /bros topic list -t --peer-slot 1 --spin-time 3
    wait "$sim"
  '
```

Expect `/cmd_vel [geometry_msgs/msg/TwistStamped]` from the Burger's
subscription, alongside its published topics such as `/odom [nav_msgs/msg/Odometry]`.

## Inspect a topic

```sh
.blood/bros topic info /odom --peer-slot 1
.blood/bros topic type /cmd_vel --peer-slot 1
```

Both commands take a fully qualified topic name and use the same loopback
discovery, slots, and `--spin-time` as `topic list`. `info` prints the type
and counts every discovered publisher and subscription on the topic, including
for hidden topics. When a topic advertises multiple types, `info` prints a
quoted list, for example `Type: ['std_msgs/msg/Bool', 'std_msgs/msg/String']`.
`type` prints the sorted distinct types, one per line, and excludes hidden
topics. If no matching topic is discovered, both exit 1; `info` writes
`Unknown topic '/name'` to stderr and `type` exits silently. Invalid arguments
exit 2; transport and output errors exit 1.

In the isolated Burger container above, replace the `topic list` command
with these queries (use `--spin-time 2` for each):

```text
$ /bros topic info /odom --peer-slot 1 --spin-time 2
Type: nav_msgs/msg/Odometry
Publisher count: 1
Subscription count: 0
$ /bros topic info /cmd_vel --peer-slot 1 --spin-time 2
Type: geometry_msgs/msg/TwistStamped
Publisher count: 0
Subscription count: 1
$ /bros topic type /cmd_vel --peer-slot 1 --spin-time 2
geometry_msgs/msg/TwistStamped
```

## Measure a topic's receiving rate

```sh
.blood/bros topic hz /chatter --window 100 --wall-time
.blood/bros topic hz /scan --use-sim-time
```

`topic hz` discovers the topic type and subscribes to serialized samples, so
ordinary ROS message types do not need Blood bindings. It reports an error if
the topic type cannot be discovered or the topic has multiple types. It uses
the same `ROS_DOMAIN_ID`, `--spin-time` (five seconds by default), and local and
repeatable peer-slot settings as [node list](#list-nodes). Its depth is 5; it
requests reliable or transient-local delivery only if every discovered
publisher offers that policy.
For `topic hz`, `topic bw`, and `topic delay`, `--discover-peers` listens
for loopback multicast announcements for up to half of `--spin-time`.
Add `--announce` on Linux when peers need to discover the monitor before
they offer topics. The monitor then subscribes with the same DDS participant
it announced during discovery. Both modes monitor up to eight discovered
peer slots. If no peers announce, type lookup fails. To include a publisher
on a new slot, restart the monitor while that publisher is announcing.
Passing either liveliness flag selects the sensor-data profile with the
specified overrides, while still discovering the topic type.

The report shows the average receiving rate in Hz, the minimum, maximum,
and population standard deviation of inter-arrival times in seconds, and the
number of intervals measured. `-w` or `--window` sets the maximum number of
recent intervals to retain (a positive integer, default 10,000). The first
sample establishes a timestamp. Like stock Lyrical, the command checks about
once a second and skips the report if the newest arrival has the same
timestamp as the last report. Equal-timestamp arrivals still count as
zero-length intervals in the window.
The default clock is system wall time. `-s` or `--use-sim-time` timestamps
arrivals with the latest `/clock` reading. Include the clock publisher in
the discovered or configured peers. Measurements need a positive clock
reading; a rewind clears the window. Discovery and report checks keep running
while simulated time is paused. `--wall-time` takes precedence if both flags
are supplied. The receiving rate can differ from the publisher's configured rate.

On a backward wall-clock step, `bros` restarts the window at the current
arrival and forgets the last reported timestamp. Stock Lyrical restarts after
a backward step only if it goes before the window's original baseline, so a
smaller step can produce a negative interval. A zero or negative wall
timestamp in `bros` clears both the intervals and their baseline; the next
positive arrival starts a new window. Stock Lyrical clears only the intervals
at zero and rejects negative clock readings in `rclpy`.

## Measure a topic's receiving bandwidth

```sh
.blood/bros topic bw /scan --window 20
```

`topic bw` discovers one named topic and subscribes to serialized samples, so
ordinary ROS message types do not need Blood bindings. Discovery, domain, and
local and repeatable peer-slot settings are the same as for
[`topic hz`](#measure-a-topics-receiving-rate). By default it chooses
reliability and durability from the discovered publishers. Supplying
any topic QoS flag instead overrides the sensor-data profile
(best effort, volatile, depth 5).

`-w` or `--window` sets the maximum number of recent messages to retain
(a positive integer, default 100). Each report divides the received bytes in
the window by the wall time from its oldest arrival to the report. The mean,
minimum, and maximum serialized message sizes use the same decimal units as the
bandwidth: B, KB, or MB. The size includes CDR encapsulation and any padding in
the received serialized sample, but excludes UDP and RTPS headers. For example,
with Fast DDS on stock Lyrical a one-character String can arrive as 12 bytes,
while a Blood publisher can send the same message as 10 bytes.

The command checks about once per second. It reports only with at least two
messages and when the newest arrival timestamp differs from the one in the
last report. If the report time is at or before the oldest arrival, it warns
and clears the window. The output reflects samples received by this subscriber;
it can differ from the publisher's sending bandwidth.

## Measure a topic's header timestamp delay

```sh
.blood/bros topic delay /scan --window 20
.blood/bros topic delay /scan --use-sim-time
```

`topic delay` discovers a single message type and measures receive time
minus the message's `header.stamp`. It uses the same discovery, domain, and
peer-slot settings as [`topic hz`](#measure-a-topics-receiving-rate) and the same
publisher-based defaults and QoS overrides as
[`topic bw`](#measure-a-topics-receiving-bandwidth).

Supported types have a known leading `std_msgs/msg/Header`, including
`diagnostic_msgs/msg/DiagnosticArray`, the supported stamped geometry
messages, `nav_msgs/msg/Odometry`, `nav_msgs/msg/Path`, and sensor messages
such as `LaserScan`, `Imu`, `Image`, `PointCloud2`, and `JointState`. See
[`topic_delay.blood`](topic_delay.blood) for the full list. Headerless
messages such as `std_msgs/msg/String`, nested headers such as those in
`tf2_msgs/msg/TFMessage`, and unknown message layouts are rejected.

The first sample establishes the time baseline. Then, about once a second,
the command prints `average delay`, minimum, maximum, population standard
deviation (all in seconds), and `window` (the number of delays retained).
`-w` or `--window` sets the maximum number of recent delays (a positive
integer, default 10,000). If a window contains delays but its latest arrival
timestamp has already been reported, the command prints `no new messages`.

The default clock is system wall time. With `-s` or `--use-sim-time`, arrivals
use the latest `/clock` reading from the discovered or configured peers.
There are no measurements until a positive reading arrives. A rewind clears
the window, and the next sample establishes a new baseline. Report checks
continue at one-second intervals while simulation is paused. Stock Lyrical
schedules reports on ROS time in simulated mode and only clears the window
for a positive rewind when an arrival falls before the original baseline.
The publisher's header must use the same time base to interpret the results
as latency. A header stamp ahead of the receive clock produces a negative
delay. The DDS source timestamp is not used.

## Discover services

```sh
.blood/bros service list
.blood/bros service list -t --include-hidden-services --peer-slot 1 --peer-slot 2
.blood/bros service info /map --verbose
.blood/bros service type /map
.blood/bros service find nav_msgs/srv/GetMap
.blood/bros service find nav_msgs/srv/GetMap --count-services
```

`service list` prints discovered service names in lexical order. `-t`
(`--show-types`) appends the sorted distinct ROS types, for example
`/map [nav_msgs/srv/GetMap]`. `-c` (`--count-services`) prints only the
number of distinct visible service names, even with `-t`.

`service info NAME` prints `Type:`, `Clients count:`, and `Services count:`.
If the name has multiple types, `Type:` shows a sorted, quoted list and the
counts cover all types. As in Lyrical Fast DDS, a reply reader counts as a
client and a request reader counts as a server, even when its paired writer
has not been discovered. An unknown name prints `Unknown service 'NAME'` to
stderr and exits 1. `-v` (`--verbose`) also shows each client and server's node
name and namespace, service type hash, and the GUIDs and QoS of the request and
response endpoints.

`service type NAME` matches a fully qualified service name and prints its
distinct types in lexical order, one per line. It exits silently with status 1
if the name does not match a discovered service.

`service find TYPE` matches the exact ROS type (for example
`nav_msgs/srv/GetMap`) and prints each matching name once in lexical order.
`-c` (`--count-services`) prints the number of matching names instead.
An empty `list` or `find` result exits 0; `find -c` prints `0` in that case.

All four commands include client-only services and accept
`--include-hidden-services` to include names with a component starting with `_`.
For `info`, put the flag before the verb: `service --include-hidden-services info NAME`.
Use `service --include-hidden-services type NAME` or put the flag after `type`.
For `list` and `find`, put it after the verb: as in Lyrical, a service-level flag
alone has no effect on those two commands. Query options can appear before or
after `NAME` or `TYPE`.
They use the same `ROS_DOMAIN_ID`, `--spin-time`, `--peer-slot`, and `--local-slot`
settings as [node list](#list-nodes). Start the peers first.
Missing operands and invalid options exit 2; transport and output errors exit 1.

## List actions

```sh
.blood/bros action list
.blood/bros action list -t
.blood/bros action list -c
```

`action list` prints fully qualified action names in lexical order,
including hidden actions. It discovers action feedback publishers and
subscribers, so an action client can appear without a server.
`-t` (`--show-types`) appends sorted distinct action types.
`-c` (`--count-actions`) prints only the number of distinct action names,
even when combined with `-t`.

The command uses the same loopback discovery and settings as
[node list](#list-nodes). An empty result prints nothing in list mode or
`0` in count mode and exits 0.
Invalid arguments exit 2; transport and output errors exit 1.

To check discovery against stock ROS 2 Lyrical in an isolated container:

```sh
docker run --init --rm -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/bros:/bros:ro" ros:lyrical-ros-base bash
```

Inside the container:

```sh
ros2 run tf2_ros buffer_server &
/bros action list -t
ros2 action list -t
/bros action list -t -c
ros2 action list -t -c
```

Both list `/tf2_buffer_server [tf2_msgs/action/LookupTransform]` in list
mode and print `1` in count mode.

## Inspect an action

```sh
.blood/bros action info /tf2_buffer_server --show-types
.blood/bros action info /tf2_buffer_server --count
```

`action info NAME` prints the action's client and server counts and lists their
nodes. It identifies clients by feedback subscriptions and servers by feedback
publications. `-t` (`--show-types`) adds the discovered types to each node row;
`-c` (`--count`) suppresses the rows. An action with no discovered endpoints
prints zero clients and servers. The command includes hidden action names and
uses the same discovery settings as [node list](#list-nodes).

See [Inspect a node](#inspect-a-node) for a stock ROS 2 comparison of
`action info`, `node info`, and `topic find` against the same TF2 server.

## Send a TF2 lookup goal

```sh
.blood/bros action send_goal /tf2_buffer_server tf2_msgs/action/LookupTransform \
  '{target_frame: map, source_frame: odom}' --timeout 10
```

Pass one flow or block YAML mapping as shown, or replace the YAML argument
with `--stdin` to read a UTF-8 goal through EOF. The supported goal fields are
`target_frame`, `source_frame`, `source_time`, `timeout`, `target_time`,
`fixed_frame`, and `advanced`. Omitted frame strings are empty, `advanced`
defaults to `false`, and omitted time and duration members default to zero.
For TF2, a zero lookup time selects the latest transform. `source_time`
and `target_time` accept `{sec: N, nanosec: N}` or `now` (wall time at
dispatch). The goal's `timeout` takes the same mapping and controls how
long TF2 waits for a transform. Seconds and nanoseconds are signed and
unsigned 32-bit message fields, respectively. YAML is limited to 4096
bytes and one document; duplicate or unknown fields, anchors, aliases,
and explicit tags are rejected. The CLI validates the goal before starting
discovery or writing to stdout.

`-t N` / `--timeout N` accepts nonnegative integer seconds. It applies one
monotonic deadline to discovery, goal acceptance, and the result. The
default is **10 seconds**, whereas stock `ros2` waits indefinitely by
default and applies an explicit timeout separately to the phases.
`--timeout 0` gives discovery no time to wait. Interrupt-driven
cancellation is unsupported. A client
timeout or interruption does not cancel a goal already accepted by the
server.

`--feedback` / `-f` prints feedback for the accepted goal UUID while
waiting for its result. `LookupTransform` has an empty feedback payload,
so each matching sample prints `Feedback:` followed by `{}`. The Blood
buffer server sends no feedback by default. The subscription uses an
additional local slot: 7 for a stock server or 0 with `--blood-peer`.

The CLI prints the goal, its accepted ID, the TF2 result, and the action
status. Like stock, it exits 0 for a terminal result (including `ABORTED`
or `CANCELED`), rejection, or a timeout. Check both the action status and
the result's `error` field: TF2 can return a lookup error with
`SUCCEEDED`. An unknown or expired goal prints `UNKNOWN` without a result
body. Invalid usage exits 2; goal parsing, transport, and I/O errors exit 1.

Use the default loopback slots for a stock Fast DDS server in slot 0.
For the [Blood buffer server](../examples/buffer_server/README.md), pass
`--blood-peer` to both commands. It pairs server slots 1–6 with client
slots 9–14. Both use domain 0 by default; the CLI reads `ROS_DOMAIN_ID`.

To compare with stock Lyrical, run this in a fresh container for each
client and goal:

```sh
docker run --rm --init -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/bros:/bros:ro" ros:lyrical-ros-base bash
```

Inside the container:

```sh
ros2 run tf2_ros buffer_server &
/bros action send_goal /tf2_buffer_server tf2_msgs/action/LookupTransform \
  '{target_frame: map, source_frame: map}' -t 10
```

Replace `/bros` with `ros2` for the stock client. A same-frame goal returns
`SUCCEEDED` with `error: 0`; a different, missing source at zero goal
timeout returns `SUCCEEDED` with `error: 1`; a missing lookup with
`timeout: {sec: 2}` returns `ABORTED` with `error: 0`. The UUIDs differ.
Use `/absent` and `-t 1` to compare discovery timeouts, or a missing
lookup with `timeout: {sec: 5}` and `-t 2` to compare result timeouts.

## List nodes

```sh
.blood/bros node list --spin-time 5
.blood/bros node list --all
```

`node list` prints sorted, fully qualified names, one per line. `--all`
(`-a`) includes hidden nodes whose basename starts with `_`. An underscore
at the start of a namespace component alone does not hide a node. Duplicate
names are printed once per advertised node and produce a warning on stderr.
`-c` (`--count-nodes`) prints only the number of visible nodes. It counts
each advertised node, including those that share a name, without the
duplicate-name warning.

`--spin-time` is the discovery window in seconds (default `5`, range
`0`–`10`, fractions accepted). Zero performs one poll without waiting.
If no visible nodes are discovered, the command prints nothing in list mode
or `0` in count mode and exits 0.
Invalid arguments exit 2; transport and output errors exit 1.

This is direct UDPv4 loopback discovery in `ROS_DOMAIN_ID`. Repeat
`--peer-slot` to list nodes from up to eight distinct ROS DDS participants.
Each slot is a nonnegative decimal integer whose DDS discovery and data ports
fit in `ROS_DOMAIN_ID`. With no `--peer-slot`, the command targets slot `0`.

Use `--local-slot` to select a free slot that differs from every peer slot
and fits in the same domain. With multiple peers, the default is the lowest
slot absent from the peer list. With one peer, the default is slot `1`
unless the peer is at slot `1`, in which case it is slot `0`. If another
process owns the default local slot, specify a different one. Run the peers
first. There is no daemon or discovery across hosts. A short window or an
incompatible peer can yield an empty list.

`node` and `action` accept `--discover-peers` for `list` and `info`.
`topic` and `service` also accept it for `type` and `find`. Both `info` commands
accept it with `--verbose`. Use it as an alternative to `--peer-slot`.
The command spends up to half of `--spin-time` listening for DDS SPDP multicast
announcements on IPv4 loopback, then uses the remaining time to query up to eight
announced slots over unicast. The default local slot in this mode is `9`;
use `--local-slot` if slot `9` is in use. Peers must advertise a loopback
discovery port via multicast during the listening window. If no peers
are heard, the command uses an empty graph without probing any slots.
With `--spin-time 0`, there is no multicast wait.

The Blood Burger simulator uses domain `0` and slot `1`. To discover it
with the Blood CLI, run both binaries in the same loopback environment:

```sh
blood build burger_udp.main -o .blood/burger_udp
.blood/burger_udp &
sim=$!
ROS_DOMAIN_ID=0 .blood/bros node list --peer-slot 1
wait "$sim"
```

Expect `/burger`.

To list `/burger` and sample its `/odom` while the Blood driver is using
slot `0`, run the simulator in `--multi-peer` mode (slot `1`) and use
slot `2` for `bros`. In a fresh Docker container with loopback only:

```sh
blood build burger_drive.main -o .blood/burger_drive
docker run --rm --network none \
  -v "$PWD/.blood/burger_udp:/burger:ro" \
  -v "$PWD/.blood/burger_drive:/drive:ro" \
  -v "$PWD/.blood/bros:/bros:ro" \
  ubuntu:26.04 sh -ec '
    /burger --multi-peer & sim=$!
    /drive --simulate & drive=$!
    /bros node list --peer-slot 1 --local-slot 2 --spin-time 2
    /bros topic echo /odom --once \
      --local-slot 2 --peer-slot 1
    /bros topic echo /odom --once \
      --field pose.pose.position.x --local-slot 2 --peer-slot 1
    wait "$drive"
    wait "$sim"
  '
```

## Inspect a node

```sh
.blood/bros node info /robot/camera
.blood/bros node info /robot/_camera --include-hidden --peer-slot 1
```

`node info` matches a fully qualified node name and uses the same discovery
window and slot options as `node list`. It prints the node's subscribers,
publishers, service servers, service clients, action servers and action clients
in that order. Each section lists fully qualified names and their distinct ROS
types in lexical order. Action servers are identified by their feedback
publishers and action clients by their feedback subscribers.

By default, the command hides nodes with an underscore-prefixed basename
and topics, services and actions with any underscore-prefixed name component.
`--include-hidden` includes these names, including underlying action topics
and services. An unknown or hidden node prints `Unable to find node 'NAME'`
to stderr and exits 1. Missing arguments and invalid options exit 2.

If multiple nodes share the requested name, `node info` warns on stderr and
reports from one DDS participant. If that participant contains multiple nodes
with the same name, it reports their combined endpoints and says so in the
warning.

To compare against stock ROS 2 Lyrical, run these commands in a fresh
`ros:lyrical-ros-base` container with `--network none`, `bros` mounted at
`/bros`, and `RMW_IMPLEMENTATION=rmw_fastrtps_cpp`. Start the stock daemon
for `ros2 action info`, which has no `--no-daemon` option:

```sh
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
ros2 run tf2_ros buffer_server &
ros2 node list --no-daemon --spin-time 2 | grep -Fx /tf_buffer
ros2 daemon start
/bros action info /tf2_buffer_server -t --peer-slot 0 --peer-slot 1 --local-slot 2 --spin-time 5
/bros node info /tf_buffer --include-hidden --peer-slot 0 --peer-slot 1 --local-slot 2 --spin-time 5
ros2 node info /tf_buffer --no-daemon --include-hidden --spin-time 3
/bros topic find tf2_msgs/action/LookupTransform_FeedbackMessage --include-hidden-topics \
  --peer-slot 0 --peer-slot 1 --local-slot 2 --spin-time 5
ros2 topic find tf2_msgs/action/LookupTransform_FeedbackMessage --include-hidden-topics --no-daemon --spin-time 3
ros2 action info /tf2_buffer_server -t
```

Both action queries report zero clients and one server, `/tf_buffer`, of type
`tf2_msgs/action/LookupTransform`. Both node queries show the action and its
feedback topic and goal, result, and cancel services. Both topic searches find
`/tf2_buffer_server/_action/feedback` when hidden topics are included.

## Read and set node parameters

```sh
.blood/bros param get /robot/state_publisher use_sim_time
.blood/bros param list /robot/state_publisher
.blood/bros param dump /robot/state_publisher
.blood/bros param load /robot/state_publisher params.yaml
.blood/bros param describe /robot/state_publisher use_sim_time
.blood/bros param set /robot/state_publisher use_sim_time true
```

`NODE` accepts an absolute name or a name interpreted from the root
namespace (for example, `robot/state_publisher`). `get` reads one
parameter and prints its type and value, for example
`Boolean value is: False`. `list` recursively lists the node's
parameters in alphabetical order, one indented name per line.
`describe` shows the declared type, read-only flag and available constraints.

`dump` writes a ROS 2 YAML parameter document to stdout. The absolute node
name is the top-level key, `ros__parameters` holds the values, and dots in
parameter names become nested mappings. Keys are sorted in each mapping.
Scalar and array elements retain their YAML types, including `null` for
unset values and `!!binary` elements in byte arrays. YAML quoting and byte
layout can differ from stock `ros2 param dump`. An empty array carries no
element type in YAML; empty arrays, nulls, non-finite doubles, and binary
elements are outside the `bros` parameter override input subset.
The file reader accepts plain strings such as `demo` and `/camera/front`
and homogeneous arrays of these strings. Quote ambiguous strings such as
`yes`, `null`, or `123` to preserve their string type.

`dump` uses one recursive list request, then one bulk get request within the
same eight-second deadline. It does not take an atomic snapshot or batch large
requests: names and values must fit unfragmented DDS service payloads
(up to 65,415 bytes each). Duplicates, names that collide with a nested
mapping, paths deeper than 64 components, and emitted keys over 1,024 bytes
are rejected.

`load NODE FILE` applies the selected `ros__parameters` in one
`SetParameters` request. It uses Lyrical's load order: `/**`, the nested
`/*` selector for a single-level namespace, top-level `/**/NODE` for
namespaced nodes, then the exact node mappings. `--no-use-wildcard` skips
the wildcard selectors. Later mappings replace earlier top-level parameter
entries before dotted names are expanded. A load with no selected values
is an error. The file, total expanded name bytes (including intermediate
mappings), and encoded request are each limited to 65,415 bytes.
Invalid files and unsupported values fail before discovery.

`load` prints one line per result, with successes on stdout and rejections
on stderr. As in stock Lyrical, a complete reply exits 0 even when individual
updates were rejected. Accepted updates remain applied.

`set` updates one parameter and prints `Set parameter successful` when the
node accepts it. Pass `VALUE` as one argument in the same single-line YAML
subset as ROS parameter overrides: booleans, integers, doubles, plain or
quoted strings, and nonempty homogeneous flow arrays of those types.
For example, `'[-1, 2]'` passes an integer array and `'"true"'` passes the
string `true`. Empty arrays, byte arrays, mixed or nested arrays, mappings,
and YAML tags and aliases are unsupported.

`bros param delete NODE NAME` sends `PARAMETER_NOT_SET` through the node's
`set_parameters` service. On a Blood server this removes a writable,
dynamically typed parameter. A missing, static or read-only parameter
produces an error. For example, `bros param delete /blood_parameters
camera.rate --blood-peer` exercises the rejection path: the example
server declares `camera.rate` as a static integer.

For all parameter commands except `dump`, discovery and the reply share a
five-second timeout. Usage errors exit 2;
an unavailable parameter, rejected `set` or `delete`, timeout, or invalid reply exits 1.

These commands use UDPv4 loopback and `ROS_DOMAIN_ID` as above, with
DDS slots 1 and 2 for `bros` and slot 0 for the stock ROS peer. Append
`--blood-peer` to any parameter command to use slots 13 and 14 and
target the matching service pair of the
[Blood parameter server example](../examples/parameter_server/README.md).
Start that server with `--blood-peer` as well, and run the commands
sequentially because they share the client slots.

## Call a service

```sh
.blood/bros service call /empty std_srvs/srv/Empty
.blood/bros service call /trigger std_srvs/srv/Trigger '{}'
.blood/bros service call /trigger std_srvs/srv/Trigger --timeout 0.5
.blood/bros service call /enabled std_srvs/srv/SetBool '{data: true}'
printf 'data: true\n' | .blood/bros service call /enabled std_srvs/srv/SetBool --stdin
.blood/bros service call /map nav_msgs/srv/GetMap
.blood/bros service call /tf2_frames tf2_msgs/srv/FrameGraph
.blood/bros service call /make_plan nav_msgs/srv/GetPlan \
  '{start: {header: {frame_id: odom}}, goal: {header: {frame_id: odom}, pose: {position: {x: 0.50}}}}'
```

`NAME` can be absolute or relative to the root namespace. Pass one YAML
mapping as `REQUEST`, or use `--stdin` to read it through EOF. Requests
are limited to 8 KiB. `Empty`, `Trigger`, `GetMap`, and `FrameGraph` take an empty
mapping; leaving out both input options is equivalent to `{}`. `SetBool` accepts a `data`
boolean (for example, `true`, `false`, `on`, or `off`) and defaults to
`false` when omitted. A quoted string is not a boolean.
`GetPlan` takes `start` and `goal` pose mappings and a float32 `tolerance`
in meters. Omitted fields use ROS message defaults: empty frame IDs,
zero timestamps and positions, identity orientations, and zero tolerance.
Use the planner's frame (for example, `odom`) in both headers. Requests
accept flow or block mappings with no duplicate or unknown fields.
Use `header: auto` on either pose to stamp a default header, or
`header: {frame_id: odom, stamp: now}` to keep an explicit frame ID. All
such stamps in a call share one wall-clock timestamp taken after discovery,
just before sending. `header: auto` leaves `frame_id` empty.

`call` sends one request and prints the request and response in the format
used by `ros2 service call`, including the full occupancy grid for
`GetMap` and all returned poses for `GetPlan`. A valid reply with
`success=False` or an empty path is still a completed call.
Input is validated before discovery. By default, discovery and the reply
share a five-second deadline. Pass `--timeout SECONDS` or
`--timeout=SECONDS` to set a separate response budget starting after the
request is sent. Discovery and dispatch still have five seconds.
The explicit timeout accepts finite values from one nanosecond to 60 seconds.
Invalid arguments exit 2; an input I/O error, timeout, transport failure,
or invalid reply exits 1.

For a server whose participant slot is unknown, use Linux loopback discovery:

```sh
.blood/bros service call /map nav_msgs/srv/GetMap --discover-peers
```

The client uses slot 9 and listens for up to eight participants. It looks for
a request reader and a reply writer on the same participant for the requested
service and type. It rejects ambiguous matches before dispatch. Discovery
can only account for servers visible before the request is sent. Use a
configured peer when the identity of the server matters. `--discover-peers`
and `--blood-peer` are mutually exclusive.

The client uses UDPv4 loopback in `ROS_DOMAIN_ID`. By default it uses
slots 1 and 2 and expects a stock ROS peer on slot 0. With `--blood-peer`,
the client uses slots 13 and 14, and the Blood server uses slots 1 and 2
for `Empty`, `GetMap`, or `GetPlan`, 3 and 4 for `SetBool`, and 5 and 6 for `Trigger`.
The [FrameGraph server](../examples/frame_graph_server/README.md) with
`--blood-peer` uses slot 1 for both service endpoints. Its response contains
the frame graph as an escaped YAML string in `frame_yaml`.
The server must be configured to reply to the same client slots. For example,
start the [map server](../examples/map_server/README.md) with `--blood-peer`
or [plan server](../examples/plan_server/README.md) with `--blood-peer`
and append the flag to the corresponding command above. Run calls
sequentially because they share the client slots. Service samples must fit in a
single UDP datagram; this limits `GetMap`, `GetPlan`, and `FrameGraph` responses.

## Observe service introspection

Start the [map server](../examples/map_server/README.md) or
[plan server](../examples/plan_server/README.md) with `--introspection`,
then start an observer before calling the service:

```sh
.blood/bros service echo /map nav_msgs/srv/GetMap --timeout 10 --discover-peers
.blood/bros service echo /make_plan nav_msgs/srv/GetPlan --timeout 10 --discover-peers
```

`service echo` subscribes to `NAME/_service_event`; it sends no service
requests and does not enable introspection on the server or client.
It requires an explicit `GetMap` or `GetPlan` type and a finite timeout
from one nanosecond to 60 seconds, including discovery. It prints each
received metadata event in Lyrical's default YAML format, including the
symbolic event type, the full 16-byte `client_gid`, and the signed sequence
number. Correlate events by both `client_gid` and `sequence_number`.
Metadata events have empty `request` and `response` arrays. Events carrying
request or response contents produce an error and exit 1. Expiry exits 0,
including when there are no events.

The observer uses reliable, volatile QoS with depth 10 and Linux UDPv4
loopback in `ROS_DOMAIN_ID`. By default it uses local slot 0, matches peer
slot 1, and announces itself via multicast so a server can discover it.
`--discover-peers` uses local slot 9 and discovers loopback peers throughout
the timeout. Run one observer per local slot.

## Read and change a node's lifecycle state

```sh
.blood/bros lifecycle get /robot/camera
.blood/bros lifecycle set /robot/camera configure
.blood/bros lifecycle set /robot/camera 3
.blood/bros lifecycle list /robot/camera
.blood/bros lifecycle list /robot/camera --all
```

`NODE` can be absolute or relative to the root namespace. `get` prints the
state label and ID, for example `unconfigured [1]`. `set` queries the
available transitions, then looks for an exact label before comparing
decimal IDs. If there is no match, it prints the available transitions
to stderr and exits 1 without requesting a change. An accepted change
prints `Transitioning successful`. A rejected change prints
`Transitioning failed` to stderr and exits 1.

`list` prints available transitions in the peer's order, with each
transition's label, ID, start state and goal state. `--all` (`-a`) lists
the full transition graph. A reply with no transitions prints nothing.

Each command has a five-second timeout, including both service calls for
`set`. Invalid arguments exit 2; a timeout or invalid response exits 1.
The commands use UDPv4 loopback in `ROS_DOMAIN_ID`. By default, `bros`
uses DDS slots 1 and 2 and talks to a stock ROS peer on slot 0.
With `--blood-peer`, `bros`
uses slots 13 and 14. The Blood peer uses slots 1 and 2 for `get`,
7 and 8 for `list` and the `set` lookup, 3 and 4 for the change request
itself, and 9 and 10 for `list --all`.

## List and locate installed packages

```sh
.blood/bros pkg list
.blood/bros pkg prefix std_msgs
.blood/bros pkg prefix --share std_msgs
.blood/bros pkg xml std_msgs
.blood/bros pkg xml std_msgs --tag version
.blood/bros pkg executables
.blood/bros pkg executables --full-path tf2_ros
```

These offline commands read package markers from `AMENT_PREFIX_PATH`, typically
set by sourcing the ROS installation or overlay. `pkg list` prints each package
name once in alphabetical order, one per line. `pkg prefix` prints the first
matching prefix in search-path order, so an overlay before its underlay wins.
`--share` prints `PREFIX/share/PACKAGE` even if that directory is absent.
`pkg xml` reads `package.xml` from that package directory. Use `-t` or
`--tag` for a relative element path such as `export/build_type`. The selector
supports `*` and `.//` but omits XPath predicates. Manifests are limited to
1 MiB and 64 levels. DTDs and custom entities are rejected.

`pkg executables` scans `lib/PACKAGE` in the first matching prefix for
each package, or for just the named package. It prints `PACKAGE EXECUTABLE`
in package-name then executable-path order. `--full-path` prints the
executable paths instead. Executable file symlinks appear under their
link names; hidden subdirectories and linked subdirectories are skipped.
A missing package or an unset or empty `AMENT_PREFIX_PATH` exits 1.
Invalid command arguments exit 2.

On Linux and macOS, `pkg executables` checks execute access with the
process's effective credentials. Stock ROS uses real credentials.
The lists can differ when the two sets of credentials differ.

## List running components

```sh
.blood/bros component list /ComponentManager --peer-slot 0
.blood/bros component list /robot/container --discover-peers --timeout 5
```

Supply the container's fully qualified name. The CLI checks its management
services, then calls `/_container/list_nodes` under that name and prints
each component ID and node name. An empty container produces no output.
`--containers-only` checks that the named container exists and skips the
service call. Listing all containers without a name is not supported yet.

`--spin-time` controls graph discovery. After that, `--timeout` gives the
service client one budget for matching, sending and receiving the reply
(default five seconds). Zero skips the call; a negative value allows an
indefinite wait. With a 0 or 10 ms budget in the Lyrical comparison, both
CLIs exited 1. Blood's new client had no match yet and reported no service;
stock ROS reported no response.

## List registered component types

```sh
.blood/bros component types
.blood/bros component types tf2_ros
.blood/bros component types --help
```

Like `ros2 component types`, this offline command reads `rclcpp_components`
markers from `AMENT_PREFIX_PATH`. The first regular marker for each package
wins, including symlinks to regular markers. The unfiltered command prints
package headings in index order with component names indented two spaces.
Passing a package prints its component names without a heading, or a blank
line if the package is installed but has no registered components. Component
names appear in marker order; library paths are omitted.

An unknown package, an unset or empty `AMENT_PREFIX_PATH`, or a marker that
cannot be read exits 1. Markers must be UTF-8 and at most 1 MiB. Extra
operands and unsupported options exit 2.

## Inspect installed interface types

```sh
.blood/bros interface list
.blood/bros interface list --only-srvs --only-actions
.blood/bros interface packages --only-actions
.blood/bros interface package std_msgs -m
.blood/bros interface show geometry_msgs/msg/PoseStamped
.blood/bros interface show diagnostic_msgs/srv/SelfTest
.blood/bros interface show tf2_msgs/action/LookupTransform
.blood/bros interface proto geometry_msgs/msg/Pose --no-quotes
.blood/bros interface proto tf2_msgs/action/LookupTransform
```

`list`, `package` and `packages` read installed `rosidl_interfaces` markers in
`AMENT_PREFIX_PATH`, with the first marker for each package taking precedence.
`list` prints sorted `Messages:`, `Services:`, and `Actions:` sections.
`package` prints `PACKAGE/KIND/TYPE` names without headings. Use
`-m` (`--only-msgs`), `-s` (`--only-srvs`), and `-a` (`--only-actions`)
alone or together to select interface kinds. `package` sorts names within
each selected kind, or sorts all names when no filters are given. An installed
package without matching interfaces prints nothing; an unknown package exits 1.

`packages` prints sorted package names, one per line. As in Lyrical, when
multiple filters are given, `-m` takes precedence over `-s`, then `-a`.

`show` reads the installed `.msg`, `.srv`, or `.action` definition. It preserves
the top-level comments and section separators, and expands each nested message
under its field with tab indentation. It uses the first matching resource
marker and first matching package prefix in `AMENT_PREFIX_PATH` order, just
like `ros2 interface show`. It works offline and does not need the ROS daemon.
The installation must include the original definition; an `.idl` alone is
insufficient. Use trusted `AMENT_PREFIX_PATH` entries: each installation
prefix, its ancestor directories, and any symbolic links used to resolve
them must stay unchanged while the command runs. Resolved marker and
definition files must remain strictly inside their respective index or
package share directories.
`show` rejects malformed declarations and cycles. Limits are 1 MiB per
interface marker, 256 KiB per definition, 32 levels, 256 definitions, and
4 MiB of output. Invalid command arguments exit 2; lookup, syntax, and
expansion errors exit 1.

`proto` uses the same installed definitions to emit a YAML prototype: all
fields of a message, the request of a service, or the goal of an action.
It expands nested messages and fixed arrays, uses declared defaults where
present, and leaves sequences empty unless they have defaults. Like
`ros2 interface proto`, it adds outer quotes unless `--no-quotes` is given.

## Run an installed executable

```sh
.blood/bros run PACKAGE EXECUTABLE [args...]
```

`run` looks up the package in `AMENT_PREFIX_PATH` and starts its executable
from `lib/PACKAGE`. It passes every remaining argument verbatim, including
`--ros-args`, and inherits stdin, stdout and stderr. The CLI does not initialize
ROS networking and returns the child's exit code (or `128 + signal`).

## Record selected ROS topics

```sh
.blood/bros bag record -o capture --topics /clock /chatter --duration 10
ros2 bag info capture
.blood/bros bag info capture
```

`bag record` discovers publishers for 1–16 distinct, fully qualified topics
on the configured DDS loopback peers. It uses `ROS_DOMAIN_ID`, repeatable
`--peer-slot`, `--local-slot`, and `--spin-time` like `topic list` (peer slot 0
and a five-second discovery window by default). Every selected topic needs a
publisher during startup discovery. Conflicting or unsupported types fail
before creating output. Supported types, regardless of topic name:

- `std_msgs/msg/String` and `rosgraph_msgs/msg/Clock`
- `nav_msgs/msg/Odometry` and `nav_msgs/msg/OccupancyGrid`
- `sensor_msgs/msg/LaserScan`, `sensor_msgs/msg/Imu`,
  `sensor_msgs/msg/JointState`, and `sensor_msgs/msg/PointCloud2`
- `tf2_msgs/msg/TFMessage` and `geometry_msgs/msg/TwistStamped`

With `--discover-peers`, recording uses the same initial multicast window as
`topic list` and keeps the discovered slots for the recording. Start the
publishers during that window. An empty window fails before creating the bag.
The default local slot is 9 in this mode. `--peer-slot` and `--discover-peers`
cannot be combined.

Add `--announce` to `--discover-peers` when the publisher also needs to
discover the recorder. The recorder announces itself on Linux loopback and
keeps the same participant for discovery and recording. It admits up to eight
peers during the first half of `--spin-time`, then spends the remaining time
collecting endpoint metadata over unicast. The shared participant caches up
to 64 live publishers per peer. Recording uses this initial snapshot.

Each MCAP schema includes its nested `.msg` definitions. There is no late type
discovery. Subscriptions use KeepLast depth 5, requesting reliable delivery
unless a discovered publisher for the topic offers best effort. If every
discovered publisher for a topic offers both reliable and transient-local
QoS, the recorder requests transient-local durability and can receive
retained samples. Otherwise it requests volatile durability. Queues may
drop samples when the recorder cannot keep up.

After discovery, the recorder waits up to five seconds for the first sample
on every selected topic. It writes those first samples immediately, then
starts the recording window. A topic that disappears or stays quiet causes
startup to fail and the incomplete output to be removed. Early samples can
make the bag's timestamp span longer than the requested recording window.
The required `--duration` flag is a Blood extension that stops recording
after a positive integer number of seconds, up to 60.
Filesystem writes and finalization can extend the command's wall time.
Stock Lyrical's `-d` / `--max-bag-duration` splits and continues recording;
Blood rejects those flags. `-o` / `--output` requires a new
directory under an existing parent. The recorder writes `recording_0.mcap`
and `metadata.yaml` there. Both stock ROS and Blood accept the directory.
`-s mcap` / `--storage mcap` is optional.

The recorder has no separate message cache (`--max-cache-size 0`, the only
supported cache setting). The MCAP writer buffers up to 2 MiB of uncompressed
message records per chunk and writes message and chunk indexes for playback
in receive timestamp order. Limits are 1 MiB per delivered sample and 64 MiB
per file, including indexes.
Chunks are uncompressed by default. Use `--chunk-compression zstd` to compress
chunks when this saves space. The file limit is still measured against the
uncompressed layout. This is MCAP storage compression; the manifest's
rosbag2 compression format and mode remain empty.
An I/O or size-limit failure exits nonzero and attempts to remove the
incomplete output. MCAP log times are Unix nanoseconds when the recorder
takes each sample; publish times use the DDS source timestamp when available
and fall back to the log time. There is no signal-triggered finalization,
split rotation, snapshotting, or simulation-time timestamping.

The version 9 manifest and MCAP channels store one offered QoS profile per
publisher found at startup. Profiles describe the publisher, independent of
the recorder's subscription QoS. History is `unknown` with depth `0` when
the DDS writer does not advertise a usable history policy. DDS liveliness
without a ROS equivalent is also `unknown`. DDS discovery supports reliable
and best-effort reliability, and volatile and transient-local durability;
other wire values for those two policies are unsupported. A valid advertised
RIHS01 hash becomes `type_description_hash` in the manifest and
`topic_type_hash` in the MCAP channel. If no publisher advertises a supported
hash or the advertised hashes disagree, the manifest hash is empty and the
MCAP key is omitted. Discovery hashes do not verify the bundled message schema.

Stock Lyrical playback uses the recorded offers to choose its publisher QoS.
With conflicting offers on one topic, stock rosbag2 can fall back to its
default. Use a stock playback QoS override if the recorded offer is unknown
or unsuitable for the intended subscribers.

To capture live Burger telemetry in a Docker container with `--network none`,
start `burger_udp --multi-peer --points` on slot 1 and run the recorder on
slot 0:

```sh
bros bag record -o burger_capture --topics /clock /odom /scan /imu /joint_states /tf /points \
  --duration 3 --peer-slot 1 --local-slot 0 --spin-time 1
ros2 bag info burger_capture
```

Omit `/points` if the simulator was started without `--points`.
To include all three retained topics, start `burger_udp` with
`--multi-peer --points --map --obstacle` and use:

```sh
bros bag record -o room_capture --topics /clock /odom /scan /imu /joint_states \
  /tf /points /map /tf_static /robot_description \
  --duration 3 --peer-slot 1 --local-slot 0 --spin-time 2
```

The simulator publishes the map, static transforms and robot description
once at startup. It must still be running when the recorder subscribes so
its reliable writers can deliver those samples.

To run the same ten-topic capture without configured peers, start
`burger_udp --discover-peers --points --map --obstacle` and replace
`--peer-slot 1 --local-slot 0` with `--discover-peers --announce` in the
recorder command. Keep both processes in the same isolated container.

Use a separate DDS domain for playback so subscribers receive only recorded
data. For example, run the first line in a separate terminal, then start
playback in the same container:

```sh
ROS_DOMAIN_ID=42 ros2 topic echo /imu sensor_msgs/msg/Imu --no-daemon --once --timeout 15 --qos-reliability best_effort
ROS_DOMAIN_ID=42 ros2 bag play burger_capture --message-order received --delay 3
```

## Inspect an MCAP bag

```sh
.blood/bros bag info recording.mcap
.blood/bros bag info capture --topic-name --sort count
```

`bag info` runs offline and ignores `ROS_DOMAIN_ID`. It reports the total
message count, the earliest and latest message log times as Unix
nanoseconds, and the elapsed duration in nanoseconds. It lists each
topic and schema type with a message count, combining channels that
share both. Channels without a schema are shown as `<unknown>`. An
empty bag has no start or end time and a duration of zero.

`-t` (`--topic-name`) prints one bare topic name per line, omitting service
events and action internals. For a rosbag2 directory, this view uses the topic
list from `metadata.yaml` when present. Topic names containing control
characters or Unicode line separators fail without printing any names.
`--sort name` is the default;
`--sort count` orders counts from lowest to highest, and `--sort type`
orders by schema type. Equal counts or types use metadata order for directories and
reverse summary channel order for standalone files (reverse definition
order if the summary omits channels). Lyrical's tie order is implementation
dependent and can differ for larger topic sets or sparse MCAP channel IDs.

`PATH` can be a standalone MCAP file or a rosbag2 directory recorded by
stock ROS or Blood. A directory must have a regular `metadata.yaml` up to
1 MiB, declare `storage_identifier: mcap`, and list exactly one `.mcap`
filename directly inside the directory. If metadata includes `files`, it
must name that same file. Split bags, additional `.mcap` entries, rosbag2-level
compression, and symbolic links at the bag directory or either of its required
files are rejected. The summary's counts, topic types, and timestamps come
from the MCAP records.

The command reads one regular MCAP file up to 64 MiB into memory. It
supports direct records and chunks with no compression, Zstandard compression,
or LZ4 frame compression. Decompressed output is limited to 64 MiB per chunk
and 256 MiB across the file. Malformed records detected by
the MCAP reader, unsupported compression, file errors, and summaries that
would exceed 4 MiB exit 1 without printing a summary. The reader verifies
nonzero chunk CRCs against uncompressed records and checks nonzero data section
and summary CRCs. It validates attachment lengths and nonzero attachment
CRCs without returning attachment contents. It checks summary offsets,
Message Index entries against uncompressed message boundaries, and Chunk
Index entries against the corresponding chunks and message indexes.
Indexed chunks require summary copies of the channels and nonzero schemas
used by their messages. Files without these optional indexes are supported.

## Play selected topics from an MCAP bag

```sh
.blood/bros bag play recording.mcap --topics /clock /odom /scan
.blood/bros bag play capture --topics /clock /odom /scan --start-offset 12.5 --rate 2
.blood/bros bag play capture --topics /clock /odom /scan --delay 3
```

`bag play` accepts the same standalone files and directories as `bag info`.
It requires at least one fully qualified topic name after `--topics` and
replays only those recorded topics. Before creating publishers it checks topic presence,
schema names and CDR encapsulation. It forwards serialized message bodies
without decoding them. Each publisher uses the agreed reliability, durability, deadline,
liveliness kind and lease duration from its MCAP channel offers, plus the
first offer's lifespan. DDS uses liveliness for matching only. Like ROS 2
Lyrical, playback uses KeepLast depth 10 and falls back to reliable, volatile
QoS when offers are missing, empty or disagree on compatibility policies.
Offer metadata on selected channels must be valid YAML with at most 32 KiB
and 64 profiles per channel. Invalid offers are rejected before advertising.
Playback retains already-played samples for reliable,
transient-local readers while the respective publisher is open.

Playback shares one DDS participant across up to 16 topic publishers.
Repeated topic names count once. The CLI rejects larger selections before
opening the bag or advertising any topics.
It uses `ROS_DOMAIN_ID` and the same `--local-slot` and `--peer-slot`
options as `topic pub`. It defaults to local slot 1 and peer slot 0. Setting
`--peer-slot 1` selects local slot 0 unless you supply another distinct slot.
Use that setting with the [Blood TF listener](../README.md#check-transformed-clouds-during-a-turn).
The player polls for discovery for two seconds before playback and, by
default, for repairs for half a second afterward. Start volatile subscribers
before playback; success does not confirm delivery.

`--start-offset` takes nonnegative decimal seconds, with one to nine digits
after the decimal point if present. The value is converted exactly to
nanoseconds. As in ROS 2 Lyrical, an explicit offset (including `0`) is
relative to the earliest log timestamp in the bag, even on a topic outside
the allowlist. Playback includes selected samples at the cutoff and preserves
the wait from the cutoff to the first selected sample after it. If no selected
samples remain, playback succeeds without publishing any messages. An offset
or cutoff outside the unsigned 64-bit nanosecond range is an error. Without the
option, playback starts immediately at the first selected sample unless
`--clock-topics` or `--clock-topics-all` is enabled.

Use `bros bag play capture --topics /odom /scan --clock-topics /scan` to
publish the current playback time on `/clock` immediately before each
replayed `/scan` message. Use `--clock-topics-all` instead to trigger an
update for every replayed message. The two flags are mutually exclusive.
`--topics` remains required. Trigger names match recorded topic names
exactly and do not add topics to the allowlist. Repeating a name does not
emit extra updates. If `--clock-topics` is supplied more than once, the
last list wins.

Both modes start at the earliest bag timestamp by default. Running playback
can be ahead of the message timestamp. A paused `PlayNext` uses the clock
position before stepping to the next sample, even if the previous step
published on a topic that did not trigger an update.

The generated publisher uses best effort, volatile durability and depth 1
and reserves one slot even if no trigger is replayed, leaving room for 15
distinct recorded topics. A recorded `/clock` is still replayed if selected
in `--topics`; it can itself trigger a generated update if named in
`--clock-topics`. Omit `/clock` from `--topics` to receive only the generated
stream. Generated timestamps must fit the signed 32-bit seconds field of
ROS Time.

With the [indexed writer probe](../bag/README.md#check-stock-lyrical-interoperability),
both Lyrical and Blood produced the following `/clock` sequences at
`--delay 3 --rate 2 --playback-duration 1`. The recorded value was exactly
42.123 s. Generated values are shown at their nominal positions; the
observed running clocks were up to 2 ms ahead in this comparison.

| Recorded topics selected | Clock triggers | Observed sequence (s) |
| --- | --- | --- |
| `/mcap_string` | Missing or filtered topic | No messages |
| `/clock /mcap_string` | `/mcap_string` repeated | 42.123, 2.0, 2.5 |
| `/clock /mcap_string` | `/clock` | 1.5, 42.123 |
| `/clock /mcap_string` | `--clock-topics-all` | 1.5, 42.123, 2.0, 2.5 |

`-r` (`--rate`) sets a positive finite playback rate. The default `1.0`
preserves exact log-time spacing. `2` plays twice as fast; `0.5` plays half as
fast. The offset is always measured in bag time. Playback divides each
delay from the starting point by the rate and rounds down to a whole
nanosecond, so rounding does not accumulate between samples. A scaled
delay outside the unsigned 64-bit nanosecond range is rejected before
advertising.

`--playback-duration` bounds playback in bag time from the earliest log
timestamp plus the start offset, regardless of topic selection or rate.
`--playback-until-sec` and `--playback-until-nsec` instead take an absolute
log timestamp since the Unix epoch. Use the nanosecond form for exact
timestamps. The two `--playback-until-*` options are mutually exclusive.
When a duration and a timestamp are both enabled, the later cutoff wins.
Samples exactly at a positive cutoff are included. A nonpositive absolute
timestamp disables that limit. Durations are truncated toward zero to whole
nanoseconds before checking the sign. A negative result disables the duration
limit. A zero result (including `-0.0000000005` seconds) publishes nothing
unless a positive absolute cutoff also applies.

`--delay SECONDS` (`-d`) gives subscribers time to connect before the first
sample. It uses wall time, independent of playback rate and bag offset.
Discovery continues during the delay. Automatic playback keeps its usual
discovery warmup as a minimum. With `--start-paused`, control services
remain available; stepping or resuming cannot publish before the delay ends.

### Start paused

Add `--start-paused` to advertise the selected topics without publishing any
samples. Discovery and the `/rosbag2_player` services keep running while
paused. Use `is_paused` to check the state, `play_next` to publish one sample
and stay paused, or `resume` (with the default `{}` request) to run. The
`pause` and `toggle_paused` services are also available. Allow the subscriber
to discover the player before stepping or resuming. Without `--start-paused`,
playback starts automatically after its usual discovery warmup and does not
open control services.

Use `get_rate` and `set_rate` while paused or running. For example:

```sh
ros2 service call /rosbag2_player/get_rate rosbag2_interfaces/srv/GetRate '{}'
ros2 service call /rosbag2_player/set_rate rosbag2_interfaces/srv/SetRate '{rate: 2.0}'
```

The seven services use the lowest consecutive block of seven DDS participant
slots that excludes the player, replay peer, and control peer (slots 2–8 by
default). Keep that block free of other local DDS participants.
Service calls use `--peer-slot` by default. With `--start-paused`, set
`--control-peer-slot SLOT` to let a service client run alongside a separate
topic subscriber. The control peer must differ from `--local-slot` and have
valid DDS ports for `ROS_DOMAIN_ID`. For example, with the default player and
replay slots (1 and 0), `--control-peer-slot 2` reserves slots 3–9 for the
services.

The duration and absolute timestamp options still limit samples in bag time,
including samples published by `play_next`. Time spent paused does not count
toward the playback timeline. With no eligible samples, or after the last
eligible sample is sent, the player finishes even if still paused.

To watch generated `/clock` updates as you step, use the indexed fixture from
the [Blood writer probe](../bag/README.md#check-stock-lyrical-interoperability).
Start the player first so that it binds its DDS slots before the stock
processes start. Keep stock echo running while calling `play_next`:

```sh
docker run --rm --init -i --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -e PYTHONUNBUFFERED=1 \
  -v "$PWD/.blood/bros:/bros:ro" \
  -v "$PWD/.blood/writer-probe-indexed.mcap:/probe.mcap:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
timeout -k 1s 45s /bros bag play /probe.mcap --topics /mcap_string \
  --clock-topics-all --start-paused --control-peer-slot 2 \
  --start-offset 0.25 --rate 1.3 &
player=$!
sleep 1
ros2 topic echo /clock rosgraph_msgs/msg/Clock --no-daemon \
  --qos-reliability best_effort --qos-durability volatile --timeout 20 &
echo_pid=$!
sleep 2
for step in 1 2 3; do
  timeout -k 1s 8s ros2 service call --timeout 6 /rosbag2_player/play_next \
    rosbag2_interfaces/srv/PlayNext '{}'
done
wait "$player"
wait "$echo_pid"
SH
```

Expect three `success=True` replies and `/clock` stamps of 1.75 s, 2 s, and
2.5 s. The first stamp uses the start offset position; the next two use the
previous step's bag timestamp.

To check selective clock triggers, replace the playback arguments with
`--topics /clock /mcap_string --clock-topics /mcap_string --start-paused --control-peer-slot 2`
and make four calls. Expect the recorded 42.123 s stamp on the first step,
followed by generated stamps of 1.5 s, 2 s, and 2.5 s.

For a stock Lyrical check, generate the indexed fixture with the
[Blood writer probe](../bag/README.md#check-stock-lyrical-interoperability).
Its `/mcap_string` samples have bag offsets of 0.5, 1.0, and 1.5 seconds.
Use an explicit start offset and a slow rate to leave time for the stock
subscriber to rediscover the player after the `resume` caller exits:

```sh
docker run --rm --init -i --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -e PYTHONUNBUFFERED=1 \
  -v "$PWD/.blood/bros:/bros:ro" \
  -v "$PWD/.blood/writer-probe-indexed.mcap:/probe.mcap:ro" \
  ros:lyrical-ros-base bash -seo pipefail <<'SH'
timeout 40s /bros bag play /probe.mcap --topics /mcap_string --start-paused \
  --start-offset 0 --rate 0.1 --playback-duration 1 &
player=$!
trap 'kill "$player" 2>/dev/null || true' EXIT

echo_topic=(ros2 topic echo /mcap_string std_msgs/msg/String --no-daemon
  --qos-reliability reliable --field data)
call() {
  timeout 8s ros2 service call --timeout 6 "/rosbag2_player/$1" "rosbag2_interfaces/srv/$2"
}

status=0
timeout 8s "${echo_topic[@]}" >/tmp/quiet || status=$?
test "$status" -eq 124
test ! -s /tmp/quiet
call is_paused IsPaused | grep -F 'paused=True'
call resume Resume | grep -F "return_code=0, error_string=''"

"${echo_topic[@]}" >/tmp/played &
subscriber=$!
trap 'kill "$player" "$subscriber" 2>/dev/null || true' EXIT
wait "$player"
kill "$subscriber"
wait "$subscriber" || true
diff -u <(printf 'early\nmiddle\n') <(grep -v '^---$' /tmp/played)
SH
```

### Wait for playback acknowledgments

Pass `--wait-for-all-acked TIMEOUT` to wait after the last selected sample is
played. `TIMEOUT` is a nonnegative integer in milliseconds, with a separate
budget for each publisher. `0` waits indefinitely; interrupt the player to
stop an indefinite wait. Omit the option to keep the usual half-second drain.
This also works with `--start-paused`: startup, stepping, and resuming behave
as usual. The control services keep responding during the acknowledgment wait,
and the player retries any pending control replies before closing them.

Only matched reliable readers are waited on. The player warns about selected
best-effort bag topics and does not wait for their acknowledgments. A generated
`/clock` is also best-effort. The wait covers samples still in writer history;
it cannot recover samples already
evicted by the configured QoS or confirm that subscriber code processed them.
As in Lyrical, a timeout is reported to stderr with the topic name and the
player continues waiting on its other publishers. A timeout alone does not
change the exit status. If the timeout fits in signed milliseconds but
overflows a signed nanosecond duration, playback reports a wait error per
topic, as Lyrical does.

To compare with stock Lyrical, build the CLI and the Blood writer/reader
probe and generate the indexed fixture:

```sh
blood build bros_cli.main -o .blood/bros
blood build bag_writer_probe.main -o .blood/bag-writer-probe
.blood/bag-writer-probe --indexed > .blood/writer-probe-indexed.mcap
```

Run the following first with `-e PLAYER=bros` and then with `-e PLAYER=stock`.
The reliable Blood reader receives both topics but drops its user-data
replies so the player cannot receive an acknowledgment. Both players should
exit successfully and report a timeout for each topic.

```sh
docker run --rm --init -i --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp -e PLAYER=bros \
  -v "$PWD/.blood/bros:/bros:ro" \
  -v "$PWD/.blood/bag-writer-probe:/bag-writer-probe:ro" \
  -v "$PWD/.blood/writer-probe-indexed.mcap:/probe.mcap:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
options=(--topics /mcap_string /clock --delay 3 --rate 10 --wait-for-all-acked 350)
if [ "$PLAYER" = bros ]; then
  timeout -k 1s 12s /bros bag play /probe.mcap "${options[@]}" >/tmp/play.log 2>&1 &
  slot=1
else
  timeout -k 1s 12s ros2 bag play /probe.mcap --disable-keyboard-controls \
    --progress-bar-update-rate 0 "${options[@]}" >/tmp/play.log 2>&1 &
  slot=0
fi
player=$!
sleep 0.5
/bag-writer-probe --stall-acks "$slot" >/tmp/reader.log &
reader=$!
trap 'kill "$player" "$reader" 2>/dev/null || true' EXIT
wait "$player"
grep -F 'received both reliable topics; withholding ACKs' /tmp/reader.log
grep -F 'Timed out while waiting for all published messages to be acknowledged for topic /mcap_string' /tmp/play.log
grep -F 'Timed out while waiting for all published messages to be acknowledged for topic /clock' /tmp/play.log
SH
```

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
/bros topic echo /chatter --once
kill "$peer" 2>/dev/null || true
```

Expect `data: "from ROS"` followed by `---`.

The `std_msgs/msg/` scalar echo types are `Bool`, `Byte`, `Char`,
`Empty`, `Float32`, `Float64`, `Int8`, `Int16`, `Int32`, `Int64`, `UInt8`,
`UInt16`, `UInt32`, and `UInt64`. They print a `data:` mapping by default
or just the value with `--field data`. `Empty` prints `{}` and has no
selectable fields. The message or value is followed by `---`. Like stock
Lyrical, `Byte` uses a YAML character in a mapping and a Python bytes
representation in field output; `Char` prints an unsigned integer.

For example, run these in the same isolated stock ROS container:

```sh
timeout 15s ros2 topic pub /reading std_msgs/msg/Float32 '{data: 0.1}' \
  --rate 10 --qos-reliability best_effort >/dev/null &
peer=$!
/bros topic echo /reading std_msgs/msg/Float32 --once --field data
kill "$peer" 2>/dev/null || true
```

Expect `0.10000000149011612` followed by `---`, the stored 32-bit float
value displayed at 64-bit precision.

Invalid scalar field paths report the first failing component and exit 1.
`bros` checks the path before subscribing, after type discovery if the type
was omitted. Stock echo waits for a sample to resolve a nonempty path.
In the same `--network none` container, compare:

```sh
timeout 15s ros2 topic pub /reading std_msgs/msg/Float32 '{data: 0.1}' \
  --rate 10 --qos-reliability best_effort >/dev/null &
peer=$!
ros2 topic echo /reading std_msgs/msg/Float32 --once --no-daemon --timeout 10 --field other
/bros topic echo /reading --once --field other
kill "$peer" 2>/dev/null || true

timeout 15s ros2 topic pub /signal std_msgs/msg/Empty '{}' \
  --rate 10 --qos-reliability best_effort >/dev/null &
peer=$!
ros2 topic echo /signal std_msgs/msg/Empty --once --no-daemon --timeout 10 --field missing.tail
/bros topic echo /signal std_msgs/msg/Empty --once --field missing.tail
kill "$peer" 2>/dev/null || true
```

Both commands print `Invalid field 'other': 'Float32' object has no attribute
'other'` for the first topic and `Invalid field 'missing.tail': 'Empty' object
has no attribute 'missing'` for the second. Scalar field output selects only
`data`; stock echo can also traverse Python object attributes and select
individual bytes. Missing `--field` arguments and repeated `--field` options
remain usage errors in `bros` (exit 2).

`bros topic pub` → stock ROS subscriber, inside the second container:

```sh
timeout 15s ros2 topic echo /chatter std_msgs/msg/String --once --no-daemon \
  --qos-reliability best_effort &
peer=$!
/bros topic pub /chatter std_msgs/msg/String '{data: hello}' --rate 10 --times 50
wait "$peer"
```

Expect `data: hello` followed by `---` from the stock subscriber.

For a one-shot exchange, start a fresh container with the same options:

```sh
timeout 15s ros2 topic echo /probe/once std_msgs/msg/String --once --no-daemon \
  --timeout 12 --qos-reliability reliable &
peer=$!
/bros topic pub /probe/once std_msgs/msg/String '{data: hello once}' -1 \
  --wait-matching-subscriptions 1 --max-wait-time-secs 8
wait "$peer"
```

Expect one `data: hello once` from the stock subscriber. With no reader,
`/bros topic pub /probe/once std_msgs/msg/Empty --once --max-wait-time-secs 0.25`
times out with status 1. Use `--once -w 0` for an intentional write without
a reader.

To measure the receiving rate, start a fresh container and run:

```sh
ros2 topic pub /chatter std_msgs/msg/String '{data: from ROS}' \
  --rate 10 --qos-reliability best_effort >/dev/null &
peer=$!
timeout 10s /bros topic hz /chatter --window 20 --wall-time
kill "$peer"
```

Expect `average rate:` near `10.000` and, once full, `window: 20`.

For header delay, run both subscribers in a fresh container. Publish a
stamp 30 seconds in the past so it is visibly different from the DDS send
time:

```sh
stamp=$(($(date +%s) - 30))
ros2 topic pub /stamped geometry_msgs/msg/TwistStamped \
  "{header: {stamp: {sec: $stamp, nanosec: 0}, frame_id: base_link}}" \
  --rate 10 --times 75 --wait-matching-subscriptions 0 --qos-reliability best_effort >/dev/null &
peer=$!
sleep 1
timeout 13s ros2 topic delay /stamped --window 3 --qos-reliability best_effort &
stock=$!
timeout 13s /bros topic delay /stamped --window 3 --qos-reliability best_effort --local-slot 2 \
  || test "$?" = 124
wait "$stock" || test "$?" = 124
wait "$peer"
```

Both subscribers report `average delay:` above 30 seconds and `window: 3`
once full, then `no new messages` after the publisher exits.
With a `std_msgs/msg/String` publisher, both diagnose
`msg does not have header`; `bros` reports it as soon as type discovery
finishes, while stock reports it when the first sample arrives.

For topic discovery, start a fresh container with the same options. In it,
start the stock publisher before the stock subscriber so they occupy slots
`0` and `1`, respectively:

```sh
ros2 topic pub /chatter std_msgs/msg/String '{data: hello}' --rate 2 &
```

Once it is publishing, run:

```sh
ros2 topic echo /robot/_private std_msgs/msg/String --no-daemon &
/bros topic list -t --peer-slot 0 --peer-slot 1
/bros topic list -t --include-hidden-topics --peer-slot 0 --peer-slot 1
ros2 topic list -t --include-hidden-topics --no-daemon --spin-time 3
```

Expect `/chatter [std_msgs/msg/String]` in both results.
`/robot/_private [std_msgs/msg/String]` is a subscription-only topic and
appears only when hidden topics are included. The typed lists with hidden
topics included match after sorting the stock output.

For graph discovery, start another fresh container with the same options:

```sh
ros2 run tf2_ros static_transform_publisher --frame-id map --child-frame-id base \
  --ros-args -r __node:=static_tf -r __ns:=/robot &
peer=$!
```

Once the publisher reports it is spinning, run:

```sh
/bros node list --spin-time 5
ros2 node list --no-daemon --spin-time 3
kill "$peer"
```

Expect `/robot/static_tf` from both commands. Run the list commands
sequentially so each can use participant slot 1.

To list two stock participants, start a fresh container. Start the first
publisher and wait for it to report it is spinning before starting the second,
so they occupy slots `0` and `1` respectively:

```sh
ros2 run tf2_ros static_transform_publisher --frame-id map --child-frame-id first \
  --ros-args -r __node:=first_tf &
```

Once the first publisher is spinning:

```sh
ros2 run tf2_ros static_transform_publisher --frame-id map --child-frame-id second \
  --ros-args -r __node:=second_tf &
/bros node list --peer-slot 0 --peer-slot 1
```

Expect `/first_tf` and `/second_tf`. The CLI uses local slot `2`.

Stock ROS parameter server → `bros param`, inside a fresh container:

```sh
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
ros2 run tf2_ros static_transform_publisher \
  --frame-id world --child-frame-id sensor \
  --ros-args -r __node:=param_peer -r __ns:=/interop &
peer=$!
/bros param get /interop/param_peer use_sim_time
/bros param list /interop/param_peer
/bros param dump /interop/param_peer > /tmp/bros-params.yaml
ros2 param dump /interop/param_peer --no-daemon --timeout 5 > /tmp/ros-params.yaml
diff -u /tmp/ros-params.yaml /tmp/bros-params.yaml
/bros param set /interop/param_peer use_sim_time true
/bros param get /interop/param_peer use_sim_time
kill "$peer"
```

Expect `Boolean value is: False` from the first `get`, indented names
including `frame_id` and `use_sim_time` from `list`, matching YAML from both
dump commands, then
`Set parameter successful` and `Boolean value is: True`.
