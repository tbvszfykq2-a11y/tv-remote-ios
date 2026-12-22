# TV Remote

Local-network remote for a Samsung Tizen TV. No cloud, no account, no telemetry.

Companion to the TV de-bloat / custom-UI work in
`~/docs/superpowers/specs/2026-12-22-samsung-tv-ctl-design.md`.

Built as an unsigned IPA via GitHub Actions with
[Jeho974/ipa-build-template](https://github.com/Jeho974/ipa-build-template), then
side-signed on device with SideStore. Push to `main` to produce a release.

## What it does

- Finds the TV on your Wi-Fi (or takes its address by hand)
- Pairs once with a TV-side approval; the token lives in the Keychain and the
  certificate is pinned
- Sends keys, text and app launches over Samsung's local WebSocket channel
- Lists installed apps, with a known-ID fallback for firmware that refuses

## Protocol notes

`wss://<tv>:8002/api/v2/channels/samsung.remote.control?name=<base64>`

- keys: `ms.remote.control` + `SendRemoteKey` (Click / Release)
- text: `SendInputString` with base64 payload, closed by `SendInputEnd`
- apps: `ms.channel.emit` with `ed.installedApp.get` / `ed.apps.launch`
- launch needs `action_type` `NATIVE_LAUNCH` for native apps, `DEEP_LINK` for web

`KEY_HDMI1`-`KEY_HDMI4` are ignored by Tizen from 2018 on, so Source cycles
inputs instead of jumping to a port.

The REST endpoint `http://<tv>:8001/api/v2/` is used for discovery only; it
gives model/year/MAC and confirms the device is a Samsung rather than a NAS.

## Untested surface

Written against documented protocol behaviour, not yet exercised against the
actual TV. The protocol carries no volume or source feedback, so the UI never
shows them as state.
