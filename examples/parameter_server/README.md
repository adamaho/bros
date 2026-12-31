# Standalone ROS 2 parameter server

The Blood server exposes all six ROS 2 parameter services under
`/blood_parameters`. It polls for 30 seconds, then closes its sockets. The
server uses DDS domain 0 and local participant slots 1–12 (one request/reply
pair per service). It expects one stock Fast DDS participant at slot 0, so
run the stock CLI calls sequentially in the same container.

| Parameter | Initial value | Access |
| --- | --- | --- |
| `camera.enabled` | `true` (bool) | Writable |
| `camera.rate` | `30` (integer) | Writable |
| `camera.gain` | `1.25` (double) | Writable |
| `camera.model` | `"demo"` (string) | Read-only |

Build from the repository root:

```sh
mkdir -p .blood
blood build parameter_server.main -o .blood/parameter-server
```

Run the server and call it with the stock ROS 2 Lyrical CLI over loopback:

```sh
docker run --rm --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/parameter-server:/parameter-server:ro" \
  ros:lyrical-ros-base bash -ec '
    /parameter-server &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT

    call() {
      timeout 5s ros2 service call --timeout 4 "/blood_parameters/$1" \
        "rcl_interfaces/srv/$2" "$3"
    }

    call get_parameters GetParameters "{names: [camera.enabled, camera.rate, camera.gain, camera.model]}"
    call list_parameters ListParameters "{prefixes: [camera], depth: 1}"
    call get_parameter_types GetParameterTypes "{names: [camera.enabled, camera.rate, camera.gain, camera.model]}"
    call describe_parameters DescribeParameters "{names: [camera.model]}"
    call set_parameters_atomically SetParametersAtomically \
      "{parameters: [{name: camera.rate, value: {type: 2, integer_value: 60}}, {name: camera.gain, value: {type: 3, double_value: 2.5}}]}"
    call set_parameters SetParameters \
      "{parameters: [{name: camera.enabled, value: {type: 1, bool_value: false}}, {name: camera.model, value: {type: 4, string_value: changed}}]}"
    call get_parameters GetParameters "{names: [camera.enabled, camera.rate, camera.gain, camera.model]}"
    wait "$server"
  '
```

Expect the initial values above, then four names under the `camera` prefix,
type IDs `[1, 2, 3, 4]`, and a read-only descriptor for `camera.model`. The
atomic call succeeds, updating both rate and gain. The ordinary set succeeds
for `camera.enabled` and rejects `camera.model`. The final get returns
`false`, `60`, `2.5`, and `"demo"`, in that order.
