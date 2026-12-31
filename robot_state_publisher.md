# Robot state publisher

`bros.robot_state_publisher.RobotStatePublisher` publishes transforms from a
parsed `bros.urdf.Tree` using the caller's `bros.Transport` layer. Construct it
with a `bros.Node`, tree, `Options`, and a startup stamp. Construction publishes
one transient-local `/tf_static` snapshot. Keep the instance alive for late
subscribers, then call `destroy` to remove its endpoints.

Drive `poll` from the application loop with the current ROS time in signed
nanoseconds (for example, from `bros.time.Clock.now_ns`). Each call takes at most
one sample from relative `joint_states` with sensor-data QoS. It returns `true`
if it published on `/tf`. A name/position count mismatch or a `nanosec` field
of 1,000,000,000 or more is dropped, even with `ignore_timestamp`.
Construction rejects the same invalid `nanosec` field in the startup stamp.
Names outside the tree are ignored for both TF and gating. Samples with no
tree joints are dropped; fixed joints in the tree can participate in gating
but produce no moving edges.

The default `publish_frequency` is 20 Hz. The interval is truncated to whole
milliseconds, and the sample stamp must meet the interval relative to the
earlier of the current clock and the least recent publication time among
tree joints in the sample. As in Lyrical, this means future-dated samples
can pass the gate repeatedly. Use the same clock for joint stamps and `poll`.
Tree joints start at time
zero, and a backward jump in the supplied clock clears the history, even on
an idle poll or a poll that drops an invalid sample. With `ignore_timestamp`,
there is no publish history and the gate is bypassed even for zero or
out-of-order stamps.
Outgoing moving transforms always carry the original sample stamp.
`frame_prefix` is prepended verbatim to both frame IDs on both TF topics; use
`"burger/"`, for example, to insert a separator.

The tree and options are set at construction. This library does not manage
`robot_description` parameters or topics and supports the joint kinds accepted
by `bros.urdf`.

## Mimic joints

In `<mimic joint="driver" multiplier="-2" offset="0.5"/>`, the follower's
position is `driver_position * multiplier + offset`. The multiplier defaults
to `1` and the offset to `0`. A source may appear anywhere in the URDF.
Coefficients must be finite, and the loader rejects duplicate mimic elements,
unknown sources, and cycles (including self-reference). Validation uses the
existing URDF joint count limit and walks dependencies without recursion.

Each sample starts with its explicit positions. The first value for a name
wins, including when a follower is explicitly supplied. A follower with no
explicit value is derived only if its source has a position in the same sample.
An explicit follower position can also drive its own followers. Derived
positions do not affect the timestamp gate or publish history, and no
positions carry over between samples. A fixed joint still only emits a
static edge, even if it has a mimic declaration; a sampled or derived value
for a fixed joint can supply a follower.

Stock Lyrical `robot_state_publisher` 3.5.6 uses the same defaults, formula,
and explicit-position precedence. It visits mimic joints once in joint name
order, so a chain member can be omitted when it sorts before its source. For
example, if `a_early` and `zz_late` both mimic `z_mid`, and only `z_mid`'s
driver is sampled, stock publishes `z_mid` and `zz_late` but skips `a_early`.
Blood resolves the entire chain in dependency order and still publishes TF
edges in joint name order. Stock Lyrical `check_urdf` accepts missing mimic
sources, self-references, and cycles; Blood rejects them at load time.
