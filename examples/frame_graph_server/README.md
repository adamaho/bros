# TF2 frame graph server

`bros.tf.FrameGraphServer` serves snapshots of the supplied `bros.tf.Buffer`
using the installed `tf2_msgs/srv/FrameGraph` binding. This example fills the
buffer from `/tf` and `/tf_static` and serves `/tf2_frames`. It uses domain 0:
service slot 1, listener slot 2, and a stock peer on slot 0. Its fixed loopback
routing is for this example; publishers and callers run sequentially below
so each can take slot 0.

### Stock Lyrical comparison

Build the server and run the same stock ROS 2 commands against both it and
stock `tf2_tools/view_frames` in separate network-isolated containers.

```sh
mkdir -p .blood
blood build frame_graph_server.main -o .blood/frame-graph-server
for peer in stock blood; do
  docker run --rm --init --pull never --network none \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -e FRAME_GRAPH_PEER="$peer" \
    -v "$PWD/.blood/frame-graph-server:/frame-graph-server:ro" \
    ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 bash -ec '
      if [ "$FRAME_GRAPH_PEER" = stock ]; then
        /opt/ros/lyrical/lib/tf2_tools/view_frames --wait-time 25 &
      else
        /frame-graph-server &
      fi
      server=$!
      trap "kill $server 2>/dev/null || true" EXIT
      timeout 8s ros2 service call /tf2_frames tf2_msgs/srv/FrameGraph "{}"

      timeout 8s ros2 topic pub --once --keep-alive 2 --qos-durability transient_local \
        /tf_static tf2_msgs/msg/TFMessage \
        "{transforms: [{header: {frame_id: probe_map, stamp: {sec: 9}}, child_frame_id: probe_base, transform: {rotation: {w: 1.0}}}]}"
      timeout 8s ros2 topic pub --once /tf tf2_msgs/msg/TFMessage \
        "{transforms: [
          {header: {frame_id: probe_base, stamp: {sec: 2}}, child_frame_id: probe_tip, transform: {rotation: {w: 1.0}}},
          {header: {frame_id: probe_base, stamp: {sec: 4}}, child_frame_id: probe_tip, transform: {rotation: {w: 1.0}}},
          {header: {frame_id: probe_map, stamp: {sec: 3}}, child_frame_id: one_sample, transform: {rotation: {w: 1.0}}}
        ]}"
      timeout 8s ros2 service call /tf2_frames tf2_msgs/srv/FrameGraph "{}"
    '
done
```

With Lyrical tf2 0.45.12 and Fast DDS, the stock CLI got `[]` from both
servers on the first call. The second response matched for every field
after normalizing YAML quotes. Both reported `broadcaster: default_authority`
for these edges:

| Child | Parent | Rate (Hz) | Oldest (s) | Most recent (s) | Buffer length (s) |
| --- | --- | ---: | ---: | ---: | ---: |
| `probe_base` | `probe_map` | 10000.000 | 0.000000 | 0.000000 | 0.000 |
| `probe_tip` | `probe_base` | 1.000 | 2.000000 | 4.000000 | 2.000 |
| `one_sample` | `probe_map` | 10000.000 | 3.000000 | 3.000000 | 0.000 |

Compare the YAML by child key: quoting and order are presentation details.
Like stock Lyrical's service, the default reply omits `transform_delay`.
Pass a `bros.time.Clock` to `FrameGraphServer.poll` to add delay on the
same ROS clock as the transforms (a zero reading omits the field).

The broadcaster field uses the stock Python listener's fallback, since
`TFMessage` does not carry publisher authority. Statistics describe the
Blood buffer's retained samples: equal stamps replace each other, dynamic
reparenting and static/dynamic changes are rejected, and standalone roots
are omitted. These rules can produce a different graph or sample count from
stock BufferCore for those inputs.

The loopback service sends one unfragmented UDP reply; a graph too large
for one datagram cannot be returned over this transport.
