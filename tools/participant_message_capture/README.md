# Capture stock Fast DDS participant liveliness

The Blood capture tool prints loopback IPv4 UDP traffic as hex: full RTPS
datagrams for `WLP` and `WLP_ACK` (the latter also prints the ACKNACK base),
and serialized DATA payloads for `SPDP`, `PUBLICATION`, and `SUBSCRIPTION`.
It uses Linux packet sockets (`CAP_NET_RAW`). Run it with
disposable stock peers in an isolated container. Only the stock peers
participate in DDS discovery and liveliness.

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
