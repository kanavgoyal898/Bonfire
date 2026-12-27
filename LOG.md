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

## 2026-12-27: Stay awake (#5)

- Done: Bonfire runs macOS's `caffeinate -i` for the length of a session. In a real session on an M3 Pro on battery, `pmset -g assertions` listed it during the session and not after. A test confirms that it also ends when Bonfire is killed.
- Learned: other loads do not beat the current one. In three alternating rounds on an M3 Pro, the Python loop with the GPU matrix product drew 62.6 to 66.0 W, NumPy vector arithmetic with the same GPU work 63.7 to 65.1 W, and vector arithmetic with a 16-bit GPU matrix product 53.8 to 54.9 W. The `PSTR` power sensor lags by about 3 seconds, so let a load settle for 6 seconds before reading it.
- Failed: a first benchmark with 1.2 seconds of settling mixed each load with the one before it, so its numbers were dropped. The Ctrl-C terminal test fails when pytest runs as a shell background job (`&`), because the shell makes such jobs ignore Ctrl-C; run it in the foreground. Not tested: waiting for a Mac to reach its idle sleep time, and closing the lid.

## 2026-12-27: Start menu (#6)

- Done: each session in a terminal starts with two questions, the target and the minutes, with the given options filled in. Bad answers are asked again; `q`, Ctrl-C and Ctrl-D leave before any heating. Checked in three real sessions on an M3 Pro: values kept, a bad answer corrected in a 40-column terminal, and `q`.
- Learned: on the same Mac, no other load in two more rounds beat the current one (60.2 to 66.8 W). With the CPU loop, GPU floating-point arithmetic drew 46.4 to 47.0 W, GPU memory work 44.0 to 44.3 W and GPU random numbers 44.9 to 47.9 W. With the GPU matrix product, CPU random numbers drew 62.1 to 63.4 W and CPU memory copies 62.3 to 64.1 W.
- Failed: the code review found two bugs, both fixed with a test. Python's `input()` sent the questions to stderr, so `2> file` hid them, and a byte that is not UTF-8 crashed the menu. Not tested: a Mac without fans.

## 2026-12-27: Swift core (#7)

- Done: added a Swift package with the control loop, the options and the dashboard layout, next to the Python app. In 1,500 random screens, Swift and Python drew the same 53,395 lines.
- Learned: a throwaway Swift heater matched the Python loads only with a SIMD loop on the CPU. In three alternating rounds on a charging M3 Pro, Python drew 77.1, 65.0 and 61.5 W, Swift with SIMD 63.4, 64.4 and 60.3 W, and Swift with a simple loop 56.6, 60.1 and 57.2 W. Swift does not add heat; the reason to move is a small native program instead of a 283 MB environment.
- Failed: the first comparison found 228 lines that were one space off, because Python centers text differently in odd widths. `Tests/` and `tests/` are the same directory on macOS, so the package names the path itself. The code review found that sessions of more than 2^31 hours showed a negative time left, which is fixed with a test.

## 2026-12-27: Swift Mac access (#8)

- Done: added the temperature sensors, thermal pressure and sleep prevention in Swift. On an M3 Pro, Swift read 34.6 C for the case and 46.5 C for the chip; Python read 34.4 C and 46.8 C a few seconds later.
- Learned: macOS has an official call for sleep prevention, `ProcessInfo.beginActivity`, so the Swift version needs no `caffeinate` process. One reading of all sensors takes about 42 ms, and 1,000 readings did not grow the memory.
- Failed: nothing. Not tested: waiting for the Mac to reach its idle sleep time.

## 2026-12-27: Swift heater (#9)

- Done: added the heater in Swift. Every CPU step makes 32 new random numbers and calculates with them, and the GPU fills a 2048 x 2048 matrix with new random numbers before each product. On a charging M3 Pro, in six alternating runs of 8 seconds, Swift drew 63.9, 60.8 and 63.4 W and Python 68.9, 63.8 and 65.7 W: about 3 W less on average, within the 5 W limit of the plan.
- Learned: new random numbers for each GPU product cost nothing measurable (59.1 W against 59.6 W with one random matrix for the whole run). A difference under about 5 W needs several rounds.
- Failed: a CPU loop with 8 random numbers per step drew about 60 W where Python drew 65 W, and the guess that this came from the order of the runs was wrong. `SIMD32` and `SIMD64` ran about 160 times slower, because Swift does not turn them into vector instructions; eight lanes of `SIMD4` do. The code review found that a stalled GPU would block quitting, which now waits 2 seconds at most, and that a test on unseeded random numbers would fail about once in 225 runs. Not tested: a long run, and a Mac without fans.

