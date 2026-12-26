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
case  33.5 C   chip  53.9 C   effort 100%   left 5:00
case  34.1 C   chip  72.6 C   effort 100%   left 2:28
case  34.3 C   chip  73.8 C   effort 100%   left 1:22
Time is up.
```

- **case** is the battery temperature. The battery lies under the palm rests, so it is close to what your hands feel, but it is not the surface itself.
- **chip** is the hottest part of the processor.
- **effort** is how hard Bonfire works. It falls from 100% to 0% over the last degree below the target.

Press Ctrl-C to stop.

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
