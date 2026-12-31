# ROS 2 bag player controls

The example opens an MCAP playback cursor for one topic and starts paused.
It serves `/rosbag2_player/{pause,is_paused,toggle_paused,resume,play_next,get_rate,set_rate}`
for 30 seconds on DDS domain 0, including after the last sample. A successful
`PlayNext` publishes one sample without resuming. It returns `success=false`
when the cursor is running or no sample remains. `Resume` acts immediately;
use the default request (`{}`) for player resume.

`GetRate` reports the active rate, initially the plan's configured rate.
`SetRate` takes effect at the current bag-time position, including while
paused, and preserves the playback window. As in stock Lyrical, a nonpositive
rate is rejected. Lyrical also accepts `NaN` and positive infinity while
paused; this cursor rejects all nonfinite rates and rates that would overflow
the remaining delay. A rejected request leaves playback as it was.

To embed the controls, call `bros.bag.playback.PlayerControls.open_with_rate`
with your node name and DDS slots. The original `open` still serves the five
controls on `first_slot` through `first_slot + 4`; `open_with_rate` adds
`GetRate` at `first_slot + 5` and `SetRate` at `first_slot + 6`. Keep
the client and topic participants on separate slots. Poll the controls with
your `Cursor` inside the same loop that calls `Cursor.poll` and `Cursor.step`.
Transient reply failures retry the encoded reply without reapplying the request.

## Verify with stock ROS 2 Lyrical

Build the example and generate the bag with the existing Blood writer probe:

```sh
mkdir -p .blood
blood build bag_player_controls.main -o .blood/bag-player-controls
blood build bag_writer_probe.main -o .blood/bag-writer-probe
.blood/bag-writer-probe > .blood/player-controls.mcap
```

Run one stock Fast DDS caller at a time on slot 0. A Blood subscriber on slot
9 checks that `/mcap_string` stays quiet while paused and receives the stepped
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

The QoS probe bag contains two `/scan` samples 14 seconds apart. Step the first
one while paused, then resume at half speed and speed up during the gap. The
final `PlayNext` fails because the faster rate has already delivered the
second sample.

```sh
.blood/bag-writer-probe --playback-qos > .blood/player-rate.mcap
docker run --init --rm -i --pull never --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/bag-player-controls:/player:ro" \
  -v "$PWD/.blood/player-rate.mcap:/bag.mcap:ro" \
  ros:lyrical-ros-base bash -seo pipefail <<'SH'
/player /bag.mcap /scan &
player=$!
trap 'kill "$player" 2>/dev/null || true' EXIT

call() {
  timeout 6s ros2 service call --timeout 5 "/rosbag2_player/$1" \
    "rosbag2_interfaces/srv/$2" "${3:-"{}"}"
}

call get_rate GetRate | grep -F 'rate=1.0'
call set_rate SetRate '{rate: 0.5}' | grep -F 'success=True'
call play_next PlayNext | grep -F 'success=True'
for rate in 0.0 -1.0 .inf .nan; do
  call set_rate SetRate "{rate: $rate}" | grep -F 'success=False'
done
call get_rate GetRate | grep -F 'rate=0.5'
call resume Resume | grep -F 'return_code=0'
call set_rate SetRate '{rate: 100.0}' | grep -F 'success=True'
call get_rate GetRate | grep -F 'rate=100.0'
call pause Pause | grep -F 'Pause_Response()'
call play_next PlayNext | grep -F 'success=False'
SH
```
