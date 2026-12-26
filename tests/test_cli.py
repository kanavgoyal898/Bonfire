import pytest

from bonfire.cli import describe, format_left, parse_args
from bonfire.sensors import Reading
from bonfire.session import Status


def test_defaults():
    args = parse_args([])
    assert (args.target, args.minutes) == (35.0, 30.0)


@pytest.mark.parametrize("value", ["-40", "0", "36.5", "5000", "inf"])
def test_any_number_is_accepted(value):
    args = parse_args(["--target", value, "--minutes", value])
    assert args.target == args.minutes == float(value)


@pytest.mark.parametrize("option", ["--target", "--minutes"])
@pytest.mark.parametrize("value", ["hot", "", "nan"])
def test_values_that_are_not_numbers_are_rejected(option, value, capsys):
    with pytest.raises(SystemExit) as error:
        parse_args([option, value])
    assert error.value.code == 2
    assert "is not a number" in capsys.readouterr().err


@pytest.mark.parametrize(
    ("seconds", "text"),
    [(0, "0:00"), (59.6, "1:00"), (1800, "30:00"), (7325, "2:02:05"), (float("inf"), "no limit")],
)
def test_time_left(seconds, text):
    assert format_left(seconds) == text


def test_status_line():
    status = Status(Reading(case=34.04, chip=71.26), effort=0.5, seconds_left=90)
    assert describe(status) == "case  34.0 C   chip  71.3 C   effort  50%   left 1:30"
