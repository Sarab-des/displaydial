# DisplayDial

A small macOS menu-bar app to control an external monitor from your Mac: brightness, contrast, night mode, movie mode and white balance. No more fiddling with the buttons under the screen.

<img src="docs/panel.png" width="320" alt="DisplayDial panel">

## Features

- **Brightness and contrast** on the monitor itself, over DDC/CI (the same cable as the picture, HDMI or USB-C/DisplayPort).
- **Night mode**: warm colour from 6500K down to 1200K, with presets (Soft, Warm, Sunset, Candle, Red). Optional **Dim at night** lowers the monitor to a night brightness and puts your normal brightness back when you turn it off.
- **Movie mode**: natural 6500K colour, cinema gamma (2.4) for deeper shadows, and its own brightness and contrast.
- **White balance**: fix a tinted screen (pinkish or greenish greys). **Find neutral grey…** opens a grid; click the square that looks most neutral until the centre one does. Saved per monitor.
- **Vivid colours**: switch between the monitor's own accurate colour profile and a punchier sRGB look.
- **Several monitors**: a switcher appears when more than one is connected.
- **Follows the cable**: the icon only shows while an external monitor is connected, and your settings come back when you plug it in.
- Starts at login and restarts itself if it ever crashes.

## Requirements

- An **Apple Silicon** Mac (M1 or newer), macOS 13 or newer.
- A monitor with **DDC/CI** turned on (usually in the monitor's own menu, under System or Setup). Most monitors support it. Night mode, movie colour and white balance work even without it.
- [Homebrew](https://brew.sh) and Xcode command line tools (`xcode-select --install`).

## Install

```bash
git clone https://github.com/Sarab-des/displaydial.git
cd displaydial
./install.sh
```

This installs [m1ddc](https://github.com/waydabber/m1ddc) (the tool that talks to the monitor), builds the app into `~/Applications/DisplayDial.app` and starts it at every login. Look for the sun icon at the right end of your menu bar. Hold ⌘ and drag it to move it.

To remove it: `./uninstall.sh`.

## Good to know

- Some monitors ignore colour commands over DDC/CI. That is why night mode, movie colour and white balance are done on the Mac side, so they work on any screen.
- Turning the input source or power off over DDC/CI is left out on purpose: it would cut the link to the Mac.
- Quitting the app puts colours back to normal.
- If brightness doesn't change, check that DDC/CI is on in the monitor's menu. Some HDMI adapters and docks don't pass DDC/CI through.

## How it works

One Swift file (`DisplayDial.swift`), about 400 lines of SwiftUI:

- Brightness and contrast go to the monitor through `m1ddc`, addressing the monitor by its system UUID.
- Night, movie and white balance change the screen's gamma table (`CGSetDisplayTransferByFormula`), per monitor.
- Vivid colours switches the display's ColorSync profile.
- Settings are kept in `UserDefaults`.

## Free and open source

DisplayDial is free, and always will be. You're welcome to use it, change it, fork it and build your own tools on top of it. The MIT license lets you do all of that, including in commercial projects, as long as you keep the license notice.

Ideas, bug reports and pull requests are welcome: open an issue or send a PR. Everything lives in one Swift file, so it's an easy place to start.

## License

[MIT](LICENSE)
