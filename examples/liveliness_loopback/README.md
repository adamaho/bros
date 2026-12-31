# Liveliness over DDS loopback

## Manual-by-topic

Two Blood processes exchange `std_msgs/msg/String` on `/liveliness_chatter`
over UDP loopback. The writer uses DDS participant slot 0 and the reader uses
slot 1 in domain 0. Both use reliable QoS and a finite one-second
`.ManualByTopic` lease.

1. Both endpoints check that they match exactly once. The reader sees no
   liveliness event or sample at discovery.
2. The writer calls `assert_liveliness()` without publishing. The reader
   observes one live writer and an empty sample queue.
3. The writer stays silent past the lease. It reports exactly one loss and
   verifies there is no repeat event while it remains silent. The reader
   observes the writer move from alive to not alive.
4. The writer calls `publish()` once. The reader observes recovery and receives
   `recovered by write`. Both endpoints check that their original match is
   preserved through the lapse and recovery.

From the repository root, build on Linux and run both processes in the same
isolated Ubuntu container. Neither process needs a ROS installation.

```sh
mkdir -p .blood
blood build liveliness_loopback.main -o .blood/liveliness-loopback
docker run --init --rm --network none -i \
  -v "$PWD/.blood/liveliness-loopback:/liveliness-loopback:ro" \
  ubuntu:26.04 timeout -k 2s 15s sh -se <<'SH'
/liveliness-loopback reader &
reader=$!
trap 'kill "$reader" 2>/dev/null || true' EXIT
/liveliness-loopback writer
wait "$reader"
SH
```

Both processes exit successfully only after their checks pass. The reader
prints these transitions in order; writer lines can interleave:

```text
reader: matched one writer with no data or liveliness event
reader: assertion without data (alive=1, not_alive=0, alive_change=1, not_alive_change=0)
reader: lease expiry (alive=0, not_alive=1, alive_change=-1, not_alive_change=1)
reader: recovery by write (alive=1, not_alive=0, alive_change=1, not_alive_change=-1)
reader: received "recovered by write" on the original match
```

For two independent readers, use the same binary and run:

```sh
docker run --init --rm --network none -i \
  -v "$PWD/.blood/liveliness-loopback:/live:ro" \
  ubuntu:26.04 timeout -k 2s 15s sh -se <<'SH'
/live reader & first=$!
/live reader-two & second=$!
/live writer-many
wait "$first"
wait "$second"
SH
```

The `MultiLoopback` writer on slot 0 waits for both readers before asserting.
The `Loopback` reader on slot 1 and `SharedLoopback` reader on slot 2 must
each observe the same three transitions. The writer still counts one loss
for its single lease.

## Automatic reader with stock Fast DDS

In the pinned Lyrical container, a stock reliable publisher writes one
sample, then stays idle. The configured Blood `Loopback` subscription
checks discovery, delivery, and three seconds of liveliness with a
one-second lease. The harness kills the stock process without discovery
teardown, so the reader must report that the lease expired while the
original match is still present.

Replace `reader-automatic` in the command below with `reader-automatic-shared`
to check `SharedLoopback` or `reader-automatic-multi` to check `MultiLoopback`
with the stock publisher on slot 0 and a second configured slot 2 left idle.

```sh
mkdir -p .blood
blood build liveliness_loopback.main -o .blood/liveliness-loopback
docker run --init --rm --pull never --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -e ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST -e PYTHONUNBUFFERED=1 \
  -v "$PWD/.blood/liveliness-loopback:/live:ro" \
  ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 \
  timeout -k 2s 20s bash -se <<'SH'
ros2 topic pub /liveliness_chatter std_msgs/msg/String '{data: stock}' \
  --once --keep-alive 30 --max-wait-time-secs 8 \
  --qos-liveliness automatic --qos-liveliness-lease-duration-seconds 1 >/tmp/pub.log 2>&1 &
publisher=$!
/live reader-automatic >/tmp/reader.log 2>&1 &
reader=$!
trap 'kill "$publisher" "$reader" 2>/dev/null || true; cat /tmp/pub.log /tmp/reader.log' EXIT
until grep -q 'stock writer stayed alive without samples for three leases' /tmp/reader.log; do
  kill -0 "$publisher" "$reader"
  sleep 0.05
done
kill -KILL "$publisher"
wait "$publisher" 2>/dev/null || true
wait "$reader"
SH
```

## Automatic writer with stock Fast DDS

The Blood writer uses `SharedLoopback` (domain 0, slot 1) with a one-second
automatic lease. Use `writer-automatic` to run the same check with configured
`Loopback`, `writer-automatic-multi` with configured `MultiLoopback`, or
`writer-automatic-discovered` with multicast-discovered `MultiLoopback`.
For the discovered mode, set `ROS_AUTOMATIC_DISCOVERY_RANGE=SUBNET` in the
container command below so the stock peer announces over multicast.
The writer matches a stock Fast DDS subscription on slot 0 and polls
for another three seconds without calling `publish()` or `assert_liveliness()`.
The loopback capture checks for automatic participant messages and advancing
built-in ACKNACK bases from the stock reader. This checks DDS wire receipt;
`ros2 topic echo` does not report subscription liveliness status.

