import os
import signal
import subprocess
import sys
import time

import pytest

from bonfire import awake

DEADLINE = 10
KEPT_AWAKE = """
import time
from bonfire.awake import keep_awake
with keep_awake():
    print("ready", flush=True)
    time.sleep(60)
"""
needs_macos = pytest.mark.skipif(sys.platform != "darwin", reason="caffeinate is part of macOS")


def wait_until(condition):
    deadline = time.monotonic() + DEADLINE
    while not condition() and time.monotonic() < deadline:
        time.sleep(0.05)
    return condition()


def holds_sleep_off(pid):
    """Whether macOS lists an idle sleep assertion that caffeinate made for this process."""
    listed = subprocess.run(
        ["/usr/bin/pmset", "-g", "assertions"], capture_output=True, check=True, text=True
    ).stdout
    return f"caffeinate asserting on behalf of Process ID {pid}\n" in listed


def test_the_helper_runs_only_during_the_session(tmp_path, monkeypatch):
    record = tmp_path / "record"
    helper = tmp_path / "caffeinate"
    helper.write_text(
        f'#!/bin/sh\necho "$$ $*" > "{record}.new"\nmv "{record}.new" "{record}"\nexec sleep 60\n'
    )
    helper.chmod(0o755)
    monkeypatch.setattr(awake, "CAFFEINATE", str(helper))
    with awake.keep_awake():
        assert wait_until(record.exists)
        pid, *arguments = record.read_text().split()
        assert arguments == ["-i", "-w", str(os.getpid())]
        os.kill(int(pid), 0)
    with pytest.raises(ProcessLookupError):
        os.kill(int(pid), 0)


@needs_macos
def test_macos_stays_awake_until_the_session_ends():
    with awake.keep_awake():
        assert wait_until(lambda: holds_sleep_off(os.getpid()))
    assert wait_until(lambda: not holds_sleep_off(os.getpid()))


@needs_macos
def test_the_mac_may_sleep_again_after_bonfire_is_killed():
    main = subprocess.Popen([sys.executable, "-c", KEPT_AWAKE], stdout=subprocess.PIPE, text=True)
    assert main.stdout.readline() == "ready\n"
    assert wait_until(lambda: holds_sleep_off(main.pid))
    main.send_signal(signal.SIGKILL)
    main.wait()
    main.stdout.close()
    assert wait_until(lambda: not holds_sleep_off(main.pid))
