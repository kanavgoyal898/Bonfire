# 0003: A x B + C on both the CPU and the GPU

- Date: 2026-12-27
- Status: Accepted
- PR: #22

## Context

Since 0002, the CPU multiplied and added random numbers one by one, and the GPU multiplied a random matrix by itself. The owner wants matrix multiplication and matrix addition on both.

These are alternating runs on an M3 Pro on battery, read from the `PSTR` sensor for 4 seconds after 3 seconds of settling:

| Load | Before | A x B + C |
| --- | --- | --- |
| CPU alone | 41.1, 40.3, 41.0 W (mean 40.8 W) | 33.0, 33.2, 34.5 W (mean 33.6 W) |
| CPU and GPU | 69.0, 67.6, 63.1 W (mean 66.6 W) | 66.6, 65.7, 65.7 W (mean 66.0 W) |

## Options

### 1. Keep the load of 0002

- For: about 7 W more from the CPU alone.
- Against: the CPU does no matrix product, and the GPU adds no separate matrix.

### 2. A x B + C, with the CPU's matrices in memory

- For: the usual way to multiply matrices, also with Apple's Accelerate.
- Against: the least heat. In one run each, with the CPU alone, two versions with Accelerate drew 22 and 27 W and two handwritten ones 25 and 28 W, where the load of 0002 drew 35 W.

### 3. A x B + C, with the CPU's random numbers made as they are needed

- For: the most heat of the matrix versions, about 30 W in an early form where the load of 0002 drew 34 W. Every number is random and used at once.
- Against: less heat from the CPU alone than option 1.

## Decision

Option 3, the owner's choice. A Bonfire session always uses the CPU and the GPU together, and there the difference is within the noise.

On the CPU, A has 4 rows, B has 16 columns, and both are 20,000 deep. On the GPU, A, B and C are 2048 x 2048, filled with new random numbers for every product.

## Consequences

- The CPU and the GPU do the same kind of work.
- The GPU keeps three matrices of 16 MB instead of two.
- These are short runs on one Mac, and they measure power, not the temperature of the case. Measure again before changing the load.
