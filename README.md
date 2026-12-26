# Bonfire

A small terminal dashboard that warms a cold MacBook by running heavy computation on its CPU and GPU.

**Status:** in setup. There is nothing to run yet; [TASKS.md](TASKS.md) lists what comes next.

## Development

You need a Mac with [uv](https://docs.astral.sh/uv/) installed.

```sh
git clone https://github.com/kanavgoyal898/Bonfire.git
cd Bonfire
uv sync
uv run ruff check && uv run ruff format --check && uv run pytest
```

The last line is the full check that CI runs on each pull request.
