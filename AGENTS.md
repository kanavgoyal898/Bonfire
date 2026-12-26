# AGENTS.md

Instructions for coding agents working in this repo. They add to, and win over, the user's global defaults.

## Project

Bonfire is a small terminal dashboard that warms a cold MacBook by running heavy computation on its CPU and GPU. It is for people using a MacBook with a cold aluminium case.

## Setup

```sh
uv sync
```

## Commands

| Task | Command |
| --- | --- |
| Run | `uv run bonfire` |
| Test | `uv run pytest` |
| Format | `uv run ruff format` |
| Full check (what CI runs) | `uv run ruff check && uv run ruff format --check && uv run pytest` |
| Run the Swift version | `swift run -c release bonfire` |
| Swift full check (what CI runs) | `swift format lint --strict -r Sources tests/BonfireCoreTests tests/FakeBonfire Package.swift && swift test` |

## Layout

- `src/bonfire/`: the application. `cli.py` is the command, `dashboard.py` the live view, `session.py` the control loop, `sensors.py` the macOS readings, `load.py` the worker processes, `awake.py` the sleep prevention.
- `Sources/BonfireCore/`: the Swift version, in progress (see `TASKS.md`). `Session.swift` is the control loop, `Options.swift` the command line, `Layout.swift` the dashboard layout, `Sensors.swift` the macOS readings, `Awake.swift` the sleep prevention, `Heater.swift` the CPU and GPU work, `Terminal.swift` the menu, keys, signals and live view, `Bonfire.swift` the command. `Sources/bonfire/` only starts it.
- `tests/`: the Python tests. The Swift tests are in `tests/BonfireCoreTests/`; `tests/FakeBonfire/` is the real command with fake sensors and no heat, for the terminal tests.
- `docs/decisions/`: decision records.

## Conventions

- Python 3.12, managed with `uv`. Dependencies are pinned to exact versions, and `uv.lock` is committed.
- `--target` and `--minutes` have no upper or lower limits. This is a product decision; do not add any.
- Heating stops for safety in two cases only: macOS reports serious thermal pressure, or temperature readings fail.
- Tests use fake sensors and never heat the machine. Control loop tests use a fake clock; `tests/test_load.py` starts real workers at zero effort to prove that they exit, and `tests/test_terminal.py` runs the real command in a pseudo-terminal the same way.

## Gotchas

- `sensors.py` calls private IOKit functions through `ctypes`. A macOS update can break them; the app then refuses to start instead of heating blind.
- CI runs on Linux, so it cannot reach the real macOS sensors or the GPU. Check those by hand on a Mac and put the result in the PR.
