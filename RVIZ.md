# RViz replacement: definition of done

To be complete, bros must ship a ground-up RViz replacement for Linux x86-64
and ROS 2 Lyrical Luth. It must deliver the complete stock workflow in a new,
polished interface. All gates below are required for release.

## Design direction

Give the robot scene most of the screen. Start with a graphite background,
warm gray maps, fine metric grid lines and cyan sensor data. Show stale
geometry as a dashed amber outline with its age. Keep robot identity, domain,
fixed frame and clock visible when panels collapse.

Use a side inspector to trace a layer from publisher to samples to transform
to scene. For example, show whether `/scan` is receiving 12 Hz but missing
a transform at the scan timestamp, or whether advertised and requested QoS
are incompatible. Silence alone cannot establish a QoS mismatch.

For initial pose, preview position, heading and uncertainty before sending.
Support drag and numeric keyboard entry. Show the robot, resolved topic and
frame on review. Cancel sends nothing. Changing the robot, domain or command
frame invalidates the draft. Distinguish a published command from a confirmed
change in localization.

## Stock inventory

Reference: [`ros2/rviz` Lyrical at `4644b8662a9b043b30b480f3260c45fbe08a1d42`][rviz].
Each name below is a class ID suffix; prepend the namespace in its row and
`/`. Match behavior, supported inputs, defaults and user-facing properties for
every entry, including classes outside the default workspace.

| Kind | Namespace | Required class ID suffixes |
| --- | --- | --- |
| Displays (32) | `rviz_default_plugins` | `AccelStamped`, `Axes`, `Camera`, `DepthCloud`, `CameraInfo`, `Effort`, `Grid`, `GridCells`, `FluidPressure`, `Illuminance`, `Image`, `InteractiveMarkers`, `LaserScan`, `Map`, `PointCloud`, `PointCloud2`, `Polygon`, `Pose`, `PoseWithCovariance`, `Range`, `RelativeHumidity`, `RobotModel`, `Temperature`, `TF`, `TwistStamped`, `Marker`, `MarkerArray`, `Odometry`, `PoseArray`, `Path`, `PointStamped`, `Wrench` |
| Display grouping (1) | `rviz_common` | `Group` |
| Tools (8) | `rviz_default_plugins` | `MoveCamera`, `PublishPoint`, `Select`, `SetGoal`, `Measure`, `FocusCamera`, `SetInitialPose`, `Interact` |
| View controllers (6) | `rviz_default_plugins` | `FPS`, `FrameAligned`, `Orbit`, `TopDownOrtho`, `XYOrbit`, `ThirdPersonFollower` |
| Panels (7) | `rviz_common` | `Displays`, `Help`, `Selection`, `Time`, `Tool Properties`, `Transformation`, `Views` |
| Frame transformer (1) | `rviz_common` | `Identity` |
| Frame transformer (1) | `rviz_default_plugins` | `TF` (distinct from the `TF` display) |
| Point cloud transformers (6) | `rviz_default_plugins` | `XYZ`, `Intensity`, `RGB8`, `RGBF32`, `AxisColor`, `FlatColor` |

Sources: [plugin manifest][plugins], [display][displays], [panel][panels],
[frame transformer][transformers] and [point cloud][cloud] registries, and
the [default workspace][default].

## Release gates

