# ROS 2 bag service client

This Blood example calls a stock Lyrical player or recorder over loopback
DDS on domain 0. Build it from the repository root:

```sh
mkdir -p .blood
blood build rosbag2_client.main -o .blood/rosbag2_client
```

The player run checks that playback starts paused, sets the rate to 1.5,
and reads the new rate back.

```sh
docker run --init --rm --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/rosbag2_client:/probe:ro" \
  -v "$PWD/bag/fixtures/none_chunk_crc.mcap:/probe.mcap:ro" \
  ros:lyrical-ros-base bash -ec '
    /opt/ros/lyrical/lib/rosbag2_transport/player --ros-args \
      -p storage.uri:=/probe.mcap -p storage.storage_id:=mcap \
      -p play.start_paused:=true -p play.disable_keyboard_controls:=true \
      -p play.progress_bar_update_rate:=0 &
    player=$!
    trap "kill $player 2>/dev/null || true" EXIT
    timeout 20s /probe
  '
```

The recorder run calls `SplitBagfile` and verifies the resulting
`WriteSplitEvent` on `/events/write_split`.

```sh
docker run --init --rm --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/rosbag2_client:/probe:ro" \
  ros:lyrical-ros-base bash -ec '
    /opt/ros/lyrical/lib/rosbag2_transport/recorder --ros-args \
      -p storage.uri:=/tmp/recording -p storage.storage_id:=mcap \
      -p record.all_topics:=true -p record.disable_keyboard_controls:=true \
      -p record.is_discovery_disabled:=true &
    recorder=$!
    trap "kill $recorder 2>/dev/null || true" EXIT
    timeout 20s /probe --recorder
  '
```
