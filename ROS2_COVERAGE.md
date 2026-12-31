# ROS 2 Lyrical rewrite checklist

Baseline: bros [`0983d8dbae9e72b1a9d0a29f1cc979df89214735`](https://github.com/adamaho/bros/tree/0983d8dbae9e72b1a9d0a29f1cc979df89214735), Linux amd64. **No upstream package is verified as a full replacement at this commit.** The strongest live result is typed best-effort pub/sub against one stock Fast DDS peer on loopback. The first application target is a headless TurtleBot3 Burger simulation.

## Scope and evidence

- **Source:** [Lyrical `ros2.repos` at `c2cce98474360df6ad183321afaaf1b875b6f6a7`](https://github.com/ros2/ros2/blob/c2cce98474360df6ad183321afaaf1b875b6f6a7/ros2.repos). Its entries are branch selectors; the [source ledger](#source-ledger) records the exact revision retrieved for each. It lists 374 distinct package names from tracked `package.xml` files across 105 repositories. It includes test packages, vendor packages and ignored manifests; it is a source inventory, not a claim that everything builds in one workspace.
- **Stock:** Official `ros:lyrical-ros-base`, local image ID `sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5`, `linux/amd64`, built 2026-12-26, Ubuntu 26.04.1. The [image ledger](#stock-image-ledger) records 194 `ros2 pkg list` names and installed `package.xml` versions, plus five installed ROS-prefixed Debian packages outside the index. The source and image snapshots have different revisions: 191 indexed names occur in both; `ros_base`, `ros_core` and `ros_workspace` are image-only.
- The ledgers define the two baseline inventories, not the entire rosdistro release catalog. Simulation, navigation and other released application stacks belong to explicit extensions. A package absent from the image can still be a released Lyrical package. RViz is inventoried, paused and outside the delivery gates.
- **Local behavior** means Blood-only implementation or tests. **Wire fixture** means byte-level evidence against stock serialization. **Stock wire** means a named live exchange with a stock peer. **Replacement** requires the package's supported behavior and dependencies to be accounted for and tested with Blood providing the functionality. **Source compatibility** requires unmodified consumers to build/import and run against the replacement; **binary compatibility** requires unmodified compiled consumers to load it and run. Track those separately. A Blood API, byte match or mixed-peer demo cannot establish either compatibility claim.
- Baseline validation: Blood 0.0.28, `blood check` passed; `blood test --engine native` passed all 257 tests. Two [README.md](README.md) typed-loopback cases were rerun against the pinned stock image in separate `--network none` containers with `ROS_DOMAIN_ID=0` and `rmw_fastrtps_cpp`: Blood received repeated stock `String` messages on `/chatter`; stock received a Blood `Twist` on `/cmd_vel` (`linear.x = 0.33`, `angular.z = -0.5`). Other live probes below are documented evidence from the audited commit.

## Progress since the baseline

### Installed DDS identifiers

The [inventory test](type_hash_install_tests.blood) reads the pinned Lyrical
ament markers and JSON definitions. It regenerates 369 RIHS01 identifiers
from the installed source files: 172 messages, four identifiers per service
and 13 for LookupTransform. It also checks encoded SEDP user data and decoded
payload hashes in both publisher and subscriber roles for 172
messages, both request and response directions of 46 services, and the
feedback, SendGoal and GetResult endpoints of LookupTransform. Its status and
cancellation endpoints use GoalStatusArray and CancelGoal, also in the
inventory. RIHS01 excludes defaults. The [message description test](rosidl/message_type_description_tests.blood)
also compares field names, types, bounds, default values and ordered references
for all 172 messages and 46 services, including the 138 standalone request,
response and event descriptions. The [action test](rosidl/action_type_description_tests.blood)
checks all 13 LookupTransform descriptions against the same installation.
Wire payloads, service execution and action behavior
need separate tests.

```sh
mkdir -p .blood/lyrical-share
docker run --rm --network none \
  ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 \
  bash -ec 'cd /opt/ros/lyrical/share
    tar -cf - */msg/*.json */srv/*.json */action/*.json */msg/*.msg */srv/*.srv */action/*.action ament_index/resource_index/rosidl_interfaces' \
  | tar -xf - -C .blood/lyrical-share
BROS_LYRICAL_SHARE="$PWD/.blood/lyrical-share" \
  blood test --engine native type_hash_install_tests.blood rosidl/message_type_description_tests.blood \
    rosidl/action_type_description_tests.blood --show-output
```

### Installed message, service and action binding generation

The [generator test](rosidl/installed_generator_tests.blood) uses the same
extracted share to generate all 172 installed `.msg` bindings across 21
packages, all 46 service bindings and the `tf2_msgs/action/LookupTransform` binding from its installed
`.action` file. It builds them together in a temporary Blood package with the
production `bros.Message` trait and CDR runtime, then checks each generated
message type name. The executable decodes and re-encodes one canonical
little-endian CDR1 sample byte for byte per message, per service request,
response and introspection event, per action payload (goal,
result and empty feedback), and per generated action envelope (feedback message
and both SendGoal and GetResult requests, responses and introspection events).
An independent Blood test helper builds all 320 samples from stock JSON type descriptions.

This verifies generated codec round trips and nested dependencies. Samples
are schema-derived, not captures from a live peer. The action check does not
cover reserved Fast DDS tail padding, live event publication, cancellation,
status routing or live action behavior.

The [stock CDR test](rosidl/stock_cdr_tests.blood) checks generated
`CameraInfo` and `PolygonStamped` fields against recorded Lyrical samples.
Generated message bindings expose `decode_rtps_data` for Fast DDS samples
with unmarked zero padding to a four-byte boundary. `CameraInfo` accepts
the full 368-byte capture through this method and re-encodes to the 365-byte
CDR payload. Ordinary `decode` still requires an exact CDR body.

```sh
BROS_LYRICAL_SHARE="$PWD/.blood/lyrical-share" BLOOD_JOBS=1 \
  blood test --engine native rosidl/installed_generator_tests.blood --timeout 240 --show-output
```

### Loopback discovery and publisher QoS

- **Blood simulation:** In isolated Ubuntu containers, the [motion observer](examples/burger_launch/README.md#discover-the-simulator-during-motion)
  joined after the first moving tick. It verified six advancing streams,
  wheel-derived pose and twist at 145 matching timestamps going forward
  and 148 turning left, and at least 200 ms at rest. The simulated Burger stopped at
  0.300060 m and 1.570899 rad respectively. Commands targeted a fixed slot.
- **Recording:** `bros bag record --discover-peers --announce` discovered
  the simulator without configured peers. Lyrical read 815 messages on ten
  topics, including one each on `/map`, `/tf_static` and `/robot_description`.
  Stock playback delivered the occupied map cell at index 3407 (`100`).
  Stock rosbag2 also recorded all 815 messages during Blood playback at
  1× and 0.5×. The [replay test](cli/bag_burger_replay_tests.blood) verified
  the 1× recording against the original by topic, ROS type, message order
  within each topic and exact CDR bytes. It ignores receipt times and order
  across topics. To compare two ten-topic captures, set `BROS_BURGER_MCAP`
  to the original MCAP file and `BROS_BURGER_RERECORDED_MCAP` to the stock
  re-recording, then run `blood test --engine native cli/bag_burger_replay_tests.blood`.
  In another run, stock `ros2 bag info` reported the same counts from the
  directory and MCAP file: 22 `/chatter` and 10 `/clock` messages from two
  stock publishers. Counts vary with startup and scheduling.
- **Zstd replay:** In a separate ten-topic run, Blood recorded 815 Burger
  messages in a 50,612-byte MCAP with `--chunk-compression zstd`. Stock
  Lyrical re-recorded all 815 messages from each player. Blood playback
  preserved every payload byte and the order within each topic. After
  stock playback, 799 messages matched exactly. Each of the 16 `/points`
  messages had the original 4,437 bytes followed by three zero bytes,
  reaching a four-byte boundary. The strict replay test rejects that
  padding difference.
- **Stock wire:** Two concurrent Blood [SPDP listeners](README.md#live-discovery-probe)
  each reported slots 0 and 1 exactly once while two Lyrical publishers ran
  in domain 0. In a separate run with only a domain 1 publisher, the domain
  0 listener returned no slots. These probes ran on Linux in isolated
  containers. Passive discovery requires a multicast announcement during
  the listening window and does not establish a subscription.
- **Stock wire:** The [continuous listener](examples/discover_once/follow.blood)
  registered `/first` and `/second` with no configured peers. It received
  `alpha` and `beta` from two stock reliable `String` publishers started
  three seconds apart in an isolated Linux container. This covers up to
  eight dynamically admitted loopback participants in the implementation;
  the live run used two. The ninth-peer, expiry, slot reuse, conflicting
  domain and disposal replay checks use simulated networking.
- **Stock wire:** A stock `ros2 topic echo` requesting reliable delivery
  received `data: checking` from `bros topic pub` without QoS overrides.
  Stock verbose inspection of a default Lyrical publisher reported reliable,
  volatile KeepLast(10), now the Blood CLI publisher default.
- **Stock wire:** The [retained publication demo](README.md#offer-a-retained-sample-to-two-late-readers)
  used `MultiLoopback(0, 9, [])` to discover two late stock Lyrical readers.
  Each native recorder received the retained reliable, transient-local
  String before the live write. The publisher reported two matches, and each
  bag contained one retained sample and one live sample. Playing each bag
  separately through stock `ros2 bag play` and `ros2 topic echo --field data`
  returned `offer-retained` followed by `offer-live`. The check used a
  three-second playback delay and a reliable transient-local subscription.
- **Stock wire:** The [multi-reader ACK probe](README.md#acknowledgment-wait-with-two-independent-stock-readers)
  used `MultiLoopback` with two stock reliable, volatile Lyrical readers in
  isolated Docker loopback. With one reader stopped after warmup, the other
  received the exact String and acknowledged it on the wire, but
  `wait_for_all_acked` timed out. After the stalled reader resumed, it received
  the same String and acknowledged it, and the wait succeeded with both
  original readers still matched.
- **Local behavior:** The [liveliness example](examples/liveliness_loopback/README.md)
  checked a one-second manual-by-topic lease with one and two readers.
  Each reader observed an assertion without data, expiry, and recovery
  on the original match. The writer reported one loss in each run.
- **Configured loopback:** The [automatic reader probe](examples/liveliness_loopback/README.md#automatic-reader-with-stock-fast-dds)
  exercised reliable `Loopback`, `SharedLoopback`, and `MultiLoopback`
  subscriptions against a stock Lyrical Fast DDS 3.6.3 publisher with a
  one-second automatic lease. Each reader received one sample, stayed alive
  through three silent leases, and reported expiry on the original match
  after abrupt publisher loss. The second configured `MultiLoopback` peer
  slot was idle.
- **Configured loopback:** The [automatic writer probe](examples/liveliness_loopback/README.md#automatic-writer-with-stock-fast-dds)
  matches a stock reliable Lyrical Fast DDS reader and stays silent on the
  user topic for three one-second leases. A loopback capture verifies
  participant-message assertions and advancing stock ACKNACK bases.
  The stock CLI does not report reader liveliness events.
- **Wire fixture:** The [participant-message capture](tools/participant_message_capture/README.md)
  records automatic and manual-by-participant writer-liveliness DATA from
  unmodified Lyrical Fast DDS peers. Blood decodes both kinds and produces
  byte-identical DATA submessages. SPDP exposes the discovered writer/reader
  flags and reader reliability; the capture also checks the corresponding SEDP
  liveliness policies.

### Fast RTPS CDR1 wide strings

The pinned Lyrical image (`sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5`,
linux/amd64) ships `ros-lyrical-rosidl-typesupport-fastrtps-c`
`3.9.8-1resolute.20261211.040530`, the C++ package
`3.9.8-1resolute.20261211.040252`, and `ros-lyrical-fastcdr`
`2.3.8-1resolute.20261210.181654`. Inspection in Docker `--network none` found
that the installed `share/rosidl_typesupport_fastrtps_c/resource/msg__type_support_c.cpp.em`
and `share/rosidl_typesupport_fastrtps_cpp/resource/msg__type_support.cpp.em`
route `AbstractWString` through their respective `cdr_serialize` and
`cdr_deserialize` helpers. Both templates match the pinned source, and the
installed helper headers match the pinned
[C header](https://github.com/ros2/rosidl_typesupport_fastrtps/blob/a1fc104e4169949d064f7be6d402cf8fe72d59d2/rosidl_typesupport_fastrtps_c/include/rosidl_typesupport_fastrtps_c/serialization_helpers.hpp#L33-L77)
and [C++ header](https://github.com/ros2/rosidl_typesupport_fastrtps/blob/a1fc104e4169949d064f7be6d402cf8fe72d59d2/rosidl_typesupport_fastrtps_cpp/include/rosidl_typesupport_fastrtps_cpp/serialization_helpers.hpp#L30-L75)
byte for byte.

The helpers write an aligned `u32` count followed by one `u32` per UTF-16
code unit, in message byte order. The count excludes any terminator; empty
strings are just a zero count, and literal zero units are preserved. A
non-BMP scalar uses two units (one surrogate pair). Pinned Fast CDR
[`Cdr.cpp`](https://github.com/eProsima/Fast-CDR/blob/cbf279d32303353c001267ca19b50a52aedf59a2/src/cpp/Cdr.cpp)
confirms 4-byte alignment and byte swapping for the integer overloads
(`serialize`/`deserialize`, lines 614–651 and 1429–1460). Its generic
`wchar_t*` serializer instead writes 16-bit units (lines 653–656, 929–960
and 1091–1104). The ROS helper does not use that overload. The ROS templates'
serialized-size estimates include a `+1`; the actual helper writes govern
the field layout.

The [Blood codec](cdr.blood) writes little-endian and reads either byte order
through `Reader.new_any_endian`. Its explicit bound is measured in UTF-16
units, consistent with the stock fixed-width sizing and `u16string` storage.
Blood validates the bound and available bytes before allocating on read,
rejects values above `0xffff` as stock does, and also rejects unpaired
surrogates because the decoded value is a Blood `str`. The
[codec tests](cdr_tests.blood) use source-derived byte fixtures. The
[generated binding test](rosidl/stock_cdr_tests.blood) also checks scalar and
collection fields against stock Lyrical using
[WideStrings.msg](rosidl/fixtures/lyrical/WideStrings.msg).

To reproduce the standalone capture, build that fixture as
`test_msgs/msg/WideStrings` with stock `rosidl_generate_interfaces` in the
pinned image under Docker `--network none`. With
`RMW_IMPLEMENTATION=rmw_fastrtps_cpp`, pass the values asserted by the generated
binding test to `rclpy.serialization.serialize_message`. It returns 195 bytes,
of which 143 are CDR through the final narrow-string terminator. The other 52
bytes varied between three fresh processes and match the size overestimate of
four bytes per wide string for its unwritten terminator. The fixture retains
the CDR and uses 52 synthetic zero bytes to reproduce the original length.
Stock deserialization accepts the full or shortened buffer; Blood's strict
decoder rejects the excess even when it is zero-filled.

In the same isolated image, `ros2 topic pub --once` sent the sample on `/wide`
to `ros2 bag record -s mcap --topics /wide` using a Fast DDS participant
profile with UDPv4 as its only transport. A loopback packet capture of RTPS
DATA matched the 143 CDR bytes and one final zero byte. The 144-byte DATA
payload had CDR encapsulation `00010000` (no declared padding). The fixture
checks that Blood accepts that exact packet payload through `decode_rtps_data`,
rejects it through strict `decode`, and rejects a nonzero alignment byte.

### Sensor data, mapping and recording

- **Simulated time:** A configured Blood `topic hz /scan --use-sim-time`
  subscriber measured 5.000 Hz from `burger_udp`. In isolated Ubuntu runs
  replaying `/clock` and `/scan` at `--rate 0.5`, the final 15 intervals
  averaged 5.000 Hz using `/clock` and 2.500 Hz with `--wall-time`.
  With `--discover-peers --announce`, a simulated-time monitor measured
  5.000 Hz while a second Blood process recorded 155 clock samples, 15 scans,
  and one retained map. A separate `topic delay /scan -s` run using the same
  discovery flags reported zero delay across 24 measurements.
- **Local behavior:** In [offline exploration](examples/burger_explore/README.md),
  ideal wheel odometry reached one frontier in 316 motion ticks. Opposing
  1% wheel scale errors prevented completion in both directions. Integrating
  ideal IMU angular velocity while retaining wheel translation restored
  agreement with maps rebuilt from those same scans at simulator poses,
  but both runs reached the 1,200-tick limit. With the optional pivot
  check, both biased cases reached a frontier in 316 ticks. This check
  assumes separate turns and straight segments; it can mistake a very tight
  moving arc for a pivot. These results cover one room and ideal gyro data.

- **Stock wire:** Blood exchanged `NavSatFix` and `BatteryState` in both
  directions with Lyrical, including NaN measurements. The
  [measurement tests](sensor_msgs/measurements_tests.blood) cover nine
  sensor types. Of the 14 [standard scalar bindings](std_msgs/scalar_tests.blood),
  `Bool`, `Empty`, `Float32`, `Int16`, `Int64` and `UInt64` were exercised
  in both directions. All 14 discovery hashes matched the installed JSON.
  Stock Lyrical also echoed all 14 scalar types published by `bros topic pub`
  and the existing `String` type. The CLI rejected out-of-range integer and
  floating-point inputs with exit status 2.
- **Local behavior:** Blood has CDR1 bindings and discovery hashes for all 27
  `sensor_msgs` messages installed in the Lyrical image, plus request and
  response bindings and discovery metadata for `SetCameraInfo`. Tests cover
  [nested sequences](sensor_msgs/sequences_tests.blood) and
  [camera calibration requests and responses](sensor_msgs/set_camera_info_tests.blood).
- **Stock wire:** All 27 message hashes and the `SetCameraInfo` service
  metadata matched the installed Lyrical JSON. Blood and stock Fast DDS
  exchanged `CompressedImage` and `MultiEchoLaserScan` in both directions
  on Docker `--network none` loopback. A stock `SetCameraInfo` client sent a
  calibration to Blood, received its response, and reported the advertised
  service hash.
- **Local behavior:** The [occupancy mapper](mapping/README.md) takes a scan
  and a supplied sensor pose. [Tests](mapping/occupancy_tests.blood) check
  the room walls, the demo obstacle, unknown cells behind it, and hits on
  the grid boundary. This step assumes the pose is known.
- **Stock wire:** Stock Lyrical replayed a Blood recording of Burger `/clock`,
  `/odom` and `/scan` after the simulator exited. Observers decoded stationary
  odometry and a 360-beam scan. The [recorder](cli/README.md#record-selected-ros-topics)
  requires an explicit topic list and a finite window. It can drop data when
  a subscription queue fills. Its startup timeout and staggered first samples
  have [separate local tests](cli/bag_record_tests.blood).
- **Indexed replay at `a95602b`:** Blood and `ros2 bag info` both counted
  154 clock ticks, 154 odometry messages and 15 scans in 3.062211210 seconds.
  The three-second recording window began when all three topics had delivered
  a sample. Stock `ros2 bag play --message-order received` replayed the file
  without a missing-index warning. A subscriber on a separate DDS domain
  decoded the scan ranges. The counts describe the file, not delivery to
  every subscriber.
- **Seven-topic replay:** A second Blood capture contained 800 messages.
  Stock Lyrical subscribers decoded samples from `/clock`, `/odom`, `/scan`,
  `/imu`, `/joint_states`, `/tf` and `/points` during playback. The probe
  checked one sample per topic. It did not measure message loss.
- **Stock re-recording at `dcf4aab`:** In a separate four-second capture,
  stock Lyrical played the Blood bag in receive order and recorded the
  replay on domain 42. Both files contained 1,065 messages: 205 each on
  `/clock`, `/imu`, `/joint_states`, `/odom` and `/tf`, plus 20 each on
  `/points` and `/scan`. The receive-time spans were 4.082804467 and
  4.082906926 seconds. This compares counts, not individual payloads.
- **Retained topics:** Blood and stock Lyrical counted 810 messages across
  ten topics in a three-second recording, including one sample each on
  `/map`, `/tf_static` and `/robot_description`. On stock playback a
  reliable transient-local subscriber read map width 82 and occupancy
  100 at cell `(45, 41)`.
- **Ten-topic playback at `359b617`:** One stock Lyrical recorder received
  all 803 messages from Blood playback with default QoS discovery: 154 each
  on `/clock`, `/imu`, `/joint_states`, `/odom` and `/tf`, 15 each on
  `/points` and `/scan`, and one each on `/map`, `/robot_description` and
  `/tf_static`. A second run with explicit QoS overrides matched the same
  per-topic counts. Neither run compared payloads.
- **Static TF discovery:** With the [Blood static publisher](tools/static_transform_publisher/README.md)
  running `--discover-peers`, stock Lyrical `tf2_echo` resolved `map` → `lidar`
  at `(1.25, -2, 3)` m. A second, late `ros2 topic echo` reader requested
  reliable transient-local delivery and received exactly one matching
  transform during five seconds of observation.
- **Late TF listeners at `359b617`:** The [recorded turn](README.md#check-transformed-clouds-during-a-turn)
  contained 973 messages, including one `/tf_static` sample. With only
  `/tf` and `/tf_static` selected, both Blood and stock `tf2_echo` joined
  Blood playback after publication began. Blood also joined stock playback
  late. All three runs resolved `odom` → `base_scan` with a scanner height
  of 0.143 m and final yaw of 90.009°. Each process used one participant.
- **Shape messages:** All four `shape_msgs` hashes matched Lyrical.
  Stock Fast DDS and Blood exchanged `Mesh` and `SolidPrimitive` in both
  directions. The [codec tests](shape_msgs/shape_tests.blood) check the
  three-element bound on `SolidPrimitive.dimensions`.
- **Trajectory messages:** All four `trajectory_msgs` hashes matched
  Lyrical. Stock and Blood exchanged `JointTrajectory` and
  `MultiDOFJointTrajectory` in both directions. The [wire tests](trajectory_msgs/trajectory_tests.blood)
  cover alignment changes inside nested points.
- **Live mapping:** After the simulator stopped, a stock subscriber received
  the [mapper's](examples/burger_mapper/README.md) retained 83 × 83 grid.
  The obstacle was occupied and a cell behind it remained unknown.
- **Localization:** The [stationary observer](examples/burger_localize/README.md)
  reduced position error from 310.6 to 5.6 mm. In the separate
  [moving simulation](examples/burger_tracking/README.md), correcting biased
  wheel odometry reduced RMS position error from 293.4 to 6.7 mm across
  50 scans. Both experiments used a known map and an approximate initial pose.

### Early headless and loopback milestones

At [`93be635`](https://github.com/adamaho/bros/tree/93be635), the
[headless Burger example](examples/burger_sim/main.blood) runs entirely in
Blood. Two nodes exchange all seven topic groups in the table below plus
`/robot_description` through `Transport.Memory`. The 200-step run checks
0.20 m of travel, pause/resume, a 1.00 rad turn, transforms, wheel angles,
IMU readings and 20 scans. It uses a simplified robot and room. The stock
Gazebo comparison and navigation scenarios remain open.

`burger_sim --local-scan` moves lidar samples through a single-consumer
Blood queue. The [simulation test](examples/burger_sim/bag_tests.blood)
compares the complete MCAP output with the default serialized run. Stock
Lyrical played and re-recorded `burger_sim --local-scan --mcap` on isolated
loopback. A three-topic run of the replay comparison verified the CDR bytes
in order for all 200 `/clock`, 200 `/odom` and 20 `/scan` messages.
The local queue itself has no DDS endpoints; this checks the recording
boundary.

Separate loopback tests cover [lost DATA and repair](dds/repair_integration_tests.blood),
[fragmented Images](dds/image_loopback_tests.blood) and
[late static TF delivery](dds/static_tf_loopback_tests.blood).
Stock Lyrical exchanged reliable String and Twist messages in both directions
using the [typed loopback procedure](README.md#typed-nodes-over-udp-loopback).
In four isolated runs of `ba37e24` with `rmw_fastrtps_cpp`, the stock
subscriber received 172 numbered Strings and 170 Twists. The Blood subscriber
received 86 copies of `Reliable-🤖` and 86 Twists with linear x = 1.25 and
angular z = −0.5. A best-effort publisher paired with the reliable Blood
subscriber reported incompatible reliability and delivered zero messages.
The counts include discovery time and do not measure loss after matching.
At `ba37e24`, multiple local endpoints targeted a single remote participant.
At `8b680b6`, [`MultiLoopback`](dds/multi_transport.blood) supports up to eight
[configured remote loopback slots](dds/peer_slots.blood). The
[topic CLI](cli/README.md), [interface generator](tools/rosidl_gen/),
[ament index](ament_index/) and [uncompressed MCAP reader](bag/mcap.blood)
cover subsets of the corresponding tools.

### Live simulator, recording and services at `659ff06`

The [UDP Burger run](README.md#observe-the-simulator-from-stock-ros-2)
used separate network-isolated containers for the stock observer and
command publisher. Twenty stamped commands at 10 Hz and 0.1 m/s produced
0.242 m of travel. The final linear and angular velocities were zero.
The exact distance depends on command arrival times and the 500 ms timeout.

Stock Lyrical recorded 2,411 samples from a ten-second run starting at rest.
Both `ros2 bag info` and [the Blood CLI](cli/README.md) reported 473 `/odom`,
472 each on `/clock`, `/imu`, `/joint_states` and `/tf`, 48 `/scan`, and
one each on `/tf_static` and `/robot_description`. Both measured 9.440964506 s
between the first and last log timestamps. Counts exclude startup before
discovery. The [in-memory capture](README.md#burger-simulation-and-mcap-capture)
also passed in the other direction: stock ROS read all 420 Blood-written
messages, spanning simulation times 0.02 to 4.00 s.

The [GetParameters example](README.md#exchange-a-parameter-service-request)
read `use_sim_time=true` from a stock transform publisher. The stock CLI
received the same value from the Blood server in a separate run. These
checks cover one request and response per process with Fast DDS.

### Reliable Images and endpoint ownership

In separate network-isolated Lyrical Fast DDS runs at `916c8ca`,
the [typed example](examples/typed_loopback/main.blood) exchanged
400 × 250 `mono8` Images over reliable UDP. Stock verified the metadata
and all 100,000 pixels of 186 consecutive Blood samples (15–200).
Blood verified all 120 stock samples in order, and the stock publisher
reported acknowledgment of all 120. The outbound count includes startup
before matching. The [loss test](dds/reliable_image_tests.blood) separately
drops a fragment and checks whole-sample repair.

With the explicit participant GUID in SEDP, stock `ros2 topic info
--verbose` reported `typed_talker` and `typed_listener` for `/chatter`
in namespace `/`. This check covered node ownership and reliability.
The stock CLI reported an invalid type hash and depth 1 in that run.
After adding `PID_HISTORY`, stock Lyrical reported depth 10 for the
reliable example and depth 5 for best effort. The original per-endpoint
participant layout produced duplicate `/burger` entries.

### Type identity and simulator telemetry

Stock Lyrical `ros2 topic info --verbose` reported the expected RIHS01
identifiers for the typed String publisher and subscriber and the eleven
Burger topics (ten outputs and `/cmd_vel`). The [SEDP writer](endpoint_writer.blood)
looks up [twenty pinned Lyrical topic definitions](type_hash.blood) by DDS name,
including `CameraInfo`, `RegionOfInterest`, and `statistics_msgs/msg/MetricsMessage`.
[SEDP tests](endpoint_writer_tests.blood) cover the stock `Log`, `ParameterEvent`,
`GoalStatusArray`, `TransitionEvent` and `LookupTransform_FeedbackMessage` hashes. The
[typed event publisher](parameter_event.blood) accepts caller-supplied events.
The hash lookup cannot detect a custom schema reusing one of those names.
Stock Lyrical `rmw_fastrtps_cpp` 9.4.12 loopback SEDP in a network-isolated
container advertised the directional request or response hash as `typehash`
and the enclosing service hash as `sertypehash`. Blood uses the captured
identifiers for fifteen service types: six parameter types, four lifecycle
types (one shared by `get_available_transitions` and `get_transition_graph`),
three `std_srvs` types, `nav_msgs/srv/GetMap` and `nav_msgs/srv/GetPlan`.
The `GetMap` request and reply
and the `MetricsMessage` topic matched the installed Lyrical type-description JSON
and stock loopback SEDP captured with Docker `--network none`.
Unknown types omit this metadata.

With [map-server](examples/map_server/README.md) running `--owned --obstacle`,
stock Lyrical listed `/map_server` once. `bros node info` and `ros2 node info`
produced identical output, including `/map: nav_msgs/srv/GetMap` under
Service Servers. Three successive stock CLI processes each received the
same 21,293-byte response line, including its newline. Each used slot 0
in turn; this check does not cover concurrent callers.

In a stationary [stock Zstandard recording](README.md#check-a-stock-recording-of-the-simulated-room),
`bros bag info` and stock `ros2 bag info` agreed on 2,460 messages across
ten topics and a duration of 9,440,149,086 ns. The [Blood integration test](sim/telemetry_tests.blood)
decoded five streams: `/clock`, `/odom`, `/map`, `/scan` and `/points`.
It checked advancing simulated timestamps, occupancy and XYZ projections
for corresponding scan and cloud timestamps. Counts vary with discovery.

The [MCAP reader](bag/mcap.blood) also reads LZ4 frames. Stock Lyrical
received a replayed message from an LZ4 recording. [Chunk tests](bag/mcap_tests.blood)
cover valid and corrupt nonzero CRCs for uncompressed, Zstandard and LZ4 data.

### Burger model and telemetry

With the output of `burger_sim --urdf` loaded by the
[Blood robot state publisher](tools/robot_state_publisher/README.md),
stock Lyrical published wheel joint positions of 1 and −1 radians.
Late stock subscribers received `base_scan` and `imu_link` on `/tf_static`
and both wheel frames on `/tf`.
In a recovery run, stock sent a `NaN` wheel position followed by valid
positions of 1 and −1 radians. The publisher stayed alive. Stock observed
wheel quaternion y components of 0.479426 and −0.479426 and received the
retained `base_scan` frame.

The [read-only observer](examples/burger_observer/README.md) checks six
streams during a supervised drive or turn. It requires advancing stamps,
a shared timestamp, and at least 200 ms of simulation clock advancement
within the observed zero-twist interval after motion.
With `--verify-wheels`, it matched encoder-derived pose and velocity to
174 odometry timestamps during a forward drive and 178 during a left turn.
Both isolated runs ended with zero linear and angular velocity.

### Burger obstacle and planning checks

Stock Lyrical read `100` at cell (45, 41) on `/map` and a 0.200031 m
return on beam 1 of `/scan` from
`burger_udp --obstacle --map --points --multi-peer`.
In a separate isolated run, stock commanded 0.1 m/s for 20 messages at
10 Hz. The simulated robot stopped at x = 0.10 m with zero twist.
The [offline route](examples/burger_route/README.md) followed 15 waypoints
around this obstacle in 438 motion ticks and stopped at (0.50 m, 0 m).
The planner and collision checks shared the same cell bounds.

The [stationary scene probe](examples/burger_scene/README.md) joined
after map publication and received the retained grid. At 1.4 s of
simulation time it matched all 360 ranges to the map, all 360 projected
points to the scan, and the stopped pose to the same timestamp.

In an isolated `ubuntu:26.04` container with `--network none`, the
[live follower](examples/burger_follow/README.md) planned three straight
segments from the retained map. The dry run left the robot at the origin.
With `--simulate`, it stopped at (0.49834 m, −0.00929 m), yaw 0.03316 rad,
9.4 mm from the goal. In a supervised run the
[observer](examples/burger_observer/README.md) checked obstacle clearance
at 20 ms odometry intervals, matched wheel motion to 360 odometry samples
and verified 200 ms of rest. The observer reuses the simulator's collision
model. The controller uses a known map and ideal odometry; these checks
do not establish localization or mapping performance.

With the [remote planner](examples/burger_follow/README.md#request-a-path-from-a-separate-blood-process)
running as a fourth Blood process, the follower obtained its path via
`/make_plan` and stopped at the same pose. The observer matched 390 wheel
and odometry samples and verified clearance and 200 ms of rest.
In a separate isolated run, a temporary Blood server returned a valid
route with its path header changed to `wrong_frame`. The follower rejected
the response with exit code 1 despite `--simulate`. After 500 steps the
simulator reported zero displacement, yaw and velocity.

In an empty room, the [Blood GetPlan probe](examples/plan_client/README.md)
received 16 waypoints for a reachable goal and an empty path
for a wall-adjacent goal. With 0.2 m tolerance it received 36 waypoints
to a nearby cell. With `--obstacle`, the probe verified a 15-waypoint
detour. A blocked goal yielded an empty path at 0.13 m tolerance and a
five-waypoint path at 0.16 m. These checks exercise a grid planner and a DDS service;
Nav2 replacement remains open.

### Graph and service CLI comparisons

Against Lyrical's `tf2_ros` buffer server in an isolated container,
`bros action info /tf2_buffer_server -t` matched the stock report of zero
clients and one server named `/tf_buffer`. `bros node info /tf_buffer
--include-hidden` matched all 25 lines, including action services.
`topic find` located the hidden feedback topic when explicitly requested.
These queries used configured loopback peers. Discovery was sensitive to
startup timing; the [comparison commands](cli/README.md#inspect-a-node)
check the server is visible and allow five seconds for Blood discovery.

[`bros action send_goal`](cli/README.md#send-a-tf2-lookup-goal) matched
stock `ros2 action send_goal` stdout after normalizing the random goal ID,
and matched exit status, in fresh `--network none` containers with Lyrical
`tf2_ros` 0.45.12 and Fast DDS. The comparisons covered an identity lookup
with explicit times, an advanced lookup, an immediate TF2 lookup error,
a server-side abort, missing-server discovery, and a client-side result
timeout. In a separate `--network none` Ubuntu container without ROS,
`--blood-peer` returned the Blood server's `(1, 2, 3)` static transform and
reported a TF2 lookup error and server-side abort. With the server starting
two seconds late, a three-second CLI deadline still accepted the goal and
reported a result timeout at about three seconds total.

The [service CLI](cli/README.md) accepts `nav_msgs/srv/GetPlan` requests
with `header: auto` or `stamp: now`. Tests use an injected clock to verify
both pose stamps come from the same reading. Live stock and Blood calls
run at different times, so their timestamps were checked separately.

### Shared Burger participant and Blood playback

`bros topic list -t` observed 11 topics from `burger_udp --multi-peer
--map --points` on slot 1, including the subscription-only `/cmd_vel`.
With a concurrent stock `ros2 topic list --no-daemon -t` on slot 0,
the Blood observer on slot 2 needed both `--peer-slot 0 --peer-slot 1`
to see the same graph. The two listings then matched byte for byte
(13 lines). The stock CLI participant contributed `/parameter_events`
and `/rosout`; the Blood observer creates no user endpoints.

With `SharedLoopback` in the [UDP simulator](examples/burger_udp/main.blood),
stock `ros2 node info --no-daemon --spin-time 3 /burger` showed one node,
eight publishers and the `/cmd_vel` subscription. In a separate isolated
run, four reliable `TwistStamped` commands at 5 Hz requested 0.2 m/s.
The simulator stopped after 0.224 m and finished 500 steps at rest.
The distance depends on command arrival times.

With `--map --points`, stock recorded 2,390 messages in 9,159,900,827 ns.
Blood matched the duration and all ten counts, and the expanded telemetry
test decoded all ten topics. That run used the single-peer configuration,
so each observer ran in its own `--network none` test.

Stock Lyrical recorded all 2,390 messages again during Blood playback.
The [replay test](cli/bag_burger_replay_tests.blood) matched ROS types and
every serialized payload in order within each of the ten topics. It ignores
inter-topic ordering and receipt times. The second recording spanned
9,159,828,276 ns.

In the reverse direction, `bros bag play` replayed the in-memory simulation's
MCAP with `--topics /clock /odom /scan`. Stock Lyrical recorded 200 clock,
200 odometry and 20 scan messages. This checks delivery counts; the recorder
timestamps reflect arrival at the stock subscriber.

### Closed-loop motion and selective repair

The [offline square](examples/burger_square/main.blood) used two Blood
nodes and odometry feedback. It stopped at tick 568 after four 0.5 m
sides and four quarter turns. In a separate isolated UDP run, stock
published 0.22 m/s at 10 Hz for the duration of the simulation. The
[room model](sim/room_drive.blood) stopped the robot at x = 1.8964 m,
with a 0.10 m circular footprint and the wall at x = 2 m.

The [relay tests](dds/reliable_image_tests.blood) deliberately drop one
Image fragment. They check retransmission of only the missing fragment,
and whole-sample recovery when the fragment heartbeat is also lost.
In separate runs with selective repair enabled and no injected loss,
stock verified 183 consecutive outbound Images (18–200) and Blood
verified 120 inbound Images, all acknowledged. Those stock runs did
not capture repair traffic.

### Concurrent observers and action clients

In an isolated Lyrical container running `burger_udp --multi-peer`, one
stock publisher was configured for 20 stamped commands at 10 Hz while another process read
`/odom`. The observer saw x rise from 0.002 m to 0.242 m and hold there.
The simulator independently reported x = 0.242 m and zero final velocity.
The exact distance depends on arrival times and the 500 ms command timeout.

At `41242b8`, the [Blood controller](examples/burger_drive/README.md) and
simulator ran together in an isolated Ubuntu container without ROS. Both
reported 0.300060 m of travel, with zero final velocity. In a separate
run with stock `ros2 topic echo` as a third participant, the observer's
last two `/odom` samples reported the same x coordinate as both processes
(0.300060 m). The target was 0.30 m.

In a separate isolated Lyrical run, `burger_drive --simulate --turn-left`
and `burger_udp --multi-peer` reported a 1.570899 rad turn. The simulator
reported no XY displacement and zero final linear and angular velocities.
Stock `ros2 topic echo` observed the `/odom` quaternion's z component
settle at 0.707143, consistent with the reported yaw for a planar turn.

The [paired TF2 examples](examples/buffer_server/README.md) ran in an
isolated Ubuntu container without ROS. The client verified an identity
transform, `LOOKUP_ERROR` for an unknown frame and terminal cancellation
of a queued lookup. The [stock server probe](README.md#read-transforms-from-stock-ros)
still has a separate cancellation limitation.

### Log retention

Stock Lyrical reported the same `Log` hash, reliable transient-local
KeepLast(1000) and 10,000,000,000 ns lifespan for its own `/rosout`
publisher and the [Blood logger](examples/rosout/main.blood). A stock
subscriber received the single retained INFO message. In a fresh container
a subscriber started 10.5 seconds after launch printed nothing during
its two-second timeout while the publisher remained alive. The
[timed memory test](logging/logger_tests.blood) checks the exact expiry
boundary for both unread and replayed records.

### Lifecycle, graph discovery and sample expiration

Stock Lyrical clients exercised all five [lifecycle services](lifecycle/server.blood)
over loopback. Configuration and activation produced transition IDs
`1, 10, 3, 30` in order. A rejected request produced no additional edges.
In the other direction, the Blood CLI changed a stock node by label and
by ID. Both lifecycle list modes matched the stock CLI output byte for byte.

The [Blood server and CLI](examples/lifecycle_server/README.md) also ran
in an isolated Ubuntu 26.04 container without ROS. The CLI observed
`unconfigured`, `inactive` and `active`, counted all 25 graph edges, then
deactivated, cleaned up and shut down the node. A final query returned
`finalized [4]`. A separate stock subscriber observed the four expected
edges during configuration and activation.

One [graph reader](dds/graph_reader.blood) received distinct snapshots
from two stock Lyrical participants. After one process was killed, its
graph expired and the surviving participant remained visible. This check
used configured loopback slots.

The [timed UDP test](dds/timed_udp_tests.blood) uses a controlled clock.
A reliable sample received 100 ms after publication expired at 500 ms
from publication. The reader delivered the next sample, and the writer
observed cumulative ACK bases 2 and 3. Separately, a Blood reader received
live samples from stock reliable and best-effort writers advertising
a 10-second lifespan. That stock check covered live delivery only.

### Service and action type identifiers

The Blood generator's `--type-hash` output matched the Lyrical service
identifiers for `GetState`, `GetParameters` and `CancelGoal`. The
[CancelGoal fixture](rosidl/service_type_hash_tests.blood) also checks
the request, response and event identifiers. Its request and response
both reference `GoalInfo`, so the service description must include that
dependency only once.

For `tf2_msgs/action/LookupTransform`, the generator matched Lyrical's
root identifier using the installed `.action` and unmodified `.msg`
dependencies, including the floating-point defaults in `Quaternion.msg`.
The [action fixture](rosidl/type_description_tests.blood) checks all 13
identifiers, including the generated services and their envelopes.

The [FrameGraph fixture](type_hash_frame_graph_tests.blood) checks the service,
request, response and event hashes against Lyrical `tf2_msgs` 0.45.12.
The [FrameGraph client](examples/frame_graph_client/README.md) calls the stock
`view_frames` service and checks the returned YAML against a published
static transform in isolated Docker loopback. The
[FrameGraph server](examples/frame_graph_server/README.md) serves the live
Blood TF buffer, with stock ROS 2 service calls and a comparison against
Lyrical `view_frames` for empty, static, and dynamic graphs.

The [rosbag2 interface fixtures](rosbag2_interfaces/type_hash_tests.blood)
check the four message hashes and the service, request, response and event
hashes for all 17 services against stock Lyrical `rosbag2_interfaces` 0.33.5.
The [bag service client](examples/rosbag2_client/README.md) exercises the
stock player and recorder in isolated Docker containers.

### Installed package discovery

In an isolated `ros:lyrical-ros-base` container, `bros pkg list` and
`ros2 pkg list` produced byte-identical output for all 194 installed
packages. Both CLIs returned the same `pkg prefix --share std_msgs` path.
`bros pkg executables` matched all 33 lines of `ros2 pkg executables`
output. In a separate unprivileged run, both CLIs skipped a root-owned
`0700` executable and included a `0755` executable.
`bros interface list` and `ros2 interface list` also produced identical
output (222 lines including section headings).
In the same image with `--network none`, `bros interface show` matched
`ros2 interface show` byte for byte for all 219 unmodified listed definitions,
including `geometry_msgs/msg/PoseStamped`, `diagnostic_msgs/srv/SelfTest`, and
`tf2_msgs/action/LookupTransform`.
`bros interface proto` also matched stock YAML for all 219 definitions.
`interface packages` matched the 23 package names and the message (21),
service (12) and action (1) filters. Packages can provide multiple kinds.
These checks exercise lookup against an existing ament index. They do
not establish that Blood can build or install those packages.

## Replacement gates

All gates remain open at bros [`8b680b6`](https://github.com/adamaho/bros/tree/8b680b6533e8941ce2d23be5fae0563d9bb2dc37). The source ledger's scope column maps repositories to these gates. The evidence below records specific Blood behavior, fixtures, and documented stock exchanges available at this revision. None establishes a full replacement for an upstream package or verifies source or binary compatibility.

| Gate | Evidence at `8b680b6` | Proof still required for full parity |
| --- | --- | --- |
| **Middleware** | Stock wire: [best-effort and reliable String/Twist and reliable fragmented Image](#progress-since-the-baseline) with Lyrical Fast DDS over UDPv4 loopback. Blood-only UDP tests cover [dropped DATA repair and GAP](dds/repair_integration_tests.blood), [selective fragment repair and whole-sample recovery](dds/reliable_image_tests.blood), [transient-local late join](dds/static_tf_loopback_tests.blood) and [lifespan](dds/timed_udp_tests.blood). `MultiLoopback` shares local endpoints across up to eight configured peer slots. The [graph tests](dds/multi_transport_graph_tests.blood) cover publishing a participant graph to two observers; a [live reader](#lifecycle-graph-discovery-and-sample-expiration) received graphs from two stock participants and expired one. [Topic and service discovery tests](dds/topic_discovery_tests.blood) cover separate endpoint accounting; service discovery includes clients as well as servers. | [ ] General network discovery and traffic beyond configured loopback peers; expand stock restart, disposal and lease checks and graph API coverage. [ ] Verify the supported QoS combinations, history, fragmentation and loss recovery across stock peers and network conditions. [ ] Implement the RMW contract, including wait sets, events, loaning and implementation selection; run RMW fixtures and `test_rmw_implementation`. [ ] Track Fast DDS, Cyclone DDS, Connext and Zenoh separately, including vendor APIs and dependencies. |
| **Interfaces** | [Blood-only CDR1 tests](cdr_tests.blood) cover primitive encoding and alignment. Stock Lyrical CDR1 fixtures cover [TwistStamped](geometry_msgs/twist_stamped_tests.blood), [Time, Header and LaserScan](sensor_msgs/laser_scan_tests.blood), and [GetMap](nav_msgs/get_map_tests.blood). The [Blood generator](tools/rosidl_gen/main_tests.blood) handles subsets of `.msg`, `.srv` and `.action`, including [action envelopes](rosidl/action_tests.blood). [Type-description fixtures](rosidl/type_description_tests.blood) check RIHS01 for selected messages, services and `LookupTransform`; matching hashes and [SEDP advertisements](#type-identity-and-simulator-telemetry) cover type identity, not complete interface packages. | [ ] Inventory every message, service and action per package. Extend schema support to IDL, bounds and binding defaults; verify descriptions, representations, introspection and runtime type support across the inventory. [ ] Run upstream generator, introspection, type-support and interface fixtures and broaden nested-schema exchanges with stock peers. [ ] Track C, C++, Python and Rust outputs and downstream imports separately from Blood generation. |
| **Client** | Blood-local: [typed nodes](node.blood), [parameter YAML](parameters/yaml_tests.blood), [clock and timers](time/), and a [context wait set](wait_set_tests.blood) that polls guards, timers and subscriptions without taking samples. [Reliable UDP service tests](services/loopback_tests.blood) correlate out-of-order replies, and the [serialized client test](services/serialized_client_tests.blood) covers overlapping requests. Documented stock loopback evidence covers [GetParameters](#live-simulator-recording-and-services-at-659ff06) and [lifecycle](#lifecycle-graph-discovery-and-sample-expiration); there are stock call procedures for [standard services](examples/standard_services/README.md) and [GetMap](examples/map_server/README.md). [TF2 LookupTransform](examples/buffer_server/README.md) exercises goal completion, lookup error and queued cancellation between Blood peers. | [ ] Complete context, shutdown and argument/remap compatibility, graph events, general executors and callback groups. [ ] Broaden concurrent service/action interop, including feedback, cancellation and result expiry, and verify mixed-client lifecycle behavior and composition. [ ] Verify parameter services, events, descriptors and YAML, `/clock` and clock jumps across stock client scenarios. [ ] Run upstream client and system tests, rebuild unmodified source consumers and exercise unmodified binaries for ABI claims. |
| **TF and model** | [Blood TF buffer tests](tf/buffer_timed_tests.blood) cover timestamped queries; [late transient-local `/tf_static` delivery](dds/static_tf_loopback_tests.blood) has Blood UDP coverage. The [Blood robot state publisher](#burger-model-and-telemetry) used the Burger URDF and stock joint states; stock observed retained fixed frames and updated wheel transforms. The [stock TF probe](README.md#read-transforms-from-stock-ros) covers static listening and lookup outcomes; its queued-cancel case times out after the stock server aborts. | [ ] Run upstream `test_tf2` and compare broader transform and sensor-filter scenarios at common simulation timestamps. [ ] Extend URDF and robot-state behavior (including mimic joints, parameter integration and simulated time) and verify kinematics against stock. [ ] Track language and conversion bindings separately. |
| **Tools** | The [Blood CLI](cli/README.md) implements selected topic, node, service, parameter, lifecycle, package, interface and bag commands. [Launch supervision](launch/README.md) has local process tests and a two-child smoke run. Stock received [retained `/rosout`](#log-retention) and [subscription period and age reports](examples/topic_statistics/README.md). Stock read a [Blood MCAP capture](#live-simulator-recording-and-services-at-659ff06); Blood reads bounded uncompressed, Zstandard and LZ4 MCAP and has [replayed selected topics to stock](#shared-burger-participant-and-blood-playback). | [ ] Verify full launch behavior, substitutions, YAML/XML/Python-facing APIs and launch testing; add supervision behaviors such as readiness and restart. [ ] Expand CLI commands, options and daemon semantics, including actions and components. [ ] Verify broader logging, diagnostics, statistics and tracing behavior. [ ] Add full bag recording/storage/replay behavior, including SQLite3, compressed writing, metadata and QoS overrides; run `rosbag2_tests`. [ ] Verify security configuration and fail-closed behavior using standard implementations and upstream security fixtures. |
| **Build and dependencies** | [Blood package](package.blood) and [workspace](workspace.blood) build bros. The [ament index reader](ament_index/) and CLI matched [selected stock package and interface queries](#installed-package-discovery) against an existing stock installation. | [ ] Verify ament-compatible build and installation, manifests, dependency and overlay semantics, environment hooks, export metadata, plugin discovery/loading, and tooling used by downstream packages. [ ] Validate `ros_core` and `ros_base` as installable replacements in a fresh environment. [ ] Account for every native/vendor dependency and inspect installed artifacts and dynamic linkage before claiming a stock-free runtime. |
| **Perception and simulation** | Blood tests cover [scan projection through timed TF](laser_geometry/transform_laser_scan_to_point_cloud_tests.blood) and [Burger telemetry](sim/telemetry_tests.blood), including scan/cloud correspondence. The simplified Blood simulator [accepted stock stamped drive commands and supplied odometry to a concurrent stock observer](#concurrent-observers-and-action-clients). This exercises a headless workload, with no Gazebo bridge or simulator replacement established. | [ ] Compare against the pinned Gazebo workload under the [TurtleBot3 milestones](#turtlebot3-simulation-first). [ ] Verify image, camera metadata, point clouds and transport plugins when required by that workload; compare laser projection against stock. [ ] Account for simulator, asset, bridge and control dependencies separately. |
| **Upstream validation** | Blood tests and fixtures, plus the named stock-peer probes above. The [benchmarks](BENCHMARKS.md) measure specific workloads. | [ ] Keep stock demos, examples and test packages as external oracles. Record exact upstream tests, outcomes, stock peer versions and remaining native dependencies for each package. Preserve fixture package test semantics. |
| **Desktop** | Source scope recorded. RViz is paused. | [ ] Track desktop packages separately from the headless gate. |

## TurtleBot3 simulation first

The external reference is the Lyrical `turtlebot3_gazebo` release `2.3.7-3` at [`2a051e93357d0d7e3d07aabf2e51f70425cb51ed`](https://github.com/ros2-gbp/turtlebot3_simulations-release/tree/2a051e93357d0d7e3d07aabf2e51f70425cb51ed). Its [world launch](https://github.com/ros2-gbp/turtlebot3_simulations-release/blob/2a051e93357d0d7e3d07aabf2e51f70425cb51ed/launch/turtlebot3_world.launch.py) starts Gazebo and robot-state publishing. Its [Burger bridge configuration](https://github.com/ros2-gbp/turtlebot3_simulations-release/blob/2a051e93357d0d7e3d07aabf2e51f70425cb51ed/params/turtlebot3_burger_bridge.yaml) defines these exact default topic types (names are relative in the configuration):

| Topic | Lyrical Burger interface | Gap at baseline `0983d8d` |
| --- | --- | --- |
| `/cmd_vel` | `geometry_msgs/msg/TwistStamped`, ROS → Gazebo | Current `Twist` demo uses a different type. Generate `TwistStamped` and verify stamped command delivery and stopping. |
| `/scan` | `sensor_msgs/msg/LaserScan`, Gazebo → ROS | Codec fixture exists. Verify repeated, correctly timestamped scans and QoS with concurrent endpoints. |
| `/odom` | `nav_msgs/msg/Odometry`, Gazebo → ROS | Generate nested poses, twists and covariances; verify pose changes and frame IDs. |
| `/imu` | `sensor_msgs/msg/Imu`, Gazebo → ROS | Generate the schema and validate timing, frame ID and values against stock. |
| `/joint_states` | `sensor_msgs/msg/JointState`, Gazebo → ROS | Generate sequences and consume them in robot-state publishing. |
| `/clock` | `rosgraph_msgs/msg/Clock`, Gazebo → ROS | Connect `use_sim_time` to received time; test pause/resume/reset and timers. |
| `/tf`, `/tf_static` | `tf2_msgs/msg/TFMessage`; dynamic transforms from the bridge and robot-state publisher, static transforms from robot-state publisher | Local buffer only. Establish the complete time-consistent frame chain and static transform delivery to late joiners. |

1. [ ] **Stock reference run.** Pin the world, model, bridge, launch dependencies and Gazebo build. Run a headless Burger in an isolated domain with no physical robot; record graph, types, negotiated QoS, TF tree, a sensor bag, and a deterministic drive/stop trace. The base image alone cannot run it.
2. [ ] **Blood participant with stock simulation peer.** Observe clock, scan, odometry, joint state, IMU and TF concurrently; send `TwistStamped`; observe motion and stop in odometry. Verify live stock graph introspection, peer restart, clock resets and `/tf_static` late join. This is an interoperability milestone.
3. [ ] **Replace the ROS side of the workload.** Run the same scenario with Blood providing ROS middleware, interfaces, launch/configuration, robot state, graph inspection and record/replay. Inventory any stock ROS components still in the process tree. With Gazebo retained as an external physics engine, remove stock `ros_gz` from the replacement run by providing the necessary bridge/spawn behavior and verify the same workload again. Keep this result separate from a Gazebo engine rewrite.
4. [ ] **Navigation extension.** Then prove map loading or SLAM, localization, lifecycle bringup and `NavigateToPose` feedback/cancel/result on the same simulated robot. Treat camera, `ros2_control`, hardware drivers and other robot models as separate workload expansions. The pinned Burger SDF uses Gazebo DiffDrive and JointStatePublisher systems; the initial bridge path does not require a `gz_ros2_control` controller.

Selected released dependencies outside the base image, from the [pinned Lyrical rosdistro catalog](https://github.com/ros/rosdistro/blob/5e06226d74e10bf194b0c6241b92be11b3879757/lyrical/distribution.yaml). Versions here are **release versions**. These are application-scope leads, not a resolved transitive dependency lock or evidence of support.

| Release repository | Version | Packages and scope |
| --- | --- | --- |
| `turtlebot3_simulations` | `2.3.7-3` | `turtlebot3_gazebo` (first scenario), `turtlebot3_fake_node` (separate lightweight peer), `turtlebot3_simulations` (metapackage). |
| `turtlebot3` | `2.4.1-1` | `turtlebot3`, `turtlebot3_bringup`, `turtlebot3_cartographer`, `turtlebot3_description`, `turtlebot3_example`, `turtlebot3_navigation2`, `turtlebot3_node`, `turtlebot3_teleop`. Broader robot stack; the pinned sim release includes its own Burger SDF and URDF. |
| `turtlebot3_msgs` | `2.4.0-3` | `turtlebot3_msgs`, for workloads that use robot-specific interfaces. |
| `ros_gz` | `3.0.12-1` | `ros_gz`, `ros_gz_bridge`, `ros_gz_image`, `ros_gz_interfaces`, `ros_gz_sim`, `ros_gz_sim_demos`. Spawn and bridge are initial stock peers; the pinned spawn launch starts the image bridge for non-Burger models. |
| Gazebo vendors | See packages | `gz_sim_vendor` `0.4.8-1`, `gz_plugin_vendor` `0.3.1-3`, `gz_transport_vendor` `0.3.7-1`. `gz_math_vendor` is also in the source ledger. |
| `navigation2` | `1.5.4-1` | Later navigation scope: `nav2_bringup`, `nav2_msgs`, `nav2_amcl`, `nav2_map_server`, `nav2_lifecycle_manager`, `nav2_bt_navigator`, `nav2_planner`, `nav2_controller`, `nav2_costmap_2d`, plus their dependency closure. |
| SLAM alternatives | See packages | `slam_toolbox` `2.10.0-2`; `cartographer_ros` `2.0.9003-3` for TurtleBot3's Cartographer launch path. |
| Control and model extensions | See packages | `ros2_control` `6.15.0-1`, `ros2_controllers` `6.11.1-1`, `gz_ros2_control` `3.0.9-1`, `xacro` `2.2.0-1`. |

## Source ledger

Each row gives the GitHub repository (also the manifest path), exact checkout SHA, gate, and every observed package with its source `package.xml` version. A version applies to the entire comma-separated group before it. All selectors are `lyrical` except `eProsima/Fast-CDR` (`2.3.x`), `eProsima/Fast-DDS` (`3.6.x`), `eProsima/foonathan_memory_vendor` (`master`), `eclipse-cyclonedds/cyclonedds` (`releases/11.0.x`), `eclipse-iceoryx/iceoryx` (`release_2.0`), and `ros2-rust/rosidl_rust` (`main`). `iceoryx_integrationtest` and `polled_camera` have `COLCON_IGNORE`; their manifests are counted as observed, not normally built. Vendor rows describe the ROS-facing package contracts, not a commitment to port every bundled dependency.

| Repository | Exact revision | Gate | Packages (source version) |
| --- | --- | --- | --- |
| `ament/ament_cmake` | `d6c6a0cfc1bf0f72b5cde7e85bf3f7506b48c0f7` | Build | ament_cmake, ament_cmake_auto, ament_cmake_core, ament_cmake_export_definitions, ament_cmake_export_dependencies, ament_cmake_export_include_directories, ament_cmake_export_libraries, ament_cmake_export_link_flags, ament_cmake_export_targets, ament_cmake_gen_version_h, ament_cmake_gmock, ament_cmake_google_benchmark, ament_cmake_gtest, ament_cmake_include_directories, ament_cmake_libraries, ament_cmake_pytest, ament_cmake_python, ament_cmake_python_test, ament_cmake_target_dependencies, ament_cmake_test, ament_cmake_vendor_package, ament_cmake_version (`2.8.10`) |
| `ament/ament_index` | `fec7e400bb2a50f32e1683482bf93da0b480839d` | Build | ament_index_cpp, ament_index_python (`1.13.3`) |
| `ament/ament_lint` | `efe741dce0cd8a36c1f6a08e35324571555961c3` | Build, validation | ament_clang_format, ament_clang_tidy, ament_cmake_clang_format, ament_cmake_clang_tidy, ament_cmake_copyright, ament_cmake_cppcheck, ament_cmake_cpplint, ament_cmake_flake8, ament_cmake_lint_cmake, ament_cmake_mypy, ament_cmake_pclint, ament_cmake_pep257, ament_cmake_pycodestyle, ament_cmake_pyflakes, ament_cmake_uncrustify, ament_cmake_xmllint, ament_copyright, ament_cppcheck, ament_cpplint, ament_flake8, ament_lint, ament_lint_auto, ament_lint_cmake, ament_lint_common, ament_mypy, ament_pclint, ament_pep257, ament_pycodestyle, ament_pyflakes, ament_uncrustify, ament_xmllint (`0.20.7`) |
| `ament/ament_package` | `98089783110f7606a90e8ef9786719c3d0cd32f9` | Build | ament_package (`0.18.3`) |
| `ament/google_benchmark_vendor` | `9c4200c9f567bbfb9c24c563236df48b16e8c6c3` | Build, validation | google_benchmark_vendor (`0.7.0`) |
| `ament/googletest` | `359b3f059a7545e66360f4fac7a60309f91662ab` | Build, validation | gmock_vendor, gtest_vendor (`1.16.1`) |
| `ament/uncrustify_vendor` | `a2a8e43c8bdd70f1005443f89f2e2c531cb493ab` | Build | uncrustify_vendor (`3.2.0`) |
| `eProsima/Fast-CDR` | `cbf279d32303353c001267ca19b50a52aedf59a2` | Interfaces, middleware | fastcdr (`2.3.8`) |
| `eProsima/Fast-DDS` | `37817b18baee7c8ceb24ebd588f1d0b2384fd558` | Middleware | fastdds (`3.6.3`) |
| `eProsima/foonathan_memory_vendor` | `347cb67581e51273a612780eb256a3c134c10bae` | Build, middleware | foonathan_memory_vendor (`1.4.1`) |
| `eclipse-cyclonedds/cyclonedds` | `c6fbafb7d45fb3c32f65b8f1f858df1c980dfaaf` | Middleware | cyclonedds (`11.0.1`) |
| `eclipse-iceoryx/iceoryx` | `35311bfe5338392d65b18f148de70b803f6fc48e` | Middleware, validation | iceoryx_binding_c, iceoryx_hoofs, iceoryx_integrationtest, iceoryx_introspection, iceoryx_posh (`2.0.8`) |
| `gazebo-release/gz_cmake_vendor` | `08d0cdfce3a1344101b098f17bbfbb9d9e9c6fb8` | Build, simulation | gz_cmake_vendor (`0.4.6`) |
| `gazebo-release/gz_math_vendor` | `2e37193cf782e5b391303b9a80342d91e71e08c0` | Build, simulation | gz_math_vendor (`0.4.5`) |
| `gazebo-release/gz_utils_vendor` | `9e6f3f4baa0ba9421f69b9326d5061fa5e489dec` | Build, simulation | gz_utils_vendor (`0.4.1`) |
| `osrf/osrf_testing_tools_cpp` | `ac950c8253b97acc463c8b697c0d49c2fcf05f99` | Validation | osrf_testing_tools_cpp, test_osrf_testing_tools_cpp (`2.3.2`) |
| `ros-perception/image_common` | `eefd790fa338f1f510b16502eac71347a41b524b` | Perception | camera_calibration_parsers, camera_info_manager, camera_info_manager_py, image_common, image_transport, image_transport_py (`6.4.11`); polled_camera (`1.11.13`) |
| `ros-perception/laser_geometry` | `968219ea2e65995fc5594e94d3aa1ce262936d5f` | Perception | laser_geometry (`2.11.3`) |
| `ros-perception/point_cloud_transport` | `98e3bb6948f5932295657d8f31e8b2ca1f9afa07` | Perception | point_cloud_transport, point_cloud_transport_py (`5.4.4`) |
| `ros-planning/navigation_msgs` | `b6df4fdf0f0ab27824f09d89e4bba563403206e4` | Interfaces | map_msgs (`2.6.1`) |
| `ros-tooling/keyboard_handler` | `be1fcdd8b86320847af10533afce210d5f7e2cba` | Tools | keyboard_handler (`0.5.2`) |
| `ros-tooling/libstatistics_collector` | `7ce1d52494c52ba20fc38ad4f72d006d40346135` | Tools | libstatistics_collector (`2.1.2`) |
| `ros-visualization/interactive_markers` | `2faa7662a27428776557de0246398042cf48478e` | Desktop | interactive_markers (`2.8.4`) |
| `ros-visualization/python_qt_binding` | `a5bb28ed4a0055c452d576486a7f6ba3a320ec84` | Desktop | python_qt_binding (`2.5.5`) |
| `ros-visualization/qt_gui_core` | `d6a293fa57e0951b0a3986213c3f40efc46b3e19` | Desktop | qt_dotgraph, qt_gui, qt_gui_app, qt_gui_core, qt_gui_cpp, qt_gui_py_common (`2.11.3`) |
| `ros-visualization/rqt` | `31987f702c6de9153929600ec818800c34acca64` | Desktop | rqt, rqt_gui, rqt_gui_cpp, rqt_gui_py, rqt_py_common (`1.10.7`) |
| `ros-visualization/rqt_action` | `dc7f8f1ca5a48d288ed270efbd914dbe302a2262` | Desktop | rqt_action (`2.5.0`) |
| `ros-visualization/rqt_bag` | `2730c6173647c205fed94dd0147179e3bf694720` | Desktop | rqt_bag, rqt_bag_plugins (`2.2.8`) |
| `ros-visualization/rqt_console` | `0a2c932e341d653115a3163383d211b8092a5b30` | Desktop | rqt_console (`2.4.4`) |
| `ros-visualization/rqt_graph` | `c4967846be7965a2b2b3bd4f1ab37c65d0feaa08` | Desktop | rqt_graph (`1.8.5`) |
| `ros-visualization/rqt_msg` | `c6ea9f1dc47468dc931b70269ede63514ca496b2` | Desktop | rqt_msg (`1.7.4`) |
| `ros-visualization/rqt_plot` | `2492c25114c83deb5a7fda47b7a210cb8fab465b` | Desktop | rqt_plot (`1.7.6`) |
| `ros-visualization/rqt_publisher` | `4e8e454577af163b2798d095ee294b493b19b0f0` | Desktop | rqt_publisher (`1.10.4`) |
| `ros-visualization/rqt_py_console` | `24cd83b84d41bef65c50e26cbf43abf6ccb2bcbf` | Desktop | rqt_py_console (`1.5.3`) |
| `ros-visualization/rqt_reconfigure` | `991037fd78d5d9086e80f55e9f0babfe71e90199` | Desktop | rqt_reconfigure (`1.8.6`) |
| `ros-visualization/rqt_service_caller` | `9befa336dadc778c69376c869da70251ef7477d8` | Desktop | rqt_service_caller (`1.5.4`) |
| `ros-visualization/rqt_shell` | `e301132a8f46d6fb32e13cbeb18373a94fc8c86d` | Desktop | rqt_shell (`1.4.2`) |
| `ros-visualization/rqt_srv` | `c0f224f783c78776e4f21b18a32f39e0ac10517a` | Desktop | rqt_srv (`1.4.1`) |
| `ros-visualization/rqt_topic` | `a75d2560b9d92735e9d67074ac8428ef1a241e99` | Desktop | rqt_topic (`2.1.2`) |
| `ros-visualization/tango_icons_vendor` | `946c3b732f24c9ca2254d66721f9605b4fa70bf1` | Desktop | tango_icons_vendor (`0.5.1`) |
| `ros/class_loader` | `a4203a9da6eb21407e07c96582a173caed224f77` | Build | class_loader (`2.9.5`) |
| `ros/kdl_parser` | `92cbd6e5d6b2d41dc360e102bc71b00a0f20e3f2` | TF and model | kdl_parser (`3.0.1`) |
| `ros/pluginlib` | `07c29a6300298d6df273f4982023cf65877f3815` | Build, tools | pluginlib, ros2plugin (`5.8.6`) |
| `ros/resource_retriever` | `6f3e24126f703ef510d9e48725dea88825cdd2bb` | Build | resource_retriever (`3.9.4`) |
| `ros/robot_state_publisher` | `e069e9cfed8d0f7fb1b5b813e1e42ec6a3a62e93` | TF and model | robot_state_publisher (`3.5.6`) |
| `ros/ros_environment` | `4deb7a5f56274e7069b15491e5b8cc34c0a2c0e6` | Build | ros_environment (`4.5.1`) |
| `ros/ros_tutorials` | `4cd7737cd6c3f7c333ba5ff7493136f8bd35964e` | Desktop, validation | turtlesim, turtlesim_msgs (`1.10.10`) |
| `ros/urdfdom` | `6d8d623326a503bd22558b9f4080d4a7c69abedb` | TF and model | urdfdom (`6.0.0`) |
| `ros/urdfdom_headers` | `9152266da22072e56ace2256509ef4c34917e7ee` | TF and model | urdfdom_headers (`3.0.0`) |
| `ros2-rust/rosidl_rust` | `b30adc744095312ca91c364bf27ebee7ef0865fe` | Interfaces | rosidl_generator_rs (`0.5.0`) |
| `ros2/ament_cmake_ros` | `c8fac25b5d47888f21aa3ea6f81367862756c942` | Build, validation | ament_cmake_ros, ament_cmake_ros_core, domain_coordinator, rmw_test_fixture, rmw_test_fixture_implementation (`0.15.8`) |
| `ros2/common_interfaces` | `66418c983fea1d610b3d97837365a9638309ced1` | Interfaces | common_interfaces, diagnostic_msgs, geometry_msgs, nav_msgs, sensor_msgs, sensor_msgs_py, shape_msgs, std_msgs, std_srvs, stereo_msgs, trajectory_msgs, visualization_msgs (`5.9.5`) |
| `ros2/console_bridge_vendor` | `1a1650a2cdc1e386d496aff42bb3aca537075763` | Build | console_bridge_vendor (`1.9.1`) |
| `ros2/demos` | `21b0c12faf892facf31985512482ff1620490074` | Validation | action_tutorials_cpp, action_tutorials_py, composition, demo_nodes_cpp, demo_nodes_cpp_native, demo_nodes_py, dummy_map_server, dummy_robot_bringup, dummy_sensors, image_tools, intra_process_demo, lifecycle, lifecycle_py, logging_demo, pendulum_control, pendulum_msgs, quality_of_service_demo_cpp, quality_of_service_demo_py, topic_monitor, topic_statistics_demo (`0.37.11`) |
| `ros2/eigen3_cmake_module` | `72e9fbb13a0d20b9452eff079a0701042ecd5915` | Build | eigen3_cmake_module (`0.5.1`) |
| `ros2/example_interfaces` | `e4f46c5762e433a72b2496bb23b0375ecfc06d1e` | Interfaces, validation | example_interfaces (`0.14.1`) |
| `ros2/examples` | `cc721964a79192e46db0111c0ba9f6a831fc9395` | Validation | launch_testing_examples, examples_rclcpp_minimal_action_client, examples_rclcpp_minimal_action_server, examples_rclcpp_minimal_composition, examples_rclcpp_cbg_executor, examples_rclcpp_multithreaded_executor, examples_rclcpp_async_client, examples_rclcpp_minimal_client, examples_rclcpp_minimal_service, examples_rclcpp_minimal_timer, examples_rclcpp_minimal_publisher, examples_rclcpp_minimal_subscriber, examples_rclcpp_wait_set, examples_rclpy_minimal_action_client, examples_rclpy_minimal_action_server, examples_rclpy_executors, examples_rclpy_guard_conditions, examples_rclpy_minimal_client, examples_rclpy_minimal_service, examples_rclpy_minimal_publisher, examples_rclpy_minimal_subscriber, examples_rclpy_pointcloud_publisher (`0.21.6`) |
| `ros2/geometry2` | `736d6bc0341e660b8230c0f58c3276dc733196f8` | TF and model, validation | examples_tf2_py, geometry2, test_tf2, tf2, tf2_bullet, tf2_eigen, tf2_eigen_kdl, tf2_geometry_msgs, tf2_kdl, tf2_msgs, tf2_py, tf2_ros, tf2_ros_py, tf2_sensor_msgs, tf2_tools (`0.45.13`) |
| `ros2/launch` | `025d57861a6eca8488513571be18363c3fc86b89` | Tools, validation | launch, launch_pytest, launch_testing, launch_testing_ament_cmake, launch_xml, launch_yaml, test_launch_testing (`3.9.10`) |
| `ros2/launch_ros` | `49817761a9770ee66aec576350f36267be41bd73` | Tools, validation | launch_ros, launch_testing_ros, ros2launch, test_launch_ros (`0.29.11`) |
| `ros2/libyaml_vendor` | `78a2eb793c0aefb399f0fc7e9882524868b117c1` | Build | libyaml_vendor (`1.8.1`) |
| `ros2/message_filters` | `5c279727659554c4754b872654a5a080427d4c57` | TF and model, perception | message_filters (`7.4.5`) |
| `ros2/mimick_vendor` | `a1d9ddd67a5973470646744f122d74c108bb3352` | Validation | mimick_vendor (`0.9.0`) |
| `ros2/performance_test_fixture` | `9d8bd9ebafcba8bbea9a2fc1d36aeafabe83728b` | Validation | performance_test_fixture (`0.4.1`) |
| `ros2/rcl` | `ca4e21909c8898e73d529dad04145e7736ffbe90` | Client | rcl, rcl_action, rcl_lifecycle, rcl_yaml_param_parser (`10.4.7`) |
| `ros2/rcl_interfaces` | `ae61bdf42cf25ad5a4cfc0093345212778e5555a` | Interfaces, validation | action_msgs, builtin_interfaces, composition_interfaces, lifecycle_msgs, rcl_interfaces, rosgraph_msgs, service_msgs, statistics_msgs, test_msgs, type_description_interfaces (`2.4.5`) |
| `ros2/rcl_logging` | `904c0971bd0b3581094af853b76b56304915248e` | Tools | rcl_logging_implementation, rcl_logging_interface, rcl_logging_noop, rcl_logging_spdlog (`3.4.1`) |
| `ros2/rclcpp` | `53681ba39c7c0bd2f889108bad85793c0ab39828` | Client | rclcpp, rclcpp_action, rclcpp_components, rclcpp_lifecycle (`32.0.8`) |
| `ros2/rclpy` | `2c0ed3e5c18b284dfe132e23261127e6e6d2cc55` | Client | rclpy (`10.0.13`) |
| `ros2/rcpputils` | `b8775ec03b9412789b34358c738b0e87c53e1b31` | Client, build | rcpputils (`2.14.5`) |
| `ros2/rcutils` | `27d880b35ef8ab6696678a6fd96ed5cb539f846a` | Client, build | rcutils (`7.1.5`) |
| `ros2/realtime_support` | `6f0295dd3ca60295d5d07b2f7a72e6f77d505127` | Client, validation | rttest, tlsf_cpp (`0.20.1`) |
| `ros2/resource_retriever_service` | `17bd37f48cc094a60a2872f7fab85a80c052d965` | Interfaces, tools | resource_retriever_interfaces, resource_retriever_service, resource_retriever_service_plugin (`0.0.3`) |
| `ros2/rmw` | `a63c727665d92ff560ef30965a5f49b004067d4d` | Middleware | rmw, rmw_implementation_cmake, rmw_security_common (`7.10.3`) |
| `ros2/rmw_connextdds` | `2a4b4516c26182eadc93159f44d4b816b521b6f0` | Middleware | rmw_connextdds, rmw_connextdds_common, rmw_connextddsmicro, rti_connext_dds_cmake_module (`1.2.9`) |
| `ros2/rmw_cyclonedds` | `ab880060d1c038f14f39a24a30ce2587cafe6a21` | Middleware | rmw_cyclonedds_cpp (`4.1.7`) |
| `ros2/rmw_dds_common` | `2f00e6e9208e925d61330ea92f857b2e67d595ab` | Middleware, interfaces | rmw_dds_common (`6.0.0`) |
| `ros2/rmw_fastrtps` | `0fd9a10647c55d457cf9f0a4c1098914227da8aa` | Middleware | rmw_fastrtps_cpp, rmw_fastrtps_dynamic_cpp, rmw_fastrtps_shared_cpp (`9.4.13`) |
| `ros2/rmw_implementation` | `cb0e039df3217bea0d4b63855738d2df61d3470e` | Middleware, validation | rmw_implementation, test_rmw_implementation (`3.1.8`) |
| `ros2/rmw_zenoh` | `d42e2ad2d603df3bf01a18feb2bf70c8ecde457c` | Middleware, validation | rmw_zenoh_cpp, test_rmw_zenoh_cpp, zenoh_cpp_vendor, zenoh_security_tools (`0.10.10`) |
| `ros2/ros2_tracing` | `15ed6cce9d02d2aca4cac0bdf134c4e1e30cc54f` | Tools, validation | lttngpy, ros2trace, test_ros2trace, test_tracetools, test_tracetools_launch, tracetools, tracetools_launch, tracetools_read, tracetools_test, tracetools_trace (`8.10.3`) |
| `ros2/ros2cli` | `160571149b6f1d9be24015edfa2edbfbc09eed26` | Tools, validation | ros2action, ros2cli, ros2cli_test_interfaces, ros2component, ros2doctor, ros2interface, ros2lifecycle, ros2lifecycle_test_fixtures, ros2multicast, ros2node, ros2param, ros2pkg, ros2run, ros2service, ros2topic (`0.40.12`) |
| `ros2/ros2cli_common_extensions` | `4625537997005f6b59d90dd9e10d5dc1b11bb46c` | Tools | ros2cli_common_extensions (`0.5.2`) |
| `ros2/ros_testing` | `5364b5e9a9537e5aee4254857bf1f5c522715c1a` | Validation | ros2test, ros_testing (`0.9.1`) |
| `ros2/rosbag2` | `4123de438e898d6ceb18af17b21d69f517164c67` | Tools, validation | lz4_cmake_module, mcap_vendor, ros2bag, rosbag2, rosbag2_compression, rosbag2_compression_zstd, rosbag2_cpp, rosbag2_examples_cpp, rosbag2_examples_py, rosbag2_interfaces, rosbag2_performance_benchmarking, rosbag2_performance_benchmarking_msgs, rosbag2_py, rosbag2_storage, rosbag2_storage_default_plugins, rosbag2_storage_mcap, rosbag2_storage_sqlite3, rosbag2_test_common, rosbag2_test_msgdefs, rosbag2_tests, rosbag2_transport, zstd_cmake_module (`0.33.6`) |
| `ros2/rosidl` | `b772d53682cb4abf815d42b0f55932907e5c9237` | Interfaces, validation | rosidl_adapter, rosidl_buffer, rosidl_buffer_backend, rosidl_buffer_backend_registry, rosidl_buffer_py, rosidl_cli, rosidl_cmake, rosidl_generator_c, rosidl_generator_cpp, rosidl_generator_tests, rosidl_generator_type_description, rosidl_parser, rosidl_pycommon, rosidl_runtime_c, rosidl_runtime_cpp, rosidl_typesupport_interface, rosidl_typesupport_introspection_c, rosidl_typesupport_introspection_cpp, rosidl_typesupport_introspection_tests (`5.2.4`) |
| `ros2/rosidl_core` | `2e34a7cb22db268e2bfac06eb8b47615818051ad` | Interfaces | rosidl_core_generators, rosidl_core_runtime (`0.4.3`) |
| `ros2/rosidl_dds` | `772632eb729ab48f368a0862659224be80caf56b` | Interfaces | rosidl_generator_dds_idl (`0.13.0`) |
| `ros2/rosidl_defaults` | `1c730458cbee50e2941f67e441e0fd5a3d3c7e6b` | Interfaces | rosidl_default_generators, rosidl_default_runtime (`1.8.1`) |
| `ros2/rosidl_dynamic_typesupport` | `f9ee0542b725244ba5633cb3c03d2f9cc0da0064` | Interfaces | rosidl_dynamic_typesupport (`0.4.1`) |
| `ros2/rosidl_dynamic_typesupport_fastrtps` | `de01f56ccbf80851b5460a3ca169b4ca71c58b48` | Interfaces, middleware | rosidl_dynamic_typesupport_fastrtps (`0.5.1`) |
| `ros2/rosidl_python` | `21abb07d52e517582a59ea9c07e2d02b95e928a6` | Interfaces | rosidl_generator_py (`0.27.3`) |
| `ros2/rosidl_runtime_py` | `3823290fbe98ba3fdbb7b18706df6184e18b6b5d` | Interfaces | rosidl_runtime_py (`0.15.3`) |
| `ros2/rosidl_typesupport` | `bcc21a8ad1394b0639d2a16d149d2be97e22c713` | Interfaces, validation | rosidl_typesupport_c, rosidl_typesupport_cpp, rosidl_typesupport_tests (`3.4.2`) |
| `ros2/rosidl_typesupport_fastrtps` | `a1fc104e4169949d064f7be6d402cf8fe72d59d2` | Interfaces, middleware | rosidl_typesupport_fastrtps_c, rosidl_typesupport_fastrtps_cpp (`3.9.8`) |
| `ros2/rpyutils` | `89fa86f67feab583fb2955afdf40e2472b7ad7df` | Client, build | rpyutils (`0.7.3`) |
| `ros2/rviz` | `4644b8662a9b043b30b480f3260c45fbe08a1d42` | Desktop (paused) | rviz2, rviz_common, rviz_default_plugins, rviz_ogre_vendor, rviz_rendering, rviz_rendering_tests, rviz_visual_testing_framework (`15.3.3`) |
| `ros2/spdlog_vendor` | `233537fc15af24bc653fcbf7cad64e81a593cc36` | Build, tools | spdlog_vendor (`1.8.0`) |
| `ros2/sros2` | `2b6dc78ea941f1065fa05ff92d5a753276603aeb` | Tools | sros2, sros2_cmake (`0.16.6`) |
| `ros2/system_tests` | `c3a94a475f5ea085e683549c12d6684bb389562b` | Validation | test_cli, test_cli_remapping, test_communication, test_quality_of_service, test_rclcpp, test_rosidl_buffer, test_security (`0.25.4`) |
| `ros2/test_interface_files` | `a565a8927962e5bcbd5667b884a0f0652568c177` | Validation | test_interface_files (`0.14.1`) |
| `ros2/tlsf` | `8179f2cd2a5018aaf752ce11a0cfa50694b0370c` | Build, client | tlsf (`0.11.1`) |
| `ros2/unique_identifier_msgs` | `b4779af6b3d3c45e710802a0e7f86113da281ae8` | Interfaces | unique_identifier_msgs (`2.8.1`) |
| `ros2/urdf` | `44689976498b52798971850061f2e2c8d8b25661` | TF and model | urdf, urdf_parser_plugin (`2.13.2`) |
| `ros2/yaml_cpp_vendor` | `47d916a33edf04cae857abcc651b36f44a442bd4` | Build | yaml_cpp_vendor (`9.2.1`) |

## Stock image ledger

The indexed names below matched `/opt/ros/lyrical/share/ament_index/resource_index/packages`. Versions come from the installed `share/<package>/package.xml`; these are package versions rather than Ubuntu build revisions. The packages use the scope of their source-ledger rows. `ros_base` and `ros_core` are metapackages from [variants](https://github.com/ros2/variants); `ros_workspace` supplies packaged workspace setup. They belong to the build/install gate.

| Installed version | Indexed packages |
| --- | --- |
| `0.4.1` | rosidl_dynamic_typesupport |
| `0.4.3` | rosidl_core_generators, rosidl_core_runtime |
| `0.5.0` | rosidl_generator_rs |
| `0.5.1` | eigen3_cmake_module, rosidl_dynamic_typesupport_fastrtps |
| `0.5.2` | keyboard_handler, ros2cli_common_extensions |
| `0.7.3` | rpyutils |
| `0.13.0` | ros_base, ros_core |
| `0.15.3` | rosidl_runtime_py |
| `0.15.8` | ament_cmake_ros, ament_cmake_ros_core, rmw_test_fixture, rmw_test_fixture_implementation |
| `0.16.6` | sros2, sros2_cmake |
| `0.18.3` | ament_package |
| `0.20.7` | ament_cmake_copyright, ament_cmake_cppcheck, ament_cmake_cpplint, ament_cmake_flake8, ament_cmake_lint_cmake, ament_cmake_mypy, ament_cmake_pep257, ament_cmake_uncrustify, ament_cmake_xmllint, ament_copyright, ament_cppcheck, ament_cpplint, ament_flake8, ament_lint, ament_lint_auto, ament_lint_cmake, ament_lint_common, ament_mypy, ament_pep257, ament_uncrustify, ament_xmllint |
| `0.27.3` | rosidl_generator_py |
| `0.29.11` | launch_ros, launch_testing_ros, ros2launch |
| `0.33.5` | lz4_cmake_module, mcap_vendor, ros2bag, rosbag2, rosbag2_compression, rosbag2_compression_zstd, rosbag2_cpp, rosbag2_interfaces, rosbag2_py, rosbag2_storage, rosbag2_storage_default_plugins, rosbag2_storage_mcap, rosbag2_storage_sqlite3, rosbag2_transport, zstd_cmake_module |
| `0.40.11` | ros2action, ros2cli, ros2component, ros2doctor, ros2interface, ros2lifecycle, ros2multicast, ros2node, ros2param, ros2pkg, ros2run, ros2service, ros2topic |
| `0.45.12` | geometry2, tf2, tf2_bullet, tf2_eigen, tf2_eigen_kdl, tf2_geometry_msgs, tf2_kdl, tf2_msgs, tf2_py, tf2_ros, tf2_ros_py, tf2_sensor_msgs, tf2_tools |
| `1.0.3` | ros_workspace |
| `1.8.0` | spdlog_vendor |
| `1.8.1` | libyaml_vendor, rosidl_default_generators, rosidl_default_runtime |
| `1.9.1` | console_bridge_vendor |
| `1.13.3` | ament_index_cpp, ament_index_python |
| `2.1.2` | libstatistics_collector |
| `2.4.5` | action_msgs, builtin_interfaces, composition_interfaces, lifecycle_msgs, rcl_interfaces, rosgraph_msgs, service_msgs, statistics_msgs, type_description_interfaces |
| `2.8.1` | unique_identifier_msgs |
| `2.8.10` | ament_cmake, ament_cmake_auto, ament_cmake_core, ament_cmake_export_definitions, ament_cmake_export_dependencies, ament_cmake_export_include_directories, ament_cmake_export_libraries, ament_cmake_export_link_flags, ament_cmake_export_targets, ament_cmake_gen_version_h, ament_cmake_gmock, ament_cmake_gtest, ament_cmake_include_directories, ament_cmake_libraries, ament_cmake_pytest, ament_cmake_python, ament_cmake_target_dependencies, ament_cmake_test, ament_cmake_version |
| `2.9.5` | class_loader |
| `2.13.2` | urdf, urdf_parser_plugin |
| `2.14.5` | rcpputils |
| `3.0.1` | kdl_parser |
| `3.1.8` | rmw_implementation |
| `3.2.0` | uncrustify_vendor |
| `3.4.1` | rcl_logging_implementation, rcl_logging_interface, rcl_logging_spdlog |
| `3.4.2` | rosidl_typesupport_c, rosidl_typesupport_cpp |
| `3.5.6` | robot_state_publisher |
| `3.9.8` | rosidl_typesupport_fastrtps_c, rosidl_typesupport_fastrtps_cpp |
| `3.9.10` | launch, launch_testing, launch_testing_ament_cmake, launch_xml, launch_yaml |
| `4.5.1` | ros_environment |
| `5.2.3` | rosidl_adapter, rosidl_buffer, rosidl_buffer_backend, rosidl_buffer_backend_registry, rosidl_buffer_py, rosidl_cli, rosidl_cmake, rosidl_generator_c, rosidl_generator_cpp, rosidl_generator_type_description, rosidl_parser, rosidl_pycommon, rosidl_runtime_c, rosidl_runtime_cpp, rosidl_typesupport_interface, rosidl_typesupport_introspection_c, rosidl_typesupport_introspection_cpp |
| `5.8.6` | pluginlib, ros2plugin |
| `5.9.4` | common_interfaces, diagnostic_msgs, geometry_msgs, nav_msgs, sensor_msgs, sensor_msgs_py, shape_msgs, std_msgs, std_srvs, stereo_msgs, trajectory_msgs, visualization_msgs |
| `6.0.0` | rmw_dds_common |
| `7.1.5` | rcutils |
| `7.4.4` | message_filters |
| `7.10.3` | rmw, rmw_implementation_cmake, rmw_security_common |
| `8.10.3` | tracetools |
| `9.2.1` | yaml_cpp_vendor |
| `9.4.12` | rmw_fastrtps_cpp, rmw_fastrtps_shared_cpp |
| `10.0.12` | rclpy |
| `10.4.6` | rcl, rcl_action, rcl_lifecycle, rcl_yaml_param_parser |
| `32.0.7` | rclcpp, rclcpp_action, rclcpp_components, rclcpp_lifecycle |

Installed `ros-lyrical-*` Debian packages absent from the ament package index:

| Debian package | Exact installed version | Scope |
| --- | --- | --- |
| `ros-lyrical-fastcdr` | `2.3.8-1resolute.20261210.181654` | Interfaces, middleware |
| `ros-lyrical-fastdds` | `3.6.3-2resolute.20261215.211722` | Middleware |
| `ros-lyrical-foonathan-memory-vendor` | `1.4.1-1resolute.20261210.181721` | Build, middleware |
| `ros-lyrical-urdfdom` | `6.0.0-3resolute.20261211.031236` | TF and model |
| `ros-lyrical-urdfdom-headers` | `3.0.0-3resolute.20261210.182524` | TF and model |

There are 199 installed `ros-lyrical-*` Debian packages in total. Count `dpkg-query` entries only when their status is `ii`; package names known to dpkg with no installed version are not evidence of installation. Ubuntu system packages outside the ROS prefix are outside this package inventory and must be included in any later native dependency audit.
