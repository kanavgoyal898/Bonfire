# 0003: A x B + C with square matrices on both the CPU and the GPU

- Date: 2026-12-27
- Status: Accepted
- PR: #22

## Context

Since 0002, the CPU multiplied and added random numbers one by one, and the GPU multiplied a random 2048 x 2048 matrix by itself. The owner wants matrix multiplication and matrix addition on both, only with square matrices, and with the highest possible power of two as their size.

A size is possible here when one product fits in the control cycle of 0.1 seconds. With a longer one, the workers follow a change of effort late, and the screen waits longer for the GPU. These are the slowest products on an M3 Pro with the CPU and the GPU both at work:

| Size | CPU, one product per core | GPU |
| --- | --- | --- |
| 512 | 22 to 54 ms | not measured |
| 1024 | 96 to 272 ms | not measured |
| 2048 | 470 ms | 11 to 17 ms |
| 4096 | not measured | 45 to 50 ms |
| 8192 | not measured | 371 ms |

Power with both at work, in alternating runs read from the `PSTR` sensor for 4 seconds after 3 seconds of settling:

| Load | Runs | Mean |
| --- | --- | --- |
| The load of 0002 | 73.8, 68.9, 66.1 W | 69.6 W |
| A x B + C, 512 on the CPU and 4096 on the GPU | 74.6, 75.7, 75.4 W | 75.2 W |

## Options

### 1. Keep the load of 0002

- For: no work, and more power from the CPU alone: 35 W, where matrix versions drew 22 to 30 W.
- Against: the CPU does no matrix product, and the GPU adds no separate matrix.

### 2. A x B + C with a narrow result on the CPU

- For: its random numbers are made as they are needed, which drew the most power of the matrix versions on the CPU alone.
- Against: the matrices are not square.

### 3. A x B + C with square matrices

- For: the same kind of work on both, and the most power with both at work.
- Against: the GPU is busy for longer at a time.

## Decision

Option 3, the owner's choice: 512 x 512 on every CPU core, with Apple's Accelerate, and 4096 x 4096 on the GPU. All three matrices get new random numbers for every product.

## Consequences

- The screen waits longer for the GPU. With this load, 95% of small drawing jobs were done within 14 ms, against 7 ms with the load of 0002 and 1.3 ms without a load.
- The GPU keeps three matrices of 64 MB, and each CPU core five of 1 MB.
- One product can be longer than a worker's share of a cycle at partial effort. The worker then rests in the next cycles until its average matches the effort. In one run each, 5% effort drew 21 W with these rests and 31 W without, where idle workers drew 11 W.
- The sizes are fixed. On a slower Mac a product can take longer than the cycle.
- These are short runs on one Mac, and they measure power, not the temperature of the case. Measure again before changing the load.