```sh
mkdir -p .blood
blood build liveliness_loopback.main -o .blood/liveliness-loopback
blood build participant_message_capture.main -o .blood/participant-message-capture
docker run --init --rm --pull never --network none -i \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -e ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST -e PYTHONUNBUFFERED=1 \
  -v "$PWD/.blood/liveliness-loopback:/live:ro" \
  -v "$PWD/.blood/participant-message-capture:/capture:ro" \
  ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 \
  timeout -k 2s 20s bash -se <<'SH'
/capture >/tmp/wire.log &
capture=$!
ros2 topic echo --no-daemon /liveliness_chatter std_msgs/msg/String \
  --qos-reliability reliable --qos-liveliness automatic \
  --qos-liveliness-lease-duration-seconds 1 >/tmp/reader.log 2>&1 &
reader=$!
trap 'kill "$capture" "$reader" 2>/dev/null || true; cat /tmp/reader.log' EXIT
until grep -q '^ready$' /tmp/wire.log; do
  kill -0 "$capture" "$reader"
  sleep 0.05
done
/live writer-automatic-shared
kill -0 "$reader"
grep -q '^WLP .*000000010000000000000000$' /tmp/wire.log
awk '$1 == "WLP_ACK" && $2 > 1 && $2 > latest { latest = $2; ++advances }
     END { print "Advancing participant-message ACKs:", advances; exit !(advances >= 4) }' /tmp/wire.log
test ! -s /tmp/reader.log
SH
```

### Two independent stock readers

`writer-automatic-many` configures reader slots 0 and 2.
`writer-automatic-many-discovered` starts with no configured peers and admits
both through loopback SPDP multicast. Each mode requires two publication
matches, then polls for three one-second leases with both matches intact.

Build the writer and capture tool as above. Run each mode in a fresh isolated
container with two independent `ros2 topic echo --no-daemon` processes. Wait
for the Blood writer to announce from slot 1 (UDP metatraffic port 7412)
before starting either reader so Fast DDS allocates slots 0 and 2. The
configured run uses `LOCALHOST`; the discovered run uses `SUBNET` to enable
multicast inside the isolated namespace.

```sh
for mode in writer-automatic-many writer-automatic-many-discovered; do
  range=LOCALHOST
  if [ "$mode" = writer-automatic-many-discovered ]; then range=SUBNET; fi
  docker run --init --rm --pull never --network none -i \
    -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
    -e ROS_AUTOMATIC_DISCOVERY_RANGE="$range" -e PYTHONUNBUFFERED=1 -e MODE="$mode" \
    -v "$PWD/.blood/liveliness-loopback:/live:ro" \
    -v "$PWD/.blood/participant-message-capture:/capture:ro" \
    ros@sha256:fcc6bb91c41241d25100fd7129cc3d290de08d43befef14f6fa091c7ff4bfed5 \
    timeout -k 2s 20s bash -se >".blood/$mode.wire" <<'SH' || exit
/capture --liveliness-streams >/tmp/wire.log &
capture=$!
trap 'kill $(jobs -pr) 2>/dev/null || true; cat /tmp/wire.log; cat /tmp/reader-*.log >&2 2>/dev/null' EXIT
until grep -q '^ready$' /tmp/wire.log; do
  kill -0 "$capture"
  sleep 0.05
done
/live "$MODE" >&2 &
writer=$!
until grep -q '^SPDP_WIRE 7412 ' /tmp/wire.log; do
  kill -0 "$writer" "$capture"
  sleep 0.05
done
for reader in first second; do
  ros2 topic echo --no-daemon /liveliness_chatter std_msgs/msg/String \
    --qos-reliability reliable --qos-liveliness automatic \
    --qos-liveliness-lease-duration-seconds 1 >"/tmp/reader-$reader.log" 2>&1 &
  if [ "$reader" = first ]; then first=$!; else second=$!; fi
done
wait "$writer"
kill -0 "$first" "$second" "$capture"
kill "$capture"
wait "$capture" 2>/dev/null || true
test ! -s /tmp/reader-first.log
test ! -s /tmp/reader-second.log
awk '
  $1 == "SPDP_WIRE" && $2 == 7412 { writer = substr($5, 17, 24) }
  $1 == "PUBLICATION_STREAM" && $2 == writer && $4 == "rt/liveliness_chatter" { publication = $3 }
  $1 == "SUBSCRIPTION_STREAM" && $4 == "rt/liveliness_chatter" { readers[$2] = 1 }
  $1 == "WLP" && $2 == writer { sent[$3, $4] = 1; sequences[$4] = 1 }
  $1 == "WLP_ACK" && $4 == writer && $2 > 1 && $2 > latest[$3] {
    latest[$3] = $2; ++advances[$3]
  }
  $1 == "USER_DATA" && $2 == writer { samples[$3] = 1 }
  END {
    ok = writer != "" && publication != "" && !samples[publication]
    for (reader in readers) {
      ++count
      print reader, "advancing ACK bases:", advances[reader] + 0, "latest base:", latest[reader] + 0
      if (advances[reader] < 4) ok = 0
    }
    for (sequence in sequences) {
      receipts = 0
      for (reader in readers)
        if (sent[reader, sequence] && latest[reader] > sequence + 0) ++receipts
      if (receipts == 2) ++shared
    }
    print "Shared assertion sequences acknowledged by both:", shared + 0
    exit !(ok && count == 2 && shared >= 4)
  }
' /tmp/wire.log >&2
SH
done
```

Each `.wire` file records the assertion sequence number and destination prefix,
and the ACKNACK base and source prefix. The check counts strictly advancing
bases separately for the two discovered subscription prefixes and requires
at least four of the same assertion sequence numbers to have been sent to
and cumulatively acknowledged by both. It also checks for zero DATA or
DATA_FRAG from the `/liveliness_chatter` writer entity; DDS graph traffic is
still expected.
