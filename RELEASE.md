# GadgetGroove — Direct-Download Release Kit (Gumroad / LemonSqueezy / GitHub)

Why direct download instead of the Mac App Store?
- **No sandbox restrictions** (Core Audio Process Taps + raw IOBluetooth RFCOMM Channel 4 + AppleScript work cleanly out of the box).
- **No App Review trademark friction** over third-party gadget names ("Alexa", "Gemmy", "Twerking Bear").
- **Higher margin & faster iteration** on Gumroad / LemonSqueezy ($2.99–$4.99, or Pay-What-You-Want with a $3 suggested price) or GitHub Releases + tip jar.

---

## 1. Developer ID Signing & Notarization (for public buyers)

Before uploading `GadgetGroove-1.0.0.dmg` to Gumroad or GitHub so buyers never see a Gatekeeper warning:

```bash
# 1. Build a universal (Apple Silicon + Intel) signed .app and .dmg
export DEVELOPER_ID="Developer ID Application: Brian Hoffman (YOUR_TEAM_ID)"
./build.sh --universal

# 2. Sign the DMG itself
codesign --force --timestamp --sign "$DEVELOPER_ID" GadgetGroove-1.0.0.dmg

# 3. Store notarytool credentials once (if not already stored)
# xcrun notarytool store-credentials "notary-profile" \
#   --apple-id "you@example.com" --team-id "YOUR_TEAM_ID" --password "app-specific-password"

# 4. Submit DMG for Apple notarization
xcrun notarytool submit GadgetGroove-1.0.0.dmg \
  --keychain-profile "notary-profile" --wait

# 5. Staple the notarization ticket to the DMG
xcrun stapler staple GadgetGroove-1.0.0.dmg

# 6. Verify Gatekeeper acceptance
spctl -a -vv -t open --context context:primary-shoe GadgetGroove-1.0.0.dmg || \
  xcrun stapler validate GadgetGroove-1.0.0.dmg
```

---

## 2. Gumroad / LemonSqueezy Listing Copy

**Product Name:**
`GadgetGroove for macOS — Revive Your Twerking Bear & Alexa Gadgets`

**Price:**
`$3.99` (or Pay What You Want, `$3+` recommended)

**Short Tagline:**
> Make your discontinued Gemmy Twerking Bear (and other Alexa Gadgets) dance to *any* audio on your Mac — Spotify, YouTube, Apple Music, games, anything. No Echo required.

**Product Description:**
Amazon discontinued third-party Alexa Gadgets years ago, leaving thousands of Gemmy Twerking Bears and Big Mouth Billy Basses gathering dust on shelves.

**GadgetGroove** brings them back to life directly from your Mac's menu bar over Bluetooth:

- **Dances to ANY Mac Audio:** Uses native macOS Core Audio Process Taps to react to YouTube, Spotify, Apple Music, browser tabs, or games — with **no virtual audio drivers** (no BlackHole required).
- **Live Tempo Detection:** Estimates BPM in real time and adjusts sensitivity (High / Medium / Low) with smart silence debouncing so songs flow smoothly.
- **Apple Music & Spotify Mode:** Prefer track-only control? Switch modes in one click.
- **Manual Controls:** Trigger **Dance Now**, **Stop**, or **Mouth Talk** anytime from your menu bar.
- **Native & Lightweight:** Pure macOS Objective-C menu-bar app. Requires macOS 14.2 or later (Apple Silicon & Intel).

**What's Included:**
- `GadgetGroove-1.0.0.dmg` (notarized macOS app — drag to Applications and go)
- Free updates for v1.x

---

## 3. GitHub Release Notes Template

```markdown
## GadgetGroove v1.0.0

Revive discontinued Alexa Gadgets (Gemmy Twerking Bear, Big Mouth Billy Bass, Echo Wall Clock) over native macOS Bluetooth — no Echo required.

### Highlights
- **System Audio Reactive Mode:** Native macOS 14.2+ Core Audio Process Tap reacts to any audio playing on your Mac with real-time RMS level meter + BPM estimation (zero virtual drivers).
- **Apple Music & Spotify Mode:** Automatic play/pause syncing with Apple Music BPM metadata.
- **Manual Mode:** Instant Dance Now / Stop Dancing / Mouth Talk controls from the menu bar.
- **Auto-Detection:** Finds paired Alexa Gadgets automatically over RFCOMM Channel 4.

### Install
Download `GadgetGroove-1.0.0.dmg`, drag **GadgetGroove.app** to **Applications**, and grant Bluetooth + System Audio Recording permissions on first launch.
```

---

## 4. Launch Post Copy (X / TikTok — pair with a 15-second video of the bear twerking to Spotify/YouTube!)

> Amazon killed Alexa Gadgets years ago, so my Gemmy Twerking Bear has been a paperweight on my shelf.
>
> Reverse-engineered its Bluetooth protocol today and built **GadgetGroove** — a tiny macOS menu-bar app that makes it twerk to *anything* playing on my Mac (Spotify, YouTube, whatever) with no Echo and no virtual audio drivers.
>
> Grab the Mac app here: [link]
