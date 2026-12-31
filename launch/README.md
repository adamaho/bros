# Launch supervision

Resolve `bros.launch.Node` actions with `Node.plan` before starting any children.
`Plan.run()` still runs a single plan, waits, and returns its exit status and
captured output.

To run several plans concurrently, call `bros.launch.Supervisor.start(plans)`
with the native `std.sys.Process` service:

```blood
let supervisor = bros.launch.Supervisor.start(plans)?
defer supervisor.shutdown()
let statuses = supervisor.poll()?
```

- `start` spawns in plan order, passes literal arguments, and returns without
  waiting for readiness or completion. If a spawn fails, it stops and reaps the
  children it already started before reporting the failing plan's zero-based
  index and I/O error. Rollback cannot undo work a child already performed.
- Call `poll` repeatedly at the cadence your application needs. It checks
  every child without waiting, reaps children that have exited, and returns
  their statuses in plan order. `None` means the child was still running when
  checked. An early exit, including a nonzero exit, stays visible on subsequent
  polls and does not stop siblings.
- `shutdown` consumes the supervisor, force-stops remaining children using
  Blood's process-group or process-tree abort support, and reaps the direct
  children. It is required even if `poll` has reported all exit statuses.

Children inherit stdout, stderr, the environment, and the working directory.
Stdin is connected to the null device. Output can interleave. Supervision
requires a native process layer and currently has no output capture, readiness
checks, restarts, parent signal handling, or graceful termination period.
Descendants that escape Blood's process-group or process-tree control are
outside this supervisor's scope.

The native Linux tests cover early exit, shutdown, and startup rollback. A
Docker smoke run on Ubuntu 26.04 with `--network none` supervised `burger_sim`
and `burger_square` together and reaped both with exit code zero. Each
simulator used its own in-memory transport.
