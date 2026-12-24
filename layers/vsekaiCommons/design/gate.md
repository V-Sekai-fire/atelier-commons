# Gate

This page covers how a step is judged. Read [CORE.md](CORE.md) first: every row of its plan names a gate and a
planted control.

## The gate

A change is done when it passes the gate, not when it compiles. Every change ships a planted control that must
fail in the same run, which catches a gate that always passes.

| Check       | Pass condition                                                                    |
| ----------- | --------------------------------------------------------------------------------- |
| Determinism | Two same-seed runs print a bit-identical `Unseed`, with no fork                   |
| No error    | The run emits no `SevError` trace event                                           |
| Assertion   | The workload's own `expectReport` or `check()` holds                              |
| Vis-check   | The host's area of interest for halo 0 matches the oracle; a planted miss is caught |
| Control     | The planted no-op or `NO_RESUME` control fails in the same run                    |
| Migration   | Node A reports 64, and node B resumes to 128                                      |
| Presence    | Bots see exactly the oracle's peers every tick, on 8 of 8 seeds a level           |
| Late        | The eight situations of "stays right when late" hold; each planted defect fails   |
| Build       | The nix development shell builds; format, tidy, and netphys pass                  |

The presence gate runs in levels: the relay in simulation, then the relay on a real network with loss and
reordering, and then the client. A person in the headset is the last check. That finding is never averaged
into a rate.

The level "stays right when late" is eight faults of the tick, run in the simulator with fault injection on: a
delayed commit, overload, a database stall, a kill in the middle of a span, two holders, an unknown commit
result, a commit that times out and lands late, and a kill between the parts of a split span. Its gates aren't
built yet. See [The situations the rules are checked against](tick.md#the-situations-the-rules-are-checked-against).
