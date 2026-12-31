# ROS 2 lifecycle server

This example serves `get_state`, `change_state`, `get_available_states`,
`get_available_transitions`, and `get_transition_graph` under `/blood_lifecycle`.
It starts unconfigured and runs for 30 seconds on DDS domain 0. The callbacks
succeed without doing work. The node publishes every applied edge on
`/blood_lifecycle/transition_event` with reliable, volatile KeepLast(10) QoS.
The node's ROS clock uses wall time in this example.

Build from the repository root:

```sh
mkdir -p .blood
blood build lifecycle_server.main -o .blood/lifecycle-server
blood build bros_cli.main -o .blood/bros
```

## Blood CLI over loopback

Start the server and run the commands sequentially in the same container.
`--blood-peer` makes each CLI command use request/reply slots 13 and 14.
The server uses slots 1–10, with one request/reply pair per service in
the order listed above. `set` queries the available transitions on slots 7/8
before sending the matching transition to `change_state` on slots 3/4.
Both calls reuse client slots 13/14 and share the five-second timeout.

```sh
docker run --rm --network none \
  -e ROS_DOMAIN_ID=0 \
  -v "$PWD/.blood/lifecycle-server:/lifecycle-server:ro" \
  -v "$PWD/.blood/bros:/bros:ro" \
  ubuntu:26.04 bash -ec '
    /lifecycle-server --blood-peer &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT

    /bros lifecycle get /blood_lifecycle --blood-peer
    /bros lifecycle list /blood_lifecycle --blood-peer
    /bros lifecycle set /blood_lifecycle configure --blood-peer
    /bros lifecycle get /blood_lifecycle --blood-peer
    /bros lifecycle set /blood_lifecycle 3 --blood-peer
    status=0
    rejected=$(/bros lifecycle set /blood_lifecycle configure --blood-peer 2>&1) || status=$?
    test "$status" -eq 1
    echo "$rejected"
    test "$rejected" = "Unknown transition requested, available ones are:
- deactivate [4]
- shutdown [7]"
    /bros lifecycle get /blood_lifecycle --blood-peer | grep -Fx "active [3]"
    /bros lifecycle list /blood_lifecycle --all --blood-peer
  '
```

Expect `unconfigured [1]` with `configure` and `shutdown` available, then
`inactive [2]` after configuring. ID `3` activates the node. Configuring again
prints `Unknown transition requested, available ones are:` followed by
`deactivate [4]` and `shutdown [7]`. The lookup exits 1 without sending a change
request, and the node stays `active [3]`. The full graph lists all 25 edges.

## Stock ROS 2 Lyrical caller and observer

Start the observer first so it uses Fast DDS slot 0. Sequential service
callers use slot 1. The Blood server uses slots 2–11 for services and slot 12
for the event publisher.

```sh
docker run --init --rm --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/lifecycle-server:/lifecycle-server:ro" \
  ros:lyrical-ros-base bash -se <<'SH'
PYTHONUNBUFFERED=1 ros2 topic echo --no-daemon --qos-reliability reliable \
  --qos-durability volatile /blood_lifecycle/transition_event \
  lifecycle_msgs/msg/TransitionEvent >/tmp/events.yaml &
observer=$!
sleep 1
/lifecycle-server &
server=$!
trap 'kill "$observer" "$server" 2>/dev/null || true; cat /tmp/events.yaml' EXIT
sleep 2

call() {
  timeout 6s ros2 service call --timeout 5 "/blood_lifecycle/$1" \
    "lifecycle_msgs/srv/$2" "$3"
}

call get_state GetState '{}'
call get_available_states GetAvailableStates '{}'
call get_available_transitions GetAvailableTransitions '{}'
call change_state ChangeState '{transition: {label: configure}}'
call change_state ChangeState '{transition: {id: 3}}'
call change_state ChangeState '{transition: {label: configure}}'
call get_state GetState '{}'
call get_transition_graph GetAvailableTransitions '{}'
sleep 1
kill -0 "$observer"
kill -0 "$server"
test "$(grep -c '^---$' /tmp/events.yaml)" -eq 4
SH
```

The two accepted calls return `success=True`. The second `configure` call
returns `success=False`, leaves the node active, and emits no events. The
observer should print exactly four events in order, with ROS timestamps:

| Transition | Start | Goal |
| --- | --- | --- |
| `configure` (1) | `unconfigured` (1) | `configuring` (10) |
| `transition_success` (10) | `configuring` (10) | `inactive` (2) |
| `activate` (3) | `inactive` (2) | `activating` (13) |
| `transition_success` (30) | `activating` (13) | `active` (3) |
