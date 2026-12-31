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
stamps. The command does not expose ROS parameter services.

The executable uses DDS over UDPv4 loopback in `ROS_DOMAIN_ID` (default `0`).
It binds participant slot `2` and talks to peers in slots `0` and `1`. Run
one instance per domain and leave the two peer slots free for ROS processes.
ROS argument blocks support exact remaps, including node name, namespace,
and topic remaps:

```sh
.blood/robot_state_publisher /path/to/robot.urdf \
  --ros-args -r __ns:=/burger -r joint_states:=wheel_states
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
