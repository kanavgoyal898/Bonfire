"""The real command in a pseudo-terminal, with fake sensors and workers at zero effort."""

import fcntl
import os
import pty
import select
import signal
import struct
import subprocess
import sys
import termios
import time

import pytest

SCRIPT = """
import contextlib
import sys
import termios

from bonfire import cli
from bonfire.load import Load
from bonfire.sensors import Reading

class WarmSensors:
    def read(self):
        return Reading(case=40.0, chip=60.0)
    def pressure(self):
        return 0

@contextlib.contextmanager
def fake_keep_awake():
    print("awake", file=sys.stderr)
    yield
    print("may sleep", file=sys.stderr)

if __name__ == "__main__":
    cli.MacSensors = WarmSensors
    cli.keep_awake = fake_keep_awake
    cli.Load = lambda **_: Load(cpu_workers=1, gpu=False)
    before = sys.stdin.isatty() and termios.tcgetattr(0)
    try:
        code = cli.main()
    finally:
        if before:
            print("settings restored:", termios.tcgetattr(0) == before)
    sys.exit(code)
"""
DEADLINE = 15
# Below the fake case temperature, so the real workers stay idle.
NO_HEAT = ("--target", "0")
# Enter twice, to keep both values in the start menu.
KEEP_VALUES = b"\n\n"
ENTER_SCREEN, LEAVE_SCREEN = b"\x1b[?1049h", b"\x1b[?1049l"


def own_terminal():
    os.setsid()
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)


