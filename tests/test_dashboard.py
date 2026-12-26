import pytest

from bonfire.dashboard import describe, format_left, graph, render
from bonfire.sensors import Reading
from bonfire.session import Status

STATUS = Status(Reading(case=34.04, chip=71.26), effort=0.5, seconds_left=90)


@pytest.mark.parametrize(
    ("seconds", "text"),
    [(0, "0:00"), (59.6, "1:00"), (1800, "30:00"), (7325, "2:02:05"), (float("inf"), "no limit")],
)
def test_time_left(seconds, text):
    assert format_left(seconds) == text


def test_status_line():
    assert describe(STATUS) == "case  34.0 C   chip  71.3 C   effort  50%   left 1:30"


def test_graph_rises_from_the_lowest_to_the_highest_value():
    assert graph([30.0, 31.0, 32.0], width=10, rows=2) == [" 32.0   █", " 30.0 ▁██"]


def test_graph_does_not_blow_up_sensor_noise():
    assert graph([34.0, 34.0, 34.1], width=10, rows=1) == [" 34.0 ▁▁▁"]


def test_long_history_is_squeezed_and_keeps_the_newest_value():
    history = [30.0] * 5000 + [40.0]
    (row,) = graph(history, width=16, rows=1)
    assert len(row) == 16
    assert row.endswith("▁█")


def test_dashboard_shows_every_value():
    text = "\n".join(render(STATUS, target=35.0, history=[33.5, 34.04], width=80, height=24))
    for part in ("Bonfire", "34.0 C", "target 35 C", "71.3 C", "50%", "1:30", "q to stop", "▁"):
        assert part in text


@pytest.mark.parametrize("width", [1, 8, 20, 40, 80, 200])
@pytest.mark.parametrize("height", [1, 3, 5, 9, 12, 24, 60])
def test_dashboard_always_fits_the_terminal(width, height):
    lines = render(STATUS, target=35.0, history=[33.0, 34.0] * 300, width=width, height=height)
    assert 0 < len(lines) <= height
    assert max(map(len, lines)) <= width


def test_a_short_terminal_drops_the_graph_first():
    lines = render(STATUS, target=35.0, history=[33.0, 34.0], width=40, height=6)
    text = "\n".join(lines)
    assert "Left" in text and "q to stop" in text
    assert "▁" not in text