## 2026-12-27: Swift command (#10)

- Done: added the Swift command with the menu, the live dashboard and the piped output. In a real 10-minute session at full effort on a charging M3 Pro, the case went from 34.5 C to 36.3 C, the chip stayed at 74 C or below in readings every 30 seconds, the memory stayed at 16 MB, and `q` stopped it in 0.1 seconds. The release build is about 200 KB.
- Learned: a signal handler that writes to a pipe lets one wait watch the keys, Ctrl-C and SIGTERM together.
- Failed: the first terminal tests never received Ctrl-C or SIGTERM. Test threads block signals and the programs that they start inherit that, and a program receives Ctrl-C only from its own terminal. The code review found that output that nobody reads, such as `bonfire | less`, froze the safety checks while the heat stayed on. The heat now ends by itself after 15 seconds without a check, and a second Ctrl-C always ends the program. It also found that Ctrl-\ left the terminal broken; the key is now off. Not tested: a session on battery with the Swift version, and a Mac without fans.

## 2026-12-27: Switch to Swift (#11)

- Done: removed the Python version, its tools and its CI job, rewrote the README and `AGENTS.md`, and recorded the decision in `docs/decisions/0002-swift.md`. The CI job is still called `check`, because the branch protection requires that name.
- Learned: the Swift version draws about 3 W less than Python in short runs on an M3 Pro, but its 10-minute session still warmed the case by 1.8 C. Python warmed it by 1.2 C in its 10-minute run on the day before; the starting conditions differed, so the two do not compare.
- Failed: nothing. Not tested: the Swift version on battery, a Mac without fans, and building without the full Xcode.

## 2026-12-27: README intro (#12)

- Done: added the user's new introduction and campfire image to the README. The image went from 6.8 MB to 0.5 MB, because every clone downloads it.
- Learned: nothing new.
- Failed: nothing.

## 2026-12-27: README image description (#13)

- Done: the description of the README image now matches the picture, for people who use a screen reader.
- Learned: nothing new.
- Failed: nothing.

## 2026-12-27: Clear dashboard (#14)

- Done: the dashboard says whether it heats at full effort, eases off or holds, and the graph shows how long ago it started. Checked in a pseudo-terminal at 80x24, 30x24 and 30x12 with fake sensors; 66 tests pass.
- Learned: a target below the case temperature showed 0% and an empty bar without a reason, which looked like a fault.
- Failed: the code review found that the new line pushed the temperatures out of a window with 4 lines. It is now the first line to go. Not tested: a real heating session, because the heat and the sensors did not change.

## 2026-12-27: Useful ending (#15)

- Done: every session, also a piped one, ends with how much the case warmed and how long it took. Status lines without a time limit say `no time limit` instead of `left no limit`. 69 tests pass.
- Learned: the terminal shows `^C` in a piped session, so the summary starts on a new line after a stop by the user.
- Failed: the first test expected an exact second and could have failed on a slow machine; it now accepts any time below ten seconds. The code review found that a log with both outputs showed the reason for a safety stop before the summary, which is fixed. Not tested: the summary after a stop for thermal pressure, which uses the same code as a failed reading.

## 2026-12-27: Live controls (#16)

- Done: the arrow keys change the target by 1 C and the time by 5 minutes, and `r` goes back to the start values. The control loop asks for the options at every check. 84 tests pass.
- Learned: a key only redraws the screen and reads no sensors, so holding a key down neither slows the safety checks nor bends the graph, whose values are one second apart. The effort follows at the next check, within a second.
- Failed: a rebase stopped on a conflict in this file while later commands went on, so the work was rebuilt on a clean base. The code review found that F3 worked as `r`, that Left could end the session a moment later, that an arrow in two parts was lost, and that scrolling could raise the target, because terminals turn the wheel into arrow keys. All four are fixed with tests. A second review found that a click could stop the session in old terminals, which send its position as raw letters; that is fixed too. About 10 seconds with the real sensors and heater worked. Not tested: scrolling with a real mouse in Terminal and iTerm2, and a long real session.

## 2026-12-27: Friendlier menu (#17)

- Done: the menu shows the current case temperature and says when the target is already reached, and a time of 0 minutes or less ends with an explanation instead of `Time is up.` Both values are still accepted. 88 tests pass.
- Learned: a reading that fails in the menu had to become a start error, because any other error there counts as the user leaving.
- Failed: nothing. Not tested: a sensor that fails on a real Mac while the menu is open.

## 2026-12-27: Target on the graph (#18)

