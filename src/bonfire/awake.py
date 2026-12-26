"""Keep the Mac from going to sleep on its own during a session."""

import contextlib
import os
import subprocess

CAFFEINATE = "/usr/bin/caffeinate"


@contextlib.contextmanager
def keep_awake():
    """Prevent idle sleep. The display may still turn off, and closing the lid still sleeps."""
    # -w ends caffeinate with this process, even if it is killed and cannot clean up.
    command = [CAFFEINATE, "-i", "-w", str(os.getpid())]
    helper = subprocess.Popen(command, stdin=subprocess.DEVNULL)
    try:
        yield
    finally:
        helper.terminate()
        helper.wait()
