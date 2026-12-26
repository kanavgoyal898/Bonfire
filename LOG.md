# Log

One entry for each PR a session opens, newest at the end.

## 2026-12-26: Set up the repo (#1)

- Done: added the standard files, a Python package skeleton and CI. No heating code yet.
- Learned: on an M3 Pro with macOS 27.2.1, a small test program read the chip and battery temperature sensors through IOKit without sudo.
- Failed: `ioreg` no longer lists a battery temperature under `AppleSmartBattery`, so it cannot be the temperature source.
