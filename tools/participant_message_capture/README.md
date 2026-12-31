# Capture stock Fast DDS participant liveliness

The Blood capture tool prints loopback IPv4 UDP traffic as hex: full RTPS
datagrams for `WLP` and `WLP_ACK` (the latter also prints the ACKNACK base),
and serialized DATA payloads for `SPDP`, `PUBLICATION`, and `SUBSCRIPTION`.
`SPDP_WIRE` lines include the UDP source port,
destination port, DATA flags in decimal, and full RTPS datagram in hex.
It uses Linux packet sockets (`CAP_NET_RAW`). Run it with
disposable stock peers in an isolated container. Only the stock peers
participate in DDS discovery and liveliness.

With `--liveliness-streams`, `WLP` records show automatic assertion DATA as
`WLP <writer-prefix> <destination-prefix> <sequence> <datagram>`.
`WLP_MANUAL` has the same fields for manual-by-participant assertion DATA.
`WLP_ACK` records show `WLP_ACK <base> <reader-prefix> <destination-prefix> <datagram>`.
`WLP_PROBE <reader-prefix> <destination-prefix> <datagram>` identifies a
Fast DDS preemptive ACKNACK with base zero, an empty bitmap and the Final
flag clear. These discovery probes acknowledge no samples.
A missing INFO_DST is printed as `-`. `PUBLICATION_STREAM` and
`SUBSCRIPTION_STREAM` records identify the RTPS source prefix, endpoint entity
ID and DDS topic name; `USER_DATA` records give the source prefix and writer
entity ID for non-builtin DATA and DATA_FRAG. The
[two-reader writer runs](../../examples/liveliness_loopback/README.md#two-independent-stock-readers)
use these records to check a shared assertion stream.

From the repository root, run this on Linux amd64 with the pinned Lyrical
image available locally:

```sh
blood build participant_message_capture.main -o .blood/participant-message-capture
for mode in automatic manual; do
  docker run --rm --init --pull never --network none -i \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -e ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST -e MODE="$mode" \
    -v "$PWD/.blood/participant-message-capture:/capture:ro" \
    -v "$PWD/tools/participant_message_capture/manual.xml:/manual.xml:ro" \
    ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 \
    timeout -k 2s 20s bash -se > ".blood/participant-$mode.log" <<'SH'
/capture &
trap 'kill $(jobs -pr) 2>/dev/null || true' EXIT
sleep 0.2
ros2 topic echo /participant_liveliness std_msgs/msg/String \
  --qos-liveliness automatic --qos-liveliness-lease-duration-seconds 4 >/tmp/sub.log &
sleep 0.5
if [ "$MODE" = manual ]; then
  FASTDDS_DEFAULT_PROFILES_FILE=/manual.xml RMW_FASTRTPS_USE_QOS_FROM_XML=1 \
    ros2 topic pub /participant_liveliness std_msgs/msg/String '{data: reference}' \
      --qos-liveliness system_default --times 10 -r 5 >/tmp/pub.log
else
  ros2 topic pub /participant_liveliness std_msgs/msg/String '{data: reference}' \
    --qos-liveliness automatic --qos-liveliness-lease-duration-seconds 1 \
    --times 8 -r 5 >/tmp/pub.log
fi
sleep 1
SH
done
blood test --engine native participant_liveliness_tests.blood
```

ROS 2's CLI does not expose DDS manual-by-participant directly. The manual
run selects `system_default` so the stock RMW keeps the Fast DDS writer QoS
from `manual.xml`. Stock publishes samples to keep that writer asserted.
The SEDP publication uses `PID_LIVELINESS` kind octet `0` (automatic) or `1`
(manual-by-participant), both with a one-second lease. The corresponding
participant messages use kind octets `00 00 00 01` and `00 00 00 02`.

The stock Fast DDS 3.6.3 messages carry writer entity ID `00 02 00 c2`
and reader ID `00 02 00 c7`, with a CDR_LE empty octet sequence followed
by an extra zero word. Stock SPDP advertises both participant-message
endpoints (mask bits `0x400` and `0x800`) and omits
`PID_BUILTIN_ENDPOINT_QOS`, which defaults the reader to reliable.

The [Blood tests](../../participant_liveliness_tests.blood) use two full
captured WLP datagrams and extracted discovery parameters. They verify the
static codec and discovery metadata only. The stock-only run above does not
exercise Blood as a DDS participant. The [automatic Loopback reader](../../examples/liveliness_loopback/README.md#automatic-reader-with-stock-fast-dds)
and [writer](../../examples/liveliness_loopback/README.md#automatic-writer-with-stock-fast-dds)
examples exercise live discovery and automatic assertions.

## Graceful participant departure

Fast DDS 3.6.3 (`rmw_fastrtps_cpp` 9.4.12, Lyrical) sent these SPDP changes
in a domain-0 capture with `burger_udp` in slot 1:

| Stock process | Advertised discovery port | UDP source port | SPDP sequence | Multicast observation |
| --- | ---: | ---: | ---: | --- |
| `/scan` echo | 7410 (slot 0) | 57159 | 1 | Live DATA (`0x05`) |
| `/scan` echo | — | 57159 | 2 | Disposal DATA (`0x03`) |
| `/map` echo, new GUID prefix | 7410 (slot 0) | 38334 | 1 | Live DATA (`0x05`) |

The disposal had no serialized payload. It carried inline `PID_KEY_HASH`
equal to the participant GUID (`prefix + 00 00 01 c1`) and
`PID_STATUS_INFO` equal to `00 00 00 03` (disposed and unregistered). Stock
sent copies to discovery multicast port 7400 and the simulator's unicast
discovery port 7412. Dynamic `MultiLoopback` handles the multicast copy in
the same queue as the next participant's announcement. It requires the
admitted prefix and multicast UDP source port and a sequence newer than
its last accepted live SPDP. These checks assume trusted local peers;
they do not authenticate the sender. The captured multicast packet is a
[regression fixture](../../dds/multi_participant_admission_tests.blood).

To reproduce the sequential capture:

```sh
mkdir -p .blood
blood build participant_message_capture.main -o .blood/participant-message-capture
blood build burger_udp.main -o .blood/burger_udp
docker run --rm --network none --cap-add NET_RAW \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/participant-message-capture:/capture:ro" \
  -v "$PWD/.blood/burger_udp:/burger:ro" \
  ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 \
  bash -ec '
    /capture >/tmp/spdp.log & capture=$!
    trap "kill $capture 2>/dev/null || true" EXIT
    while ! grep -q ready /tmp/spdp.log; do kill -0 "$capture"; sleep .05; done
    /burger --discover-peers --map --obstacle & sim=$!
    ros2 topic echo --no-daemon --once --timeout 4 --field range_min \
      --qos-reliability best_effort /scan sensor_msgs/msg/LaserScan
    ros2 topic echo --no-daemon --once --timeout 4 --field info.width \
      --qos-reliability reliable --qos-durability transient_local /map nav_msgs/msg/OccupancyGrid
    wait "$sim"
    grep "^SPDP_WIRE " /tmp/spdp.log
  ' >.blood/participant-departure.log
```

At `1b0f6fc` the first echo received a scan and the second echo timed out
without a map width. With disposal handling, the second echo receives the
retained map (`info.width: 82`) on the reused slot. The explicit reliable
and transient-local map QoS requests replay of the startup sample.
In a separate run, killing the scan reader with `SIGKILL` produced no
disposal and the subsequent three-second map echo returned no sample.

### Blood publisher departure observed by stock ROS

At `8d6fb06`, a persistent Lyrical daemon listed a dynamic Blood publisher
while it ran. The first `ros2 topic list` after normal exit no longer showed
the topic. After `SIGKILL`, the first query still showed it. Each topic had
one publisher and no subscribers. These observations concern discovery,
not delivery of the String sample.

Normal exit also unregisters the publisher. To isolate participant disposal,
an experimental CLI build omitted `defer publisher.destroy()?` in
`publish_samples` in `cli/main.blood`. This left the writer registered until
`MultiLoopback` closed. All three topics disappeared by the first query
after exit. Those queries finished 351–494 ms after `wait` returned, including
CLI startup. The [simulated socket test](../../dds/multi_spdp_tests.blood)
separately checks the disposal packet's source, GUID and sequence.

For a negative control, a second experimental build also skipped the
`send_session_packet` call in `close_multi_participant` in
`dds/multi_transport.blood`. Each topic was still listed on the first
query after exit (309–362 ms after `wait` returned). This control used a
fresh container and daemon per topic. Neither build is shipped. The
timings bound when the graph was queried, not the daemon's processing time.

Run the following with the CLI under test mounted at `/bros` inside the
isolated Lyrical container above (`--network none`). Use a persistent daemon
so the second query reads the same graph. Check that the topic appeared
before interpreting its absence.

```sh
set -e
ros2 daemon start
for topic in alpha beta gamma; do
  /bros topic pub "/$topic" std_msgs/msg/String '{data: sample}' \
    --discover-peers --once -w 0 --keep-alive 5 &
  publisher=$!
  for i in {1..8}; do
    ros2 topic list >/tmp/before
    grep -qx "/$topic" /tmp/before && break
  done
  grep -x "/$topic" /tmp/before
  wait "$publisher"
  ros2 topic list >/tmp/after
  if grep -qx "/$topic" /tmp/after; then exit 1; fi
done
ros2 daemon stop
```
