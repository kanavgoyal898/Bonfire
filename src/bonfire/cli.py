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


class PlainLines:
    """Output for pipes and logs, where a dashboard makes no sense."""

    tick = 5
    wait = staticmethod(time.sleep)

    def show(self, status: Status):
        print(describe(status), flush=True)


def main() -> int:
    args = parse_args()
    in_terminal = sys.stdin.isatty() and sys.stdout.isatty()
    view = Dashboard(args.target) if in_terminal else contextlib.nullcontext(PlainLines())
    try:
        sensors = MacSensors()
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
    except KeyboardInterrupt:
        print("\nStopped.")
        return 0
    if stop is Stop.TIME_UP:
        print(stop.value)
        return 0
    print(f"bonfire: {stop.value}", file=sys.stderr)
    return 1
