# Subscription topic statistics

Use one `bros.topic_statistics.SubscriptionTopicStatistics` per subscription.
Construct it with the node's unqualified name. After
`subscription.take_with_info()` returns `(message, info)`, call
`collector.record(info.source_timestamp_ns)` at delivery. The source timestamp
is in Unix-epoch nanoseconds, with `0` meaning unavailable. `new`, `record`,
and `finish_window` read wall time through the injectable `std.sys.Clock` service.

Call `finish_window` on your reporting schedule. It returns the
`message_age` and `message_period` reports, in that order, as two typed
`bros.statistics_msgs.msg.MetricsMessage` values. To use the Lyrical reporting
defaults, call it once per second and publish both reports on `/statistics`.
The caller owns the timer, publisher, and delivery hook.
See the [live subscription example](../examples/topic_statistics/README.md)
for wiring and a two-peer stock ROS 2 run.

- **Age:** receive time minus middleware source timestamp. A zero source or
  receive timestamp skips the age measurement. A future source can give a
  negative age.
- **Period:** time since the previous delivery, including across window
  boundaries. The first delivery establishes the baseline; a zero receive
  time is Lyrical's unset baseline.
- Both metrics report milliseconds. Each window emits average, maximum,
  minimum, sample count, and population standard deviation. A singleton has
  zero standard deviation. An empty metric has count zero and NaN for the
  other four values.

The collector follows Lyrical's [`libstatistics_collector` implementation][collector].
`MetricsMessage` and its nested `StatisticDataPoint` both implement
`bros.Message` using little-endian CDR1.

[collector]: https://github.com/ros-tooling/libstatistics_collector/tree/7ce1d52494c52ba20fc38ad4f72d006d40346135
