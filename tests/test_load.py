import os
import signal
import subprocess
import sys
import time

import pytest

from bonfire.load import Load, busy_seconds

# Real processes at zero effort: they start, idle and exit without heating anything.
IDLE_LOAD = """
import sys, time
from bonfire.load import Load
if __name__ == "__main__":
    with Load(cpu_workers=2, gpu=False) as load:
        print(*[p.pid for p in load.processes], flush=True)
        time.sleep(60)
"""
EXIT_DEADLINE = 10


def is_running(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


def wait_until_gone(pids):
    deadline = time.monotonic() + EXIT_DEADLINE
    while any(map(is_running, pids)) and time.monotonic() < deadline:
        time.sleep(0.05)
    return not any(map(is_running, pids))


@pytest.mark.parametrize(("effort", "busy"), [(0.0, 0.0), (0.5, 0.05), (1.0, 0.1)])
def test_busy_share_of_each_cycle(effort, busy):
    assert busy_seconds(effort) == pytest.approx(busy)


def test_leaving_the_load_stops_every_worker():
    with Load(cpu_workers=2, gpu=False) as load:
        pids = [p.pid for p in load.processes]
        assert load.alive()
    assert wait_until_gone(pids)


def test_a_dead_worker_is_noticed():
    with Load(cpu_workers=2, gpu=False) as load:
        load.processes[0].kill()
        load.processes[0].join()
        assert not load.alive()


def test_workers_exit_when_the_main_program_is_killed(tmp_path):
    script = tmp_path / "idle.py"
    script.write_text(IDLE_LOAD)
    main = subprocess.Popen([sys.executable, str(script)], stdout=subprocess.PIPE, text=True)
    pids = [int(pid) for pid in main.stdout.readline().split()]
    assert len(pids) == 2
    main.send_signal(signal.SIGKILL)
    main.wait()
    main.stdout.close()
    assert wait_until_gone(pids)
