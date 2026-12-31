# Blood-to-Blood TF2 lookup

Build both examples from the repository root and run them in the same
network-isolated container. This uses DDS over loopback in domain 0 and
requires no ROS runtime.

```sh
mkdir -p .blood
blood build buffer_server.main -o .blood/buffer-server
blood build lookup_client.main -o .blood/lookup-client
docker run --rm --network none \
  -v "$PWD/.blood/buffer-server:/buffer-server:ro" \
  -v "$PWD/.blood/lookup-client:/lookup-client:ro" \
  ubuntu:26.04 sh -ec '
    /buffer-server --blood-peer &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT
    /lookup-client --blood-peer --cancel-test
  '
```

Expect `identity lookup: succeeded`, `unknown frame: LOOKUP_ERROR`,
`expired lookup: aborted`, and `queued lookup: canceled`. Omit `--cancel-test`
to skip the cancellation check. Omit `--blood-peer` when running either
binary against a stock ROS 2 peer instead.

To send a goal with `bros` instead of the example client, build the CLI
with `blood build bros_cli.main -o .blood/bros` and mount it in the same
network-isolated container as `/bros`. With `/buffer-server --blood-peer`
running, request the sample static transform:

```sh
/bros action send_goal /tf2_buffer_server tf2_msgs/action/LookupTransform \
  '{target_frame: map, source_frame: odom}' --blood-peer
```

Expect `SUCCEEDED`, `error: 0`, and translation `(1.0, 2.0, 3.0)`.

### CLI acceptance-timeout regression

The probe runs the built `bros` CLI against a Blood peer that receives the
goal but withholds its acceptance response. It checks for exit 0 and the
acceptance-timeout message, with no result or cancel request.

```sh
mkdir -p .blood
blood build bros_cli.main -o .blood/bros
blood build buffer_server.acceptance_timeout_probe.main -o .blood/acceptance-timeout-probe
docker run --rm --init --network none \
  -v "$PWD/.blood/bros:/bros:ro" \
  -v "$PWD/.blood/acceptance-timeout-probe:/acceptance-timeout-probe:ro" \
  ubuntu:26.04 /acceptance-timeout-probe /bros
```