- Done: a labeled line marks the target on the graph, and the graph stretches to include it, so the distance left is visible. 93 tests pass.
- Learned: a target far away would flatten the graph, so it is marked only within 10 C of the temperatures shown.
- Failed: a test for the colors of the graph rows used a target of 35 C, which now adds empty rows above the graph; it runs without a target instead, and the line has its own color test. The code review found that a column lost its top when it reached the target exactly, which is fixed. Not tested: a long real session.

## 2026-12-27: Target always on the graph (#19)

- Done: the graph marks every target, not only one within 10 C of the temperatures shown. The user chose this over a line at the edge of the graph. 95 tests pass.
- Learned: the line that vanished above 44 C, with the case at about 34 C, looked like a limit on the target.
- Failed: nothing. Known cost: a target far away makes the curve flatter. Not tested: a long real session.

## 2026-12-27: Global command (#20)

- Done: the README says how to install `bonfire` as a command. The release build is one file of about 200 KB that needs only macOS libraries, so a copy in `~/.local/bin` is enough. Checked from a fresh login shell and in a session of about 10 seconds with the real sensors.
- Learned: nothing new.
- Failed: nothing. Not tested: a Mac where `~/.local/bin` is not on the `PATH`.

## 2026-12-27: Uninstall (#21)

- Done: the README has a section on how to remove Bonfire entirely. The source has no code that writes files, and a search of the library, cache and temporary folders found only files of development tools, so an uninstall command would add code for one `rm`.
- Learned: nothing new.
- Failed: nothing. Not tested: the steps themselves, because the command is in use on this Mac.

## 2026-12-27: Matrix multiply and add (#22)

- Done: the CPU and the GPU both calculate A x B + C with square random matrices. Each worker starts at 1 x 1 and doubles the size while a product fits in the control cycle; an M3 Pro settles at 1024 on the CPU and 4096 on the GPU in about 1.2 seconds. The size also follows a Mac that gets busy or free later. The new load drew 70.2 W and the old one 63.0 W, means of seven alternating runs with overlapping ranges. 108 tests pass. The GPU calculation was checked by hand from 1 x 1 to 64 x 64. A real session of 12 seconds worked, and Ctrl-C during the growth stopped it in 0.14 seconds.
- Learned: Metal makes random numbers only in fours, so a 1 x 1 matrix crashed the program until its buffer got room for four. Swift's arrays kept 900 MB of the size that turned out too large, so the CPU matrices use memory straight from the system.
- Failed: a first version with a narrow CPU result drew no more than the old load. The code review found that a large product overran the share of a low effort, so 5% effort worked the GPU about half the time; workers now rest longer after an overrun, with tests. A second review found that closing the lid could count as hours of work, that a failed trial of a larger size ended the session, that a worker could stay on a size that was too slow, and that the size never changed again after the start. A third one found that a size that had worked before still ended the session when it failed later. All five are fixed; only the lid has no test. Known cost: small drawing jobs wait up to 14 ms for the GPU instead of 7 ms, for 95% of them. Not tested: the case temperature in a long session, and other Macs.

## 2026-12-27: Richer dashboard (#23)

- Done: the dashboard shows the gain, the time to the target, the matrix sizes and the battery, and one screen serves the setup and the session. 139 tests pass. Checked as pictures in dark and light at 34 to 100 columns, and with the real sensors in a pseudo-terminal for about a minute.
- Learned: the battery sensor has steps of 0.05 C and changes every few seconds, so the speed of the last minute is usable. Against an 8-minute run, the estimate was typically 0.4 minutes off, and up to 2.5 minutes too early in the first rush. That run raised the case from 33.0 C to 38.5 C, much more than the README said for an older load.
- Failed: a line kept free for messages left a hole in the setup screen; the messages now use the line under the name. The code review found that minutes of holding counted as `levelled off` when the target went up, and that `36,5` was read as 365 because the comma was dropped. Both are fixed with tests. Not tested: `levelled off` on a real Mac, a switch between battery and charger, and Terminal and iTerm2 by eye.

## 2026-12-27: Graph in the color of the chip (#24)

- Done: the whole graph has one color, from blue at 45 C to red at about 75 C on the chip. The dot of the chip has the same color, so it explains the graph; the dot of the case became violet, which the scale does not use. 141 tests pass.
- Learned: in a real session of one minute at full effort on an M3 Pro, the chip went from 51.5 C to 68.0 C and the graph from teal over green and yellow to orange. Near the limit between two colors it switched back for one second twice.
- Failed: nothing. Not tested: blue and red in a real session, other Macs, and Terminal and iTerm2 by eye.