class Terminal:
    def __init__(self, script, *arguments, stderr=None):
        self.master, self.slave = pty.openpty()
        fcntl.ioctl(self.slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
        self.output = b""
        self.process = subprocess.Popen(
            [sys.executable, str(script), *NO_HEAT, *arguments],
            stdin=self.slave,
            stdout=self.slave,
            stderr=stderr or self.slave,
            preexec_fn=own_terminal,  # noqa: PLW1509 - the tests start no threads
        )

    def read(self):
        if select.select([self.master], [], [], 0.05)[0]:
            self.output += os.read(self.master, 65536)

    def wait_for(self, text):
        deadline = time.monotonic() + DEADLINE
        while text not in self.output:
            assert time.monotonic() < deadline, self.output
            self.read()

    def wait_for_frames(self, count):
        deadline = time.monotonic() + DEADLINE
        while self.output.count(b"q to stop") < count:
            assert time.monotonic() < deadline, "the screen stopped updating"
            self.read()

    def wait_for_exit(self):
        deadline = time.monotonic() + DEADLINE
        while self.process.poll() is None:
            assert time.monotonic() < deadline, self.output
            self.read()
        self.read()
        return self.process.returncode

    def close(self):
        self.process.kill()
        # First let go of the terminal: a killed program waits for its last output to be read.
        os.close(self.master)
        os.close(self.slave)
        self.process.wait()


@pytest.fixture
def terminal(tmp_path):
    script = tmp_path / "fake_bonfire.py"
    script.write_text(SCRIPT)
    opened = []

    def start(*arguments, answers=KEEP_VALUES, stderr=None):
        opened.append(Terminal(script, *arguments, stderr=stderr))
        os.write(opened[-1].master, answers)
        return opened[-1]

    yield start
    for each in opened:
        each.close()


def assert_restored(terminal):
    assert terminal.output.count(ENTER_SCREEN) == terminal.output.count(LEAVE_SCREEN) == 1
    assert b"settings restored: True" in terminal.output


@pytest.mark.parametrize("key", [b"q", b"Q", b"\x03"])
def test_a_stop_key_ends_the_session_and_restores_the_terminal(terminal, key):
    screen = terminal()
    screen.wait_for(b"q to stop")
    os.write(screen.master, b"x\x1b[A" + key)
    assert screen.wait_for_exit() == 0
    assert_restored(screen)
    after = screen.output.split(LEAVE_SCREEN)[1]
    assert b"case  40.0 C" in after and b"Stopped." in after


def test_the_terminal_is_restored_when_the_time_is_up(terminal):
    screen = terminal("--minutes", "0.02")
    assert screen.wait_for_exit() == 0
    assert_restored(screen)
    assert b"Time is up." in screen.output.split(LEAVE_SCREEN)[1]


def test_the_terminal_is_restored_when_the_program_is_terminated(terminal):
    screen = terminal()
    screen.wait_for(b"q to stop")
    screen.process.send_signal(signal.SIGTERM)
    assert screen.wait_for_exit() == 128 + signal.SIGTERM
    assert_restored(screen)


def test_piped_output_stays_plain(tmp_path):
    script = tmp_path / "fake_bonfire.py"
    script.write_text(SCRIPT)
    result = subprocess.run(
        [sys.executable, str(script), *NO_HEAT, "--minutes", "0.01"],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        check=False,
        text=True,
        timeout=DEADLINE,
    )
    assert result.returncode == 0
    assert "\x1b" not in result.stdout
    assert result.stdout.startswith("case  40.0 C")
    assert result.stderr == "awake\nmay sleep\n"


@pytest.mark.parametrize(("no_color", "colored"), [(None, True), ("1", False)])
def test_no_color_turns_the_color_off(terminal, monkeypatch, no_color, colored):
    monkeypatch.delenv("NO_COLOR", raising=False)
    if no_color:
        monkeypatch.setenv("NO_COLOR", no_color)
    screen = terminal("--minutes", "0.02")
    assert screen.wait_for_exit() == 0
    assert (b"38;5;" in screen.output) is colored


def test_ctrl_s_does_not_freeze_the_session(terminal):
    screen = terminal()
    screen.wait_for(b"q to stop")
    os.write(screen.master, b"\x13")
    frames = screen.output.count(b"q to stop")
    screen.wait_for_frames(frames + 2)
    os.write(screen.master, b"q")
    assert screen.wait_for_exit() == 0


def test_no_key_can_suspend_the_dashboard(terminal):
    screen = terminal()
    screen.wait_for(b"q to stop")
    settings = termios.tcgetattr(screen.slave)
    disabled = os.fpathconf(screen.slave, "PC_VDISABLE").to_bytes()
    assert settings[6][termios.VSUSP] == disabled
    # macOS suspends on Ctrl-Y too, as one of the "extended" keys.
    assert not settings[3] & termios.IEXTEN


def test_the_menu_shows_the_given_options(terminal):
    screen = terminal("--minutes", "0.02")
    assert screen.wait_for_exit() == 0
    assert b"Target in C [0]: " in screen.output
    assert b"Minutes [0.02]: " in screen.output


def test_answers_in_the_menu_replace_the_options(terminal):
    screen = terminal("--minutes", "inf", answers=b"-5\n0.02\n")
    assert screen.wait_for_exit() == 0
    assert b"target -5 C" in screen.output
    assert b"Time is up." in screen.output


@pytest.mark.parametrize("answer", [b"hot", b"nan", b"35 C"])
def test_the_menu_asks_again_after_a_bad_answer(terminal, answer):
    screen = terminal(answers=answer + b"\n-5\n0.02\n")
    assert screen.wait_for_exit() == 0
    assert b"'" + answer + b"' is not a number" in screen.output
    assert screen.output.count(b"Target in C [0]: ") == 2
    assert b"target -5 C" in screen.output


@pytest.mark.parametrize("answers", [b"q\n", b"\nQ\n", b"\x03", b"\x04"])
def test_leaving_the_menu_never_starts_a_session(terminal, answers):
    screen = terminal(answers=b"")
    screen.wait_for(b"Target in C [0]: ")
    os.write(screen.master, answers)
    assert screen.wait_for_exit() == 0
    assert b"Stopped." in screen.output
    assert ENTER_SCREEN not in screen.output
    assert b"awake" not in screen.output


def test_the_menu_is_visible_when_errors_go_elsewhere(terminal):
    screen = terminal("--minutes", "0.02", stderr=subprocess.DEVNULL)
    assert screen.wait_for_exit() == 0
    assert b"Target in C [0]: " in screen.output
    assert b"Minutes [0.02]: " in screen.output


def test_the_menu_asks_again_after_bytes_that_are_not_text(terminal, monkeypatch):
    monkeypatch.setenv("PYTHONIOENCODING", "utf-8:strict")
    screen = terminal(answers=b"\xe9\n-5\n0.02\n")
    assert screen.wait_for_exit() == 0
    assert b"not a number" in screen.output
    assert b"target -5 C" in screen.output
