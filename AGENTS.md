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
| Test | `uv run pytest` |
| Format | `uv run ruff format` |
| Full check (what CI runs) | `uv run ruff check && uv run ruff format --check && uv run pytest` |

## Layout

- `src/bonfire/`: the application.
- `tests/`: the tests.
- `docs/decisions/`: decision records.

## Conventions

- Python 3.12, managed with `uv`. Dependencies are pinned to exact versions, and `uv.lock` is committed.
- `--target` and `--minutes` have no upper or lower limits. This is a product decision; do not add any.
- Heating stops for safety in two cases only: macOS reports serious thermal pressure, or temperature readings fail.
- Tests use fake sensors and fake load. They never heat the machine or read the real clock.

## Gotchas

- CI runs on Linux, so it cannot reach the real macOS sensors or the GPU. Check those by hand on a Mac and put the result in the PR.
