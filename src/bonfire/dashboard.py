"""The live dashboard. render() is pure; Dashboard owns the terminal."""

import math
import os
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
LARGEST_GRAPH_ROWS = 8
SMALLEST_GRAPH_ROWS = 2
WIDEST_CONTENT = 72
MARGIN = 2
# Three values side by side need this much room; below it they are stacked.
NARROWEST_COLUMNS = 36

ENTER_SCREEN = "\x1b[?1049h\x1b[?25l"
LEAVE_SCREEN = "\x1b[?25h\x1b[?1049l"
TOP_LEFT = "\x1b[H"
CLEAR_LINE = "\x1b[K"
# 256-color codes with enough contrast on both light and dark terminals; paler shades vanish
# on white. Text keeps the terminal's own color, so it is readable everywhere.
VIOLET = "38;5;98"
BLUE = "38;5;68"
TEAL = "38;5;30"
GREEN = "38;5;64"
YELLOW = "38;5;136"
ORANGE = "38;5;166"
RED = "38;5;167"
GRAY = "38;5;244"
PLAIN = "0"
BOLD = "1"
# The visible spectrum of white light, the graph's colors from bottom to top.
SPECTRUM = [VIOLET, BLUE, TEAL, GREEN, YELLOW, ORANGE, RED]
DOT = "●"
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
    """Draw values as columns over the whole width, oldest on the left."""
    newest = len(values) - 1
    values = [values[column * newest // max(1, width - 1)] for column in range(width)]
    low = min(values)
    span = max(max(values) - low, SMALLEST_SPAN_C)
    heights = [max(1, round((value - low) / span * rows * STEPS)) for value in values]
    return [
        "".join(BLOCKS[min(STEPS, max(0, height - row * STEPS))] for height in heights)
        for row in reversed(range(rows))
    ]


def _header(status, target, room):
    goal, left = f"target {target:g} C", f"{format_left(status.seconds_left)} left"
    if target == math.inf:
        goal = "no target"
    if math.isinf(status.seconds_left):
        left = "no time limit"
    together = f"{goal}  ·  {left}"
    details = [together] if len(together) <= room else [goal, left]
    return [[(BOLD, "Bonfire")], *([(PLAIN, detail)] for detail in details)]


def _values(status, room):
    values = [
        ("case", f"{status.reading.case:.1f} C", RED),
        ("chip", f"{status.reading.chip:.1f} C", VIOLET),
        ("effort", f"{status.effort:.0%}", GREEN),
    ]
    if room < NARROWEST_COLUMNS:
        return [
            [(color, DOT), (PLAIN, f" {name} "), (BOLD, value)] for name, value, color in values
        ]
    column = room // len(values)
    names = []
    for name, _, color in values:
        before, after = f"{DOT} {name}".center(column).split(DOT)
        names += [(PLAIN, before), (color, DOT), (PLAIN, after)]
    return [[(BOLD, value.center(column)) for _, value, _ in values], names]


def _bar(effort, room):
    full = round(effort * room)
    return [[(GREEN, "━" * full), (GRAY, "─" * (room - full))]]


def _history(history, room, rows):
    lines = graph(history, room, rows)
    colors = [SPECTRUM[row * (len(SPECTRUM) - 1) // (rows - 1)] for row in reversed(range(rows))]
    caption = f"{min(history):.1f} C to {max(history):.1f} C"
    return [[(color, line)] for color, line in zip(colors, lines, strict=True)] + [
        [(PLAIN, caption)]
    ]


def _center(line, width):
    """Clip a line of (style, text) spans to the width and pad it to the middle."""
    clipped, room = [], width
    for style, text in line:
        clipped.append((style, text[:room]))
        room -= len(clipped[-1][1])
    return [(PLAIN, " " * (room // 2)), *clipped]


def render(status: Status, target: float, history: list[float], width: int, height: int):
    """Lay the dashboard out as centered lines of (style, text) spans that fit the terminal."""
    room = max(1, min(WIDEST_CONTENT, width - 2 * MARGIN))
    hint = [(PLAIN, "q to stop")]
    blocks = [_header(status, target, room), _values(status, room), _bar(status.effort, room)]
    used = sum(map(len, blocks)) + 1
    gaps = len(blocks) + 1
    rows = min(LARGEST_GRAPH_ROWS, height - used - gaps - 1)
    if rows >= SMALLEST_GRAPH_ROWS:
        blocks.insert(2, _history(history, room, rows))
    lines = []
    for block in blocks:
        lines += block
        if used + gaps <= height:
            lines.append([])
    lines = [*lines[: height - 1], hint]
    above = (height - len(lines)) // 2
    below = height - above - len(lines)
    return [[]] * above + [_center(line, width) for line in lines] + [[]] * below


def paint(line) -> str:
    return "".join(f"\x1b[{style}m{text}{RESET}" for style, text in line)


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
        settings = termios.tcgetattr(self._keyboard)
        # Ctrl-S would block the next redraw, and with it every check on the heat.
        settings[0] &= ~termios.IXON
        # Ctrl-Z, and Ctrl-Y on macOS, would leave the shell on the dashboard's screen.
        settings[3] &= ~termios.IEXTEN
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
        if self._color:
            lines = [paint(line) for line in lines]
        else:
            lines = ["".join(text for _, text in line) for line in lines]
        # Clearing comes before the text: after a full line it would erase the last character.
        text = "\r\n".join(CLEAR_LINE + line for line in lines)
        self._write(TOP_LEFT + text)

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
