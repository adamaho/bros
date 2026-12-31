# Live subscription statistics

`statistics_listener` subscribes to `std_msgs/msg/String` on `/chatter` and
passes each delivered sample to an injected
[`SubscriptionTopicStatistics`](../../topic_statistics/README.md) collector.
It runs ten one-second windows and publishes both reports on `/statistics`
as `statistics_msgs/msg/MetricsMessage` with reliable, volatile QoS.

The example reads the writer's middleware source timestamp through
`subscription.take_with_info()`. Samples without a source timestamp still
contribute to `message_period`. A window with no stamped samples has a
`message_age` sample count of `0` and NaN for the other age statistics.

The example takes one sample per poll and sleeps 10 ms between polls.
That limits throughput to roughly 100 samples per second. Scheduling
and processing time can extend the one-second windows.

From the repository root, build and run with simultaneous stock ROS 2
Lyrical publisher and subscriber:

```sh
mkdir -p .blood
blood build topic_statistics.main -o .blood/topic-statistics
docker run --init --rm --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/topic-statistics:/topic-statistics:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
set -eu
PYTHONUNBUFFERED=1 ros2 topic echo --no-daemon --qos-profile default \
  /statistics statistics_msgs/msg/MetricsMessage &
observer=$!
ros2 topic pub -r 10 -w 1 --max-wait-time-secs 8 \
  /chatter std_msgs/msg/String '{data: "hello from ROS"}' >/dev/null &
talker=$!
trap 'kill "$observer" "$talker" 2>/dev/null || true' EXIT
/topic-statistics
kill -0 "$observer" "$talker"
SH
```

The two stock peers use DDS slots 0 and 1, and the example uses slot 2.
After discovery, look for `measurement_source_name: statistics_listener`,
`unit: ms`, and `message_period` reports with `data_type: 1` (average) near
100 ms and `data_type: 5` (sample count) near 10 per window. Timing varies
with discovery and polling. With the stock Fast DDS publisher, look for
`message_age` reports with finite millisecond values and nonzero counts
once the subscription is receiving samples.