- **Blood implementation.** Build the app, renderer, ROS integration,
  extension API, tests and generators in Blood. Use the official
  [Blood UI toolkit](https://github.com/anomalyco/blood/tree/v0.0.28/pkg/ui)
  for the native workspace and experimental
  [`anomalyco/blood-web`](https://github.com/anomalyco/blood-web) for the
  browser. Share the scene model, transforms, selection and command logic.
  Exercise the same fixtures and operator actions on both surfaces. Isolate
  platform access in the UI packages, outside the ROS library. Pin the
  framework and Blood toolchain; disclose which framework-owned JavaScript
  runtime bundles and browser adapters ship, and use them from the pinned
  revision. No bros-authored JavaScript/TypeScript or native app shims,
  Qt/Ogre wrapper, embedded RViz, or stock ROS runtime dependency. Stock ROS
  and RViz serve as external reference and test peers.
- **Configuration and migration.** Open existing Lyrical `.rviz` files,
  including the stock default, with equivalent display trees, properties,
  topics/QoS, frames, tools, panels and saved views. Save, reopen and recover
  those settings; verify stock can reopen exported stock-compatible configs.
  Map portable layout state to the new workspace; report Qt-specific layout
  and unsupported plugin entries without dropping their data. Run existing
  config-based launches with `--display-config`, `--fixed-frame` and ROS
  arguments for namespaces, remaps, parameters and `use_sim_time`. Document the
  launch/CLI mapping and replacement Blood plugin APIs with a working
  third-party port. Document C++/pluginlib source changes and ABI limits;
  native RViz plugin binaries are not supported.
- **Scene and ROS behavior.** Verify geometry, scale, orientation, colors,
  opacity, depth/occlusion and picking against stock for matched scenes.
  Cover URDF visuals/collisions and `package://` meshes, camera calibration
  and overlays, image/cloud encodings, map updates and marker lifecycles
  (including deletes, expiry and frame locking). Verify fixed/target frames,
  `/tf` and late-join `/tf_static`, timestamped transforms and interpolation,
  missing/stale transform diagnostics and recovery, ROS/wall time and the
  Time panel's synchronization modes. Exercise `/clock` pause, resume and
  backward jumps without stale scene state. Verify ROS discovery, type
  matching, QoS defaults and overrides, sensor best effort, latched data via
  transient local, and visible QoS mismatch diagnostics.
- **Interactions and commands.** Verify navigation in every view controller,
  saved-view recall, picking, box selection, inspection, focus, measurement
  and interactive marker initialization, updates, controls, menus and feedback
  to the stock server. Capture commands
  with stock subscribers: `geometry_msgs/msg/PoseStamped` on `/goal_pose`,
  `geometry_msgs/msg/PoseWithCovarianceStamped` on `/initialpose` and
  `geometry_msgs/msg/PointStamped` on `/clicked_point` in the stock workspace.
  Check remapped topics, publisher QoS, fixed-frame IDs, ROS timestamps, pose
  yaw, covariance and picked coordinates. Canceling a gesture, switching tools
  or making an invalid pick must send nothing; preserve one-shot versus
  repeated-tool behavior.
- **Original, accessible workspace.** Deliver a distinct visual design with
  a clear scene-first layout, readable typography, coherent controls and
  useful empty, loading and error states. Make adding a display by topic or
  type, filtering properties, diagnosing TF/QoS, inspecting objects, changing
  views and issuing commands easy to discover and complete. Verify keyboard
  operation, visible focus, labeled controls, screen-reader access to
  controls and scene inspection, and status cues that do not rely on color.
  Check contrast and legibility on laptop and large, high-DPI displays;
  preserve useful panel layouts and shortcuts across sessions.
- **Release evidence.** Publish a pass/fail matrix for every inventory entry
  and gate, with reproducible configs, fixtures, commands and results. Run
  live Lyrical peers and replay a representative robot bag with simulated
  time, TF, maps, images/clouds and markers. Compare native Blood UI and
  browser blood-web separately against stock RViz under matched workloads.
  Record hardware, browser where applicable, revisions, workload
  rates/scene sizes, frame-time percentiles, message-to-render latency, CPU,
  memory and dropped data. Meet published performance budgets set before
  measurement for startup, sustained load and interaction responsiveness.
  Include matched scene captures and workflow recordings. Require human
  sign-off for each running target on rendering fidelity and that the new design
  makes the common workflows clearer and easier than stock.

[rviz]: https://github.com/ros2/rviz/tree/4644b8662a9b043b30b480f3260c45fbe08a1d42
[plugins]: https://github.com/ros2/rviz/blob/4644b8662a9b043b30b480f3260c45fbe08a1d42/rviz_default_plugins/plugins_description.xml
[displays]: https://github.com/ros2/rviz/blob/4644b8662a9b043b30b480f3260c45fbe08a1d42/rviz_common/src/rviz_common/display_factory.cpp
[panels]: https://github.com/ros2/rviz/blob/4644b8662a9b043b30b480f3260c45fbe08a1d42/rviz_common/src/rviz_common/panel_factory.cpp
[transformers]: https://github.com/ros2/rviz/blob/4644b8662a9b043b30b480f3260c45fbe08a1d42/rviz_common/src/rviz_common/transformation/transformation_manager.cpp
[cloud]: https://github.com/ros2/rviz/blob/4644b8662a9b043b30b480f3260c45fbe08a1d42/rviz_default_plugins/src/rviz_default_plugins/displays/pointcloud/point_cloud_transformer_factory.cpp
[default]: https://github.com/ros2/rviz/blob/4644b8662a9b043b30b480f3260c45fbe08a1d42/rviz_common/default.rviz
