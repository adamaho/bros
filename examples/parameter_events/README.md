# Parameter events from ROS 2 service calls

This Blood server uses `ParameterServer.poll_with_events` to publish updates
from stock ROS 2 Lyrical `SetParameters` and `SetParametersAtomically` callers.
A separate stock subscriber stays running throughout the calls.

From the repository root:

```sh
mkdir -p .blood
blood build parameter_events.main -o .blood/parameter-events
```

```sh
docker run --init --rm --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/parameter-events:/parameter-events:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
set -eu
PYTHONUNBUFFERED=1 ros2 topic echo --no-daemon --qos-profile parameter_events \
  --filter 'm.stamp.sec == 123 or m.node == "/interop/blood_parameters"' \
  /parameter_events rcl_interfaces/msg/ParameterEvent >/tmp/events.yaml &
observer=$!
sleep 1
/parameter-events &
server=$!
trap 'kill "$observer" "$server" 2>/dev/null || true; cat /tmp/events.yaml' EXIT
sleep 2

call() {
  timeout 6s ros2 service call --timeout 5 "/interop/blood_parameters/$1" \
    "rcl_interfaces/srv/$2" "$3"
}

call set_parameters SetParameters \
  '{parameters: [{name: camera.enabled, value: {type: 1, bool_value: false, integer_value: 999}}, {name: camera.model, value: {type: 4, string_value: changed}}, {name: camera.rate, value: {type: 2, integer_value: 45}}]}'
call set_parameters_atomically SetParametersAtomically \
  '{parameters: [{name: camera.rate, value: {type: 2, integer_value: 60}}, {name: camera.gain, value: {type: 3, double_value: 2.5}}]}'
call set_parameters_atomically SetParametersAtomically \
  '{parameters: [{name: camera.rate, value: {type: 2, integer_value: 90}}, {name: camera.model, value: {type: 4, string_value: changed}}]}'

sleep 2
kill -0 "$observer"
kill -0 "$server"
test "$(grep -c '^---$' /tmp/events.yaml)" -eq 3
test "$(grep -c '^node: /interop/blood_parameters$' /tmp/events.yaml)" -eq 3
test "$(grep -c '^  sec: 123$' /tmp/events.yaml)" -eq 3
test "$(grep -c '^  nanosec: 456$' /tmp/events.yaml)" -eq 3
if grep -Eq 'camera\.model|integer_value: (90|999)$' /tmp/events.yaml; then exit 1; fi
SH
```

The observer starts first at DDS slot 0; each sequential stock caller uses
slot 1. The Blood server uses slots 2–13 for services and slot 14 for events.

The ordinary call returns `[true, false, true]` in request order. The first
atomic call succeeds and the second fails because `camera.model` is read-only.
The observer should print exactly these events, in order:

| Event | `changed_parameters`, in order |
| --- | --- |
| 1 | `camera.enabled`: bool (`type: 1`), `false`; inactive `integer_value` is `0` |
| 2 | `camera.rate`: integer (`type: 2`), `45` |
| 3 | `camera.rate`: integer (`type: 2`), `60`; `camera.gain`: double (`type: 3`), `2.5` |

Every event has `node: /interop/blood_parameters`, the example's fixed
stamp `{sec: 123, nanosec: 456}`, and empty `new_parameters` and
`deleted_parameters`. Neither `camera.model` nor the rejected value `90`
appears.
