# bros

Goal: reimplement the ROS 2 stack entirely in idiomatic Blood, preserving
ROS APIs and behavior. Use Blood services and layers for dependency injection.
Keep stock ROS outside the implementation as a compatibility test peer.
The first compatibility target is Linux x86-64 and
[ROS 2 Lyrical Luth](https://docs.ros.org/en/rolling/Releases.html) (supported
through May 2031). This is a proposed baseline, not a support claim.

## Definition of done

Completion requires both the ROS 2 stack below and a **ground-up replacement
for RViz**. Use [Blood UI](https://github.com/anomalyco/blood/tree/v0.0.28/pkg/ui)
for the native workspace and [blood-web](https://github.com/anomalyco/blood-web)
for the browser. Share scene data and interaction logic in Blood. Give it an
original visual identity and interaction design, with the robot scene taking
priority. Preserve existing RViz workflows, configuration and extension
contracts. Track each compatibility gap until it has a passing test.

Verify both products together: connect to a live robot and replay recorded
data, inspect transforms and sensor displays, diagnose stale or missing
data, and verify published interactions against a simulated robot.
The visualization requirement remains open until the [62 Lyrical inventory
entries and RViz release gates](RVIZ.md) pass review.

## What works

Run `blood test --engine native` with Blood 0.0.28. Two Blood nodes can
exchange `std_msgs/msg/String` messages offline using `Transport.Memory`.
Nodes resolve absolute, relative, and private topic names. The memory
transport supports volatile KeepLast queues and reliability matching.
Subscriptions are polled with `take`, and endpoints are explicitly destroyed
on the transport that created them. Separate tests exercise RTPS DATA over UDP
loopback and decode a captured participant announcement. The node API still
needs a network transport and discovery integration.

`lib.blood` emits unpadded little-endian CDR1 and accepts that representation
and its four-byte-aligned variant. The unpadded fixtures came from `rosbags`
0.11.11 (`Stores.ROS2_LYRICAL`) and were independently confirmed with
stock ROS 2 Lyrical.

### In-memory `/chatter`

This example is tested in `node_tests.blood`:

```blood
namespace bros

test "two nodes exchange String on /chatter" {
    provide { Transport.Memory } {
        let talker = Node.new("talker", "/")?
        let listener = Node.new("listener", "/robot")?
        let publisher = talker.create_publisher<bros.std_msgs.msg.String>("chatter", QoS.default())?
        defer publisher.destroy()?
        let subscription = listener.create_subscription<bros.std_msgs.msg.String>("/chatter", QoS.default())?
        defer subscription.destroy()?

        publisher.publish(bros.std_msgs.msg.String { data: "hello, robot 🤖" })?
        assert subscription.take()? is .Some(message) && message.data == "hello, robot 🤖"
        assert subscription.take()?.is_none()
    }
}
```

### Live discovery probe

The [one-shot probe](examples/discover_once/main.blood) listens on
`127.0.0.1:7412` (DDS domain 0, participant slot 1). It is passive by default.
With `--active`, it creates a fresh GUID and sends PL_CDR_LE SPDP announcements
from that socket to `127.0.0.1:7410` every 250 ms while waiting for an
announcement from a different participant. It advertises only the SPDP
announcer and detector. Either mode prints the discovered GUID and exits 0,
or times out after five seconds and exits 1.

From the repository root, build the probe and start an isolated container:

```sh
blood build discover_once.main -o .blood/discover-once
docker run --rm -it --network none \
  --mount "type=bind,src=$PWD/.blood/discover-once,dst=/discover-once,readonly" \
  ros:lyrical-ros-base bash
```

Inside the container, start stock ROS 2 Lyrical:

```sh
unset ROS_STATIC_PEERS
ROS_DOMAIN_ID=0 RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  ros2 topic pub /chatter std_msgs/msg/String '{data: probe}' &
```

Once the publisher prints `publishing #1`, run:

```sh
/discover-once           # negative control: times out
/discover-once --active  # receives the publisher's SPDP announcement
/discover-once --endpoints  # receives the publisher's SEDP announcement
```

`--endpoints` adds the SEDP publications detector and waits up to five seconds
for the slot-0 peer on `127.0.0.1:7410` to advertise a writer on DDS topic
`rt/chatter` (ROS topic `/chatter`) with DDS type `std_msgs::msg::dds_::String_`
(ROS type `std_msgs/msg/String`). It prints the writer GUID and both names on
success. It sends discovery traffic only; it does not create a ROS subscription
or exchange ROS messages. Start the publisher first in a fresh container so
it occupies slot 0.

With stock Lyrical Fast DDS 3.6.3 in this setup, passive timed out and active
received an announcement while the same publisher was running. Active also
timed out without a peer. Passive received an announcement when the publisher
was instead started with `ROS_STATIC_PEERS=127.0.0.1`.

## Benchmarks

See the [ROS 2 Lyrical C++ baseline](BENCHMARKS.md) for matched String
workloads and the limits of the in-memory comparison.

Run `blood bench` for a quick check. For a change to a hot path, run the
first command before editing and the second after editing on the same machine:

```sh
blood bench --samples 15 --warmup-ms 100 --min-ms 100 --save before
blood bench --samples 15 --warmup-ms 100 --min-ms 100 --save after --compare before
```

Compare `median_ns`, `allocs` and `heap_bytes` per iteration in the saved
`.blood/bench/*.jsonl` files. Repeat in reverse order to check for drift.
Run `blood test --engine native` to verify behavior separately.

- String benchmarks count UTF-8 input bytes. RTPS parsing uses a prepared frame.
- Transport benchmarks count serialized bytes. One iteration publishes once
  and drains all matching subscribers (one or eight).
- Typed `/chatter` includes encoding, in-memory delivery and decoding for one
  subscriber. The 7- and 4,087-byte strings produce 16- and 4,096-byte samples.

These measurements cover steady-state local work. Benchmark sample percentiles
describe batch averages, not individual message latency over a network.

## First milestone: `/chatter` in both directions

1. Exercise the same publisher and subscription with a native Blood DDS/RTPS
   layer. Use the [ROS middleware API](https://github.com/ros2/rmw/blob/lyrical/rmw/include/rmw/rmw.h)
   as a behavioral reference. Keep discovery and sockets behind the service.
2. In an isolated ROS domain with stock Lyrical and `rmw_fastrtps_cpp`,
   start a Blood listener, then run:

   ```sh
   ros2 topic pub --once /chatter std_msgs/msg/String '{data: "hello from ROS"}'
   ```

   Require the exact string within a timeout. Reverse the test: start
   `ros2 topic echo --once /chatter std_msgs/msg/String`, wait for a match,
   then publish from Blood. Check `ros2 node list` and `ros2 topic info
   --verbose` for the expected names, type and QoS. Restart either peer
   and verify rediscovery and clean shutdown.

## Replacing the stack

Keep those two tests running as each dependency is removed.

| Area | Next proof |
| --- | --- |
| Interfaces | Generate Blood types and codecs from `.msg` and IDL. Compare nested fields, alignment, bounded sequences and type hashes with ROS. Use `geometry_msgs/msg/Twist` and `sensor_msgs/msg/Image` next. |
| Client runtime | Implement contexts, remapping, graph queries, clocks, timers, wait sets and executors. Test cancellation and QoS mismatches against stock nodes. |
| Distributed APIs | Add `.srv` and `.action` generation, request correlation, feedback and cancellation, parameters and lifecycle transitions. Mix Blood and stock clients and servers. |
| Native middleware | Start with participant and endpoint discovery, ROS topic/type mapping and best-effort UDP. Add reliability, durability, fragmentation and security before claiming parity. Run against Fast DDS and Cyclone DDS without linking ROS libraries. |
| Tools and packages | Exercise launch, CLI, logging, bag record/replay, transforms, package discovery, builds and diagnostics on a recorded robot workload. Track visualization, simulation, drivers and other middleware backends separately. |

The [Lyrical source manifest](https://github.com/ros2/ros2/blob/lyrical/ros2.repos)
is a starting inventory. Pin repository revisions and track **packages**,
their upstream tests, replacement status and remaining native dependencies.
Include released packages outside that manifest as separate scope. Wire
interoperability alone does not let existing `rclcpp` or `rclpy` programs
run unchanged against bros. Track source compatibility and binary compatibility
separately, with upstream examples and unmodified binaries as their tests.
