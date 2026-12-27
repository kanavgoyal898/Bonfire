# Changelog

All notable changes to this project are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `bonfire` warms the Mac with CPU and GPU work, with `--target` and `--minutes`, and prints a status line every 5 seconds. (#2)
- A live dashboard in the terminal, centered, with a violet-to-red spectrum that works on light and dark terminals: case and chip temperature, effort, time left and a graph of the case temperature. Press `q` to stop. Piped output keeps the plain status lines. (#3)
- The Mac no longer goes to sleep on its own during a session. Closing the lid still puts it to sleep. (#5)
- A menu at the start of every session in a terminal sets the target and the minutes, with the given options filled in. (#6)
- The dashboard says in words what Bonfire is doing, and the graph shows how far back it goes. (#14)
- Every session ends with how much the case warmed and how long it took. (#15)
- The arrow keys change the target and the time of a running session, and `r` goes back to the values it started with. (#16)
- The menu shows the current case temperature and says when the target is already reached. A time of 0 minutes or less is explained instead of ending with `Time is up.` (#17)
- A line on the graph marks the target, and the graph stretches to include it. (#18, #19)
- The dashboard shows how much the case has warmed and about how long the target will take, or that the case has levelled off. (#23)
- The dashboard shows the matrix sizes on the CPU and the GPU, and the battery's charge when the Mac is not on a charger. (#23)

### Changed

- **Breaking:** without options, `bonfire` now heats at full effort until you stop it, instead of towards 35 C for 30 minutes. Use `--target 35 --minutes 30` for the old behavior. (#4)
- **Breaking:** Bonfire is now a Swift program. It needs Xcode instead of `uv`, starts with `swift run -c release bonfire`, and heats with random numbers. Options must be written in full, such as `--target`. (#11)
- The CPU and the GPU now both heat with A x B + C on square random matrices, which grow from 1 x 1 to the largest size that the Mac keeps up with. (#22)
- A setup screen in the style of the dashboard replaces the two questions of the start menu. Set the target and the time with the arrow keys or by typing, and press Enter to start. (#23)
- Narrow windows list all keys, on several lines. (#23)
- The graph is an area in one color, which goes from blue to red as the chip gets hotter, instead of a spectrum from bottom to top. The dot of the chip has the same color, and the dot of the case is now violet. (#24)

### Fixed

- The heat ends by itself when Bonfire is stuck, for example in `bonfire | less`, and a second Ctrl-C always ends the program. (#10)
- Ctrl-\ no longer leaves the terminal broken. (#10)
