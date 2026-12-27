# 0001: MLX for GPU heat, plain Python for CPU heat

- Date: 2026-12-26
- Status: Superseded by 0002
- PR: #2

## Context

Bonfire needs heavy work for both the CPU and the GPU. Python cannot reach the GPU without a library, and every dependency makes the install larger.

Whole-system power was read from the `PSTR` sensor on an M3 Pro (11 CPU cores) with macOS 27.2.1. Each load ran alone for about 4 seconds, in two rounds, the second in reverse order.

| Load | Round 1 | Round 2 |
| --- | --- | --- |
| Idle | 8.3 W | 5.1 W |
| Python loop, 11 processes | 47.4 W | 32.2 W |
| NumPy matrix product, 1 process | 11.2 W | 20.8 W |
| NumPy matrix product, 11 processes | 35.2 W | 36.4 W |
| MLX matrix product on the CPU | 27.8 W | 22.1 W |
| MLX matrix product on the GPU | 50.6 W | 50.4 W |
| MLX on the GPU and NumPy, 11 processes | 68.4 W | 56.7 W |
| MLX on the GPU and Python loop, 11 processes | 72.8 W | 57.8 W |

The CPU rows differ by up to 15 W between rounds, so small differences between them mean nothing.

## Options

### 1. MLX on the GPU, a Python loop on the CPU

- For: the most heat measured, with one dependency.
- Against: MLX needs Apple silicon.

### 2. MLX on the GPU, NumPy on the CPU

- For: a more typical heavy computation.
- Against: a second dependency, with no gain beyond the noise.

### 3. CPU only

- For: no dependencies.
- Against: about 32 to 47 W, against 57 to 73 W with the GPU.

## Decision

Option 1. The GPU adds clearly more heat than the noise, and NumPy does not beat a plain loop.

## Consequences

- MLX and its Metal library take most of a 273 MB environment that also held NumPy.
- Bonfire does not run on Intel Macs.
- These are short runs on one Mac. Measure again before changing the load.
