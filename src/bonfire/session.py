"""The control loop: read, check, set the effort, wait."""

from dataclasses import dataclass
from enum import Enum

from bonfire.sensors import Reading, SensorError

TICK_SECONDS = 5
# Effort falls from full to none over this many degrees below the target.
EASE_OFF_C = 1.0
# macOS calls this level "heavy"; ProcessInfo.thermalState calls it "serious".
SERIOUS_PRESSURE = 2


class Stop(Enum):
    TIME_UP = "Time is up."
    THERMAL_PRESSURE = "Stopped: macOS reports serious thermal pressure. Let the Mac cool down."
    SENSORS_FAILED = "Stopped: the temperature could not be read."
    WORKER_DIED = "Stopped: a heating process ended unexpectedly."


@dataclass(frozen=True)
class Status:
    reading: Reading
    effort: float
    seconds_left: float


def effort_for(case: float, target: float) -> float:
    """Effort from 0 to 1 for a case temperature."""
    return min(1.0, max(0.0, (target - case) / EASE_OFF_C))


def run(target, minutes, *, read, pressure, load, report, clock, sleep) -> Stop:
    """Heat towards the target until the time is up or something forces a stop."""
    end = clock() + minutes * 60
    while (left := end - clock()) > 0:
        try:
            reading = read()
            level = pressure()
        except SensorError:
            return Stop.SENSORS_FAILED
        if level >= SERIOUS_PRESSURE:
            return Stop.THERMAL_PRESSURE
        if not load.alive():
            return Stop.WORKER_DIED
        effort = effort_for(reading.case, target)
        load.set_effort(effort)
        report(Status(reading, effort, left))
        sleep(min(TICK_SECONDS, left))
    return Stop.TIME_UP
