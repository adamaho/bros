# TF2 frame graph service client

This Blood probe calls the `/tf2_frames` service exposed by stock Lyrical
`tf2_tools/view_frames`. It checks that the response describes a static
`probe_map` → `probe_base` transform published by stock `tf2_ros`.

Use `--burger` to call the [live Burger FrameGraph server](../frame_graph_server/README.md#live-burger-simulator)
and verify topology, rates, and an advancing dynamic transform stamp.

```sh
mkdir -p .blood
blood build frame_graph_client.main -o .blood/frame_graph_client
docker run --init --rm --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/frame_graph_client:/probe:ro" \
  ros:lyrical-ros-base bash -ec '
    /opt/ros/lyrical/lib/tf2_tools/view_frames --wait-time 20 >/tmp/view-frames.log 2>&1 &
    viewer=$!
    trap "kill -TERM $viewer 2>/dev/null || true" EXIT
    for ((i = 0; i < 50; i++)); do
      if grep -q "Listening to tf data" /tmp/view-frames.log; then break; fi
      sleep 0.1
    done
    grep -q "Listening to tf data" /tmp/view-frames.log
    /opt/ros/lyrical/lib/tf2_ros/static_transform_publisher \
      --frame-id probe_map --child-frame-id probe_base &
    publisher=$!
    trap "kill -TERM $viewer $publisher 2>/dev/null || true" EXIT
    sleep 1
    timeout 8s /probe
  '
```
