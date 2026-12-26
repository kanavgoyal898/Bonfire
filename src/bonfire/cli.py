"""The bonfire command."""

import argparse
import math
import os
import sys
import time

from bonfire.load import Load
from bonfire.sensors import MacSensors, SensorError
from bonfire.session import Status, Stop, run

DEFAULT_TARGET_C = 35.0
DEFAULT_MINUTES = 30.0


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
        description="Warm a cold MacBook by running heavy computation. Press Ctrl-C to stop.",
    )
    parser.add_argument(
        "--target",
        type=number,
        default=DEFAULT_TARGET_C,
        metavar="C",
        help="case temperature to reach, in Celsius (default: %(default)g)",
    )
    parser.add_argument(
        "--minutes",
        type=number,
        default=DEFAULT_MINUTES,
        metavar="M",
        help="how long to heat; 'inf' for no end (default: %(default)g)",
    )
    return parser.parse_args(argv)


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


def main() -> int:
    args = parse_args()
    try:
        sensors = MacSensors()
        with Load(cpu_workers=os.cpu_count(), gpu=True) as load:
            stop = run(
                args.target,
                args.minutes,
                read=sensors.read,
                pressure=sensors.pressure,
                load=load,
                report=lambda status: print(describe(status), flush=True),
                clock=time.monotonic,
                sleep=time.sleep,
            )
    except SensorError as error:
        print(f"bonfire: cannot start: {error}.", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\nStopped.")
        return 0
    if stop is Stop.TIME_UP:
        print(stop.value)
        return 0
    print(f"bonfire: {stop.value}", file=sys.stderr)
    return 1
