import math

import pytest

from bonfire.cli import parse_args


def test_defaults():
    args = parse_args([])
    assert (args.target, args.minutes) == (math.inf, math.inf)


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
