# Robot state publisher

`bros.robot_state_publisher.RobotStatePublisher` publishes transforms from a
parsed `bros.urdf.Tree` using the caller's `bros.Transport` layer. Construct it
with a `bros.Node`, tree, `Options`, and a startup stamp. Construction publishes
one transient-local `/tf_static` snapshot. Keep the instance alive for late
subscribers, then call `destroy` to remove its endpoints.

Drive `poll` from the application loop with the current ROS time in signed
nanoseconds (for example, from `bros.time.Clock.now_ns`). Each call takes at most
one sample from relative `joint_states` with sensor-data QoS. It returns `true`
if it published on `/tf`. A name/position count mismatch is dropped. Unknown
and fixed joint names produce no moving edges.

The default `publish_frequency` is 20 Hz. The interval is truncated to whole
milliseconds, and the sample stamp must meet the interval relative to the
least recently published joint in the sample. Unseen names start at time zero,
and a backward jump in the supplied clock clears the history. With
`ignore_timestamp`, the gate is bypassed even for zero or out-of-order stamps.
Outgoing moving transforms always carry the original sample stamp.
`frame_prefix` is prepended verbatim to both frame IDs on both TF topics; use
`"burger/"`, for example, to insert a separator.

The tree and options are set at construction. This library does not manage
`robot_description` parameters or topics and supports the joint kinds accepted
by `bros.urdf`, which currently excludes mimic joints.
