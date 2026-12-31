# bros

Goal: reimplement the ROS 2 stack entirely in idiomatic Blood, preserving
ROS APIs and behavior. Use Blood services and layers for dependency injection.
Keep stock ROS outside the implementation as a compatibility test peer.
The first compatibility target is Linux x86-64 and
[ROS 2 Lyrical Luth](https://docs.ros.org/en/rolling/Releases.html) (supported
through May 2031). This is a proposed baseline, not a support claim.

## Definition of done

The release target is the ROS 2 stack below. Verify interoperability with
stock peers, preserve API behavior, and track package coverage and remaining
dependencies. See the [Lyrical package inventory and replacement gates](ROS2_COVERAGE.md).
The [RViz project](RVIZ.md) is paused and optional.

## What works

Run `blood test --engine native` with Blood 0.0.28. Blood nodes can exchange
typed messages including `std_msgs/msg/String` and `geometry_msgs/msg/Twist`
offline using `Transport.Memory`. Nodes support exact topic remapping and
local parameter declarations, reads and updates. `--ros-args -p`
and `--param` can override declaration defaults for the remapped node.
Use `Context.init_with_files` with an injected `std.sys.Fs` to load
`--params-file` at initialization. YAML node selectors match the remapped
fully qualified name. Use `*` for one slash-delimited token (for example,
`/robot/*`) and `**` for zero or more (for example, `/**/driver`). Wildcards
must occupy a whole token. Quote mapping keys that start with `*`, such as
`'**'`, and quote string values.

Exact and wildcard selectors have equal precedence: matching groups apply in
order of first appearance across `--params-file` and `-p`, with the last
assignment within each group winning. Relative and absolute spellings form
separate groups. An unscoped `-p` assignment shares the `/**` group.

`Node.declare_parameters(namespace, declarations)` takes a sequence of
`parameters.Declaration` entries with a name, value and optional descriptor.
It returns the effective initial values in input order. Lyrical `rclcpp`
iterates its input map in key order; Blood uses the supplied sequence order.
Both leave earlier declarations in place on failure and skip later entries.
A nonempty namespace always adds a dot (`camera.` plus `rate` becomes
`camera..rate`); an empty namespace leaves names unchanged.
Pass `true` as the last argument to `Node.declare_parameter` or
`Node.declare_parameters` to ignore configured overrides during that call.
Those overrides remain available for later declarations.

`Node.get_parameter_overrides()` borrows the map of resolved initial overrides
by full parameter name, including names that have never been declared. As in
Lyrical's `NodeParametersInterface`, ignoring an override, updating a value,
or deleting a declaration leaves the override map unchanged.

`Node.has_parameter` checks for an existing declaration on that node.
`Node.undeclare_parameter` removes a writable, dynamically typed parameter.
It returns `NotDeclared` for an absent name, `ReadOnly` for a read-only
parameter, and `CannotUndeclareStatic` for a writable, statically typed
parameter. A later declaration still uses any configured override.
Like Lyrical `rclcpp`, direct undeclaration does not publish a parameter event.

`Node.list_parameters(prefixes, depth)` lists declared names in lexicographic
order and their unique immediate parent prefixes in first appearance order.
Depth `0` searches recursively; other depths are relative to each prefix.
`Node.get_parameters`, `Node.get_parameter_types`, and `Node.describe_parameters`
preserve input order and duplicate names. Those methods and
`Node.describe_parameter` return `NotDeclared` for an absent name. The
corresponding parameter services return an empty response sequence if any
requested name is absent.

`Node.get_parameters_by_prefix("camera")` returns a map of declared
descendants: `camera.lens.gain` appears under `lens.gain` with its full name
in the returned parameter. An empty prefix uses full names as keys and
includes all declarations. Lyrical `rclpy` uses the same method name;
`rclcpp::Node` calls its typed wrapper `get_parameters(prefix, map)`.
Like the C++ query, Blood requires a nonempty suffix, so `camera.` is not a
descendant of `camera`.

`Node.get_parameter_or(name, fallback)` returns a value, like the C++ value
overload. It uses the supplied fallback only when the name isn't declared and
never creates a declaration. Lyrical `rclpy` instead takes and returns a
`Parameter`, with an optional `NOT_SET` fallback. Deleted dynamic parameters
are absent from prefix results and use the fallback.

`Node.set_parameter` returns a `SetParametersResult`. Read-only updates,
static type mismatches, and `NOT_SET` on statically typed parameters return an
unsuccessful result. `Node.set_parameters` applies entries in order, including
repeated names, and continues after unsuccessful results. An empty or undeclared
name fails with `EmptyName` or `NotDeclared` and stops the call; earlier writes
stay applied. An empty batch returns an empty result list.
`Node.set_parameters_atomically` applies the whole batch or leaves it unchanged.

The local API supports strict declarations only. Unlike Lyrical `rclcpp`,
Blood cannot retain an uninitialized declaration: a `NOT_SET` declaration
fails, and setting a writable dynamic parameter to `NOT_SET` removes it.
Descriptors report the current type, `read_only`, and `dynamic_typing`;
the declaration API does not accept description text, constraints, or ranges.

`Node.get_name()`, `Node.get_namespace()`, and `Node.get_fully_qualified_name()`
report the node identity after remapping. `Node.resolve_topic_name(topic)`
returns the expanded, validated ROS topic name used by publishers and
subscriptions. `Node.resolve_service_name(name)` does the same for services.
Pass `true` as the second argument (`only_expand`) to skip remapping. Graph
counts always expand names without remapping.

With `--ros-args -r`, exact rules without a scheme apply to both topics and
services. A `rostopic://` or `rosservice://` prefix limits the rule to that
kind of endpoint, for example `rosservice://~/add:=~/sum`. The first eligible
rule wins, and a node prefix matches the node's name after renaming.
`Node.with_topic_remaps` and `Node.with_pattern_remaps` only remap topics.

