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

# Save flows against two local servers

`saves/run.py` plays small generated Game Boy games in the app, with two throwaway RomM servers next to it.
After every step it compares the files on the device and the saves on the server, not only what the screen says.

You need Docker, Maestro, Java 17 and a booted iOS simulator.

```
# with 461 481 added for the scenarios with an older RomM
.maestro/server/servers.sh up a b 461 481
python3 .maestro/saves/run.py --list
python3 .maestro/saves/run.py --app romm.app --old-app romm-before.app --device <udid>
python3 .maestro/saves/run.py --app romm.app --device <udid> server_is_newer two_accounts
.maestro/server/servers.sh down
```

- `--app` is a simulator build, installed before each scenario. Build it with the `romm` scheme.
- `--old-app` is only for the `update_…` scenarios: a build from before saves were kept apart per server.
- `--second` is only for `second_device`: another booted simulator.
- `--evidence` is where pictures and the sync log go, by default `/tmp/romm-e2e`. After a failure it also holds a copy of the app's files.

Each scenario starts with a wiped app and empty servers, so they can run in any order and on their own.
The app is wiped on the simulator you name, so do not use one whose data you still need.
A scenario takes two to six minutes.

If every native start crashes in `AudioToolbox`, the audio service of the Mac hangs. `sudo killall coreaudiod` helps.

## Servers

`servers.sh` starts separate RomM servers that only listen on 127.0.0.1.
Without names it starts a and b.

| Server | RomM | Addresses | Games |
| --- | --- | --- | --- |
| a | 5.5.2 | http://127.0.0.1:18180, http://127.0.0.1:18182 | Alpha, Bravo, Timer |
| b | 5.5.2 | http://127.0.0.1:18181, http://127.0.0.1:18183 | Bravo, Charlie |
| 461 | 4.6.1 | http://127.0.0.1:18186, http://127.0.0.1:18187 | Alpha |
| 481 | 4.8.1 | http://127.0.0.1:18188, http://127.0.0.1:18189 | Alpha |

All of them have the users `anna` (admin) and `ben` (viewer).
Their random password is in `~/.cache/romm-e2e/env` and goes away with `servers.sh down`.
The id of Bravo differs between a and b, and the same id is a different game on each.
RomM before 4.9.0 cannot plan a sync, so the `461_…` and `481_…` scenarios check that the app compares the saves itself.

Some scenarios need the server to vanish in the middle of a sync.
They sign in through `server/proxy.py`, which cuts the connection at a chosen request.

## Games

`server/make_roms.py` writes the games, so there is nothing to download and no license to check.
A game counts one up on every start and on every press of A or B, and saves the number at once.
A save therefore reads as a letter and a number: `A03` is Alpha at 3.
The simulator always reports a controller, which hides the touch controls of the native player, so there only the starts count.

## What needs a real iPhone

- Delta: hand a game over, play, and get the save back from its folder.
- Manic EMU and RetroArch: pick their save folder in the Files dialog, then sync. The scenarios skip that dialog.
- Controller and touch controls: the simulator always reports a controller, so the touch controls never show.
- Background: lock the phone or switch apps while playing and while syncing, then come back.
- Killing the app while playing: the last save has to be there on the next start.
- Losing the network: flight mode, and moving from Wi-Fi to mobile data.
