# Static transform publisher

Build from the bros workspace root:

```sh
mkdir -p .blood
blood build static_transform_publisher.main -o .blood/static_transform_publisher
.blood/static_transform_publisher --frame-id map --child-frame-id lidar \
  --x 1.25 --y -2 --z 3 --roll 0.2 --pitch -0.3 --yaw 0.7
```

Translation is in meters. Supply fixed-axis roll, pitch, and yaw in radians,
or use `--qx`, `--qy`, `--qz`, `--qw` for a unit quaternion. Omitted
components retain the identity defaults: zero translation and angles, or
quaternion `(0, 0, 0, 1)`. Parent and child must be distinct. The command
writes one reliable, transient-local `/tf_static` sample and stays running
so late subscribers can receive it. Press Ctrl+C to stop.

This command uses direct UDPv4 loopback in `ROS_DOMAIN_ID` (default `0`),
with local DDS participant slot `1` and peer slot `0`. Run one instance per
domain. ROS argument blocks support exact topic remaps (including `/tf_static`),
node name and namespace remaps, for example:

```sh
.blood/static_transform_publisher --frame-id map --child-frame-id lidar \
  --ros-args -r __node:=lidar_mount -r __ns:=/robot
```

The transform comes from the named command-line flags and uses a wall-clock
stamp. The command does not expose ROS parameter services or support
simulated time or ROS logging options.

## Stock Lyrical late subscriber

```sh
docker run --rm -it --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/static_transform_publisher:/static_transform_publisher:ro" \
  ros:lyrical-ros-base bash
```

Inside the container, start the Blood publisher before starting stock `tf2_echo`:

```sh
/static_transform_publisher --frame-id map --child-frame-id lidar \
  --x 1.25 --y -2 --z 3 --roll 0.2 --pitch -0.3 --yaw 0.7 &
publisher=$!
sleep 2
ros2 run tf2_ros tf2_echo map lidar
# Stop tf2_echo with Ctrl+C, then kill "$publisher".
```

Expect translation `[1.250, -2.000, 3.000]` and quaternion
`[0.144, -0.106, 0.351, 0.919]`.
