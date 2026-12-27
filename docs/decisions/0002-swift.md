# 0002: Swift and Metal instead of Python and MLX

- Date: 2026-12-27
- Status: Accepted
- PR: #11

## Context

Bonfire was a Python program with one process per CPU core and MLX for the GPU. Its environment took 283 MB. The owner asked for a move to a low-level language, and for random numbers wherever possible.

The language does not decide the heat; the power that the chip draws does. These are alternating runs of 8 seconds on a charging M3 Pro, read from the `PSTR` sensor after 6 seconds of settling:

| Version | Run 1 | Run 2 | Run 3 | Mean |
| --- | --- | --- | --- | --- |
| Python loop and MLX | 68.9 W | 63.8 W | 65.7 W | 66.1 W |
| Swift, random numbers on the CPU and the GPU | 63.9 W | 60.8 W | 63.4 W | 62.7 W |

## Options

### 1. Stay with Python and MLX

- For: no work, and about 3 W more on average.
- Against: a large environment, and worker processes that need care to stop.

### 2. Swift with Metal

- For: one program of about 200 KB with no dependencies. Threads end with the program. Metal, thermal state and sleep prevention are official Swift interfaces.
- Against: a full rewrite. Building needs Xcode, and CI needs macOS machines.

### 3. C with Metal

- For: as small as Swift.
- Against: Metal has no C interface, so the GPU part needs another language.

## Decision

Option 2. The owner prefers a small native program, and the loss of heat is within the 5 W that the plan allowed.

The CPU makes 32 random numbers per step (xorshift) and calculates with them. The GPU fills a 2048 x 2048 matrix with new random numbers and multiplies it by itself. Other loads were no better: with the same CPU loop, GPU arithmetic, memory copies and random numbers alone drew 44 to 48 W, where the matrix product drew 60 to 67 W.

## Consequences

- There is no Python, `uv` or MLX to install or update.
- The program is about 200 KB, but building it leaves about 81 MB in `.build/`, and Xcode itself is large.
- Sharing a ready-made program with others would need signing with a paid Apple developer account.
- The temperature sensors still use private functions, so a macOS update can break them.
- These are short runs on one Mac. Measure again before changing the load.
