This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).
Write all implementation, generators and tests in Blood. Preserve ROS 2 API
contracts. Use Blood services and layers for injectable dependencies.
Use stock ROS only as an external reference or test peer.
Run Blood commands sequentially within each checkout, including `blood lint`.
Integrate reviewed changes directly on dev. No pull requests.
The definition of done includes the complete RViz rewrite in Blood UI (native)
and anomalyco/blood-web (browser) with an original design. See RVIZ.md.
Author application code in Blood. Keep browser runtime
adapters in the upstream framework. Verify visualization and ROS behavior together.
