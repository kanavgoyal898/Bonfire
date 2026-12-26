import pytest

from bonfire.sensors import Reading, SensorError
from bonfire.session import Stop, effort_for, run

SERIOUS = 2


class Fakes:
    """A fake Mac: scripted sensors, a recorded load and a clock that only sleep() moves."""

    def __init__(self, cases=(30.0,), pressures=(0,), dies_at=None):
        self.cases, self.pressures, self.dies_at = list(cases), list(pressures), dies_at
        self.now = 0.0
        self.efforts = []
        self.reports = []

    def next(self, values):
        value = values.pop(0) if len(values) > 1 else values[0]
        if isinstance(value, Exception):
            raise value
        return value

    def read(self):
        return Reading(case=self.next(self.cases), chip=60.0)

    def pressure(self):
        return self.next(self.pressures)

    def set_effort(self, effort):
        self.efforts.append(effort)

    def alive(self):
        return self.dies_at is None or self.now < self.dies_at

    def sleep(self, seconds):
        self.now += seconds

    def run(self, target=35.0, minutes=1.0, tick=5):
        return run(
            target,
            minutes,
            tick=tick,
            read=self.read,
            pressure=self.pressure,
            load=self,
            report=self.reports.append,
            clock=lambda: self.now,
            sleep=self.sleep,
        )


@pytest.mark.parametrize(
    ("case", "target", "effort"),
    [
        (20.0, 35.0, 1.0),
        (34.0, 35.0, 1.0),
        (34.5, 35.0, 0.5),
        (35.0, 35.0, 0.0),
        (40.0, 35.0, 0.0),
        (90.0, 1000.0, 1.0),
        (20.0, -50.0, 0.0),
        (20.0, float("inf"), 1.0),
    ],
)
def test_effort_eases_off_over_the_last_degree(case, target, effort):
    assert effort_for(case, target) == pytest.approx(effort)


def test_stops_when_the_time_is_up():
    mac = Fakes()
    assert mac.run(minutes=1.0) is Stop.TIME_UP
    assert mac.now == pytest.approx(60.0)
    assert mac.reports[0].seconds_left == pytest.approx(60.0)


def test_checks_once_per_tick():
    mac = Fakes()
    mac.run(minutes=1.0, tick=1)
    assert len(mac.reports) == 60


def test_never_sleeps_past_the_end():
    mac = Fakes()
    mac.run(minutes=0.05)
    assert mac.now == pytest.approx(3.0)


@pytest.mark.parametrize("minutes", [0.0, -5.0])
def test_no_time_means_no_heat(minutes):
    mac = Fakes()
    assert mac.run(minutes=minutes) is Stop.TIME_UP
    assert mac.efforts == []


def test_very_long_sessions_are_allowed():
    mac = Fakes(pressures=[0] * 5000 + [SERIOUS])
    assert mac.run(minutes=float("inf")) is Stop.THERMAL_PRESSURE
    assert mac.now > 120 * 60


def test_stops_on_serious_thermal_pressure_but_not_on_fair():
    mac = Fakes(pressures=[0, 1, 1, SERIOUS])
    assert mac.run() is Stop.THERMAL_PRESSURE
    assert len(mac.efforts) == 3


def test_stops_on_a_failed_reading():
    mac = Fakes(cases=[30.0, SensorError("gone")])
    assert mac.run() is Stop.SENSORS_FAILED
    assert len(mac.efforts) == 1


def test_a_failed_first_reading_never_starts_heating():
    mac = Fakes(cases=[SensorError("gone")])
    assert mac.run() is Stop.SENSORS_FAILED
    assert mac.efforts == []


def test_a_hot_battery_does_not_stop_the_session():
    mac = Fakes(cases=[45.0])
    assert mac.run(target=50.0) is Stop.TIME_UP
    assert set(mac.efforts) == {1.0}


def test_stops_when_a_worker_dies():
    mac = Fakes(dies_at=10.0)
    assert mac.run() is Stop.WORKER_DIED
