# ROS 2 standard services example

The example runs for 30 seconds on DDS domain 0. `Handlers.Demo` starts
disabled. Supply a different `Handlers` layer to replace the typed handlers
without changing DDS setup or request/reply handling.

| Service | Type | Server request/reply slots | Behavior |
| --- | --- | --- | --- |
| `/blood_standard_services/reset` | `std_srvs/srv/Empty` | 1/2 | Restore the initial disabled state. |
| `/blood_standard_services/enable` | `std_srvs/srv/SetBool` | 3/4 | Set the state to `data` and return `success=true` with `enabled` or `disabled`. |
| `/blood_standard_services/status` | `std_srvs/srv/Trigger` | 5/6 | Return `success=true` with the current state as `enabled` or `disabled`. |

Malformed requests are discarded. When a response is temporarily
unavailable, the server retries the encoded response on the next two
polls without rerunning its handler.

Build from the repository root:

```sh
mkdir -p .blood
blood build standard_services.main -o .blood/standard-services
```

## Stock ROS 2 Lyrical

Run one stock Fast DDS caller at a time on slot 0.

```sh
docker run --init --rm -i --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/standard-services:/standard-services:ro" \
  ros:lyrical-ros-base bash -seo pipefail <<'SH'
/standard-services &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT

call() {
  timeout 6s ros2 service call --timeout 5 "/blood_standard_services/$1" \
    "std_srvs/srv/$2" "$3"
}

call status Trigger '{}' | grep -F "success=True, message='disabled'"
call enable SetBool '{data: true}' | grep -F "success=True, message='enabled'"
call status Trigger '{}' | grep -F "success=True, message='enabled'"
call reset Empty '{}' | grep -F 'std_srvs.srv.Empty_Response()'
call status Trigger '{}' | grep -F "success=True, message='disabled'"
SH
```

## Blood client

Start the server with `--blood-peer`. The client reuses request/reply slots
13/14 for sequential calls. Its probe checks `disabled → enabled → disabled`
through the same service sequence as the stock client.

```sh
docker run --init --rm --network none \
  -v "$PWD/.blood/standard-services:/standard-services:ro" \
  ubuntu:26.04 bash -ec '
    /standard-services --blood-peer &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT
    /standard-services --client
  '
```
