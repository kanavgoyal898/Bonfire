# Log

One entry for each PR a session opens, newest at the end.

## 2026-12-26: Set up the repo (#1)

- Done: added the standard files, a Python package skeleton and CI. No heating code yet.
- Learned: on an M3 Pro with macOS 27.2.1, a small test program read the chip and battery temperature sensors through IOKit without sudo.
- Failed: `ioreg` no longer lists a battery temperature under `AppleSmartBattery`, so it cannot be the temperature source.

## 2026-12-26: Heat the Mac with CPU and GPU work (#2)

- Done: added the `bonfire` command with sensors, worker processes, the control loop and plain text output.
- Learned: on an M3 Pro, one 10-minute run at full effort took the case from 34.3 C to 35.5 C, where it levelled off for the last 4 minutes. The chip reached 74.5 C at most, and `thermalState` went to fair after 150 seconds and never to serious. CPU and GPU together drew 57 to 73 W, against 5 to 8 W idle.
- Failed: the first version read thermal pressure from the `OSThermalNotification` level and stopped after 3.7 minutes. That level said "heavy" while the official `thermalState` said only "fair", so the code now reads `thermalState`. The tests could not catch this because they fake the level. The battery's own power figures did not change in 24 seconds of polling, so short measurements used the `PSTR` power sensor instead.

## 2026-12-27: Live dashboard (#3)

- Done: added the dashboard with a case temperature graph and `q` to stop. After the user's review, redesigned it with a violet-to-red spectrum and a layout that stays centered at any size, on the terminal's own background. Pipes and logs keep the plain lines. The case temperature is now the median of the battery sensors.
- Learned: an M3 Pro has six battery sensors, and two report whole degrees only. Their flips moved the average by up to a third of a degree, which the median ignores. The real dashboard drew correctly at 80x24, 120x40, 40x12 and 24x6, and `q` stopped it in 0.02 seconds.
- Failed: a version with pale pastels needed its own dark background, which the user did not want. Pale 256-color codes do not reach 3:1 contrast on white, so the spectrum uses deeper shades and a test checks each one on white, black and dark gray. The code review found that Ctrl-S froze the redraw and with it the temperature checks while the heat stayed on, and that Ctrl-Y could suspend the dashboard; both keys are now off. The first terminal tests read the terminal settings after the program had exited, but macOS disconnects a pseudo-terminal at that point. The test program now compares its own settings before and after.

## 2026-12-27: Infinite defaults (#4)

- Done: without options, the target and the time are now infinite, and the dashboard header says "no target" and "no time limit". A 12-second real session on an M3 Pro ran at 100% effort and `q` stopped it.
- Learned: the terminal tests relied on the old 35 C default to keep their real workers idle. They now pass `--target 0`, so the tests still never heat the machine.
- Failed: nothing. Not tested: a long session, a session on battery, and a Mac without fans.
