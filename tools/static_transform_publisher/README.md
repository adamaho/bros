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
with local DDS participant slot `1` and peer slot `0` by default. On Linux,
add `--discover-peers` to continuously discover up to eight peers that
announce over DDS loopback multicast, including subscribers that start
after the publisher. The publisher still writes the transform only once.
Run one instance per domain. ROS argument blocks support exact topic
remaps (including `/tf_static`), node name and namespace remaps, for example:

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

## Two late subscribers with discovery

In a fresh container started as above, run:

```sh
/static_transform_publisher --discover-peers --frame-id map --child-frame-id lidar \
  --x 1.25 --y -2 --z 3 &
publisher=$!
sleep 2
read_tf() (
  export PYTHONUNBUFFERED=1
  exec ros2 topic echo /tf_static tf2_msgs/msg/TFMessage --no-daemon \
    --qos-reliability reliable --qos-durability transient_local
)
read_tf > /tmp/tf-first & first=$!
sleep 3
read_tf > /tmp/tf-second & second=$!
sleep 10
grep -c '^---$' /tmp/tf-first /tmp/tf-second
kill "$publisher" "$first" "$second"
```

Each reader should print one `map` → `lidar` transform with the same
timestamp. The counts should stay at one while both readers are running.