`Node.with_pattern_remaps` is an opt-in Blood extension based on the
[ROS 2 static remapping design](https://design.ros2.org/articles/static_remapping.html).
It accepts exact rules and whole-token `*` and `**` captures, with `\1` through
`\9` on the replacement side. For example:

```blood
let node = bros.Node.with_pattern_remaps("camera", "/", ["/robot/*:=/sensors/\\1"])?
```

The first eligible rule wins. `Node.with_topic_remaps` and `--ros-args` reject
wildcards and backreferences, as stock Lyrical does.

The memory transport supports volatile queues, transient-local KeepLast replay and
reliability, durability, deadline and liveliness matching. Use `bros.Transport.TimedMemory()` with an injected
`std.sys.Clock` to expire queued and retained samples by publisher lifespan.
TimedMemory and the DDS topic transport layers provide `bros.DeadlineEvents`
for taking missed deadline status.
The clock-free `Memory()` layer ignores lifespan.
Subscriptions are polled with `take`, and endpoints are explicitly destroyed
on the transport that created them. `bros.dds.Loopback` connects the same
typed `Node` API to a single local RTPS peer over UDP. For several remote
processes, `bros.dds.MultiLoopback(0, 1, [0, 2])` shares one participant
across local endpoints and talks to slots 0 and 2 in domain 0. Configure
one to eight distinct remote slots for loopback unicast, or pass `[]` and
poll a [multicast listener](#live-discovery-probe) to discover peers as they arrive.

On a live publisher or subscription, `get_topic_name()` returns the fully
qualified ROS topic name after remapping, and `get_actual_qos()` returns its
transport QoS profile, including the resolved history depth when zero was
requested. Lifespan is a publisher policy: subscriptions and clock-free
`Memory` publishers report `.None`; `TimedMemory` and DDS publishers report
their configured lifespan. Both methods use `bros.EndpointMetadata` in the
same provider scope as the transport. `Memory`, `TimedMemory`, `Loopback`,
`SharedLoopback` and `MultiLoopback` provide it; custom transports can opt in.
Queries on destroyed handles fail with `UnknownPublisher` or `UnknownSubscription`.

`spin_once_with_timer` dispatches a single subscription or timer.
`Context.create_guard_condition` creates a shared local wakeup flag.
`spin_once_with_guard` polls one subscription and one guard using the injected
clock and transport. A ready guard takes precedence over a sample. Repeated
triggers coalesce until dispatch or an explicit `reset`. Shutdown observed
before a poll returns `Cancelled` and leaves pending work alone. Close each
owning guard handle, including handles made with `share`.

`spin_once_with_guard_and_timer` waits on a typed subscription, guard and timer
together and dispatches at most one callback. A ready guard goes first; keep
the same `SpinOrder` across calls to alternate between the subscription and
timer when both are ready. Undispatched work stays pending. As with the other
spin calls, a nonpositive timeout polls without sleeping and a positive timeout
uses the monotonic clock. The executor polls at intervals of up to 1 ms.

For multiple guards and timers, use [`Context.create_wait_set`](wait_set.blood).
Register each guard once with `add_guard`. Pass the timer slice, clock and
timeout to `wait`. Ready indices identify the triggered guards and due
timers. Waiting consumes guard triggers and leaves timers scheduled.
Call `close` to release the wait set's shared guard handles.

`wait_with_subscriptions` also accepts IDs from `Subscription.wait_id()`.
Use the transport that created those subscriptions. The wait set polls
that transport and reports ready indices without taking the samples.
The [Burger observer](examples/burger_observer/main.blood) waits on six
subscriptions together.

Local `AddTwoInts` clients and servers can use an injected memory layer or
[reliable UDP](services/loopback.blood). TF lookups
compose static and timestamped edges at a common time. `bros.rosidl` can
generate Blood structs and CDR1 codecs for a subset of `.msg` definitions,
`.srv` requests and responses, and `.action` goal, result and feedback payloads.
Actions also generate `FeedbackMessage` and both sides of `SendGoal` and
`GetResult`. The TF2 `LookupTransform` implementation includes a
[local goal server](tf/lookup_server.blood) and a [DDS adapter](tf/lookup_wire.blood).
The generator limits fixed primitive arrays to 64 KiB total per schema.
Typed codecs include `Time`, `Header`, `Image`, `LaserScan`, `Imu`,
`JointState`, `TwistStamped`, `Odometry`, and `TFMessage`. `TimeSource` can
apply `/clock` samples to a ROS clock and its timers. The one-shot user
message probe exchanges `String`.

Typed bindings and DDS discovery hashes cover the 30 [standard](std_msgs/),
32 [geometry](geometry_msgs/) and 8 [navigation](nav_msgs/) messages in the
Lyrical 5.9.4 image. See the [scalar](std_msgs/scalar_tests.blood),
[array](std_msgs/multi_array_tests.blood) and
[geometry](geometry_msgs/lyrical_tests.blood) tests for CDR examples.

For a robot with a known occupancy grid and an approximate sensor pose,
[`bros.localization.refine`](localization/README.md) compares a laser scan
with the map within ±0.40 m on each grid axis and ±0.24 rad of yaw.
It can reject ambiguous fits. A bad starting pose can still lead to an
incorrect match inside the search window.

[Subscription topic statistics](topic_statistics/README.md) collect message
age and period and return typed `statistics_msgs/msg/MetricsMessage` reports
for publication. `Subscription.take_with_info()` consumes from the same queue
as `take()` and also returns `MessageInfo.source_timestamp_ns` from the writer's
RTPS `INFO_TS`. The value is zero when unavailable, as with in-memory delivery
or unstamped DDS data.

DDS topic publications use middleware wall time, and reliable replay and
repairs preserve the original timestamp. If the wall time is outside the
signed 32-bit RTPS seconds range, infinite-lifespan topics still publish
without `INFO_TS`; publications with a finite, nonzero lifespan still reject
that wall time. A serialized topic payload fits in one IPv4 UDP DATA datagram
up to 65,435 bytes with `INFO_TS` or 65,447 bytes without it. Larger topic
payloads use DATA_FRAG.

`lib.blood` emits unpadded little-endian CDR1 and accepts that representation
and its four-byte-aligned variant. The unpadded fixtures came from `rosbags`
0.11.11 (`Stores.ROS2_LYRICAL`) and were independently confirmed with
stock ROS 2 Lyrical.

For explicit decoding of plain CDR1 buffers, use
`bros.cdr.Reader.new_any_endian(payload)`. It selects big-endian (`0x0000`) or
little-endian (`0x0001`) from the encapsulation. Pass the cursor to a codec
that reads multibyte fields through the cursor, such as
`bros.sensor_msgs.msg.JointState.read_cdr(mut reader)`, then call
`reader.finish()` after reading the complete body. `Reader.new`, the writer,
and the existing transport and message decode entry points remain
little-endian only.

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

### Run the headless Burger simulation

```sh
blood run --release burger_sim.main
```

Two Blood nodes exchange typed messages through `Transport.Memory`.
The controller sends stamped `/cmd_vel` commands at 20 ms intervals.
The robot drives at 0.1 m/s for two simulated seconds, pauses, then turns
at 0.5 rad/s for two more seconds. The expected final pose is **x = 0.20 m,
y = 0 m, yaw = 1.00 rad**.

The [example](examples/burger_sim/main.blood) exits with an error if the
received odometry, transforms, wheel positions, IMU, clock or lidar readings
fail its checks. It also checks late delivery of `/tf_static` and
`/robot_description`. The [model](sim/) uses a 33 mm wheel radius, 160 mm wheel
separation, and a centered scanner in a 4 m square room. The motion is
ideal and the sensors are noiseless. This run uses no network, Gazebo,
stock ROS installation or physical robot.

Run `blood run --release burger_sim.main -- --local-scan` to move each
`LaserScan` directly from the simulator to its observer. Only `/scan`
changes: it has no registered endpoints in this mode. The two stages run
in one execution context, and `bros.local.SensorQueue` keeps the five
newest unread samples. `publish(move sample)` reports whether it had to
discard the oldest sample. `take()` transfers ownership to the consumer.
Use `--local-scan --mcap` to serialize the received scans at recording time.

For a closed-loop run, use `blood run --release burger_square.main`.
The [controller](examples/burger_square/main.blood) reads odometry and
sends stamped velocity commands to a second in-memory node. It drives
four 0.5 m sides, turns 90° at each corner, then checks that the robot
has stopped at its starting pose. Missing feedback triggers a stop.

The [Burger route example](examples/burger_route/README.md) plans around a
solid obstacle in the room map, follows the detour using odometry, and
verifies that the simulated drive stops at the goal.

Run `blood run burger_explore.main` to [explore a partially mapped room](examples/burger_explore/README.md).
The robot plans from lidar observations and a surveyed 17 cm starting
area, follows the route using wheel odometry, and stops after observing
more free and occupied space. The baseline uses simulator poses to place
the scans on the map. To place scans using time-matched wheel estimates
instead, run `blood run burger_explore.main -- --wheel-pose`.

### Build an occupancy grid from laser scans

The [known-pose mapper](mapping/README.md) starts with an unknown grid.
For each `LaserScan`, supply the sensor's position and yaw in the map frame
at the scan timestamp. A valid return marks the hit cell occupied and clears
the observed part of the ray. Space behind a hit stays unknown until another
ray observes it. The mapper requires an external pose estimate; it does not
localize the robot or correct odometry drift.

The [Burger mapper](examples/burger_mapper/README.md) pairs live `/scan`
and `/odom` messages by timestamp and publishes a retained `/map`. Run the
simulator with `--multi-peer --obstacle` and omit `--map` so the mapper
is the only map publisher. In an isolated run it published 49 updates.
After the simulator exited, a stock Lyrical subscriber received the final
83 × 83 grid at 10 seconds, with the obstacle marked occupied and a cell
behind it still unknown.

The [localization observer](examples/burger_localize/README.md) uses the
simulator's retained map and one live scan to refine a supplied pose.
It checks the result against odometry at the same timestamp. In a stationary
run with `--prior 0.26 -0.17 0.16`, position error fell from 310.6 mm to
5.6 mm and absolute yaw error from 160 to 2.5 mrad. The observer publishes
no commands. With the map omitted it timed out despite receiving scans and
odometry.

The [moving Burger example](examples/burger_tracking/README.md) compares
two estimates from the same biased wheel measurements over ten simulated
seconds. One uses wheel odometry alone. The other refines each prediction
against a known grid at 5 Hz. Across all 50 scans, including three scripted
dropouts, RMS position error fell from 293.4 mm to 6.7 mm. Both estimates
start near the true pose. This experiment uses ideal simulated ranges.
Its read-only `--live` mode tracks the moving UDP simulator from
`/joint_states`, `/scan`, and the retained `/map`, using `/odom` only to
score estimates at exact scan timestamps.

### Drive the simulator over DDS without ROS

For a stationary test, run the [late observer example](examples/burger_launch/README.md#discover-a-simulated-burger-from-a-late-observer)
in an isolated Ubuntu container. With `--discover-telemetry`, the simulator and
observer find each other over loopback DDS without configured peers. The
observer starts after the map is published, checks the retained map and
verifies a shared timestamp across six live streams.

For a live detour, the [route follower](examples/burger_follow/README.md)
reads the retained obstacle map and follows a planned path using odometry.
Run the [supervised example](examples/burger_launch/README.md) with
`--detour` to check the plan or `--detour --simulate` to drive it inside
an isolated container. The goal is 0.50 m ahead of the starting pose.

To run the planner as a separate Blood process, pass the `plan_server`
path after the simulator and follower paths and use `--plan-service`.
The follower checks the `/make_plan` response against its own map and
waits for fresh clock and odometry samples. The default run ends without
sending velocity commands. In the isolated simulation, append
`--simulate --verify-detour /demo/burger_observer` to drive the route and
check wheel motion, obstacle clearance and the final stop.

The [odometry drive example](examples/burger_drive/README.md) runs the
controller and simulator as separate Blood processes in an isolated Ubuntu
container. The controller defaults to a dry run. With `--simulate`, it
waits for advancing `/clock` and `/odom`, then drives 0.30 m at up to
0.10 m/s. Run it only in the documented network-isolated simulation.

### Observe the simulator from stock ROS 2

The [UDP example](examples/burger_udp/main.blood) runs for ten seconds
and starts at rest. Use an isolated container for each test. By default,
the simulator targets a single stock participant at slot 0.
`bros.dds.SharedLoopback` gives
the simulator one DDS participant and one socket pair for up to 16
local topic endpoints. Each 20 ms step checks a 0.10 m circular footprint
against the room walls. If a command would cross a wall, the simulator
blocks translation for that tick and still allows rotation.

```sh
mkdir -p .blood
blood build burger_udp.main -o .blood/burger_udp
docker run --rm -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/burger_udp:/burger:ro" ros:lyrical-ros-base bash
```

To check graph ownership, run `/burger &` and then
`ros2 node info --no-daemon --spin-time 3 /burger` in the container.
Expect one `/burger` node with eight publishers and a `/cmd_vel`
subscription. In a fresh container, receive one odometry sample:

```sh
/burger &
sim=$!
ros2 topic echo --once --no-daemon /odom nav_msgs/msg/Odometry
wait "$sim"
```

In a fresh container **with networking disabled and no robot attached**,
send a short sequence of stamped velocity commands:

```sh
timeout 9s ros2 topic pub --qos-reliability reliable -r 10 -t 20 -w 1 \
  /cmd_vel geometry_msgs/msg/TwistStamped \
  '{twist: {linear: {x: 0.1}}}' >/dev/null &
/burger
```

Check the simulator's final report for positive x and zero velocity. The
robot stops moving 500 ms after the last valid command arrives. Commands
above 0.22 m/s or 2.84 rad/s in magnitude are ignored. This run uses
wall time for pacing and command expiry. Use the in-memory example above
for exact trajectory checks.

To observe motion while a second process sends commands, start a fresh
isolated container as above. `--multi-peer` keeps the simulator in slot 1
and targets slots 0 and 2. Run only these three processes in the domain:

```sh
/burger --multi-peer &
sim=$!
timeout 9s ros2 topic pub --qos-reliability reliable -r 10 -t 20 -w 1 \
  /cmd_vel geometry_msgs/msg/TwistStamped \
  '{twist: {linear: {x: 0.1}}}' >/dev/null &
timeout 8s ros2 topic echo --no-daemon --field pose.pose.position.x /odom nav_msgs/msg/Odometry
wait "$sim"
```

The reported x coordinate should increase, then hold steady after command
expiry. The simulator's final report should show zero linear velocity.

For a ground-truth map and projected lidar points, run `/burger --map
--points` inside the same isolated setup. `/map` is a reliable,
transient-local `nav_msgs/msg/OccupancyGrid` in `odom`. It represents the
known room geometry at 5 cm resolution with one occupied border cell
outside each wall. `/points` is a best-effort `sensor_msgs/msg/PointCloud2`
in the scanner frame, with packed XYZ coordinates for valid beams.
The two flags work independently. The default run omits both topics.

Add `--obstacle` to `burger_udp` to put a 5 cm square in column 45,
row 41 of the room grid, about 20 cm ahead of the initial pose.
The drive, lidar, optional map and projected points share its bounds.
The circular footprint blocks forward motion about 10 cm from the
starting pose. Rotation remains possible. The lidar has a 12 cm minimum
range, so nearby obstacle faces can disappear from `/scan` and `/points`
while still blocking motion. The [map server](examples/map_server/README.md)
and the [standalone planning server](examples/plan_server/README.md)
accept the same `--obstacle` flag. Both default to the empty room.

The [read-only scene probe](examples/burger_scene/README.md) joins after
map publication and checks all 360 laser returns against that map. It
also checks each projected XYZ point against its beam at the same
simulation timestamp. Run it with the robot stationary at the origin.

For additional point fields, use
[`bros.laser_geometry.project_laser_with_options`](laser_geometry/project_laser_with_options.blood).
It can include intensity, original beam index, distance, time offset and
viewpoint. The simulator keeps the XYZ-only layout.

### Check a stock recording of the simulated room

With `.blood/burger_udp` built as above, run this from the workspace
root. It records the stationary simulator for ten seconds on isolated
loopback. The recorder gets an extra second to finish, and the capture
goes into a fresh directory under `.blood`.

```sh
capture=$(mktemp -d "$PWD/.blood/capture.XXXXXX")
docker run --init --rm -t --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/burger_udp:/burger:ro" -v "$capture:/capture" \
  ros:lyrical-ros-base bash -ec '
    /burger --map --points &
    sim=$!
    timeout --foreground -k 6s -s INT 11s ros2 bag record \
      --disable-keyboard-controls --max-cache-size 0 -s mcap \
      --storage-preset-profile zstd_fast -o /tmp/robot \
      --topics /odom /tf /tf_static /scan /imu /joint_states /clock \
        /robot_description /map /points || test $? = 124
    wait "$sim"
    cp /tmp/robot/*.mcap /capture/burger.mcap
    ros2 bag info /capture/burger.mcap'
BROS_BURGER_MCAP="$capture/burger.mcap" blood test --engine native sim/telemetry_tests.blood
```

The [telemetry test](sim/telemetry_tests.blood) decodes all ten outputs.
It checks the robot description, static transforms, map occupancy and
clock progression. It matches odometry to dynamic transforms, IMU and
joint states, and scans to XYZ clouds by simulation timestamp. Discovery
time and best-effort packet loss can change the sample counts.

### Check transformed clouds during a turn

Run the simulator, recorder and controller on separate loopback slots in
one isolated container. The recorder listens on slot 2. Only the controller
on slot 0 publishes velocity commands.

```sh
mkdir -p .blood/turn-demo
for entry in burger_udp burger_drive bros_cli; do
  blood build "$entry.main" -o ".blood/turn-demo/$entry"
done
capture=$(mktemp -d)
docker run --init --rm --network none --user "$(id -u):$(id -g)" \
  -v "$PWD/.blood/turn-demo:/demo:ro" -v "$capture:/captures" ubuntu:26.04 bash -ec '
    /demo/burger_udp --multi-peer --points --map & sim=$!
    /demo/bros_cli bag record -o /captures/turn --topics /tf /tf_static /odom /points /scan /clock \
      --spin-time 1 --duration 6 --local-slot 2 --peer-slot 1 & recorder=$!
    /demo/burger_drive --simulate --turn-left
    wait "$recorder"
    wait "$sim"'
BROS_REQUIRE_TURN=1 BROS_BURGER_MCAP="$capture/turn/recording_0.mcap" \
  blood test --engine native tf/point_cloud_burger_tests.blood
```

The [cloud test](tf/point_cloud_burger_tests.blood) transforms every cloud
with matching `/tf` and `/odom` timestamps from `base_scan` into `odom`.
It compares each point against the odometry pose and the scanner height
of 0.143 m. `BROS_REQUIRE_TURN=1` requires at least ten distinct matched
timestamps and a yaw change of more than 0.45 rad from the first match.

To replay the same transform chain using only Blood, build the listener
and start it after the player has published the static transforms. The
listener runs on slot 1, so `--peer-slot 1` puts the player on slot 0.

```sh
blood build tf2_echo.main -o .blood/turn-demo/tf2_echo
docker run --init --rm --network none \
  -v "$PWD/.blood/turn-demo:/demo:ro" -v "$capture/turn:/turn:ro" \
  ubuntu:26.04 bash -ec '
    /demo/bros_cli bag play /turn --topics /tf /tf_static --peer-slot 1 & player=$!
    sleep 3
    /demo/tf2_echo odom base_scan & listener=$!
    wait "$player"
    kill "$listener"'
```

To check the recorded transform chain independently, replay the same bag
with stock Lyrical after the simulation exits:

```sh
docker run --init --rm --network none -e ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST \
  -v "$capture/turn:/turn:ro" ros:lyrical-ros-base bash -ec '
    ros2 run tf2_ros tf2_echo odom base_scan -r 5 &
    ros2 bag play /turn --delay 3 --disable-keyboard-controls --progress-bar-update-rate 0'
```

In one run, both bag readers counted 973 messages, including 30 clouds and
one static transform message. Stock `tf2_echo` reported a scanner height of
0.143 m and a final yaw of 90.009°. The recording can start partway through
the turn because the controller and recorder discover the simulator independently.

### Updating a custom transport

Custom `bros.Transport` layers must implement `poll()` to advance pending
work without taking a sample. A synchronous provider can return immediately.
Also add a second argument, `owner: Option<bros.EndpointOwner>`, to both
`advertise` and `subscribe`. Node-created endpoints supply a name and
namespace; direct callers can omit the argument. See the
[memory provider](transport.blood) for the complete signatures.

### Command-line tools

Build both binaries from the workspace root:

```sh
mkdir -p .blood
blood build bros_cli.main -o .blood/bros
blood build rosidl_gen.main -o .blood/rosidl_gen
```

The [CLI](cli/README.md) lists nodes, queries and changes parameters
and lifecycle states, inspects MCAP files and replays selected topics.
Use `bros pkg list` to see installed packages and `bros run` to start
an installed executable. For example, `bros pkg prefix --share std_msgs`
locates the shared files for `std_msgs`.
The `topic echo` and `topic pub` commands support `std_msgs/msg/String`,
`geometry_msgs/msg/Twist`, and `geometry_msgs/msg/TwistStamped`.
`topic pub` also supports [standard scalar messages](cli/README.md#publish-standard-scalar-messages).
See the [isolated stock ROS example](cli/README.md#publish-twist-messages)
for publishing Twist messages.
With a best-effort publisher in participant slot 0, run
`.blood/bros topic echo /chatter --once`. Echo discovers the type from its
configured DDS peer when the type is omitted. The command
uses `ROS_DOMAIN_ID` and waits up to ten seconds. Both topic commands accept
explicit reliability, durability, history depth and participant slots for
exchanges with stock ROS or another Blood peer.
Use [topic hz](cli/README.md#measure-a-topics-receiving-rate) to discover a
topic's type and report its receiving rate over a rolling window:
`.blood/bros topic hz /chatter --window 100 --wall-time`.
Use [topic bw](cli/README.md#measure-a-topics-receiving-bandwidth) to
measure serialized message sizes and receiving bandwidth.
Use [topic delay](cli/README.md#measure-a-topics-header-timestamp-delay) to
measure how far a supported message's `header.stamp` is behind receive time,
using wall time by default or `/clock` with `--use-sim-time`.

To generate bindings, pass a package name and the interface files. For
example, `.blood/rosidl_gen my_interfaces Reading.msg Sample.srv` writes
Blood source to stdout and reports input errors on stderr.

Use `.blood/rosidl_gen --service-events my_interfaces Sample.srv` to also
generate `Sample_Event` for service introspection. For `.action` files the
same flag adds `SendGoal_Event` and `GetResult_Event` bindings prefixed by
the action name. Each event's `request` and
`response` sequences hold at most one element each. Include bindings for
`service_msgs/msg/ServiceEventInfo` and `builtin_interfaces/msg/Time` in
the consuming package. Action bindings also require
`unique_identifier_msgs/msg/UUID`. This option generates codecs only; it does not
enable event publication.

To compute a REP-2011 type hash, supply the root `.msg`, `.srv`, or `.action` followed by
one package/file pair for each transitive dependency. For example, with
the Lyrical definitions installed:

```sh
msgs=/opt/ros/lyrical/share/geometry_msgs/msg
.blood/rosidl_gen --type-hash geometry_msgs "$msgs/Twist.msg" \
  geometry_msgs "$msgs/Vector3.msg"
```

Expected output: `RIHS01_9c45bf16fe0983d80e3cfe750d6835843d265a9a6c46bd2e609fcddde6fb8d2a`.
For `.srv` and `.action` roots, include
`service_msgs/msg/ServiceEventInfo` and `builtin_interfaces/msg/Time` among the
dependency pairs. For actions, also include `unique_identifier_msgs/msg/UUID`.
Blood callers can use `bros.rosidl.service_type_hashes` to get the service,
request, response and event hashes, and `bros.rosidl.action_type_hashes` to get
the action, goal, result, feedback, send-goal and get-result service hashes
(including their request, response and event hashes), and the feedback message
hash. The generator preserves scalar boolean, integer, string and finite floating-point
defaults in `.msg`, `.srv` and `.action` files. Fixed arrays and sequences
also support boolean, integer, string and finite floating-point defaults. REP-2011
excludes defaults from hashes. Other field defaults are unsupported. For `string<=N`, the
bound counts UTF-8 bytes, excluding the CDR terminator. DDS discovery
separately advertises [pinned standard hashes](type_hash.blood) by wire
name. Use those names only for the corresponding Lyrical definitions.

### Burger simulation and MCAP capture

The [supervised Burger example](examples/burger_launch/README.md) runs
the simulator and odometry controller as separate Blood processes in
an isolated Ubuntu container. It defaults to a stationary check.
Use `--simulate` for a 0.30 m drive or `--simulate --turn-left` for
a quarter turn. Both modes stop using odometry feedback.

For an independent pose estimate, feed timestamped `JointState` messages to
[`WheelOdometry.update`](sim/wheel_odometry.blood). The first sample sets
the encoder baseline. Later samples produce `Odometry` using the configured
wheel radius and separation. Use `reset_baseline()` after an encoder or
clock reset to keep the estimated pose.

The [grid planner](navigation/README.md) finds a shortest four-connected
path through free cell centers in the simulated room. It checks the
robot's circular footprint at the endpoints and cell centers. Callers
must check the short segments connecting exact poses to cell centers.
The [plan server example](examples/plan_server/README.md) exposes this
planner to stock ROS 2 clients as `/make_plan` (`nav_msgs/srv/GetPlan`).

To inspect the robot's frames, pass the URDF string to
[`bros.urdf.parse`](urdf/parse.blood). The returned tree provides
[`fixed_transforms(stamp)` and `moving_transforms(joint_state)`](urdf/kinematics.blood).
The latter uses the `JointState` timestamp and returns parent-to-child
transforms for the named moving joints and their [mimic followers](robot_state_publisher.md#mimic-joints).
These methods calculate transforms without publishing them. The loader supports
fixed, continuous, revolute and prismatic joints and skips visuals, dynamics
and limits.

`burger_sim --urdf` writes the simulator's robot description to stdout.
The [robot state publisher](tools/robot_state_publisher/README.md) loads
this file, publishes fixed frames and updates the wheels from `joint_states`.
The [library](robot_state_publisher.md) also works with an injected transport.

The `burger_sim` example runs entirely in memory. With no arguments it prints
the smoke-test report. `--mcap` runs the same checks and writes a standalone
MCAP to stdout containing 200 `/clock`, 200 `/odom` and 20 `/scan` samples,
with simulation timestamps and bundled ROS 2 message definitions.
The bag has no message index, so stock playback reads in file order.
For writing a bag incrementally from Blood, see the [MCAP writer API](bag/README.md).

```sh
mkdir -p .blood
blood build burger_sim.main -o .blood/burger_sim
blood build bros_cli.main -o .blood/bros
.blood/burger_sim
(set -C; .blood/burger_sim --mcap > .blood/burger.mcap)
.blood/bros bag info .blood/burger.mcap
docker run --rm --network none \
  --mount "type=bind,src=$PWD/.blood/burger.mcap,dst=/burger.mcap,readonly" \
  ros:lyrical-ros-base bash -c \
  'ros2 bag info /burger.mcap && ros2 bag play /burger.mcap --disable-keyboard-controls'
```

### Run the simulator through the ament index

Use a local prefix to try `bros run` without a ROS installation. From the
workspace root, install the headless executable and its package marker:

```sh
prefix="$PWD/.blood/sim-prefix"
mkdir -p "$prefix/share/ament_index/resource_index/packages" "$prefix/lib/bros_sim"
touch "$prefix/share/ament_index/resource_index/packages/bros_sim"
blood build burger_sim.main -o "$prefix/lib/bros_sim/burger_sim"
blood build bros_cli.main -o .blood/bros
AMENT_PREFIX_PATH="$prefix" .blood/bros run bros_sim burger_sim
```

The child prints the same 200-step smoke report as a direct run.
Appending `--mcap` sends the binary recording to stdout instead.

### Typed nodes over UDP loopback

The [typed example](examples/typed_loopback/main.blood) sends or receives
for ten seconds. Reliable senders then poll for another half second.
It provides `bros.dds.Loopback(0, 1, 0)` for domain 0, local slot 1 and peer
slot 0. Each endpoint owns a participant and a loopback socket pair. The
layer uses the requested slot and scans up to 15 more slots, skipping busy
ports and the peer slot. All endpoints target the same remote participant.
The default example uses volatile, best-effort QoS. Add `--reliable` to
any mode for the ROS default profile (reliable, volatile, KeepLast 10).
Publish and take calls advance discovery. Volatile samples sent before
matching are dropped, so check delivery at the receiver.
Readers may advertise loopback unicast locators in SEDP or inherit them
from SPDP. Large best-effort samples use RTPS fragmentation. The receiver
bounds pending reassembly to 32 samples and 16 MiB.

Reliable topic writers retain up to 1,000 samples and 16 MiB of payload per
endpoint. Service writers are capped at 100 samples. Reliable topic writers accept
serialized samples up to 1 MiB, using `DATA_FRAG` above 65,435 bytes
with `INFO_TS` or 65,447 bytes without it. The reader requests missing sequence numbers
and releases repaired messages in order. Once history evicts a requested
sample, the writer sends a GAP so the reader can continue. Repair requires
continued polling. Call `bros.Transport.poll()` to advance every endpoint
when idle. The reliable example polls for another 500 ms after its last
publish; this gives the reader time to request repairs without guaranteeing
an acknowledgment. On `HEARTBEAT_FRAG`, a reader can request just the
missing fragments with `NACK_FRAG`. If the fragment heartbeat is lost,
an ordinary `HEARTBEAT` can still trigger whole-sample repair. The
[UDP repair tests](dds/reliable_image_tests.blood) drop a fragment and
check ordered delivery through both paths. Service requests and replies
still need to fit in a single datagram.

**Wait for publisher acknowledgments**

Call `publisher.wait_for_all_acked(timeout)` after publishing to check whether
the currently matched reliable readers have acknowledged the samples still in
the writer's history. Like Lyrical Fast DDS, the wait uses the live reader set:
concurrent publishes and newly matched transient-local readers can add work.
Disconnected readers and samples removed by eviction or lifespan expiry no
longer hold up the wait. A `true` result does not prove that the application
took any sample, or that a reader received a sample that was evicted.

A zero timeout checks without sleeping. A positive timeout uses the injected
monotonic clock and returns `false` on expiry. A negative timeout (the default)
waits indefinitely. Both wait methods report `std.tasks.Cancelled` if the
current task scope is cancelled; `publisher.wait_for_all_acked_cancelable(timeout, source)`
also observes an explicit cancellation source. Cancellation takes precedence
over completion and timeout. Best-effort publishers and in-memory transports
have no pending acknowledgments.

The wait polls the transport for discovery and repairs, but does not wait for a
match to appear: no matched reliable readers means nothing is pending. With
dynamic `MultiLoopback`, drive `MultiDiscovery.poll_peers` separately to admit
multicast peers; the wait only advances unicast discovery. DDS tracks up to
32 reliable readers per writer. A matched reliable reader without a tracked
route makes the wait fail with `TransportError.Backend`; match counts and
publication behavior are unchanged.

`SerializedClient.open_owned` and `SerializedServer.open_owned` advertise
both service endpoints under one ROS node on a single local DDS participant.
Pass the same remote slot for both legs to talk to a stock participant, or
distinct slots for a peer with separate request and reply participants.

`SerializedServer.open_owned_many` accepts one to eight configured client
slots. Each client must use one participant for both endpoints. The
[GetPlan example](examples/plan_server/README.md#two-concurrent-stock-ros-2-callers)
serves two concurrent callers. The server shares its pending-call limit
across clients and skips queued requests whose reply route is missing.
Keep polling: after five seconds of observed route loss the server drops
those queued requests. Rediscovery resets the timer. A replacement reader
on the same participant may have to wait for expiry and retransmission.

For late subscribers, configure both endpoints with reliable,
transient-local QoS. The writer can replay the samples still in its
KeepLast history while it remains active and polling. Volatile and
best-effort readers receive only live samples. Loopback supports
best-effort transient-local topics for live delivery; reliable readers
are incompatible with best-effort writers.

Set `QoS.deadline_ns` on a topic publisher to offer a maximum interval between
samples, or on a subscription to request one. A finite request matches only
an offer no longer than the request. The default `.None` is infinite. An infinite
request accepts any offer; an infinite offer satisfies only an infinite request.
Memory and DDS apply this rule alongside reliability and durability. DDS
announces finite deadlines in SEDP and rejects durations whose whole seconds
exceed the signed 32-bit wire limit. Deadline does not schedule publication
or expire samples.

`QoS.liveliness` defaults to `.Automatic`. A writer must offer at least the
reader's requested kind, from `.Automatic` through the DDS-only
`.ManualByParticipant` to `.ManualByTopic`. A finite
`QoS.liveliness_lease_duration_ns` request also requires an equal or shorter
finite offer. `.None` is infinite; `.Some(0)` encodes an explicit zero lease.
DDS advertises non-default liveliness in SEDP and rejects leases with more
than `2_147_483_647` whole seconds. Memory and DDS use these settings for
matching. `Transport.TimedMemory()`, `dds.Loopback`, `dds.SharedLoopback`
and `dds.MultiLoopback` provide `LivelinessEvents`:

- Call `publisher.assert_liveliness()` to renew a `.ManualByTopic` publisher
  without publishing a sample. The first write or assertion starts tracking;
  either operation renews the lease or restores liveliness after loss.
- The publisher loses liveliness once per lapse of its finite offered lease.
  Each matched subscription tracks the writer using its own requested lease.
  `.Some(0)` expires at the assertion time; `.None` has no liveliness events
  for that endpoint. TimedMemory keeps `.Automatic` publishers alive while
  registered and accepts explicit assertions for them as a no-op.
- Call `publisher.take_liveliness_lost()` for the lifetime loss count and new
  losses, or `subscription.take_liveliness_changed()` for the current alive
  and not-alive counts and their signed net changes. `Transport.poll()` and
  the liveliness takes process due expiries. Taking clears the changes and
  returns `None` only when no event is pending; loss followed by recovery can
  leave a pending subscription event with two zero deltas. The signed
  32-bit status fields saturate instead of wrapping.
- Loss and recovery preserve matches and queued samples. Destroying a writer
  removes it from the appropriate liveliness count and disconnects the match.

The TimedMemory model uses the injected clock and does not simulate periodic
automatic heartbeats, DDS-only `.ManualByParticipant` assertion, or wire
liveliness. TimedMemory counts automatic writers when the endpoints match.
A late TimedMemory reader starts from the last assertion and its own lease.
Clock-driven Blood tests cover independent leases, first write and assertion,
loss and recovery, removal, and counter and timer limits.

On DDS, an explicit `.ManualByTopic` assertion sends a directed liveliness
HEARTBEAT to matched readers without advancing the DATA sequence. It renews
the publisher lease even with no readers. If a send fails, the transport
tries the remaining routes and reports the first error without renewing the
local lease. Some readers may already have received the assertion.

In `dds.Loopback`, an explicit `.ManualByParticipant` assertion renews
the local publisher lease and sends a manual participant message to a
discovered peer's built-in participant-message reader. It sends no topic
DATA, works locally without a reader, and fails without renewing the
lease if the assertion DATA cannot be sent to a matched built-in reader.
A successful write also renews a finite manual-by-participant lease and
sends a participant message. If the metatraffic socket would block, poll
retries the write's assertion until its local lease expires. Loopback does
not generate periodic manual assertions. Each Loopback endpoint has its own DDS participant and GUID
prefix. Stock Lyrical Fast DDS supports this policy via XML QoS profiles;
the ROS 2 RMW QoS enum does not expose it directly.

Call `Transport.poll()` to process incoming assertions and discovery changes.
Taking a status checks elapsed time without reading sockets. A subscription
with a finite lease tracks each matched `.ManualByTopic` writer from its
first accepted sample or liveliness HEARTBEAT.

A `dds.Loopback`, `dds.SharedLoopback` or `dds.MultiLoopback` subscription with a finite `.Automatic` or
`.ManualByParticipant` lease also tracks compatible finite writers through
fresh assertions from the peer's advertised built-in participant-message
writer. An `.Automatic` subscription accepts both automatic and manual
participant assertions; a `.ManualByParticipant` subscription requires a
manual participant assertion. Neither kind renews a `.ManualByTopic` writer.
Built-in HEARTBEAT and GAP control messages do not renew leases. The receive path
accepts loopback datagrams from ephemeral UDP source ports and checks the RTPS
prefix against the discovered participant.
That prefix check does not authenticate the sender.

`dds.Loopback`, `dds.SharedLoopback`, and `dds.MultiLoopback` advertise the built-in
participant-message writer while they have a topic publisher with a finite
`.Automatic` lease. Poll more frequently than half the shortest such lease
to send automatic assertions on the discovery socket, even when no topic
samples are published. Publishers on a shared participant use one built-in
writer and one sequence independent of topic DATA. The writer retains one
assertion for reliable repair. A zero lease cannot keep a reader live.
Assertions go to matching built-in readers on configured or discovered peers
and do not produce automatic publisher liveliness-loss events.

The [DDS liveliness loopback example](examples/liveliness_loopback/README.md)
uses `LivelinessEvents` on two live UDP peers to check an assertion without
data, lease expiry, and recovery by writing on the existing match. Its
[stock Fast DDS runs](examples/liveliness_loopback/README.md#automatic-reader-with-stock-fast-dds)
exercise automatic liveliness in both directions while the publisher is idle.

`Transport.TimedMemory()`, `dds.Loopback`, `dds.SharedLoopback`, and
`dds.MultiLoopback` provide `IncompatibleQoSEvents`. For a publisher
and subscription with the same topic and type, an incompatible pair raises
one event on each side at registration in memory or discovery over DDS.
Call `Transport.poll()` to advance DDS discovery. Repeated announcements
of the same incompatible endpoint and policy leave the count
unchanged. Call `publisher.take_offered_incompatible_qos()` or
`subscription.take_requested_incompatible_qos()` to read `total_count`,
`total_count_change` and `last_policy_kind`. Each take clears only the
change count and returns `None` if no new incompatibility occurred.
When several policies conflict, the reported policy is the first of
reliability, liveliness, deadline and durability, in that order. Both
liveliness kind and lease mismatches report `.Liveliness` (RMW value `8`).
Use `.rmw_id()` on the policy to get its Lyrical RMW value.

The [incompatible QoS probe](examples/typed_loopback/incompatible_qos_probe.blood)
checks the event count and policy for one Fast DDS peer on slot 0.
Build it with `blood build typed_loopback.main -o .blood/typed-loopback`.
Run `--incompatible-requested` alongside a best-effort String publisher, or `--incompatible-offered`
alongside a reliable String subscription. Both use `/incompatible_qos_probe`
on domain 0. Use a fresh network-isolated container for each direction.

For liveliness, use the same topic, domain and reliable String peers. Each
row is a separate `ros:lyrical-ros-base` container with `--network none` and
`RMW_IMPLEMENTATION=rmw_fastrtps_cpp`. Start the stock command in the
background and run the corresponding Blood probe:

| Blood probe flag | Stock command and QoS options |
| --- | --- |
| `--incompatible-offered-kind` | `ros2 topic echo --no-daemon --qos-reliability reliable --qos-liveliness manual_by_topic /incompatible_qos_probe std_msgs/msg/String` |
| `--incompatible-requested-kind` | `ros2 topic pub -r 10 --qos-reliability reliable --qos-liveliness automatic /incompatible_qos_probe std_msgs/msg/String '{data: stock}'` |
| `--incompatible-offered-lease` | `ros2 topic echo --no-daemon --qos-reliability reliable --qos-liveliness-lease-duration-seconds 1 /incompatible_qos_probe std_msgs/msg/String` |
| `--incompatible-requested-lease` | `ros2 topic pub -r 10 --qos-reliability reliable --qos-liveliness-lease-duration-seconds 2 /incompatible_qos_probe std_msgs/msg/String '{data: stock}'` |

In all four probes against Lyrical with Fast DDS 3.6.3, Blood reported
`Incompatible LIVELINESS: total_count=1, total_count_change=1` with no
endpoint match or message delivery. The stock CLI also reported `LIVELINESS`.

`Transport.TimedMemory()`, `dds.Loopback`, `dds.SharedLoopback`, and
`dds.MultiLoopback` provide `MatchedEvents`. Call
`publisher.take_publication_matched()` or `subscription.take_subscription_matched()`
to read the lifetime and current counts and clear both changes. Every new
compatible endpoint match, including a rematch, increments the lifetime count.
Disposal, incompatibility, participant replacement and participant expiry lower
the current count. A disconnect and a new match can cancel out in
`current_count_change` while still increasing `total_count_change`.
A take returns `None` when there are no new events.

`subscription.publisher_count()` reads the current number of compatible
publishers without polling or clearing changes. It uses `SubscriptionMatches`,
available on all three DDS transports and both memory transports. A writer
whose liveliness lease expires still counts until it unmatches.

Call `Transport.poll()` to process DDS discovery before taking statuses. Shared
and multi-peer transports also seed newly registered endpoints from the live
discovery cache. Repeated SEDP announcements of a still-compatible GUID do not
count again, even when its compatible QoS changes.

The [matched probe](examples/typed_loopback/matched_probe.blood) verifies one
match followed by one disconnect with a stock peer. In subscription mode it
also checks the publisher count before taking each match event. Build it with
`blood build typed_loopback.matched_probe.main -o .blood/matched-probe`.
In a fresh stock Lyrical `--network none` container (domain 0, Fast DDS),
mount the binary at `/matched-probe`. Run the probe as a subscription:

```sh
timeout -s INT 7s ros2 topic pub -r 10 --qos-reliability reliable \
  /matched_probe std_msgs/msg/String '{data: "hello from ROS"}' &
/matched-probe shared subscription
```

For the other direction, run `/matched-probe shared publisher` alongside
`timeout -s INT 7s ros2 topic echo --no-daemon --qos-reliability reliable /matched_probe std_msgs/msg/String`.
Use `loopback` or `multi` instead of `shared` to select those providers. Expect
`total=1 added=1 current=1 delta=1` followed by
`total=1 added=0 current=0 delta=-1`. All three providers reported these events
in both directions against stock Lyrical with Fast DDS 3.6.3.

`Transport.TimedMemory()`, `dds.Loopback`, `dds.SharedLoopback`, and
`dds.MultiLoopback` provide `DeadlineEvents`. Call
`publisher.take_offered_deadline_missed()` or
`subscription.take_requested_deadline_missed()` in the same provider scope.
Each returns `None` if nothing new has happened, or a status with lifetime
`total_count` and `total_count_change` since the last successful event take.
Taking clears only the change and does not consume samples.

`spin_once_with_deadlines` polls the same transport and dispatches at most one
missed deadline or one sample from an optional typed subscription. Build the
deadline list with `publisher.offered_deadline_endpoint()` and
`subscription.requested_deadline_endpoint()`; the deadline callback receives
the list index and status. Keep a `DeadlineSpinOrder` across calls with the
same sources to rotate fairly when several are ready. Only the selected
status or sample is taken. Pass `context.cancellation()` to stop on shutdown.
A nonpositive timeout polls once; a positive timeout uses one monotonic
deadline and checks at intervals of up to 1 ms.

The [deadline listener example](examples/deadline_listener) shows a typed Blood
subscription detecting a missed deadline and continuing to receive from a
stock ROS 2 publisher.

For a positive finite interval, tracking starts at the first successful write or first
accepted reception (including transient-local replay), respectively. Each
subsequent write or reception restarts that endpoint's interval; reading
from the queue does not. Taking deadline status and new activity account for
all elapsed periods, as does polling TimedMemory. A sample at the exact boundary
is processed after the miss. Infinite deadlines never generate events.
A literal `.Some(0)` produces one saturated status (`u32.MAX`) at endpoint
creation, like native Fast DDS; stock ROS 2 treats a zero RMW duration as
unspecified.

[Fast DDS 3.6.3's writer](https://github.com/eProsima/Fast-DDS/blob/v3.6.3/src/cpp/fastdds/publisher/DataWriterImpl.cpp)
and [reader](https://github.com/eProsima/Fast-DDS/blob/v3.6.3/src/cpp/fastdds/subscriber/DataReaderImpl.cpp)
arm positive deadlines after the first successful write or accepted
reception, restart their timer after each miss, and clear the change count
when status is read. The Blood transports model one unkeyed stream
per endpoint. They aggregate elapsed periods from the injected monotonic
clock rather than using DDS's background timers, instance handles, or
listener and wait-set notifications. The two counters saturate independently;
for a positive interval, new changes are still reported after the lifetime
count saturates, whereas Fast DDS stops its timer. Clock-free `Memory` supports
deadline matching only.

DDS uses the local monotonic clock when transport work accepts a sample, rather
than the source timestamp or when the datagram reached the socket. Call
`Transport.poll()` regularly to process pending traffic; taking deadline status
does not pump the network. Complete reliable samples count when first admitted,
even if they wait for in-order delivery. Repeated DATA or repairs for an already
resolved sequence do not count again while the reader retains the writer's
protocol state. Discovery retirement or peer expiry may reset that state.
These events cover topic endpoints, with one requested timer per subscription
across all its matched writers.

Stock ROS 2 Lyrical (Fast DDS 3.6.3, Docker `--network none`) exchanged
reliable Strings in both directions with equal 500,000,001 ns deadlines and
with a finite offer and an infinite request. A request one nanosecond shorter
than the offer and a finite request against an infinite offer both delivered
zero samples in either direction; stock reported incompatible `DEADLINE`.

In stock ROS 2 Lyrical (Fast DDS 3.6.3, Docker `--network none`), a single
String published before discovery (`--times 1 -w 0 --keep-alive 40`) was
replayed only from the reliable transient-local writer to a reliable
transient-local reader, including stock `ros2 topic echo` when it adapted
its default QoS to that writer. Stock and Blood exchanged live best-effort
transient-local Strings in both directions; neither late reader received
the earlier sample.

**Keep this demo isolated.** Its `--send-twist` mode publishes velocity
commands on `/cmd_vel`. Use a fresh container with networking disabled for
each direction, with no robot attached.

```sh
mkdir -p .blood
blood build typed_loopback.main -o .blood/typed-loopback
docker run --rm -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/typed-loopback:/typed:ro" ros:lyrical-ros-base bash
```

Stock publisher → Blood subscription, inside the container:

```sh
timeout 13s ros2 topic pub -r 10 --qos-reliability best_effort \
  /chatter std_msgs/msg/String '{data: "hello from ROS"}' >/dev/null &
/typed --receive
```

Blood publisher → stock subscription, in a fresh container:

```sh
timeout 13s ros2 topic echo /cmd_vel geometry_msgs/msg/Twist \
  --csv --no-daemon --qos-reliability best_effort &
/typed --send-twist
```

Expect repeated `/chatter: hello from ROS` lines in the first run. In the
second, linear x increases by 0.01 per publish and angular z stays at −0.5.
Use `--send` for String publication and `--receive-twist` for Twist reception.

`--send-image` and `--receive-image` exercise fragmentation on `/image`
with a 400 × 250 `mono8` Image. Add `--reliable` for reliable delivery.
The receiver expects the example's exact pattern: frame `typed_loopback`,
`step=400`, `is_bigendian=0`, zero stamp seconds, a sample number from
1 to 999,999,999 in stamp nanoseconds, and byte `(offset + sample_number)
% 251` at each zero-based offset.

To repeat either direction with reliable QoS, change the stock CLI option
to `--qos-reliability reliable` and append `--reliable` to the `/typed`
command. A best-effort publisher cannot satisfy a reliable subscription.

To verify `Publisher.wait_for_all_acked` with a stock reliable reader, build
the acknowledgment probe and run both peers in a fresh isolated container:

```sh
blood build typed_loopback.ack_probe.main -o .blood/ack-probe
docker run --rm -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/ack-probe:/ack-probe:ro" ros:lyrical-ros-base bash
```

Inside the container:

```bash
(
  set -eu
  export PYTHONUNBUFFERED=1
  coproc {
    exec ros2 topic echo /publisher_ack_probe std_msgs/msg/String \
      --no-daemon --qos-reliability reliable --csv
  }
  reader=$COPROC_PID
  trap 'kill "$reader" 2>/dev/null || true' EXIT
  /ack-probe
  IFS= read -r -t 5 received <&"${COPROC[0]}"
  test "$received" = publisher-ack-wire-probe
  printf 'stock received: %s\n' "$received"
)
```

The probe waits for one discovery match, publishes one String, then checks
for acknowledgment with a zero timeout. That check can process an ACK, so
the probe reports whether the sample is already acknowledged or still
pending. If pending, it waits up to five seconds for completion. The reader
must still be matched when the check completes, since disconnecting also
clears its pending acknowledgments. The stock CLI must independently print
the exact String.

#### Acknowledgment wait with two independent stock readers

The [multi-reader probe](examples/typed_loopback/multi_ack_probe.blood) uses
`MultiLoopback(0, 9, [0, 1])`. Two separate stock Lyrical `ros2 topic echo`
processes use reliable, volatile QoS. The publisher waits for both matches and
ACKs on a warmup String. The driver then checks the warmup from both readers
and confirms that Linux stopped the second process before triggering the
probe publication.

From the repository root on Linux amd64, with the pinned ROS image already
cached locally (`--pull never`):

```bash
blood build typed_loopback.multi_ack_probe.main -o .blood/multi-ack-probe
docker run --rm --init --pull never --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -e ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST -e PYTHONUNBUFFERED=1 \
  -v "$PWD/.blood/multi-ack-probe:/multi-ack-probe:ro" \
  ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 \
  timeout -k 2s 25s bash -se <<'SH'
dir=$(mktemp -d)
mkfifo "$dir"/{fast,slow,control,probe}
exec 3<>"$dir/fast" 4<>"$dir/slow" 5<>"$dir/control" 6<>"$dir/probe"

reader() {
  exec ros2 topic echo /publisher_ack_probe std_msgs/msg/String \
    --no-daemon --qos-reliability reliable --qos-durability volatile --csv
}

expect() {
  local fd=$1 seconds=$2 expected=$3 label=$4 actual
  if ! IFS= read -r -t "$seconds" actual <&"$fd" || [[ "$actual" != "$expected" ]]; then
    printf '%s: expected [%s], got [%s]\n' "$label" "$expected" "$actual" >&2
    return 1
  fi
  printf '%s: %s\n' "$label" "$actual"
}

stopped() {
  local status
  for status in "/proc/$slow/task/"*/status; do
    grep -q '^State:[[:space:]]*T' "$status" || return 1
  done
}

reader >&3 & fast=$!
reader >&4 & slow=$!
/multi-ack-probe <&5 >&6 & probe=$!
trap 'kill -CONT "$slow" 2>/dev/null || true; kill "$fast" "$slow" "$probe" 2>/dev/null || true' EXIT

expect 6 14 'both readers acknowledged warmup' Blood
expect 3 2 publisher-ack-warmup fast
expect 4 2 publisher-ack-warmup slow
kill -STOP "$slow"
for attempt in {1..100}; do
  if stopped; then break; fi
  sleep 0.01
done
stopped
printf p >&5
expect 3 2 publisher-ack-wire-probe fast
expect 6 2 'one wire ACK; wait timed out with both readers matched' Blood
kill -CONT "$slow"
printf r >&5
expect 4 2 publisher-ack-wire-probe slow
expect 6 3 'two wire ACKs; wait succeeded with both original readers matched' Blood
wait "$probe"
SH
```

While the slow reader is stopped, the fast reader prints the exact payload and
sends an RTPS ACKNACK advancing past the probe sequence. Blood checks that
only one participant sent such an ACK and that the one-second wait timed out
with both matches still present. After `SIGCONT`, the second stock process
prints the same payload, Blood observes a second participant ACK, and the wait
succeeds. The publisher also checks that neither match was replaced, since
dropping a reader would otherwise clear its outstanding ACKs.

For the Lyrical `NavSatFix` and `BatteryState` codecs, use the same isolated
container setup. In separate runs, send stock messages to the Blood peer:

```sh
timeout 13s ros2 topic pub -r 10 --qos-reliability best_effort \
  /probe/fix sensor_msgs/msg/NavSatFix \
  '{header: {stamp: {sec: 2, nanosec: 42}, frame_id: probe},
    status: {status: -1, service: 9}, latitude: 51.5, longitude: -0.125,
    altitude: .nan, position_covariance: [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0],
    position_covariance_type: 3}' >/dev/null &
/typed --receive-fix
```

```sh
timeout 13s ros2 topic pub -r 10 --qos-reliability best_effort \
  /probe/battery sensor_msgs/msg/BatteryState \
  '{header: {stamp: {sec: 2, nanosec: 42}, frame_id: probe},
    voltage: 12.5, temperature: .nan, current: -1.5, charge: 2.0,
    capacity: 4.0, design_capacity: 5.0, percentage: 0.5,
    power_supply_status: 2, power_supply_health: 1, power_supply_technology: 2,
    present: true, cell_voltage: [3.25, .nan], cell_temperature: [.nan],
    location: slot, serial_number: SN-1}' >/dev/null &
/typed --receive-battery
```

Expect `verified NavSatFix` or `verified BatteryState`. To reverse either
exchange, run `ros2 topic echo --once --no-daemon --qos-reliability best_effort`
in the background with the same topic and message type. Then run
`/typed --send-fix` or `/typed --send-battery`. Stock echo prints the same
field values, including the NaN altitude, scalar temperature and individual
cell readings.

The `rosgraph_msgs` bindings include all nine Lyrical messages. To exchange
a `Graph` with nested parameters and QoS, use fresh containers with the same
isolated setup. For stock → Blood:

```sh
timeout 13s ros2 topic pub -r 10 /probe/graph rosgraph_msgs/msg/Graph \
  '{nodes: [{name: /probe, parameters: [{name: rate, type: 2}],
    parameter_values: [{type: 2, integer_value: 27}],
    publishers: [{name: /data, type: {name: std_msgs/msg/String},
      qos: {depth: 11, deadline: {sec: 1, nanosec: 23},
        lifespan: {sec: 2, nanosec: 34}, history: 1, reliability: 2,
        durability: 1, liveliness: 3, liveliness_lease_duration: {sec: 3, nanosec: 45}}}],
    action_servers: [{name: /act, send_goal: {name: /act/_action/send_goal},
      get_result: {name: /act/_action/get_result}, cancel_goal: {name: /act/_action/cancel_goal},
      feedback: {name: /act/_action/feedback}, status: {name: /act/_action/status}}]}]}' \
  >/dev/null &
/typed --receive-graph --reliable
```

Expect `verified all Graph fields`. For Blood → stock:

```sh
/typed --send-graph --reliable &
timeout 12s ros2 topic echo --no-daemon --once /probe/graph rosgraph_msgs/msg/Graph
```

### AddTwoInts over UDP

`bros.services.AddTwoIntsTransport.Loopback` provides one client or
server per layer. The local request slot is followed by the reply slot.
For example, a client using `(0, 1, 3, 4, .Client, 2)` sends requests
from slot 1 and receives replies at slot 2. Pair it with a server using
`(0, 3, 1, 2, .Server, 2)`. The last argument limits pending calls to two.
Both sides require `std.sys.Net`, `std.sys.Clock` and `std.sys.Random`.

The [UDP tests](services/loopback_tests.blood) exercise out-of-order
responses and cancellation. Cancelling a pending call discards its reply
locally; the server may still process the request. Keep polling both sides
to advance discovery and repairs.

### Observe a retained log message

The [rosout example](examples/rosout/main.blood) publishes one INFO record,
then polls for 15 seconds. The publisher offers reliable, transient-local
KeepLast(1000) with a ten-second lifespan.

```sh
mkdir -p .blood
blood build rosout.main -o .blood/rosout
docker run --init --rm --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/rosout:/logger:ro" ros:lyrical-ros-base bash -ec '
    /logger 2>/tmp/logger.stderr &
    sleep 2
    ros2 topic echo --no-daemon --once --timeout 4 --qos-reliability reliable \
      --qos-durability transient_local /rosout rcl_interfaces/msg/Log > /tmp/echo.yaml
    grep -Fx "msg: Hello from Blood" /tmp/echo.yaml
  '
```

Expect `msg: Hello from Blood` from the stock subscriber. The DDS writer
expires retained samples on publish and poll. DDS readers discard expired
samples before delivery, including samples already queued. They use the
writer's `INFO_TS` source timestamp when available and otherwise measure
from reception. Source timestamps require synchronized wall clocks.

To expose logger levels, open `bros.logging.LoggerServer` for a node and
poll it in the same `bros.logging.Levels.Memory` scope as its loggers.
The `rosout` example's `--logger-services` mode serves
`/lab/rosout_demo/get_logger_levels` and `/lab/rosout_demo/set_logger_levels`
on loopback. Get reports explicit levels; a named logger with no explicit
level reports `0` even when its log filtering inherits a parent threshold.
Set accepts `0` to unset a logger and reports success or failure separately
for each entry. An empty logger name addresses the default threshold.

### Exchange a parameter service request

The [GetParameters example](examples/parameter_loopback/main.blood) uses
separate reliable DDS request and response endpoints. It correlates the
reply to the client's GUID and sequence number. The client asks for the
boolean `use_sim_time`; the server handles one request and exits.

```sh
mkdir -p .blood
blood build parameter_loopback.main -o .blood/parameters
docker run --init --rm -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/parameters:/parameters:ro" ros:lyrical-ros-base bash
```

Query a stock node from Blood inside the container:

```sh
ros2 run tf2_ros static_transform_publisher --frame-id map \
  --child-frame-id odom --ros-args -r __node:=stock_parameters \
  -p use_sim_time:=true &
/parameters --client stock_parameters
```

Expect `/stock_parameters/get_parameters: use_sim_time=true`. In a fresh
container, query the Blood server from the stock CLI:

```sh
/parameters --server blood_parameters &
server=$!
timeout 16s ros2 service call /blood_parameters/get_parameters \
  rcl_interfaces/srv/GetParameters '{names: [use_sim_time]}'
wait "$server"
```

Look for `bool_value=True` in the stock response. Ordinary nodes still
require explicit setup to expose parameter services. The
[standalone parameter server example](examples/parameter_server/README.md)
uses [`ParameterServer.open`](parameter_server.blood) to serve all six:
GetParameters, SetParameters, ListParameters, SetParametersAtomically,
GetParameterTypes, and DescribeParameters. Call `poll` to advance requests
and `close` to release the sockets.
The six service pairs use 12 consecutive local DDS slots.
The [parameter event publisher](parameter_event.blood) uses reliable,
volatile KeepLast(1000). To publish changes from service calls, use
`ParameterServer.poll_with_events` with that publisher and a node clock
or ROS timestamp. Each successful `SetParameters` entry emits one event;
a successful atomic batch emits one ordered event. Ordinary `poll` does
not emit events. A failed publication leaves accepted changes in place.
The [parameter events example](examples/parameter_events/README.md)
runs a stock subscriber alongside stock service callers. It demonstrates
partial success, an ordered atomic update and rejection of a read-only write.

### Serve standard ROS 2 services

The [standard services example](examples/standard_services/README.md) serves
`Empty`, `SetBool`, and `Trigger` under `/blood_standard_services`, with
stock ROS 2 and paired Blood clients.

### Stamped TF2 transforms

`bros.tf.Buffer` provides `transform_point`, `transform_pose`,
`transform_vector`, `transform_quaternion`, `transform_polygon`,
`transform_wrench`, `transform_pose_with_covariance`, and
`transform_point_cloud` (for `PointCloud2`). These methods treat a zero
input stamp as a request for the latest common time. The output header
names the target frame and carries the resolved stamp (zero for a
static-only path queried at zero). A same-frame lookup uses the identity
transform even if the buffer has never seen that frame.

Each has an `_exact` counterpart, such as `transform_polygon_exact`
or `transform_point_cloud_exact`. These methods preserve the input stamp,
interpret zero as a literal timestamp, and require a known frame even for
a same-frame lookup. The default methods can return `std.Overflow` if the
resolved timestamp cannot be represented as a ROS `Time`.

### Live TF2 buffer server

For two Blood processes without ROS installed, follow the
[paired action example](examples/buffer_server/README.md). It checks an
identity lookup, an unknown frame and cancellation of a queued goal.

The [buffer server example](examples/buffer_server/main.blood) serves
`tf2_msgs/action/LookupTransform` at the stock default name
`/tf2_buffer_server`. It starts with a static `map` → `odom` transform:
translation `(1, 2, 3)`, identity rotation.

Build from the repository root:

```sh
mkdir -p .blood
blood build buffer_server.main -o .blood/buffer-server
docker run --rm -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/buffer-server:/buffer-server:ro" ros:lyrical-ros-base bash
```

In the container, run the server and look up the sample:

```sh
/buffer-server &
ros2 action send_goal --timeout 10 /tf2_buffer_server tf2_msgs/action/LookupTransform \
  '{target_frame: map, source_frame: odom}'
```

Expect `SUCCEEDED`, with `frame_id='map'`, `child_frame_id='odom'`,
the translation above, and `error=0`. Use a fresh container and server
for the timeout case:

```sh
/buffer-server &
ros2 action send_goal --timeout 10 /tf2_buffer_server tf2_msgs/action/LookupTransform \
  '{target_frame: map, source_frame: missing, timeout: {sec: 2}}'
```

The goal is accepted, then returns `ABORTED` when the two-second lookup
timeout elapses. As in stock Lyrical, this timeout path returns the default
result (`error=0`); the failure is indicated by the action status.

The example runs for 30 seconds. It polls the pending lookups alongside
discovery and requests, so a missing transform does not block other goals
or cancellation. It retains results for five seconds, with at most 16
active or retained goals and 16 outstanding request IDs per service.
It uses wall time and does not subscribe to `/tf`, `/tf_static`, or `/clock`;
it publishes status but does not send feedback. The loopback transport
uses separate DDS participants for the endpoints and targets one local
Fast DDS peer in domain 0, participant slot 0.

### Read transforms from stock ROS

For the reverse direction, the [Blood static transform publisher](tools/static_transform_publisher/README.md)
can send a fixed transform to a late-joining stock listener.

Build the [TF listener](tools/tf2_echo/main.blood) and the
[action client](examples/lookup_client/main.blood) from the workspace root:

```sh
mkdir -p .blood
blood build tf2_echo.main -o .blood/tf2_echo
blood build lookup_client.main -o .blood/lookup-client
docker run --rm -it --network none -e ROS_DOMAIN_ID=0 \
  -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/tf2_echo:/tf2_echo:ro" \
  -v "$PWD/.blood/lookup-client:/lookup-client:ro" ros:lyrical-ros-base bash
```

Inside the container, read the pose of `odom` in `map`:

```sh
ros2 run tf2_ros static_transform_publisher --x 1 --y 2 --z 3 \
  --frame-id map --child-frame-id odom &
/tf2_echo map odom --once
```

Expect translation `[1.000, 2.000, 3.000]` and an identity quaternion.
The listener looks up the latest transform by default. Use `-t TIME` for a
fixed lookup at a positive timestamp in seconds; zero and negative values use
the latest transform. Without `--once`, it echoes at 1 Hz by default; use
`-r RATE` to set the rate in Hz (for example, `-r 2.5`). `--once` waits up to
five seconds for one result regardless of the rate. `-p PRECISION` sets the
number of decimal places for translation, quaternion, Euler angles and the
4×4 matrix. Blood accepts 0–18 places and defaults to 3. The timestamp
always uses the ROS seconds and nanoseconds fields.

On Linux, `tf2_echo --discover-peers` discovers up to eight loopback
participants in domain 0. Leave local slot 9 free. The same
participant receives `/tf` and retained `/tf_static` data throughout the
lookup. For example, with `burger_udp --discover-peers` running in the
same isolated network namespace, use
`tf2_echo odom base_scan --discover-peers --once` to check the scanner pose.

To test action requests, start a fresh container with the same mounts and run:

```sh
ros2 run tf2_ros buffer_server &
/lookup-client
```

The probe uses `bros.tf.LookupTransformClient`. It checks a successful identity
lookup, an immediate missing-frame lookup (`LOOKUP_ERROR`), and a missing-frame
lookup that reaches its server-side timeout (`ABORTED`). To send your own YAML
goal with the same client, see [`bros action send_goal`](cli/README.md#send-a-tf2-lookup-goal).
Run the separate `--cancel-test` probe with a
[Blood peer](examples/buffer_server/README.md):
stock `tf2_ros` 0.45.12 aborts on the `EXECUTING` to `CANCELED` transition.

### Live discovery probe

On Linux, `MultiLoopback(0, 9, [])` starts without any remote slots. Open
`bros.rtps.LoopbackSpdpListener` for the same domain and local slot, and
call `bros.dds.MultiDiscovery.poll_peers(mut listener)` regularly. Each call
receives up to eight multicast datagrams and progresses unicast discovery
and delivery. `Transport.poll()` alone handles only the unicast side.
Close the listener when done. The [follow example](examples/discover_once/follow.blood)
registers two reliable subscriptions before either publisher is known:

```sh
mkdir -p .blood
blood build discover_once.main -o .blood/discover-once
docker run --init --rm --network none \
  -v "$PWD/.blood/discover-once:/discover:ro" ros:lyrical-ros-base bash -ec '
    /discover --follow & listener=$!
    ros2 topic pub /first std_msgs/msg/String "{data: alpha}" -w 0 -r 10 >/tmp/a &
    sleep 3
    ros2 topic pub /second std_msgs/msg/String "{data: beta}" -w 0 -r 10 >/tmp/b &
    wait "$listener"'
```

The example waits up to 15 seconds for a sample on each topic. Peers must
announce over loopback multicast and advertise standard loopback discovery
ports. Up to eight peers can be active. After five seconds without a fresh
announcement a slot becomes reusable. A fresh Fast DDS 3.6 participant
disposal from the admitted peer's multicast source port also releases the
slot immediately and retires that prefix. See the
[stock departure capture](tools/participant_message_capture/README.md#graceful-participant-departure).
After a successful multicast announcement, dynamic `MultiLoopback` also
sends one best-effort participant disposal on shutdown. See the
[stock daemon observations](tools/participant_message_capture/README.md#blood-publisher-departure-observed-by-stock-ros).

Pending endpoint removals are retained for a returning participant until
replacement. New endpoints require room
in a 32-entry window counting endpoints and removals owed to active peers.
The aggregate limit including expired peers is 256 entries. A returning
peer can delay new registrations until it acknowledges pending removals.
Use dynamic discovery with trusted local peers. The UDP source port,
participant GUID and SPDP sequence checks do not authenticate announcements
or disposals.

On Linux, a `bros.dds.SharedLoopback` participant can opt in to multicast
SPDP by calling `bros.dds.enable_shared_spdp_multicast()` inside the layer
with `std.os.Libc` provided.
On subsequent polls, the participant also sends its usual SPDP
packet to the domain's discovery multicast group using `127.0.0.1` and
TTL 0. Socket setup errors are reported to the caller. By default,
`SharedLoopback` sends SPDP only to its configured peer.

To see a Blood publisher at domain 0, slot 1 through the passive probe:

```sh
mkdir -p .blood
blood build rosout.main -o .blood/rosout
blood build discover_once.main -o .blood/discover-once
docker run --rm --init --network none \
  -v "$PWD/.blood/rosout:/rosout:ro" \
  -v "$PWD/.blood/discover-once:/discover:ro" debian:13 sh -ec '
    /rosout --announce-spdp &
    /discover --slots'
```

Expect `peer slot: 1`. Omitting `--announce-spdp` gives no slots from this
publisher. The option sends only participant announcements: `SharedLoopback`
does not join the multicast group or use the observed slots to find peers.
For endpoint discovery and data exchange, configure the two participants
with each other's unicast slots (`rosout` uses local slot 1 and peer slot 0).
With the Blood CLI on slot 0, `bros topic list -t --discover-peers
--local-slot 0 --spin-time 4` found `/rosout [rcl_interfaces/msg/Log]`.
The equivalent `bros node list --discover-peers --local-slot 0 --spin-time 4`
found `/rosout_demo` in the same isolated Ubuntu container.
The probe only lists slots whose discovery and user ports lie in the
domain's default port block.

On Linux, `discover_once --slots` passively listens for domain 0 participant
announcements on `239.255.0.1:7400` through the loopback interface. It does
not send an announcement. Start a publisher during the five-second window
to catch its startup announcements:

```sh
mkdir -p .blood
blood build discover_once.main -o .blood/discover-once
docker run --rm --init --network none \
  -v "$PWD/.blood/discover-once:/discover:ro" ros:lyrical-ros-base bash -ec '
    /discover --slots & listener=$!
    ros2 topic pub /chatter std_msgs/msg/String "{data: probe}" -w 0 >/tmp/pub &
    wait "$listener"'
```

The probe prints `peer slot: N` for each distinct eligible participant slot.
It excludes slot 9, reserved for a local observer in this example. A quiet
window can produce no output even if a participant is running. Discovery
stops at eight slots or 256 datagrams and accepts only loopback sources
advertising default loopback discovery ports and compatible SEDP endpoints.
The [socket layer](local_discovery.blood) uses Blood's standard library
to enable address reuse before binding and restrict reception to its own
multicast membership. Two concurrent listeners each observed slots 0 and 1
with two stock Lyrical publishers in an isolated container.

#### Exchange retained samples without configured peers

On Linux, call `bros.dds.enable_shared_spdp_multicast()` inside
`MultiLoopback(domain, local_slot, [])` to announce the participant even
before any remote peers are known. Keep polling `MultiDiscovery` with a
matching listener. The [exchange example](examples/discover_once/exchange.blood)
does both. Give each process a distinct local slot from 0 to 119 in domain 0,
its node name and the name it expects to receive.

```sh
mkdir -p .blood
blood build discover_once.main -o .blood/discover-once
docker run --init --rm --network none \
  -v "$PWD/.blood/discover-once:/discover:ro" ubuntu:26.04 bash -ec '
    /discover --exchange 9 alpha beta & a=$!
    sleep 1
    /discover --exchange 3 beta alpha & b=$!
    wait "$a"
    wait "$b"'
```

Each participant writes its name once on `/exchange`, then polls for five
seconds. Expect `alpha received beta` and `beta received alpha` in either
order. Each rejects duplicate or unexpected samples. Both endpoints use
reliable transient-local QoS so the initial write can reach a late reader.

#### Offer a retained sample to two late readers

[`discover_once --offer`](examples/discover_once/offer.blood) starts at domain
0, slot 9 with no configured peers. It publishes a reliable, transient-local
`std_msgs/msg/String` on `/late_chatter` before polling for peers. It waits up
to 15 seconds for two matched readers and an `offer-ready` file in the working
directory, then publishes one live sample and polls for another second to
service repairs. Use a fresh working directory. The marker lets the driver
confirm both readers received the retained sample: a publisher match alone
does not establish that the reliable route is ready to send.

The two stock Lyrical recorders below start after the first write, with the
second starting only after the first recorder has stored `offer-retained`.
They use the native recorder executable and adopt the offered QoS.

```sh
mkdir -p .blood
blood build discover_once.main -o .blood/discover-once
docker run --init --rm --network none --entrypoint bash \
  -v "$PWD/.blood/discover-once:/discover:ro" ros:lyrical-ros-base -ec '
    cd /tmp
    ros=/opt/ros/lyrical
    export AMENT_PREFIX_PATH=$ros LD_LIBRARY_PATH=$ros/lib/x86_64-linux-gnu:$ros/lib
    export ROS_DOMAIN_ID=0 RMW_IMPLEMENTATION=rmw_fastrtps_cpp
    record() {
      exec "$ros/lib/rosbag2_transport/recorder" --ros-args \
        -r "__node:=offer_reader_$1" -p "storage.uri:=$1" \
        -p storage.storage_id:=sqlite3 -p storage.max_cache_size:=0 \
        -p "record.topics:=[/late_chatter]"
    }
    wait_for() {
      for ((i=0; i<100; i++)); do
        if "$@"; then return 0; fi
        sleep .05
      done
      return 1
    }
    has_retained() { grep -asqF offer-retained "$1"/*.db3; }
    /discover --offer >offer.log & publisher=$!
    wait_for grep -qF "Published retained sample" offer.log
    record a >a.log 2>&1 & a=$!
    wait_for has_retained a
    record b >b.log 2>&1 & b=$!
    wait_for has_retained b
    touch offer-ready
    wait "$publisher"
    kill -TERM "$a" "$b"
    wait "$a" "$b"
    cat offer.log
    for bag in a b; do
      grep "^  message_count:" "$bag/metadata.yaml"
      grep -aoE "offer-(retained|live)" "$bag"/*.db3
    done'
```

Expect `Publisher matched count: 2` before `Published live sample`. Each bag
reports `message_count: 2` and contains one `offer-retained` and one
`offer-live`. The raw SQLite byte matches do not show delivery order.

#### Probe discovery on a fixed slot

The [one-shot probe](examples/discover_once/main.blood) listens on
`127.0.0.1:7412` (DDS domain 0, participant slot 1). It is passive by default.
With `--active`, it creates a fresh GUID and sends PL_CDR_LE SPDP announcements
from that socket to `127.0.0.1:7410` every 250 ms while waiting for an
announcement from a different participant. It advertises only the SPDP
announcer and detector. Either mode prints the discovered GUID and exits 0,
or times out after five seconds and exits 1.

From the repository root, build the probe and start an isolated container:

```sh
mkdir -p .blood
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

### Observe a node's topics and services

`bros.dds.GraphReader.open_node_topics` observes one to eight configured
loopback peers from one local DDS slot. Call `poll` with the same
`bros.graph.Cache` to read each participant's reliable node snapshots and
join its SEDP metadata by endpoint GID.

`Cache.nodes()` lists the nodes. `Cache.publishers(name, namespace)` and
`Cache.subscriptions(name, namespace)` list currently matched ROS topics,
excluding service endpoints and unsupported ROS message types. Each peer
contributes up to 256 publications and 256 subscriptions. The reader
acknowledges excess topic announcements so graph writer discovery can
progress on the same SEDP stream.

Use `cache.count_publishers("/scan")` or `cache.count_subscribers("/scan")`
for a fully qualified topic. Like Lyrical Fast DDS, the graph counts by
exact DDS topic name, including endpoints with nonstandard DDS types or
no node snapshot. Topic counts exclude service endpoints. The corresponding
`node.count_publishers(cache, "scan")?` and `node.count_subscribers(cache, "~/scan")?`
expand relative and private names without applying remaps. None of these calls
polls DDS. To count compatible writers for one subscription, use
`subscription.publisher_count()`.

Use `GraphReader.open_node_endpoints` to include services in the cache.
`cache.count_services("/map")` counts request readers and
`cache.count_clients("/map")` counts reply readers. They also include
readers with nonstandard DDS types and do not require a node snapshot.
The corresponding `node.count_services(cache, "map")?` and `node.count_clients(cache, "map")?`
expand names without remapping. A reader count alone cannot confirm that
both directions of a service call are available.

`Cache.service_servers(name, namespace)` lists request
readers and `Cache.service_clients(name, namespace)` matches response
readers. Each result carries the ROS service name in `topic_name` and
service type in `type_name`. Counted endpoints whose DDS type cannot be
decoded are omitted from typed listings and owner lookups. In this mode,
topics and services share the 256-endpoint limit per direction per peer,
including count-only endpoints. Both joined modes acknowledge
and omit excess endpoints, so large participants can produce partial
listings. The [node info command](cli/README.md#inspect-a-node) uses the
combined mode.

For sorted ROS names and distinct types, use `node.get_publisher_names_and_types_by_node`,
`node.get_subscriber_names_and_types_by_node`, `node.get_service_names_and_types_by_node`,
or `node.get_client_names_and_types_by_node` with `(cache, name, namespace)`.
An empty namespace means `/`. A missing node fails with `std.NotFound`; an
advertised node with no matching typed endpoints returns an empty map.
Duplicate node names use the first match by participant GID and snapshot order.
`node.get_service_names_and_types(cache)` lists typed services from discovered
request and reply readers or writers, even before node snapshots arrive.
Service writers share the 256-publication limit per peer with topic writers.

### One-shot String exchange with stock ROS 2

Use the same container setup above, starting a **fresh container for each
direction**. Both modes target a single Fast DDS peer on loopback in domain 0,
slot 0. They time out after five seconds. Use short, unfragmented, little-endian
CDR1 messages and volatile, best-effort delivery.

Stock publisher → Blood receiver:

```sh
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp ROS_DOMAIN_ID=0
timeout 9s ros2 topic pub -r 10 /chatter std_msgs/msg/String '{data: "hello from ROS"}' &
/discover-once --receive
```

Blood sender → stock subscriber:

```sh
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp ROS_DOMAIN_ID=0
timeout 9s ros2 topic echo /chatter std_msgs/msg/String --once --no-daemon --qos-reliability best_effort &
peer=$!
/discover-once --send 'hello from Blood' && wait "$peer"
```

Check the receiving process for the exact text. A successful local send alone
does not establish delivery. These probes do not implement general ROS graph
visibility, reliable user data, or a long-running executor.

## Benchmarks

See [benchmarks](BENCHMARKS.md) for typed UDP latency, matched String
workloads and the limits of the in-memory comparison. Run
`blood run --release udp_latency.main` for the loopback latency test.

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

### Check the graph probe

In a fresh isolated container using the discovery probe setup above:

```sh
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp ROS_DOMAIN_ID=0
/discover-once --graph &
probe=$!
ros2 node list --no-daemon --spin-time 3
wait "$probe"
```

Look for `/blood_graph` in the stock CLI. The probe prints
`ROS graph: published /blood_graph` after receiving an acknowledgment.
Ordinary publishers and subscriptions created through `Node` on
`bros.dds.Loopback` also publish `ros_discovery_info` automatically.
Each endpoint announces its owner from its own DDS participant. A node
with multiple endpoints can therefore appear more than once. Each
participant still targets a single configured peer.

In a fresh [typed loopback container](#typed-nodes-over-udp-loopback), run:

```sh
/typed --send --reliable >/dev/null &
talker=$!
ros2 node list --no-daemon --spin-time 3
wait "$talker"
```

Look for `/typed_talker`. To check the subscription, repeat in a fresh
container with `--receive` and look for `/typed_listener`.
The listener times out and exits with status 1 after ten seconds in this
graph-only check because `ros2 node list` sends no `/chatter` samples.

## Lifecycle transitions

`bros.lifecycle.StateMachine` starts unconfigured. Its inspection handlers
return the 11 states, the 25-edge transition graph or the outgoing edges
for the current state. `handle_change_state` runs the supplied
`TransitionCallbacks` without publishing events.

To publish each applied edge, create a publisher with
`node.create_transition_event_publisher()` and call
`handle_change_state_observed` with
`bros.lifecycle.TransitionObserver.Publishing(publisher, clock)`.
For simulated time, provide the layer again after each clock update:
the layer captures the current ROS time override by value.
The [publisher tests](lifecycle/transition_publisher_tests.blood) show
the event order for configuration, activation and error recovery.
Invalid requests produce no edges. A timestamp or publication failure
is reported on stderr and callbacks continue.

`bros.lifecycle.LifecycleServer` hosts `get_state`, `change_state`,
`get_available_states`, `get_available_transitions` and
`get_transition_graph` under a fully qualified node name. The server
uses ten consecutive local DDS slots, one request/reply pair per service
in that order. Choose a disjoint peer allocation:

| Constructor | Remote DDS slots |
| --- | --- |
| `open` | One stock ROS participant |
| `open_client_pair` | Two slots reused by a Blood client for sequential calls |
| `open_paired` | Ten slots for five dedicated Blood client pairs |

Call `poll_observed()` with the observer layer to publish transition
events, or `poll()` for silent operation. Both require `TransitionCallbacks`.
Retries send the cached response without repeating callbacks or events.
Close the server with `defer server.close()` after opening it.
The [lifecycle server example](examples/lifecycle_server/README.md)
shows how to configure and activate a node with the Blood CLI and
observe transitions with stock Lyrical.

## Graph interoperability checks

1. Run the [three-process example](cli/README.md) to check discovery
   while the Blood driver controls the simulator. `MultiLoopback` lets
   the simulator share a participant across both peers.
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
| Interfaces | Extend generation to IDL and defaults. Compare nested alignment and type descriptions across the interface inventory. |
| Client runtime | Exercise graph changes, cancellation, clock jumps and callback groups with concurrent subscriptions, services and timers. |
| Distributed APIs | Verify concurrent remote goals, cancellation, result expiry, parameter events and lifecycle transitions with mixed Blood and stock clients and servers. |
| Native middleware | Verify concurrent remote participants, discovery after restarts, durability and repair with both Fast DDS and Cyclone DDS. Track security separately. |
| Tools and packages | Exercise launch, CLI, logging, bag record/replay, transforms, package discovery, builds and diagnostics on a recorded robot workload. Track visualization, simulation, drivers and other middleware backends separately. |

The [Lyrical source manifest](https://github.com/ros2/ros2/blob/lyrical/ros2.repos)
is a starting inventory. Pin repository revisions and track **packages**,
their upstream tests, replacement status and remaining native dependencies.
Include released packages outside that manifest as separate scope. Wire
interoperability alone does not let existing `rclcpp` or `rclpy` programs
run unchanged against bros. Track source compatibility and binary compatibility
separately, with upstream examples and unmodified binaries as their tests.
