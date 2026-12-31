# Standalone ROS 2 parameter server

By default, the Blood server exposes all six ROS 2 parameter services under
`/blood_parameters`. It polls for 30 seconds, then closes its sockets. The
server uses DDS domain 0 and local participant slots 1–12 (one request/reply
pair per service). By default it expects one stock Fast DDS participant at
slot 0. With `--blood-peer`, it expects a Blood client at request slot 13
and reply slot 14. Run CLI calls sequentially in the same container.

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

For the split Blood benchmark on Linux, `--benchmark --socket-wait` wakes on
UDP traffic and falls back to polling after a 10 ms wait. Plain `--benchmark`
still sleeps 100 µs after each poll. See [the measurements](../../BENCHMARKS.md#six-service-tail-latency-follow-up).

## Blood CLI over loopback

Build the Blood CLI from the repository root:

```sh
blood build bros_cli.main -o .blood/bros
```

Start the server with `--blood-peer` and append the same flag to each
`bros param` command. The CLI uses server slot pairs 1/2 for `get`, 3/4
for `set`, 5/6 for `list`, and 11/12 for `describe`.
`dump` calls `list`, then `get` on the same client slots.

```sh
docker run --rm --network none \
  -e ROS_DOMAIN_ID=0 \
  -v "$PWD/.blood/parameter-server:/parameter-server:ro" \
  -v "$PWD/.blood/bros:/bros:ro" \
  ubuntu:26.04 bash -ec '
    /parameter-server --blood-peer &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT

    /bros param get /blood_parameters camera.rate --blood-peer
    /bros param list /blood_parameters --blood-peer
    /bros param dump /blood_parameters --blood-peer
    /bros param describe /blood_parameters camera.model --blood-peer
    /bros param set /blood_parameters camera.rate 60 --blood-peer
    /bros param get /blood_parameters camera.rate --blood-peer
    status=0
    /bros param set /blood_parameters camera.model changed --blood-peer || status=$?
    test "$status" -eq 1
    /bros param get /blood_parameters camera.model --blood-peer
  '
```

Expect rate `30`, the four camera parameter names, a YAML dump with those
values under `/blood_parameters` → `ros__parameters` → `camera`, and a
descriptor with `Read only: true`. Setting rate succeeds and the next `get` prints `60`.
Setting the model fails with a read-only rejection; the final `get` still
prints `demo`.

## Stock ROS 2 Lyrical CLI over loopback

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

To check batch query ordering, pass `{names: [camera.rate, camera.model,
camera.rate]}` to `GetParameters`, `GetParameterTypes` and
`DescribeParameters` before the writes. Stock Lyrical received values
`[30, "demo", 30]`, type IDs `[2, 4, 2]` and three descriptors in request
order. With `{names: [camera.rate, absent]}`, each service returned an
empty sequence. The equivalent local `Node` queries report `NotDeclared`.

### Remap the node and one service

Put server flags before `--ros-args` or after a closing `--`. This example
renames the node to `/robot/cam`, moves only `get_parameters` to
`/read_camera`, and sets `camera.rate` to `42`:

```sh
docker run --rm --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/parameter-server:/parameter-server:ro" \
  ros:lyrical-ros-base bash -ec '
    /parameter-server --ros-args -r __node:=cam -r __ns:=/robot \
      -r "cam:rosservice://~/get_parameters:=/read_camera" -p camera.rate:=42 &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT

    timeout 7s ros2 service call --timeout 4 /read_camera \
      rcl_interfaces/srv/GetParameters "{names: [camera.rate]}"
    timeout 7s ros2 service call --timeout 4 /robot/cam/list_parameters \
      rcl_interfaces/srv/ListParameters "{prefixes: [camera], depth: 1}"

    for old in /robot/cam/get_parameters /blood_parameters/get_parameters; do
      status=0
      timeout 3s ros2 service call --timeout 2 "$old" \
        rcl_interfaces/srv/GetParameters "{names: [camera.rate]}" || status=$?
      test "$status" -eq 124
    done
  '
```

Expect `integer_value=42`, the four original camera parameter names, and
both old `get_parameters` names to time out waiting for a service.

For file overrides, add `--params-file /path/to/camera.yaml` inside the ROS
argument block. The file must be accessible to the server; mount it if running
in Docker. Use the remapped node name as the YAML selector, for example:

```yaml
/robot/cam:
  ros__parameters:
    camera:
      gain: 2.5
```
