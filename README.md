# Reflex

Record your touches and replay them with one tap, like **FRep (Finger Replayer)** on Android. For jailbroken **iOS 15, 16 and 17** on **Dopamine** (rootless) and **Dopamine RootHide**.

## Features

- **Floating console** with two buttons, over every app:
  - upper button: choose a record (tap or flick), double-tap for the next page (Main / Sub / Back), hold to edit it in the app
  - lower button: ● record, ▶ replay, ■ stop; drag it to move the console
- Records **every touch** with its timing: taps, swipes, long presses, several fingers
- **Repeat** (a number of times or until stopped), **speed**, pause between repeats, start delay
- Records per app, or for all apps
- **Scripts made of steps**, named as you like: taps and swipes (as recorded), **image checks** ("if this is on screen: tap it / go to a label / stop, otherwise …"), **labels**, **go to** (with a limit, for loops like "repeat while this image is still shown"), **waits**
- **Screenshot mode** on the console (📷, past New Recording): take screenshots while you play, then turn them into taps and image checks in the app
- **+** to start an empty script; reorder, duplicate and delete steps
- **Zoomable picture editor**: pinch to zoom, tap to place a touch exactly, drag to draw the image box
- **Image matching**: before a touch, wait until the screen shows an image (at the same place or anywhere) and touch where it was found; if it isn't found: stop, skip the touch or continue
- Stop a replay by touching the screen or pressing a button
- Recording modes **Simple** and **Till Gap**, Edit after Recording, restricted apps
- Share and import records (`.reflex` files)
- **Control Center toggle** to show or hide the console (CCSupport is installed with Reflex); opening the app also turns the console on

## How it works

- `tweak/` (SpringBoard): an `IOHIDEventSystemClient` sees every touchscreen event while recording; replay builds digitizer events and dispatches them with the touchscreen's sender ID. The console is a small SpringBoard window. Image matching compares the screen with the picture saved when the touch was recorded (`tweak/RFMatch.c`).
- `app/`: the Reflex app (records, editors, settings).
- Data: `/var/mobile/Library/Reflex` (records, settings, log).

## Install

Add the Sileo source **https://stefanncm.github.io/reflex/** and install Reflex, then respring.

## License

GPL-3.0. See [LICENSE](LICENSE). Zip support uses miniz (MIT, see `app/zip/miniz/LICENSE`).
