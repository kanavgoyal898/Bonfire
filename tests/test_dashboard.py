import pytest

from bonfire.dashboard import GRAY, SPECTRUM, describe, format_left, graph, paint, render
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


def screen(width, height, status=STATUS, target=35.0, history=(33.5, 34.04)):
    lines = render(status, target, list(history), width, height)
    return ["".join(text for _, text in line) for line in lines]


def test_graph_rises_from_the_lowest_to_the_highest_value():
    assert graph([30.0, 31.0, 32.0], width=3, rows=2) == ["  █", "▁██"]


def test_graph_does_not_blow_up_sensor_noise():
    assert graph([34.0, 34.0, 34.1], width=3, rows=1) == ["▁▁▁"]


def test_short_history_is_stretched_over_the_whole_width():
    assert graph([30.0, 40.0], width=6, rows=1) == ["▁▁▁▁▁█"]
    assert graph([30.0], width=4, rows=1) == ["▁▁▁▁"]


def test_long_history_is_squeezed_and_keeps_the_newest_value():
    assert graph([30.0] * 5000 + [40.0], width=10, rows=1) == ["▁" * 9 + "█"]


def test_dashboard_shows_every_value():
    text = "\n".join(screen(80, 24))
    for part in ("Bonfire", "34.0 C", "target 35 C", "71.3 C", "50%", "1:30", "q to stop", "▁"):
        assert part in text
    assert "33.5 C to 34.0 C" in text


def test_without_limits_the_header_says_so():
    status = Status(STATUS.reading, effort=1.0, seconds_left=float("inf"))
    text = "\n".join(screen(80, 24, status, target=float("inf")))
    assert "no target  ·  no time limit" in text


@pytest.mark.parametrize("width", [1, 8, 20, 40, 80, 200])
@pytest.mark.parametrize("height", [1, 3, 5, 9, 12, 24, 60])
def test_dashboard_always_fits_the_terminal(width, height):
    lines = screen(width, height, history=[33.0, 34.0] * 300)
    assert len(lines) == height
    assert max(map(len, lines)) <= width


@pytest.mark.parametrize("width", [20, 33, 40, 80, 121, 200])
def test_every_line_is_centered(width):
    # A flat history, because a rising graph has more ink on its right side.
    for line in screen(width, 30, history=[34.0]):
        text = line.strip()
        if text:
            left = len(line) - len(line.lstrip())
            right = width - left - len(text)
            # Text inside a stat column can sit a little off, never a whole column.
            assert abs(left - right) <= 3, line


@pytest.mark.parametrize("height", [24, 41, 60])
def test_the_dashboard_is_centered_from_top_to_bottom(height):
    lines = screen(80, height)
    used = [index for index, line in enumerate(lines) if line.strip()]
    above, below = used[0], height - 1 - used[-1]
    assert abs(above - below) <= 1


def test_a_narrow_terminal_stacks_the_values():
    lines = [line.strip() for line in screen(24, 24)]
    assert "● case 34.0 C" in lines
    assert "● chip 71.3 C" in lines
    assert "● effort 50%" in lines


def test_a_short_terminal_drops_the_graph_first():
    text = "\n".join(screen(60, 7))
    assert "34.0 C" in text and "q to stop" in text
    assert "▁" not in text


def test_the_way_out_is_always_visible():
    for height in range(1, 30):
        assert any("q to stop" in line for line in screen(30, height))


def luminance(red, green, blue):
    channels = [value / 255 for value in (red, green, blue)]
    linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in channels]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def terminal_rgb(style):
    """The RGB value of a "38;5;N" style from the 256-color cube or its grays."""
    index = int(style.removeprefix("38;5;"))
    if index >= 232:
        return (8 + 10 * (index - 232),) * 3
    levels = [0, 95, 135, 175, 215, 255]
    index -= 16
    return levels[index // 36], levels[index // 6 % 6], levels[index % 6]


@pytest.mark.parametrize("style", [*SPECTRUM, GRAY])
@pytest.mark.parametrize("background", [(255, 255, 255), (30, 30, 30), (0, 0, 0)])
def test_colors_stand_out_on_light_and_dark_terminals(style, background):
    light, dark = sorted((luminance(*terminal_rgb(style)), luminance(*background)), reverse=True)
    # WCAG AA for graphics.
    assert (light + 0.05) / (dark + 0.05) >= 3


@pytest.mark.parametrize("height", range(16, 30))
def test_the_graph_always_runs_from_violet_to_red(height):
    lines = render(STATUS, 35.0, [33.0, 34.0], 80, height)
    colors = [line[1][0] for line in lines if len(line) == 2 and "█" in line[1][1]]
    assert colors[0] == SPECTRUM[-1]
    assert colors[-1] == SPECTRUM[0]


def test_text_and_background_stay_the_terminals_own():
    for line in render(STATUS, 35.0, [33.0, 34.0], 80, 24):
        assert "48;" not in paint(line)
        for style, text in line:
            if any(character.isalnum() for character in text):
                assert "38;" not in style
