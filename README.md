# MPC Element Control

[![Tests](https://github.com/kmutafchiev/mpc-element-control/actions/workflows/tests.yml/badge.svg)](https://github.com/kmutafchiev/mpc-element-control/actions/workflows/tests.yml)

MPC Element Control lights the Akai MPC Element's pads and buttons, remaps them, and switches between presets from
Ableton Live, without Akai's driver.

## Why this exists

Akai's driver for the MPC Element does not support Macs with Apple silicon (ARM: M1 and later). The version examined here,
3.3.11, contains only Intel code, which the MIDI service of macOS cannot load on these Macs. Without it:

- In its default mode, the Element does not show up as a MIDI device at all.
- In low power mode, it works as a plain MIDI controller, but its pads and buttons stay dark, because the computer has to
  switch every light on and off.

This app takes the place of the driver. It is an ordinary program that talks to the Element over USB or MIDI, so it needs no
kernel extension and no changes to the security settings of macOS.

## Installing

Download the zip from the [releases](https://github.com/kmutafchiev/mpc-element-control/releases), unpack it and follow its
`README.txt`. You need neither Xcode nor Python: a short script installs the app and starts it at every login. It runs on Macs
with Apple silicon; it is built for macOS 13 and later, but has only been tried on macOS 27.

Apple has not checked the app, because that takes a paid developer account, so macOS would refuse to run the download. The
installer says so and asks before it lifts that block, for this app only. To check that a zip was built from this repository:

    gh attestation verify MPC-Element-Control-1.0.0.zip --repo kmutafchiev/mpc-element-control

## Usage

    ./mpc-element-control [--idle 0-63] [--hit velocity|0-63] [--buttons 0|1]

- `--idle` pad colour at rest (default 1, dim green; 0 = dark)
- `--hit` colour when hit (default `velocity`: yellow, orange, red by force)
- `--buttons` button lights at rest (default 0; 1 = always on)

Stop it with Ctrl-C. Only one copy can run at a time.

## Building

    make            # builds mpc-element-control
    make test       # runs the tests
    make lint       # looks for likely mistakes
    make install    # builds, installs and starts it at every login

| In `app/`          | What it does |
|--------------------|--------------|
| `MPCApplication`   | Connects the parts and keeps looking for the Element |
| `MPCController`    | Turns presses into remapped MIDI, applies configurations |
| `MPCLights`        | Decides which lights are on |
| `MPCBeatClock`     | Turns MIDI clock into Tap's blink |
| `MPCUSBConnection` | Talks to the Element in default mode |
| `MPCMIDIPorts`     | The ports other apps see, and the Element in low power mode |
| `MPCPanelServer`   | Exchanges messages with the Live device |
| `MPCUSBWatcher`    | Notices an Element being plugged in, in default mode |
| `MPCProcessWatcher` | Notices that the MIDI service of macOS ended; the app then restarts |
| `MPCLivenessMonitor` | Notices an Element that stopped answering |
| `MPCProtocol`      | Note, controller and light numbers |

## Modes

USB ID 09E8:0021 in both.

- **Low power mode**: standard USB MIDI. macOS shows the ports MPC Private, MPC Public and MPC Port 1. Lights go to MPC Public.
- **Default mode**: interface 1 is vendor-specific (class 255), so macOS makes no ports. It still carries normal
  USB-MIDI packets (bulk in 0x82, out 0x01); the public port is cable 1. The app drives it over USB.

In both modes, what you play (remapped, if set) comes out of the MIDI port "MPC Element Control". In low power mode the
original "MPC Public" port still exists too: turn off its Track switch in Live, or notes arrive twice.

## Pads (same in both modes, channel 10)

Notes for pads 1-16 (hex): 25 24 2A 52 28 26 2E 2C 30 2F 2D 2B 31 37 33 35 (default pad program)

- Note on: lights the pad, colour by velocity. Velocity 0: off.
- CC, colour value = 8*red + green, each 0-7. 0 off, 1 dim green, 7 green, 56 red, 63 yellow. No blue seen.
  The app sends this both to the pad's note number and to its index 0-15; which one matters was not separated.
- The SysEx RGB format of the MPC Studio Mk2 (F0 47 47 .. 65 ..) does nothing here.

## Buttons (channel 1, decimal)

Lights: CC <light number>, 0 = off, 1 = on. No dim level.

| Button      | Default: sends | Default: light | Low power: sends | Low power: light |
|-------------|----------------|----------------|------------------|------------------|
| Full Level  | note 39        | 39             | note 39          | 39               |
| 16 Level    | note 40        | 40             | note 40          | 40               |
| Rec         | CC 119         | 73             | note 67          | 67               |
| Overdub     | CC 114         | 80             | note 73          | 73               |
| Play        | CC 118         | 82             | note 80          | 80               |
| Mute Track  | note 117       | 117            | note 50          | 50               |
| Solo Track  | note 118       | 118            | note 51          | 51               |
| Tap         | note 53        | 53             | note 96          | none              |

Buttons without a light (default / low power): Undo note 67 / 53, Erase note 9 / 9, Note Repeat note 11 / 43,
Main note 52 / 48, Stop CC 117 / note 81, Play Start CC 113 / note 83, Pad Bank note 121 / 49, Track Up note 120 / 14,
Track Down note 119 / 15. Names of these nine come from the manual's diagram and the order they were pressed.

## Lights from other apps

Send to the MIDI destination "MPC Element Control Lights": notes flash pads, CC on channel 10 (pad note, colour) sets a pad,
CC on channel 1 (default-mode light number, 0/1) sets a button in either mode.

## Tap blinks with the tempo (default mode)

MIDI clock sent to "MPC Element Control Lights" blinks Tap on each beat. In Ableton Live: Settings > Link, Tempo & MIDI,
find the output "MPC Element Control Lights" and turn on Sync. Tap has no light in low power mode, so nothing blinks there.

## Max for Live device

Drag `live-device/MPC Element.amxd` onto a MIDI track. Keep
`mpc-element-panel.js` and `mpc-element-link.js` next to it. The app must be running. The device needs a version of Live
with Max 9; it was tested with Live 12.4.2 Suite.

- **Preset** (1-16) and **Brightness** are Live parameters: automate them, or map them to MIDI or keys.
- Edits go into the current preset at once and are saved with the Live set.
- Click a pad or button to edit it. Shift-click adds more, double-click a pad selects all 16.
- **Rest / Hit** choose which colour the palette sets. **By force** makes the hit colour follow velocity.
- **Sends**: note, CC or nothing. Drag the number up or down; with several selected they get consecutive numbers.
- Use one copy of the device at a time: all copies control the same hardware.

Rebuild it with `python3 live-device/build.py`.

### How it talks to the app

The device and the app exchange small messages over UDP, on ports 9021 (app) and 9022 (device). Both listen on this Mac's
internal address only, so nothing on the network can reach them, and both ignore messages they do not know. Other programs
on the same Mac can still send to them. The messages are described in `app/MPCPanelServer.h` and `app/MPCProtocol.h`.

On the device's side this is done by `mpc-element-link.js` in Node for Max, which comes with Live Suite, because Max's own
`udpreceive` accepts messages from the whole network. It runs beside Live as two small processes, about 115 MB together.

## Start at login

`./install.sh` copies the app to `~/Library/Application Support/MPC Element Control` and starts it now and at every login.
Run it again after rebuilding. `./install.sh remove` undoes it.

To see what it has been doing:

    log show --last 1h --predicate 'subsystem == "local.mpc-element-control"'


- Stop until next login: `launchctl bootout gui/$UID/local.mpc-element-control`
- Start again: `launchctl bootstrap gui/$UID ~/Library/LaunchAgents/local.mpc-element-control.plist`

## Tests

`tests/run.sh` tests the app, the device's panel, its link to the app and the device file in a few seconds. It uses stand-ins for the
hardware, so the Element isn't needed and the running app isn't disturbed. It can't check how lights look, or Live itself.

`make lint` looks for likely mistakes without running anything: Clang's static analyzer checks the app, and ESLint the scripts
of the Live device. ESLint needs npm, which comes with Node.js; without it, that part is skipped.

GitHub builds the app and runs the tests and both linters for every pull request and every change to `main`.

## Making a release

    git tag v1.0.0
    git push origin v1.0.0

GitHub then builds, tests and packs that version, and prepares a draft release. Look it over on the releases page and publish
it there. `./package.sh 1.0.0` makes the same zip locally, after `make`.

## If the Element stays dark

The device in Live says what the app sees. **Not responding** means the Element is connected but has not answered for
about ten seconds: unplug it at the Mac for ten seconds. **App not running** means the app is not there.
**Open elsewhere** means another copy of the device is already connected; only one can be.

To see what the app noticed, and when, use the `log show` command under [Start at login](#start-at-login).

## Licence

[MIT](LICENSE). This project is not affiliated with or endorsed by Akai Professional or Ableton.
