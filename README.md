# bros

Goal: reimplement the ROS 2 stack entirely in idiomatic Blood, preserving
ROS APIs and behavior. Use Blood services and layers for dependency injection.
Keep stock ROS outside the implementation as a compatibility test peer.
The first compatibility target is Linux x86-64 and
[ROS 2 Lyrical Luth](https://docs.ros.org/en/rolling/Releases.html) (supported
through May 2031). This is a proposed baseline, not a support claim.

## What works

Run `blood test` with Blood 0.0.19. `lib.blood` encodes and decodes one
unpadded little-endian CDR1 representation of `std_msgs/msg/String`. The
fixtures come from `rosbags` 0.11.11 with `Stores.ROS2_LYRICAL`. They check
the bytes independently of our own round trip. There is no live node yet.

## First milestone: `/chatter` in both directions

1. Run stock Lyrical with `rmw_fastrtps_cpp` in an isolated ROS domain.
   Capture `rclpy.serialization.serialize_message` output for the three
   fixtures. Check that `deserialize_message` accepts Blood output. Keep
   middleware padding differences explicit in these tests.
2. Exercise the same publisher and subscription with an in-memory Blood
   layer and a native Blood DDS/RTPS layer. Use the [ROS middleware API](https://github.com/ros2/rmw/blob/lyrical/rmw/include/rmw/rmw.h)
   as a behavioral reference. Keep discovery and sockets behind the service.
3. Start a Blood listener, then run:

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
| Client runtime | Implement contexts, naming, remapping, graph queries, clocks, timers, wait sets and executors. Test cancellation and QoS mismatches against stock nodes. |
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
