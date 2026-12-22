# Maestro E2E flows

`save-state-sync.yaml` proves that save state cloud sync (PR #259) survives a full reinstall against a RomM 5.5 server: it logs in to a demo server, turns on cloud save sync and the native emulator engine, downloads the GBA homebrew ROM "simonchu", saves to slot 0 in-game, wipes the app, logs back in, downloads the same ROM again, and checks that slot 0 comes back occupied (a date instead of "Empty") and loads cleanly. Shared steps live in `subflows/login.yaml` and `subflows/enable-sync-native.yaml` so other flows can reuse them. Needs a real RomM 5.5+ server; credentials are never hardcoded, only passed as env vars.

Run it with:

```
maestro test --device <simulator-udid> \
  -e ROMM_URL=https://your-romm-server \
  -e ROMM_USER=your-user \
  -e ROMM_PASSWORD=your-password \
  .maestro/save-state-sync.yaml
```
