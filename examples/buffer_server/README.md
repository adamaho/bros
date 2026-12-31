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
