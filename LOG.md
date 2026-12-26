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
