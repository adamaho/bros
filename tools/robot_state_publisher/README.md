# Robot state publisher

Build from the bros workspace root:

```sh
mkdir -p .blood
blood build robot_state_publisher.main -o .blood/robot_state_publisher
.blood/robot_state_publisher /path/to/robot.urdf
```

The command loads a regular UTF-8 URDF file of at most 1,048,567 bytes.
It publishes the original text on relative `robot_description` and fixed
transforms on `/tf_static`, both reliable and transient-local. Keep it
running for late subscribers. Incoming relative `joint_states` messages
drive `/tf`; moving transforms keep the input stamp and use the library's
default 20 Hz gate. Use current stamps for live joint states. Press Ctrl+C
to stop.

Use a URDF with fixed, continuous, revolute, or prismatic joints, including
[mimic joints](../../robot_state_publisher.md#mimic-joints). Expand xacro before
starting the command. The file is loaded once. The command uses wall-clock
time by default and accepts a startup `use_sim_time` override:

```sh
.blood/robot_state_publisher /path/to/robot.urdf --ros-args -p use_sim_time:=true
```

With simulated time enabled, the startup `/tf_static` stamp is zero. The
publisher uses the latest valid `/clock` sample for clock-jump detection,
holding that time between samples. A backward jump resets the joint
publication gate. Moving transforms still carry their input joint-state
stamps.

The executable uses DDS over UDPv4 loopback in `ROS_DOMAIN_ID` (default `0`).
It binds participant slot `2` and talks to peers in slots `0` and `1`. Run
one instance per domain and leave the two peer slots free for ROS processes.
ROS argument blocks support exact remaps, including node name, namespace,
and topic remaps:

```sh
.blood/robot_state_publisher /path/to/robot.urdf \
  --ros-args -r __ns:=/burger -r joint_states:=wheel_states
```

## Opt-in parameter services

Pass `--parameter-services` before `--ros-args` to expose the six ROS
parameter services under the resolved node name. The default invocation
does not open parameter services.

```sh
.blood/robot_state_publisher --parameter-services /path/to/robot.urdf \
  --ros-args -r __ns:=/burger -p publish_frequency:=12.5 -p frame_prefix:=burger/
```

`robot_description` is the exact file text also published on the topic.
`publish_frequency` (double, default `20.0`), `frame_prefix` (string,
default empty), `ignore_timestamp` (bool, default `false`), and
`use_sim_time` (bool, default `false`) report the settings applied at startup.
`use_robot_description_topic` is `false` because this tool loads the model
from a file.

Stock Lyrical 3.5.6 exposes these parameters by default and can reload the
URDF from a valid runtime `robot_description` assignment. This tool fixes
its model and settings at startup: both set services return a read-only
rejection, including for an assignment of the current value. Changing
settings requires restarting the tool. The file and settings together must
fit one unfragmented DDS service reply (less than 64 KiB including CDR
overhead). The larger topic-only URDF limit still applies without the flag.

Parameter services use additional participant slots `3`–`14` in the same
domain and expect the parameter client at slot `0`. Run the CLI commands one
at a time without a daemon, before starting other ROS peers in that domain:

```sh
ros2 param list /burger/robot_state_publisher --no-daemon
ros2 param get /burger/robot_state_publisher robot_description --no-daemon
ros2 param dump /burger/robot_state_publisher --no-daemon
ros2 param describe /burger/robot_state_publisher frame_prefix --no-daemon
ros2 param set /burger/robot_state_publisher frame_prefix changed/ --no-daemon
```

## Stock ROS 2 Lyrical smoke test

Export the simulator's Burger URDF from the workspace root. This writes
the same XML as `/robot_description` without starting the simulation.

```sh
blood build burger_sim.main -o .blood/burger_sim
.blood/burger_sim --urdf > .blood/burger.urdf
docker run --rm -it --network none \
  -e ROS_DOMAIN_ID=17 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/robot_state_publisher:/robot_state_publisher:ro" \
  -v "$PWD/.blood/burger.urdf:/burger.urdf:ro" \
  ros:lyrical-ros-base bash
```

Inside the container, start both publishers before starting the first subscriber.
Run the echo commands one at a time so each uses the second peer slot.

```sh
/robot_state_publisher /burger.urdf &
publisher=$!
ros2 topic pub -r 10 -p 0 -w 1 /joint_states sensor_msgs/msg/JointState \
  '{header: auto, name: [wheel_left_joint, wheel_right_joint], position: [1.0, -1.0]}' &
joints=$!
sleep 3

ros2 topic echo --no-daemon --once --timeout 15 --full-length \
  --qos-reliability reliable --qos-durability transient_local \
  /robot_description std_msgs/msg/String
ros2 topic echo --no-daemon --once --timeout 15 \
  --qos-reliability reliable --qos-durability transient_local \
  /tf_static tf2_msgs/msg/TFMessage
ros2 topic echo --no-daemon --once --timeout 15 /tf tf2_msgs/msg/TFMessage

kill "$joints" "$publisher"
```

Expect the original URDF, fixed transforms for `base_scan` and `imu_link`,
and current moving transforms for `wheel_left_link` and `wheel_right_link`.
In a ROS environment with `joint_state_publisher` installed, you can replace
the `ros2 topic pub` command with `ros2 run joint_state_publisher
joint_state_publisher`. Start it without a URDF path to have it configure
itself from the retained `robot_description`.
