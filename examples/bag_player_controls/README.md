# ROS 2 bag player controls

The example opens an MCAP playback cursor for one topic and starts paused.
It serves `/rosbag2_player/{pause,is_paused,toggle_paused,resume,play_next}`
for 30 seconds on DDS domain 0, including after the last sample. A successful
`PlayNext` publishes one sample without resuming. It returns `success=false`
when the cursor is running or no sample remains. `Resume` acts immediately;
use the default request (`{}`) for player resume.

To embed the controls, open `bros.bag.playback.PlayerControls` with your node
name and DDS slots. Poll it with your `Cursor` inside the same loop that calls
`Cursor.poll` and `Cursor.step`. Transient reply failures retry the encoded
reply without reapplying the request.

## Verify with stock ROS 2 Lyrical

Build the example and generate the bag with the existing Blood writer probe:

```sh
mkdir -p .blood
blood build bag_player_controls.main -o .blood/bag-player-controls
blood build bag_writer_probe.main -o .blood/bag-writer-probe
.blood/bag-writer-probe > .blood/player-controls.mcap
```

Run one stock Fast DDS caller at a time on slot 0. A Blood subscriber on slot
7 checks that `/mcap_string` stays quiet while paused and receives the stepped
sample after the service call.

```sh
docker run --init --rm -i --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/bag-player-controls:/player:ro" \
  -v "$PWD/.blood/player-controls.mcap:/bag.mcap:ro" \
  ros:lyrical-ros-base bash -seo pipefail <<'SH'
/player /bag.mcap /mcap_string &
player=$!
/player --observe > /tmp/observed &
observer=$!
trap 'kill "$player" "$observer" 2>/dev/null || true' EXIT

call() {
  timeout 6s ros2 service call --timeout 5 "/rosbag2_player/$1" \
    "rosbag2_interfaces/srv/$2" "${3:-"{}"}"
}

call is_paused IsPaused | grep -F 'paused=True'
call pause Pause | grep -F 'Pause_Response()'
for i in {1..80}; do
  if grep -q 'matched and no sample while paused' /tmp/observed; then break; fi
  sleep 0.1
done
grep -Fx 'matched and no sample while paused' /tmp/observed
call play_next PlayNext | grep -F 'success=True'
wait "$observer"
grep -Fx 'received: blood mcap' /tmp/observed
call is_paused IsPaused | grep -F 'paused=True'
call play_next PlayNext | grep -F 'success=False'
call toggle_paused TogglePaused | grep -F 'TogglePaused_Response()'
call is_paused IsPaused | grep -F 'paused=False'
call pause Pause | grep -F 'Pause_Response()'
call resume Resume '{resume_mode: 1}' | grep -F 'return_code=1'
call is_paused IsPaused | grep -F 'paused=True'
call resume Resume | grep -F "return_code=0, error_string=''"
call is_paused IsPaused | grep -F 'paused=False'
SH
```
