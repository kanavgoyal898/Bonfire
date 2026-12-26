"""The bonfire command."""

import argparse
import contextlib
import math
import os
import sys
import time

from bonfire.awake import keep_awake
from bonfire.dashboard import Dashboard, describe
from bonfire.load import Load
from bonfire.sensors import MacSensors, SensorError
from bonfire.session import Status, Stop, run

DEFAULT_TARGET_C = math.inf
DEFAULT_MINUTES = math.inf


def number(text: str) -> float:
    try:
        value = float(text)
    except ValueError:
        value = math.nan
    if math.isnan(value):
        raise argparse.ArgumentTypeError(f"{text!r} is not a number")
    return value


def parse_args(argv=None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="bonfire",
        description="Warm a cold MacBook by running heavy computation. Press q or Ctrl-C to stop.",
    )
    parser.add_argument(
        "--target",
        type=number,
        default=DEFAULT_TARGET_C,
        metavar="C",
        help="case temperature to reach, in Celsius (default: no target, full effort)",
    )
    parser.add_argument(
        "--minutes",
        type=number,
        default=DEFAULT_MINUTES,
        metavar="M",
        help="how long to heat (default: until you stop it)",
    )
    return parser.parse_args(argv)


def ask(question: str, value: float) -> float:
    """Ask for a number until the answer is one. An empty answer keeps the value."""
    while True:
        # Not as input()'s own prompt, which Python can send to stderr.
        print(f"{question} [{value:g}]: ", end="", flush=True)
        try:
            answer = input().strip()
        except UnicodeDecodeError:
            print("That is not a number. Type a number, inf or q.")
            continue
        if not answer:
            return value
        if answer.lower() == "q":
            raise KeyboardInterrupt
        try:
            return number(answer)
        except argparse.ArgumentTypeError as error:
            print(f"{error}. Type a number, inf or q.")


def menu(args: argparse.Namespace):
    """Let the user change the options before the heating starts."""
    print("Bonfire: Enter keeps the value in brackets, inf means no limit, q quits.")
    args.target = ask("Target in C", args.target)
    args.minutes = ask("Minutes", args.minutes)


class PlainLines:
    """Output for pipes and logs, where a dashboard makes no sense."""

    tick = 5
    wait = staticmethod(time.sleep)

    def show(self, status: Status):
        print(describe(status), flush=True)


def main() -> int:
    args = parse_args()
    in_terminal = sys.stdin.isatty() and sys.stdout.isatty()
    try:
        sensors = MacSensors()
        if in_terminal:
            menu(args)
        view = Dashboard(args.target) if in_terminal else contextlib.nullcontext(PlainLines())
        with keep_awake(), Load(cpu_workers=os.cpu_count(), gpu=True) as load, view as output:
            stop = run(
                args.target,
                args.minutes,
                tick=output.tick,
                read=sensors.read,
                pressure=sensors.pressure,
                load=load,
                report=output.show,
                clock=time.monotonic,
                sleep=output.wait,
            )
    except SensorError as error:
        print(f"bonfire: cannot start: {error}.", file=sys.stderr)
        return 1
    except (KeyboardInterrupt, EOFError):
        print("\nStopped.")
        return 0
    if stop is Stop.TIME_UP:
        print(stop.value)
        return 0
    print(f"bonfire: {stop.value}", file=sys.stderr)
    return 1
