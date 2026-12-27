# Bonfire

**A hand-warmer for your MacBook.** On cold winter days, aluminium gets icy. Bonfire puts a closed-loop load on your CPU and GPU to warm the whole case up — and watches the temperatures the whole time, and stops if macOS reports serious thermal pressure.

<img src="docs/assets/image.jpg" alt="Illustration of a campfire glowing in a desert at night" width="100%">

## Install

You need a Mac with Apple silicon, macOS 15 or later, and [Xcode](https://developer.apple.com/xcode/) 16 or later.

```sh
git clone https://github.com/kanavgoyal898/Bonfire.git
cd Bonfire
swift build -c release
```

To run it from any folder as `bonfire`, copy it to a folder on your `PATH`:

```sh
mkdir -p ~/.local/bin
install .build/release/bonfire ~/.local/bin/
```

If your shell does not find `bonfire`, add `export PATH="$HOME/.local/bin:$PATH"` to `~/.zshrc` and open a new terminal. To update, run `git pull`, build and copy it again.

## Use

```sh
bonfire                            # full effort until you press q
bonfire --target 35 --minutes 30   # heat towards 35 C for 30 minutes
bonfire --minutes 60               # full effort for an hour
```

Without the copy, use `swift run -c release bonfire` in the project folder instead.

In a terminal, each session starts with a short menu that shows the case temperature, the target and the time. Press Enter to keep a value, or type a new one. `inf` means no limit, and `q` quits. The heating starts after the second answer.

```
Bonfire: Enter keeps the value in brackets, inf means no limit, q quits.
The case is at 30.6 C now.
Target in C [inf]: 35
Minutes [inf]: 30
```

The menu tells you when the case is already as warm as the target. With a time of 0 minutes or less, Bonfire says that there is nothing to do and ends.

Options that you give on the command line are already filled in. There is no menu when the input or the output is a file or a pipe.

The dashboard stays centered in the window. The graph follows the spectrum of white light, from violet at the bottom to red at the top. The colors work on light and dark terminals, and it keeps your terminal's own background and text color. This is an example of `--target 35 --minutes 30` with made-up values:

```
                            Bonfire
                     Heating at full effort
                   target 35 C  ·  24:39 left

         30.6 C              72.4 C              100%
         ● case              ● chip             ● effort

  target ─────────────────────────────────────────────────────

                                               ▁▁▂▂▃▃▄▄▄▅▅▅▆▆▆
                                  ▁▁▂▃▃▄▅▅▆▇▇█████████████████
                         ▁▂▃▄▅▅▆▇█████████████████████████████
                 ▁▃▃▄▅▆▇██████████████████████████████████████
         ▁▂▃▄▅▆▇██████████████████████████████████████████████
  ▁▁▂▄▅▆▇█████████████████████████████████████████████████████
  5:21 ago              19.0 C to 30.6 C                   now

  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

      ↑↓ target  ·  ←→ time  ·  r reset  ·  q to stop
```

- The line under the name says what Bonfire is doing: heating at full effort, easing off near the target, or holding because the case is warm enough.
- **Case** is the battery temperature. The battery lies under the palm rests, so it is close to what your hands feel, but it is not the surface itself.
- **Chip** is the hottest part of the processor.
- The graph shows the case temperature since the start. Below it are how long ago the start was, and the lowest and highest value. A line marks the target. The graph stretches to include it, so a target far away makes the curve flatter.
- **Effort**, also shown as the thin bar, is how hard Bonfire works. It falls from 100% to 0% over the last degree below the target, and stays at 100% without a target.

While it runs, these keys change the session and keep the graph:

| Key | What it does |
| --- | --- |
| Up, Down | Raise or lower the target by 1 C. Without a target, Down holds the case at its current temperature, rounded up. |
| Right, Left | Add or take away 5 minutes. Without a time limit, Left sets one that ends in 30 minutes. |
| `r` | Go back to the target and time that the session started with |

Left and `r` never end the session: they change the time only if at least a minute is left afterwards. Scrolling does nothing. To select text in the dashboard, hold Fn in Terminal or Option in iTerm2.

Press `q` or Ctrl-C to stop. At the end Bonfire says how much the case warmed and how long it took, for example `Case 30.6 C -> 35.0 C in 24:10`.

The dashboard adapts to the window: a narrow one stacks the values, and a short one hides the graph. Set `NO_COLOR=1` to turn the colors off. When the output goes to a file or a pipe, Bonfire prints a plain status line every 5 seconds instead; give it `--minutes`, or it runs until you stop it with Ctrl-C.

Warming is slow: on an M3 Pro, a 10-minute run at full effort raised the case from 34.3 C to 35.5 C, and it levelled off there. A target above what the Mac can reach keeps it at full effort until the time is up.

## Before you use it

`--target` and `--minutes` have no limits, and without them Bonfire heats at full effort until you stop it. It stops by itself only when:

- the time is up,
- macOS reports serious thermal pressure,
- a temperature reading fails, or
- the GPU work fails.

The heat also pauses when Bonfire cannot check the temperatures for 15 seconds, for example because nothing reads its output.

It does **not** stop when you unplug the charger or when the battery gets hot. It drains the battery quickly, a session without `--minutes` can run it flat, and heat ages batteries faster.

Bonfire keeps the Mac from going to sleep on its own during a session, also on battery. The display can still turn off while the heating goes on. Closing the lid still puts the Mac to sleep.

## Uninstall

Press `q` in any running session, then delete the command:

```sh
rm ~/.local/bin/bonfire
```

Then delete the `Bonfire` folder that you cloned. That is everything: Bonfire saves no settings, logs or other files, and nothing of it runs in the background. If you added the `PATH` line to `~/.zshrc` only for Bonfire, remove that too.

## Development

```sh
swift format lint --strict -r Sources tests Package.swift && swift test && swift build -c release
```

This is the full check that CI runs on each pull request.
