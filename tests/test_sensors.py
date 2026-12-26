import pytest

from bonfire.sensors import Reading, SensorError, summarize


def test_case_is_the_battery_average_and_chip_is_the_hottest_die():
    samples = [
        ("gas gauge battery", 34.0),
        ("gas gauge battery", 35.0),
        ("PMU tdie1", 60.0),
        ("PMU tdie2", 71.5),
        ("PMU tcal", 99.0),
        ("NAND CH0 temp", 37.0),
    ]
    assert summarize(samples) == Reading(case=34.5, chip=71.5)


@pytest.mark.parametrize(
    "samples",
    [
        [],
        [("PMU tdie1", 60.0)],
        [("gas gauge battery", 34.0)],
        [("gas gauge battery", 0.0), ("PMU tdie1", 60.0)],
        [("gas gauge battery", float("nan")), ("PMU tdie1", 60.0)],
        [("gas gauge battery", -200.0), ("PMU tdie1", 60.0)],
    ],
)
def test_missing_or_impossible_values_are_a_failed_reading(samples):
    with pytest.raises(SensorError):
        summarize(samples)


def test_a_freezing_mac_can_still_be_read():
    samples = [("gas gauge battery", -5.0), ("PMU tdie1", -2.0), ("PMU tdie2", 0.0)]
    assert summarize(samples) == Reading(case=-5.0, chip=-2.0)
