# AGENTS.md

Instructions for coding agents working in this repo. They add to, and win over, the user's global defaults.

## Project

Bonfire is a small terminal dashboard that warms a cold MacBook by running heavy computation on its CPU and GPU. It is for people using a MacBook with a cold aluminium case.

## Commands

| Task | Command |
| --- | --- |
| Run | `swift run -c release bonfire` |
| Test | `swift test` |
| Format | `swift format -i -r Sources tests Package.swift` |
| Full check (what CI runs) | `swift format lint --strict -r Sources tests Package.swift && swift test && swift build -c release` |

## Layout

- `Sources/BonfireCore/`: the application. `Bonfire.swift` is the command, `Options.swift` the command line and the keys that change a session, `Setup.swift` the choices before a session, `Terminal.swift` keys, signals and the live view, `Layout.swift` the layout of the setup and the dashboard, `Progress.swift` the gain and the estimate, `Session.swift` the control loop, `Sensors.swift` the macOS readings, `Heater.swift` the CPU and GPU work, `Awake.swift` the sleep prevention.
- `Sources/bonfire/`: only starts the application.
- `tests/BonfireCoreTests/`: the tests. `tests/FakeBonfire/` is the real command with fake sensors and no heat, for the terminal tests.
- `docs/decisions/`: decision records.

## Conventions

- Swift 6 and Apple's own frameworks, with no other dependencies. It runs on macOS 15 or later.
- The heat comes from random numbers wherever possible. This is a product decision.
- `--target` and `--minutes` have no upper or lower limits. This is a product decision; do not add any.
- Heating stops for safety in three cases only: macOS reports serious thermal pressure, temperature readings fail, or the control loop has not checked them for 15 seconds.
- Tests use fake sensors and never heat the machine. Control loop tests use a fake clock; `TerminalTests.swift` runs the real command in a pseudo-terminal with workers at zero effort.

## Gotchas

- `Sensors.swift` calls private IOKit functions, which it looks up by name. A macOS update can break them; the app then refuses to start instead of heating blind.
- CI does not check the real sensors, the GPU work or the heat. Check those by hand on a Mac and put the result in the PR.
- macOS does not tell `Tests/` and `tests/` apart. The directory is `tests/`, and `Package.swift` names it.
- Measure heat with several alternating runs: single runs of the same load differ by 5 W or more.
