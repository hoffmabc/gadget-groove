# GadgetGroove

**Revive your discontinued Alexa Gadgets on macOS — no Echo required.**

GadgetGroove is a lightweight, native macOS menu-bar app that connects over Bluetooth (RFCOMM Channel 4) to discontinued Alexa Gadgets like the **Gemmy Twerking Bear**, **Big Mouth Billy Bass**, and **Echo Wall Clock**. It makes them dance automatically to **any audio coming out of your Mac** (YouTube, Spotify, Apple Music, browser tabs, games, Zoom, anything), with **zero virtual audio drivers** (no BlackHole needed). It can also make them **lip-sync** to anything you type.

[**⬇ Download GadgetGroove 1.0.0 (.dmg)**](https://github.com/hoffmabc/gadget-groove/releases/download/v1.0.0/GadgetGroove-1.0.0.dmg) · [All releases](https://github.com/hoffmabc/gadget-groove/releases)

## Features
- **System Audio Reactive Mode (Default):** Uses the native macOS 14.2+ Core Audio Process Tap to listen to all system audio output from any app (Spotify, Apple Music, YouTube, browser audio, games, etc.). It estimates tempo (BPM) in real time and starts/stops your gadget smoothly with smart silence debouncing.
- **Apple Music & Spotify Mode:** Watches Apple Music (including real track BPM metadata) and Spotify playback directly, without touching system audio capture.
- **Speak Text… Lip-Sync (⌘S):** Type anything and your Mac speaks it while your gadget moves its mouth in real time. Audio-driven dancing is paused while it speaks, so the gadget's own voice coming out of your speakers won't switch it from lip-syncing to twerking. A **Stop Speaking** item appears while it's talking.
- **Mouth Talk (Test):** Streams a short lip-sync sequence to check mouth movement.
- **Manual Controls:** One-click **Dance Now / Stop Dancing** from your menu bar.
- **Auto-Detection:** Automatically finds paired Alexa Gadgets (Twerking Bear, Billy Bass, Echo Wall Clock, or any device advertising the Alexa Gadgets service `0x1201`). You can also pick any paired Bluetooth device.
- **Live Audio Meter:** Watch your Mac's real-time audio level and detected BPM right in the menu bar dropdown.
- **Zero Dependencies:** Pure native Objective-C using Apple's Cocoa, IOBluetooth, CoreAudio, and AVFoundation frameworks.
- **Universal:** One build runs on both Apple Silicon and Intel Macs.

### How lip-sync works
Amazon's Alexa Gadgets Toolkit sends mouth shapes as `Speechmarks` directives. The gadget firmware's protobuf definition allows only **one viseme per `Speechmarks` directive**, so packing several visemes into one packet made the bear ignore them (it just gave a little twerk). GadgetGroove instead:

1. sends `wakeword=active` (`Alexa.Gadget.StateListener`),
2. streams **one uppercase `VISEME` per directive** (`a, e, i, o, u, p, t, s, k, f, r`, with `sil` for pauses), spaced about 130 ms apart,
3. sends `sil` and then `wakeword=cleared` when speech ends.

For **Speak Text…**, `AVSpeechSynthesizer` reports each word as it is spoken. GadgetGroove maps that word's vowels and consonants to 1–3 visemes and streams them to the gadget.

## Requirements
- **macOS 14.2 (Sonoma) or later** (Apple Silicon or Intel)
- A Bluetooth-paired Alexa Gadget (e.g., Gemmy Twerking Bear, Big Mouth Billy Bass)

## Install
1. Download **GadgetGroove-1.0.0.dmg** from the [latest release](https://github.com/hoffmabc/gadget-groove/releases/latest) and open it.
2. Drag **GadgetGroove.app** into **Applications**.
3. This build is ad-hoc signed (not notarized by Apple), so macOS may block the first launch. Either:
   - **right-click** (or Control-click) **GadgetGroove.app** in Applications and choose **Open**, then click **Open** again, or
   - run `xattr -cr /Applications/GadgetGroove.app` in Terminal.
4. Pair your gadget in **System Settings → Bluetooth** (hold the gadget's button until it enters pairing mode).
5. Launch **GadgetGroove** and look for the pawprint icon in your Mac's menu bar.
6. Approve the one-time **Bluetooth** and **System Audio Recording** permission prompts.
7. Play any music or video on your Mac and your bear starts dancing automatically. To make it talk, choose **Speak Text…** (⌘S) from the menu.
   *(Tip: If the bear went to sleep, tap its button once to wake it.)*

## Building from Source
You only need the macOS Command Line Tools (`xcode-select --install`):

```bash
# Native build (.app + .dmg)
./build.sh

# Universal build (arm64 + x86_64)
./build.sh --universal

# Sign with a Developer ID instead of ad-hoc
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" ./build.sh --universal
```

Logs are written to `~/Library/Logs/GadgetGroove.log` (also available via **Open Logs** in the menu bar).

Always quit GadgetGroove normally (menu → **Quit GadgetGroove**, or ⌘Q). Force-killing it can leave the gadget's Bluetooth channel half-open until the gadget is power-cycled.

## License
[MIT](LICENSE) © 2026 Brian Hoffman

GadgetGroove is an independent project and is not affiliated with or endorsed by Amazon, Gemmy, or Alexa.
