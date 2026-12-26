"""Heat: worker processes that keep the CPU and the GPU busy."""

import multiprocessing
import os
import signal
import time

CYCLE_SECONDS = 0.1
STOP_SECONDS = 2
SPIN_STEPS = 10_000
# One product takes a few milliseconds, short enough for the screen to keep drawing.
MATRIX_SIZE = 2048


def busy_seconds(effort: float) -> float:
    """How long a worker computes in each cycle. It sleeps for the rest."""
    return effort * CYCLE_SECONDS


def _spin():
    x = 1.0
    for _ in range(SPIN_STEPS):
        x = x * 1.0000001 + 0.1


def _matrix_product():
    import mlx.core as mx  # Only the GPU worker needs it, and it exists only on macOS.

    a = mx.random.normal((MATRIX_SIZE, MATRIX_SIZE))
    mx.eval(a)
    return lambda: mx.eval(mx.matmul(a, a, stream=mx.gpu))


def _work(effort, parent, gpu):
    # Ctrl-C reaches every process in the terminal; the main program decides when to stop.
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    compute = _matrix_product() if gpu else _spin
    # A killed main program cannot stop its workers, so each one checks that it still has it.
    while os.getppid() == parent:
        start = time.monotonic()
        busy = busy_seconds(effort.value)
        while time.monotonic() - start < busy:
            compute()
        time.sleep(max(0.0, CYCLE_SECONDS - (time.monotonic() - start)))


class Load:
    """Use as a context manager: workers start at zero effort and are gone on exit."""

    def __init__(self, cpu_workers: int, gpu: bool):
        context = multiprocessing.get_context("spawn")
        self._effort = context.Value("d", 0.0)
        self.processes = [
            context.Process(target=_work, args=(self._effort, os.getpid(), on_gpu), daemon=True)
            for on_gpu in [False] * cpu_workers + [True] * gpu
        ]

    def __enter__(self):
        for process in self.processes:
            process.start()
        return self

    def __exit__(self, *_):
        for process in self.processes:
            process.terminate()
        for process in self.processes:
            process.join(STOP_SECONDS)
            if process.is_alive():
                process.kill()
                process.join()

    def set_effort(self, effort: float):
        self._effort.value = effort

    def alive(self) -> bool:
        return all(process.is_alive() for process in self.processes)
