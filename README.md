# Bonfire

A small terminal dashboard that warms a cold MacBook by running heavy computation on its CPU and GPU.

**Status:** the heater works and prints plain text. The live dashboard comes next; see [TASKS.md](TASKS.md).

## Install

You need a Mac with Apple silicon and [uv](https://docs.astral.sh/uv/).

```sh
git clone https://github.com/kanavgoyal898/Bonfire.git
cd Bonfire
uv sync
```

## Use

```sh
uv run bonfire                            # heat towards 35 C for 30 minutes
uv run bonfire --target 38 --minutes 60
uv run bonfire --minutes inf              # heat until you press Ctrl-C
```

```
case  34.3 C   chip  54.0 C   effort 100%   left 10:00
case  35.3 C   chip  71.4 C   effort 100%   left 4:56
case  35.4 C   chip  71.2 C   effort 100%   left 0:01
Time is up.
```

- **case** is the battery temperature. The battery lies under the palm rests, so it is close to what your hands feel, but it is not the surface itself.
- **chip** is the hottest part of the processor.
- **effort** is how hard Bonfire works. It falls from 100% to 0% over the last degree below the target.

Press Ctrl-C to stop.

Warming is slow: on an M3 Pro, a 10-minute run at full effort raised the case from 34.3 C to 35.5 C, and it levelled off there. A target above what the Mac can reach keeps it at full effort until the time is up.

## Before you use it

`--target` and `--minutes` have no limits. Bonfire stops by itself only when:

- the time is up,
- macOS reports serious thermal pressure,
- a temperature reading fails, or
- one of its own heating processes ends unexpectedly.

It does **not** stop when you unplug the charger or when the battery gets hot. It drains the battery quickly, and heat ages batteries faster. The Mac can still go to sleep during a session; `caffeinate -i uv run bonfire` prevents that.

## Development

```sh
uv run ruff check && uv run ruff format --check && uv run pytest
```

This is the full check that CI runs on each pull request.
