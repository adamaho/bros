# Requested deadline misses

`deadline_listener` subscribes to `std_msgs/msg/String` on `/deadline_chatter`
with best-effort, volatile QoS and a 250 ms requested deadline. It prints a
received sample, takes the requested deadline status during a quiet interval,
then confirms that another sample arrives. It exits with an error if this
sequence does not complete within 10 seconds.

A compatible publisher must offer a deadline of 250 ms or less. This test
offers 250 ms but publishes at 1 Hz, deliberately missing that deadline.
The stock `ros:lyrical-ros-base` CLI does not accept `--qos-deadline`. The
command below uses a Fast DDS writer profile for the finite offer and runs
the unmodified `ros2 topic pub` in the same isolated container as the listener.

From the repository root:

```sh
mkdir -p .blood
blood build deadline_listener.main -o .blood/deadline-listener
docker run --init --rm --pull never --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/deadline-listener:/deadline-listener:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
cat >/tmp/deadline.xml <<'XML'
<profiles xmlns="http://www.eprosima.com/XMLSchemas/fastRTPS_Profiles">
  <data_writer profile_name="deadline_talker" is_default_profile="true">
    <qos>
      <deadline><period><sec>0</sec><nanosec>250000000</nanosec></period></deadline>
    </qos>
    <historyMemoryPolicy>PREALLOCATED_WITH_REALLOC</historyMemoryPolicy>
  </data_writer>
</profiles>
XML
FASTDDS_DEFAULT_PROFILES_FILE=/tmp/deadline.xml RMW_FASTRTPS_USE_QOS_FROM_XML=1 \
  ros2 topic pub -r 1 -w 1 --max-wait-time-secs 8 --qos-profile sensor_data \
  /deadline_chatter std_msgs/msg/String '{data: "hello from ROS"}' &
talker=$!
trap 'kill "$talker" 2>/dev/null || true' EXIT
/deadline-listener
SH
```

Look for these listener lines in order (counts can vary with timing):

```text
Received: hello from ROS
Requested deadline missed: total_count=1, total_count_change=1
Received after deadline miss: hello from ROS
```
