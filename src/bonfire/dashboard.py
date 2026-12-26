"""The live dashboard. render() is pure; Dashboard owns the terminal."""

import math
import os
import re
import select
import signal
import sys
import termios
import time
import tty

from bonfire.session import Status

BLOCKS = " ▁▂▃▄▅▆▇█"
STEPS = len(BLOCKS) - 1
# A flat line should look flat, so the graph never zooms in further than this.
SMALLEST_SPAN_C = 1.0
AXIS = "{:5.1f} "
AXIS_WIDTH = 6
LARGEST_GRAPH_ROWS = 8

ENTER_SCREEN = "\x1b[?1049h\x1b[?25l"
LEAVE_SCREEN = "\x1b[?25h\x1b[?1049l"
TOP_LEFT = "\x1b[H"
CLEAR_LINE = "\x1b[K"
CLEAR_BELOW = "\x1b[J"
# Dark orange: readable on both black and white backgrounds.
EMBER = "\x1b[38;5;166m"
RESET = "\x1b[0m"


def format_left(seconds: float) -> str:
    if math.isinf(seconds):
        return "no limit"
    minutes, seconds = divmod(round(seconds), 60)
    hours, minutes = divmod(minutes, 60)
    return f"{hours}:{minutes:02}:{seconds:02}" if hours else f"{minutes}:{seconds:02}"


def describe(status: Status) -> str:
    return (
        f"case {status.reading.case:5.1f} C   chip {status.reading.chip:5.1f} C   "
        f"effort {status.effort:4.0%}   left {format_left(status.seconds_left)}"
    )


def graph(values: list[float], width: int, rows: int) -> list[str]:
    """Draw values as columns, with the highest and lowest value on the axis."""
    columns = width - AXIS_WIDTH
    if len(values) > columns:
        values = [values[(i + 1) * len(values) // columns - 1] for i in range(columns)]
    low = min(values)
    span = max(max(values) - low, SMALLEST_SPAN_C)
    heights = [max(1, round((value - low) / span * rows * STEPS)) for value in values]
    lines = []
    for row in reversed(range(rows)):
        cells = "".join(BLOCKS[min(STEPS, max(0, height - row * STEPS))] for height in heights)
        label = AXIS.format(low) if row == 0 else " " * AXIS_WIDTH
        lines.append(label + cells)
    if rows > 1:
        lines[0] = AXIS.format(low + span) + lines[0][AXIS_WIDTH:]
    return [line.rstrip() for line in lines]


def render(status: Status, target: float, history: list[float], width: int, height: int):
    """Lay the dashboard out as plain lines that fit the terminal."""
    title, hint = "Bonfire", "q to stop"
    bar = max(0, width - len("Effort   100%  "))
    lines = [
        title + hint.rjust(width - len(title)),
        f"Case    {status.reading.case:5.1f} C   target {target:g} C",
        f"Chip    {status.reading.chip:5.1f} C",
        f"Effort  {status.effort:5.0%}  {'█' * round(status.effort * bar)}",
        f"Left    {format_left(status.seconds_left)}",
    ]
    rows = min(LARGEST_GRAPH_ROWS, height - len(lines) - 3)
    if rows >= 2 and width > AXIS_WIDTH:
        lines.insert(1, "")
        lines += ["", "Case temperature since the start", *graph(history, width, rows)]
    return [line[:width] for line in lines[:height]]


class Dashboard:
    """Use as a context manager: the terminal is put back however the session ends."""

    tick = 1

    def __init__(self, target: float):
        self._target = target
        self._history = []
        self._last = None
        self._color = "NO_COLOR" not in os.environ

    def __enter__(self):
        self._keyboard = sys.stdin.fileno()
        self._settings = termios.tcgetattr(self._keyboard)
        self._terminate = signal.signal(signal.SIGTERM, lambda number, _: sys.exit(128 + number))
        tty.setcbreak(self._keyboard)
        # Ctrl-Z would leave the shell on the dashboard's screen.
        settings = termios.tcgetattr(self._keyboard)
        settings[6][termios.VSUSP] = os.fpathconf(self._keyboard, "PC_VDISABLE").to_bytes()
        termios.tcsetattr(self._keyboard, termios.TCSADRAIN, settings)
        self._write(ENTER_SCREEN)
        return self

    def __exit__(self, *_):
        self._write(LEAVE_SCREEN)
        termios.tcsetattr(self._keyboard, termios.TCSAFLUSH, self._settings)
        signal.signal(signal.SIGTERM, self._terminate)
        if self._last:
            print(describe(self._last))

    def show(self, status: Status):
        self._last = status
        self._history.append(status.reading.case)
        size = os.get_terminal_size(sys.stdout.fileno())
        lines = render(status, self._target, self._history, size.columns, size.lines)
        text = "\r\n".join(line + CLEAR_LINE for line in lines)
        if self._color:
            text = re.sub("[▁-█]+", lambda blocks: EMBER + blocks[0] + RESET, text)
        self._write(TOP_LEFT + text + CLEAR_BELOW)

    def wait(self, seconds: float):
        """Sleep, but stop the session as soon as q is pressed."""
        end = time.monotonic() + seconds
        while (left := end - time.monotonic()) > 0:
            if select.select([self._keyboard], [], [], left)[0]:
                keys = os.read(self._keyboard, 64)
                if not keys or b"q" in keys.lower():
                    raise KeyboardInterrupt

    def _write(self, text: str):
        sys.stdout.write(text)
        sys.stdout.flush()
