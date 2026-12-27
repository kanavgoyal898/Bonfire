# Tasks

The backlog for this repo. Add new tasks at the end. Mark a task done in the same PR as the work, with the PR number.

- [x] Standard repo files and CI (#1)
- [x] Heater with plain text output: read temperatures without sudo, run heavy work on the CPU and the GPU, ease off near `--target`, stop after `--minutes`, on serious thermal pressure or on failed readings, and leave no workers behind. Measure the heat output before choosing the compute library, and record the choice in `docs/decisions/`. (#2)
- [x] Live dashboard: case and chip temperature, history graph, effort, time left, and `q` or Ctrl-C to stop (#3)
- [x] Infinite defaults: without options, heat at full effort until `q` (#4)
- [x] Stay awake: prevent idle sleep during a session (#5)
- [x] Start menu: set the target and the minutes at the start of every session in a terminal, with any given options filled in (#6)
- [x] Swift core: control loop, options and dashboard layout as a Swift package next to the Python app (#7)
- [x] Swift Mac access: temperature sensors, thermal pressure and sleep prevention (#8)
- [x] Swift heater: CPU threads and Metal GPU work on random numbers, within 5 W of the Python version (#9)
- [x] Swift command: menu, live dashboard and piped output (#10)
- [x] Switch to Swift: remove Python, update the docs and record the decision in `docs/decisions/` (#11)
- [x] Clear dashboard: a line that says what Bonfire is doing, and the time span under the graph (#14)
- [x] Useful ending: how much the case warmed and how long it took, instead of the last reading (#15)
- [x] Live controls: change the target and the time with the arrow keys, without losing the graph (#16)
- [x] Friendlier menu: show the current case temperature and explain values that do nothing (#17)
- [x] Target on the graph: a labeled line at the height of the target (#18)
- [x] Target always on the graph: mark it however far away it is (#19)
- [x] Global command: document how to run `bonfire` from any folder (#20)
- [x] Uninstall: document how to remove Bonfire entirely (#21)
- [x] Matrix work: A x B + C with square random matrices on both the CPU and the GPU, which grow from 1 x 1 to the largest size for the machine (#22)
