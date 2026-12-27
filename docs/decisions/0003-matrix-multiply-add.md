# 0003: A x B + C with square matrices that grow to fit the machine

- Date: 2026-12-27
- Status: Accepted
- PR: #22

## Context

Since 0002, the CPU multiplied and added random numbers one by one, and the GPU multiplied a random 2048 x 2048 matrix by itself. The owner wants matrix multiplication and addition on both, only with square matrices. Their size starts at 1 x 1 and doubles as far as the machine supports, with no upper limit in the code.

Something has to tell when a machine does not support a size. Memory alone is not enough: long before it runs out, one product takes so long that the screen stutters and Bonfire is slow to ease off or stop. On an M3 Pro, an 8192 x 8192 product took 371 ms on the GPU.

## Options

### 1. Fixed sizes

- For: the least code.
- Against: right for one Mac only.

### 2. Grow until the memory is full

- For: the largest matrices.
- Against: products of many seconds that cannot be stopped, and no memory left for other programs.

### 3. Grow while a product fits in the control cycle of 0.1 seconds

- For: fits any Mac, and a faster one gets larger matrices without a change.
- Against: each session tries one size too many, for about a second.

## Decision

Option 3. Every worker finds its own size when it starts to heat. It doubles the size after two products that fit in the cycle. After two that do not, or when there is no memory for the next size, it returns to the last size and stays there. Two of three products decide, so one hiccup does not.

An M3 Pro settled at 1024 x 1024 on every CPU core and 4096 x 4096 on the GPU in all three runs, 1.1 to 1.3 seconds after the start.

Power with the CPU and the GPU at work, in alternating runs read from the `PSTR` sensor for 4 seconds after 3 seconds of settling. The first three runs of the new load were before a change to how it gets its memory:

| Load | Runs | Mean |
| --- | --- | --- |
| The load of 0002 | 71.9, 60.2, 60.0, 68.7, 67.8 W | 65.7 W |
| Growing matrices | 69.9, 71.2, 70.3, 69.9, 71.3 W | 70.5 W |

The ranges overlap, so the new load is at least as good, and perhaps a few watts better.

## Consequences

- One product can be longer than a worker's share of a cycle at partial effort. The worker then rests in the next cycles until its average matches the effort.
- The screen waits longer for the GPU: 95% of small drawing jobs were done within about 14 ms, against 7 ms with the load of 0002 and 1.3 ms without a load.
- Bonfire uses about 530 MB on an M3 Pro, and 1.6 GB for about a second while it tries the sizes that turn out too large.
- The CPU matrices use memory straight from the system, because Swift's arrays did not give back the memory of the largest size.
- These are short runs on one Mac, and they measure power, not the temperature of the case. Measure again before changing the load.
