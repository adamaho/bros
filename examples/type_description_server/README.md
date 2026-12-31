# Type description server

The example parses the `std_msgs/msg/String` source and computes its RIHS01
hash and typed description from the same schema. It serves the description
and `.msg` source on `/demo/schema_demo/get_type_description`. The registry
matches requests by RIHS01 hash, as ROS 2 Lyrical does. It holds at most
`bros.TYPE_DESCRIPTION_MAX_ENTRIES` entries and rejects any registration whose
full reply exceeds the unfragmented DDS service payload limit.

Build from the repository root and call the server using the stock Lyrical CLI:

```sh
mkdir -p .blood
blood build type_description_server.main -o .blood/type-description-server
docker run --rm --network none \
  -e ROS_DOMAIN_ID=0 -e RMW_IMPLEMENTATION=rmw_fastrtps_cpp \
  -v "$PWD/.blood/type-description-server:/type-description-server:ro" \
  ros:lyrical-ros-base bash -ec '
    /type-description-server &
    server=$!
    trap "kill $server 2>/dev/null || true" EXIT
    name=/demo/schema_demo/get_type_description
    type=type_description_interfaces/srv/GetTypeDescription
    hash=RIHS01_df668c740482bbd48fb39d76a70dfd4bd59db1288021743503259e948f6b1a18
    ros2 service call --timeout 5 "$name" "$type" "{type_name: std_msgs/msg/String, type_hash: $hash}"
    ros2 service call --timeout 5 "$name" "$type" "{type_hash: $hash, include_type_sources: false}"
    ros2 service call --timeout 5 "$name" "$type" "{type_name: std_msgs/msg/String}"
  '
```

The first two calls return the description, with source text only in the
first reply. The third returns `Failed to parse type hash`. A well-formed hash
for an unregistered type instead returns `Type not currently in use by this node`.
