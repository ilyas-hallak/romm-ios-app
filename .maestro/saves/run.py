#!/usr/bin/env python3
"""Plays through what can happen to a save, against two real RomM servers.

run.py [--app romm.app] [--old-app romm.app] [--device UDID] [--second UDID]
       [--evidence DIR] [--list] [scenario ...]

The flows drive the screens, everything they claim is checked against the files
on the device and on the server. The number in a save goes up by one with every
start of the game, so A03 is game Alpha, started three times in a row.
"""
import argparse
import shutil
import sys
import time
import traceback
from contextlib import contextmanager

from app import APP_ID, BASE, App, Failure, Server, eventually, expect, server_saves, server_states, servers
from proxy import Proxy  # noqa: E402, app.py adds the folder

SCENARIOS = {}


def scenario(function):
    SCENARIOS[function.__name__] = function
    return function


def newest(server, game, user="anna"):
    return (server_saves(server, game, user) or [None])[0]


def begin(app, server="a", game="Alpha"):
    """A fresh install, signed in, with one game downloaded."""
    app.sign_in(server, fresh=True)
    app.download(game)
    return app.home()


# One device


@scenario
def download_stays_on_the_page(app, **_):
    app.sign_in("a", fresh=True)
    app.download("Alpha")
    app.do({"assertVisible": "E2E Alpha"}, {"assertVisible": "Downloaded"})


@scenario
def native_save_survives(app, **_):
    """Save, quit, open again: battery save and save state, here and on the server."""
    home = begin(app)
    app.play("Alpha", "save-state")
    expect(app.saves(), {f"{home}/1": "A01"}, "battery save after the first session")
    state = app.states()[f"{home}/1/states/0.dltastate"]
    eventually(lambda: newest("a", "Alpha"), "A01", "uploaded battery save")
    eventually(lambda: server_states("a", "Alpha"), [state], "uploaded save state")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A02"}, "battery save after the second session")
    eventually(lambda: newest("a", "Alpha"), "A02", "uploaded battery save")
    app.play("Alpha", start="Continue")
    expect(app.saves(), {f"{home}/1": "A01"}, "battery save after going back to the save state")


@scenario
def web_and_native_take_turns(app, **_):
    """Each engine picks up where the other one stopped."""
    home = begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "save from the native engine")
    app.play_on_web("Alpha")  # starts once and presses A twice
    eventually(lambda: newest("a", "Alpha"), "A04", "save from the web player")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A05"}, "native save after playing on the web")
    eventually(lambda: newest("a", "Alpha"), "A05", "server after playing natively again")


@scenario
def web_after_playing_twice(app, **_):
    """Only the web player has moved on, so its save has to come over."""
    home = begin(app)
    app.play("Alpha")
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A02", "second save from the device")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A05", "save from the web player")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A06"}, "native save after playing on the web")


def synced_then_played_on_web(app):
    """The device's save is on the server, and the web player went on from it.
    With a save state around RomM calls that a conflict."""
    home = begin(app)
    app.play("Alpha", "save-state")
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A02", "second save from the device")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A05", "save from the web player")
    return home


@scenario
def web_after_save_state(app, **_):
    """Nothing to ask here: the web save comes over, the old one is backed up."""
    home = synced_then_played_on_web(app)
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A06"}, "native save after playing on the web")
    expect(app.backups(), ["A02"], "backup of the save it replaced")
    eventually(lambda: newest("a", "Alpha"), "A06", "server save afterwards")


@scenario
def web_after_save_state_then_sync(app, **_):
    """The same with the sync button instead of a start."""
    home = synced_then_played_on_web(app)
    app.do("launch", "sync-screen", "sync-now")
    app.screenshot("synced")
    expect(app.saves(), {f"{home}/1": "A05"}, "local save after the sync")
    expect(app.backups(), ["A02"], "backup of the save it replaced")
    expect(newest("a", "Alpha"), "A05", "server save after the sync")


@scenario
def web_after_loading_a_state(app, **_):
    """Going back to a save state and then playing on the web, twice."""
    home = begin(app)
    app.play("Alpha", "save-state")
    app.play("Alpha")
    app.play("Alpha", start="Continue")
    eventually(lambda: newest("a", "Alpha"), "A01", "save after going back to the save state")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A04", "first save from the web player")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A07", "second save from the web player")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A08"}, "native save after playing on the web")


# Both sides moving


@scenario
def server_is_newer(app, **_):
    home = begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    Server("a").put_save("Alpha", 20)
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A21"}, "local save after another device saved")
    eventually(lambda: newest("a", "Alpha"), "A21", "server save")


@scenario
def server_is_newer_and_slow(app, **_):
    """The game must not start from the old save while the new one still loads."""
    with Proxy(BASE["a"], 18184) as proxy:
        app.sign_in("a", address=proxy.url, fresh=True)
        app.download("Alpha")
        app.play("Alpha")
        eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
        Server("a").put_save("Alpha", 20)
        proxy.slow("GET", "/api/saves/", 3)
        app.play("Alpha")
        expect(app.saves(), {f"{app.home()}/1": "A21"}, "local save after another device saved")
        eventually(lambda: newest("a", "Alpha"), "A21", "server save")


@scenario
def device_is_newer(app, **_):
    """Played while the server was off, synced by hand once it is back."""
    home = begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    servers("stop", "a")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A02"}, "local save made without the server")
    servers("start", "a")
    expect(newest("a", "Alpha"), "A01", "server save before syncing")
    app.do("launch", "sync-screen", "sync-now")
    eventually(lambda: newest("a", "Alpha"), "A02", "server save after syncing")


def both_changed(app, server="a", number=20):
    home = begin(app, server)
    app.play("Alpha")
    eventually(lambda: newest(server, "Alpha"), "A01", "first upload")
    servers("stop", server)
    app.play("Alpha")
    servers("start", server)
    Server(server).put_save("Alpha", number)
    return home


@scenario
def both_changed_keep_server(app, **_):
    home = both_changed(app)
    app.do("launch", "sync-screen", ("resolve", {"KEEP": "Keep Server"}))
    expect(app.saves(), {f"{home}/1": "A20"}, "local save")
    expect(newest("a", "Alpha"), "A20", "server save")
    expect(app.backups(), ["A02"], "backup of the local save")


@scenario
def both_changed_keep_device(app, **_):
    home = both_changed(app)
    app.do("launch", "sync-screen", ("resolve", {"KEEP": "Keep This Device"}))
    expect(app.saves(), {f"{home}/1": "A02"}, "local save")
    eventually(lambda: newest("a", "Alpha"), "A02", "server save")
    expect(app.backups(), ["A20"], "backup of the server save")


@scenario
def both_changed_then_played(app, **_):
    """Playing on without deciding must not hide that there are two versions."""
    home = both_changed(app)
    answer(app, "Decide Later and Play")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save")
    expect("A20" in server_saves("a", "Alpha"), True, "the other device's save is still there")
    app.do("launch", "sync-screen")
    app.screenshot("both-changed-then-played")
    app.do("launch", "sync-screen", {"assertNotVisible": ".*Up to date.*"})


def played_without_sync(app):
    """Synced once, then both sides went on without knowing of each other."""
    home = begin(app)
    app.play("Alpha", "save-state")
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A02", "second save from the device")
    app.play("Alpha", SYNC="NO")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A05", "save from the web player")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save before the question")
    return home


def answer(app, choice):
    """Starts the game, answers the question and plays."""
    app.do("launch", ("decide", {"GAME": "Alpha", "KEEP": choice}))
    app.screenshot("which-save")
    app.do({"tapOn": choice}, "running", "quit")


@scenario
def first_sync_with_save_on_both(app, **_):
    """A save that never got to the server, which has one from the web player."""
    home = begin(app)
    app.play("Alpha", SYNC="NO")
    expect(server_saves("a", "Alpha"), [], "server saves with sync switched off")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A03", "save from the web player")
    expect(app.saves(), {f"{home}/1": "A01"}, "local save before the question")
    answer(app, "Keep Server")
    expect(app.saves(), {f"{home}/1": "A04"}, "local save after keeping the server")
    expect(app.backups(), ["A01"], "backup of the local save")
    eventually(lambda: newest("a", "Alpha"), "A04", "server save afterwards")


@scenario
def unsynced_decide_later(app, **_):
    home = played_without_sync(app)
    before = server_saves("a", "Alpha")
    answer(app, "Decide Later and Play")
    expect(app.saves(), {f"{home}/1": "A04"}, "local save after deciding later")
    time.sleep(3)
    expect(server_saves("a", "Alpha"), before, "server saves, still undecided")
    app.do("launch", "downloads", {"assertVisible": "Conflict"})
    app.screenshot("conflict-badge")
    answer(app, "Decide Later and Play")
    expect(server_saves("a", "Alpha"), before, "server saves after being asked again")


@scenario
def unsynced_keep_server(app, **_):
    home = played_without_sync(app)
    answer(app, "Keep Server")
    expect(app.saves(), {f"{home}/1": "A06"}, "local save after keeping the server")
    expect(app.backups(), ["A03"], "backup of the local save")
    eventually(lambda: newest("a", "Alpha"), "A06", "server save afterwards")


@scenario
def unsynced_keep_device(app, **_):
    home = played_without_sync(app)
    answer(app, "Keep This Device")
    expect(app.saves(), {f"{home}/1": "A04"}, "local save after keeping this device")
    expect(app.backups(), ["A05"], "backup of the server save")
    eventually(lambda: newest("a", "Alpha"), "A04", "server save afterwards")


@scenario
def unsynced_then_sync(app, **_):
    """The sync button leaves the decision to the player."""
    home = played_without_sync(app)
    before = server_saves("a", "Alpha")
    app.do("launch", "sync-screen", "sync-now")
    app.screenshot("synced")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save after the sync")
    expect(server_saves("a", "Alpha"), before, "server saves after the sync")


@scenario
def unsynced_without_server(app, **_):
    """No server, no question."""
    home = played_without_sync(app)
    before = server_saves("a", "Alpha")
    servers("stop", "a")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A04"}, "local save made without the server")
    servers("start", "a")
    expect(server_saves("a", "Alpha"), before, "server saves")


# The server goes away


@scenario
def server_stops_while_playing(app, **_):
    home = begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    app.do("launch", ("play", {"GAME": "Alpha"}))
    servers("stop", "a")
    app.do("quit")
    expect(app.saves(), {f"{home}/1": "A02"}, "local save")
    servers("start", "a")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save once the server is back")
    eventually(lambda: newest("a", "Alpha"), "A03", "server save once it is back")


@scenario
def server_hangs_while_syncing(app, **_):
    home = begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    servers("stop", "a")
    app.play("Alpha")
    servers("start", "a")
    app.do("launch", "sync-screen")
    servers("pause", "a")
    try:
        app.do({"tapOn": "Sync Now"})
        time.sleep(5)
        expect(app.saves(), {f"{home}/1": "A02"}, "local save while the server hangs")
    finally:
        servers("unpause", "a")
    app.do("launch", "sync-screen", "sync-now")
    eventually(lambda: newest("a", "Alpha"), "A02", "server save after a second try")
    expect(app.saves(), {f"{home}/1": "A02"}, "local save")


def played_offline(app):
    """Set to the web player, played on the device while the server was off."""
    home = begin(app)
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A03", "web save")
    servers("stop", "a")
    app.do(("launch", {"ENGINE": "web"}), ("play-offline", {"GAME": "Alpha"}), "quit")
    expect(app.saves(), {f"{home}/1": "A01"}, "save made offline, which starts from the beginning")
    servers("start", "a")
    app.do(("launch", {"ENGINE": "web"}), "sync-screen", "sync-now")
    expect(newest("a", "Alpha"), "A03", "server save after a sync, still undecided")
    expect(app.saves(), {f"{home}/1": "A01"}, "local save after a sync, still undecided")
    return home


@scenario
def offline_then_keep_device(app, **_):
    """The web player goes on from the save made offline."""
    played_offline(app)
    app.do(("launch", {"ENGINE": "web"}), ("decide", {"GAME": "Alpha", "KEEP": "Keep This Device"}))
    app.screenshot("which-save")
    expect(newest("a", "Alpha"), "A03", "server save before deciding")
    app.do({"tapOn": "Keep This Device"}, "web-start", "web-quit")
    eventually(lambda: newest("a", "Alpha"), "A04", "web save after keeping this device")


@scenario
def offline_then_keep_server(app, **_):
    home = played_offline(app)
    app.do(("launch", {"ENGINE": "web"}), ("decide", {"GAME": "Alpha", "KEEP": "Keep Server"}),
           {"tapOn": "Keep Server"}, {"extendedWaitUntil": {"notVisible": "Keep Server", "timeout": 30000}})
    expect(app.saves(), {f"{home}/1": "A03"}, "local save after keeping the server")
    expect(app.backups(), ["A01"], "backup of the save made offline")
    app.do("web-start", "web-quit")
    eventually(lambda: newest("a", "Alpha"), "A06", "web save after keeping the server")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A07"}, "native save afterwards")


# Saves another emulator app has written


@contextmanager
def external_save_waiting(app, method=None):
    """RetroArch has a newer save, and the server goes away before the sync, or
    during it: when the app asks for its saves (GET) or uploads this one (POST)."""
    with Proxy(BASE["a"], 18184) as proxy:
        app.sign_in("a", address=proxy.url, fresh=True)
        app.download("Alpha")
        app.play("Alpha")
        eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
        folder = app.retroarch_folder("Alpha", 30)
        app.do(("launch", {"FOLDER": folder}), "sync-screen")
        proxy.cut(method, "/api/saves") if method else proxy.stop()
        app.do({"tapOn": "Sync Now"}, {"extendedWaitUntil": {"visible": "(?i).*waiting for the server.*", "timeout": 90000}})
        app.do({"assertVisible": "Sync Now"})
        app.screenshot("waiting")
        waiting = [path for path in app.files() if "/external/retroarch/" in path]
        expect(len(waiting), 1, "copies waiting on the device")
        app.simctl("terminate", app.device, APP_ID)
        expect(newest("a", "Alpha"), "A01", "server save while the copy is waiting")
        yield proxy


@scenario
def external_save_without_server(app, **_):
    with external_save_waiting(app) as proxy:
        proxy.restore()
        app.do("launch")
        eventually(lambda: newest("a", "Alpha"), "A30", "server save once the server is back")


@scenario
def external_save_goes_out_later(app, **_):
    with external_save_waiting(app, "POST") as proxy:
        proxy.restore()
        app.do("launch")
        eventually(lambda: newest("a", "Alpha"), "A30", "server save once the server is back")


@scenario
def external_save_is_outdated(app, **_):
    """Another device saved while the copy was waiting."""
    with external_save_waiting(app, "GET") as proxy:
        Server("a").put_save("Alpha", 40)
        proxy.restore()
        app.do("launch")
        eventually(app.backups, ["A30"], "backup of the copy that came too late")
        expect(newest("a", "Alpha"), "A40", "server save")


@scenario
def external_save_already_there(app, **_):
    """The server got the very same save another way, so nothing is backed up."""
    with external_save_waiting(app) as proxy:
        Server("a").put_save("Alpha", 30)
        proxy.restore()
        app.do("launch")
        eventually(lambda: [path for path in app.files() if "/external/retroarch/" in path], [], "copies left")
        expect(app.backups(), [], "backups")
        expect(newest("a", "Alpha"), "A30", "server save")


@scenario
def sync_without_server(app, **_):
    """The sync has to end with an error, and work again later."""
    begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    app.do("launch", "sync-screen")
    servers("stop", "a")
    app.do({"tapOn": "Sync Now"}, {"extendedWaitUntil": {"visible": ".*[Nn]etwork error.*", "timeout": 40000}})
    app.screenshot("no-server")
    servers("start", "a")
    app.do("launch", "sync-screen", "sync-now")
    expect(newest("a", "Alpha"), "A01", "server save")


# Servers and accounts


@scenario
def switch_servers_and_back(app, **_):
    """Id 1 is a different game on each server."""
    first = begin(app)
    app.play("Alpha", "save-state")
    eventually(lambda: newest("a", "Alpha"), "A01", "save on server a")
    app.log_out("Log out and keep downloads")
    app.sign_in("b")
    app.download("Bravo")
    second = app.home()
    app.play("Bravo")
    expect(app.saves(), {f"{first}/1": "A01", f"{second}/1": "B01"}, "local saves on server b")
    eventually(lambda: newest("b", "Bravo"), "B01", "save on server b")
    expect(server_states("b", "Bravo"), [], "states on server b")
    app.log_out("Log out and keep downloads")
    app.sign_in("a")
    app.play("Alpha")
    expect(app.saves(), {f"{first}/1": "A02", f"{second}/1": "B01"}, "local saves back on server a")
    eventually(lambda: newest("a", "Alpha"), "A02", "save on server a")
    expect(newest("b", "Bravo"), "B01", "save on server b")


@scenario
def switch_right_after_playing(app, **_):
    """The upload of the last session is still waiting when the server changes."""
    first = begin(app)
    app.do(("play", {"GAME": "Alpha"}))
    servers("pause", "a")
    try:
        app.do("quit", ("log-out", {"CHOICE": "Log out and keep downloads"}))
        app.sign_in("b")
    finally:
        servers("unpause", "a")
    time.sleep(10)
    expect(app.saves(), {f"{first}/1": "A01"}, "local saves")
    expect(server_saves("b", "Bravo"), [], "saves on server b")
    app.log_out("Log out and keep saves")  # nothing is downloaded from server b
    app.sign_in("a")
    app.play("Alpha")
    expect(app.saves(), {f"{first}/1": "A02"}, "local saves back on server a")
    eventually(lambda: newest("a", "Alpha"), "A02", "save on server a")


@scenario
def same_server_other_address(app, **_):
    """The server knows this device, so the app does not have to ask."""
    home = begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    app.log_out("Log out and keep downloads")
    app.sign_in("a", address="http://127.0.0.1:18182")
    app.do({"extendedWaitUntil": {"visible": "Home", "timeout": 20000}}, {"assertNotVisible": "Same Server as Before.*"})
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A02"}, "local saves under the other address")
    expect(len(app.index()["servers"]), 1, "servers the app knows")
    eventually(lambda: newest("a", "Alpha"), "A02", "server save")


@scenario
def two_accounts(app, game="Alpha", **_):
    """Two people, one device, the same game: each keeps their own save."""
    letter = game[0]
    app.sign_in("a", fresh=True)
    app.download(game)
    app.play(game, "save-state")
    app.play(game)
    eventually(lambda: newest("a", game), f"{letter}02", "save of anna")
    states = server_states("a", game)
    app.log_out("Log out and keep downloads")
    app.sign_in("a", "ben")
    app.play(game)
    eventually(lambda: server_saves("a", game, "ben"), [f"{letter}01"], "saves of ben")
    expect(server_states("a", game, "ben"), [], "save states of ben")
    expect(newest("a", game), f"{letter}02", "save of anna after ben played")
    app.log_out("Log out and keep downloads")
    app.sign_in("a")
    app.play(game)
    eventually(lambda: newest("a", game), f"{letter}03", "save of anna after coming back")
    expect(newest("a", game, "ben"), f"{letter}01", "save of ben after anna played")
    expect(server_states("a", game), states, "save states of anna")
    expect(sorted(app.saves().values()), [f"{letter}01", f"{letter}03"], "local saves")


@scenario
def two_accounts_with_clock(app, **_):
    """The same with a cartridge that has a clock, its file is separate."""
    two_accounts(app, game="Timer")


@scenario
def other_account_at_other_address(app, **_):
    begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "save of anna")
    app.log_out("Log out and keep downloads")
    app.sign_in("a", "ben", address="http://127.0.0.1:18182")
    app.do({"tapOn": "Same Server"}, "skip-password", {"extendedWaitUntil": {"visible": "Home", "timeout": 20000}})
    expect(len(app.index()["servers"]), 1, "servers the app knows")
    app.play("Alpha")
    eventually(lambda: server_saves("a", "Alpha", "ben"), ["A01"], "saves of ben")
    expect(server_saves("a", "Alpha"), ["A01"], "saves of anna")


@scenario
def switch_account_while_syncing(app, **_):
    """A sync that is still waiting for the server must not go on as ben."""
    begin(app)
    app.play("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A01", "save of anna")
    servers("stop", "a")
    app.play("Alpha")
    servers("start", "a")
    app.do("launch", "sync-screen")
    servers("pause", "a")
    try:
        app.do({"tapOn": "Sync Now"}, {"tapOn": {"id": "BackButton"}},
               ("log-out", {"CHOICE": "Log out and keep downloads"}))
    finally:
        servers("unpause", "a")
    app.sign_in("a", "ben")
    time.sleep(5)
    expect(server_saves("a", "Alpha", "ben"), [], "saves of ben")
    app.play("Alpha")
    eventually(lambda: server_saves("a", "Alpha", "ben"), ["A01"], "saves of ben after playing")
    expect(sorted(app.saves().values()), ["A01", "A02"], "local saves")


@scenario
def web_session_follows_account(app, **_):
    """The web player must not go on as the account that was logged out."""
    begin(app)
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A03", "web save of anna")
    app.log_out("Log out and keep downloads")
    app.sign_in("a", "ben")
    app.play_on_web("Alpha", user="ben")
    time.sleep(3)
    expect(newest("a", "Alpha"), "A03", "saves of anna after ben played")
    expect(newest("a", "Alpha", "ben"), "A03", "saves of ben")
    app.log_out("Log out and keep downloads")
    app.sign_in("a")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A06", "saves of anna after coming back")
    expect(newest("a", "Alpha", "ben"), "A03", "saves of ben after anna played")


# Updating from the release before saves were kept apart


def before_update(app, old_app, new_app):
    """Plays in the old version, then installs the new one over it."""
    if not old_app or not new_app:
        raise Failure("needs --old-app and --app")
    app.simctl("uninstall", app.device, APP_ID)
    app.install(old_app)
    app.sign_in("a", fresh=True)
    app.download("Alpha")
    app.play("Alpha", "save-state")
    app.play("Alpha")
    expect(app.saves(), {"1": "A02"}, "local saves before the update")
    eventually(lambda: newest("a", "Alpha"), "A02", "server save before the update")
    files = app.saved_files()
    app.install(new_app)
    return files


@scenario
def update_saves_are_mine(app, app_path=None, old_app=None, **_):
    """The app asks once, and everything goes on where it was."""
    before = before_update(app, old_app, app_path)
    app.do("launch", ("claim-saves", {"MINE": "Yes, They Are Mine"}))
    expect(app.saved_files(), before, "files after the update")
    app.do("launch", {"extendedWaitUntil": {"visible": "Home", "timeout": 20000}},
           {"assertNotVisible": "Are These Your Saves.*"})
    app.play("Alpha")
    expect(app.saves(), {"1": "A03"}, "local saves after playing on")
    eventually(lambda: newest("a", "Alpha"), "A03", "server save after playing on")


@scenario
def update_saves_are_not_mine(app, app_path=None, old_app=None, **_):
    """Nothing is lost or uploaded, and they can still be assigned by hand."""
    before = before_update(app, old_app, app_path)
    app.do("launch", ("claim-saves", {"MINE": "No"}))
    app.do("launch", {"extendedWaitUntil": {"visible": "Home", "timeout": 20000}},
           {"assertNotVisible": "Are These Your Saves.*"})
    expect(app.saved_files(), before, "files after answering no")
    app.do("sync-screen", "sync-now")
    app.screenshot("not-mine")
    expect(app.saved_files(), before, "files after a sync")
    expect(server_saves("a", "Alpha"), ["A02"], "saves on the server")


@scenario
def update_then_assign(app, app_path=None, old_app=None, **_):
    """Saves whose game was deleted cannot be matched, the button assigns them."""
    before_update(app, old_app, app_path)
    shutil.rmtree(app.data / "Documents/ROMs/gb/E2E Alpha")
    servers("stop", "a")
    app.do("launch")
    servers("start", "a")
    app.answer_questions()
    app.do("launch", "sync-screen", "assign")
    app.do("launch")
    app.download("Alpha")
    app.play("Alpha")
    expect(app.saves(), {"1": "A03"}, "local saves after assigning")
    eventually(lambda: newest("a", "Alpha"), "A03", "server save after assigning")


@scenario
def update_keeps_web_session(app, app_path=None, old_app=None, **_):
    """The web player stays signed in as anna, and only as anna."""
    before_update(app, old_app, app_path)
    app.install(old_app)
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A05", "web save before the update")
    app.install(app_path)
    app.answer_questions()
    app.do(("launch", {"ENGINE": "web"}), ("web-open", {"GAME": "Alpha"}),
           {"extendedWaitUntil": {"visible": "Play|Spielen", "timeout": 30000}},
           {"assertNotVisible": "Password|Passwort"}, "web-start", "web-quit")
    eventually(lambda: newest("a", "Alpha"), "A08", "web save after the update")
    app.log_out("Log out and keep downloads")
    app.sign_in("a", "ben")
    app.do(("launch", {"ENGINE": "web"}), ("web-open", {"GAME": "Alpha"}),
           {"extendedWaitUntil": {"visible": "Password|Passwort", "timeout": 30000}},
           ("web-start", {"ROMM_USER": "ben"}), "web-quit")
    eventually(lambda: newest("a", "Alpha", "ben"), "A03", "web save of ben")
    expect(newest("a", "Alpha"), "A08", "save of anna after ben played")


# Logging out


def logged_out(app, choice, unsynced):
    begin(app)
    app.play("Alpha", "save-state")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    if unsynced:
        servers("stop", "a")
        app.play("Alpha")
        servers("start", "a")
    before = app.files()
    app.log_out(choice)
    return before


@scenario
def log_out_and_keep(app, **_):
    expect(logged_out(app, "Log out and keep downloads", True), app.files(), "files on the device")


@scenario
def log_out_cancelled(app, **_):
    expect(logged_out(app, "Cancel", True), app.files(), "files on the device")
    app.do("launch", {"extendedWaitUntil": {"visible": "Home", "timeout": 15000}})


@scenario
def log_out_and_delete(app, **_):
    """The dialog warns about the save that is only here."""
    logged_out(app, "Log out and delete downloads", True)
    expect(app.saves(), {}, "saves on the device")
    expect(app.states(), {}, "save states on the device")
    expect(app.saved_files(), {}, "anything else of the player on the device")
    expect(newest("a", "Alpha"), "A01", "save on the server")


@scenario
def log_out_and_delete_all_accounts(app, **_):
    """Saves of two accounts and two servers, some of them only here."""
    begin(app)
    app.play("Alpha", "save-state")
    app.log_out("Log out and keep downloads")
    app.sign_in("b")
    app.download("Bravo")
    servers("stop", "b")
    app.play("Bravo")
    servers("start", "b")
    app.log_out("Log out and keep downloads")
    app.sign_in("a", "ben")
    app.play("Alpha")
    app.log_out("Log out and delete downloads")
    expect(app.saved_files(), {}, "anything of a player on the device")
    eventually(lambda: newest("a", "Alpha"), "A01", "save of anna on the server")
    expect(newest("a", "Alpha", "ben"), "A01", "save of ben on the server")


def only_saves_left(app, choice):
    begin(app)
    app.play("Alpha", "save-state")
    eventually(lambda: newest("a", "Alpha"), "A01", "first upload")
    app.simctl("terminate", app.device, APP_ID)
    app.remove_games()
    before = app.saved_files()
    app.log_out(choice)
    return before


@scenario
def log_out_and_keep_saves(app, **_):
    """No game is left on the device, but its saves are."""
    expect(only_saves_left(app, "Log out and keep saves"), app.saved_files(), "files of a player on the device")


@scenario
def log_out_and_delete_saves(app, **_):
    only_saves_left(app, "Log out and delete saves")
    expect(app.saved_files(), {}, "files of a player on the device")
    expect(newest("a", "Alpha"), "A01", "save on the server")


def web_save_without_server(app, choice):
    """The web player closes while the server is off, so its save stays in it."""
    begin(app)
    app.do(("launch", {"ENGINE": "web"}), ("web-play", {"GAME": "Alpha"}))
    servers("stop", "a")
    app.do("web-quit")
    servers("start", "a")
    expect(server_saves("a", "Alpha"), [], "server saves while it was off")
    app.log_out(choice)
    app.sign_in("a")


@scenario
def log_out_deletes_web_saves(app, **_):
    web_save_without_server(app, "Log out and delete downloads")
    app.download("Alpha")
    app.play_on_web("Alpha")
    eventually(lambda: newest("a", "Alpha"), "A03", "web save after starting over")


@scenario
def log_out_deletes_waiting_external_save(app, **_):
    with external_save_waiting(app, "POST") as proxy:
        app.log_out("Log out and delete downloads")
        proxy.restore()
        expect(app.saved_files(), {}, "files of a player on the device")
        app.sign_in("a", address=proxy.url)
        time.sleep(5)
        expect(newest("a", "Alpha"), "A01", "server save after signing in again")


# More than one install


@scenario
def second_device(app, second=None, app_path=None, **_):
    """Save and save state reach a freshly installed second device and come back."""
    if second is None:
        raise Failure("needs --second")
    home = begin(app)
    app.play("Alpha", "save-state")
    eventually(lambda: newest("a", "Alpha"), "A01", "upload of the first device")
    state = app.states()[f"{home}/1/states/0.dltastate"]
    begin(second)
    second.do("launch", ("play", {"GAME": "Alpha"}), "quit")
    expect(second.saves(), {f"{home}/1": "A02"}, "battery save on the second device")
    expect(second.states().get(f"{home}/1/states/0.dltastate"), state, "save state on the second device")
    eventually(lambda: newest("a", "Alpha"), "A02", "upload of the second device")
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A03"}, "battery save back on the first device")
    eventually(lambda: newest("a", "Alpha"), "A03", "upload of the first device")


# RomM before 4.9.0, which cannot plan a sync: the app compares the saves itself


def on_old_servers(function):
    """The same scenario for each old version, as 461_... and 481_..."""
    for server in ("461", "481"):
        def play(app, server=server, **_):
            function(app, server)
        play.__doc__ = function.__doc__
        play.servers = (server,)
        SCENARIOS[f"{server}_{function.__name__}"] = play
    return function


@on_old_servers
def same_on_both(app, server):
    """Another device brought the same save: nothing to ask."""
    home = both_changed(app, server, number=2)
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save")
    eventually(lambda: newest(server, "Alpha"), "A03", "server save")


@on_old_servers
def only_server_changed(app, server):
    home = begin(app, server)
    app.play("Alpha")
    eventually(lambda: newest(server, "Alpha"), "A01", "first upload")
    Server(server).put_save("Alpha", 20)
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A21"}, "local save after another device saved")
    eventually(lambda: newest(server, "Alpha"), "A21", "server save")
    expect("A01" in app.backups(), True, "backup of the save it replaced")


@on_old_servers
def only_device_changed(app, server):
    home = begin(app, server)
    app.play("Alpha")
    eventually(lambda: newest(server, "Alpha"), "A01", "first upload")
    servers("stop", server)
    app.play("Alpha")
    servers("start", server)
    app.play("Alpha")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save")
    eventually(lambda: newest(server, "Alpha"), "A03", "server save")


@on_old_servers
def keep_server(app, server):
    home = both_changed(app, server)
    answer(app, "Keep Server")
    expect(app.saves(), {f"{home}/1": "A21"}, "local save")
    eventually(lambda: newest(server, "Alpha"), "A21", "server save")
    expect("A02" in app.backups(), True, "backup of the local save")


@on_old_servers
def keep_device(app, server):
    home = both_changed(app, server)
    answer(app, "Keep This Device")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save")
    eventually(lambda: newest(server, "Alpha"), "A03", "server save")
    expect("A20" in app.backups(), True, "backup of the server save")


@on_old_servers
def decide_later(app, server):
    """Nothing is replaced until there is an answer, and the app asks again."""
    home = both_changed(app, server)
    answer(app, "Decide Later and Play")
    time.sleep(5)
    expect(app.saves(), {f"{home}/1": "A03"}, "local save")
    expect(newest(server, "Alpha"), "A20", "server save")
    answer(app, "Keep Server")
    expect(app.saves(), {f"{home}/1": "A21"}, "local save after the answer")
    eventually(lambda: newest(server, "Alpha"), "A21", "server save after the answer")
    expect("A03" in app.backups(), True, "backup of the local save")


@on_old_servers
def slow_answer(app, server):
    """Three seconds for every list of saves, first with one side changed, then with both."""
    with Proxy(BASE[server], 18184) as proxy:
        app.sign_in(server, address=proxy.url, fresh=True)
        app.download("Alpha")
        app.play("Alpha")
        eventually(lambda: newest(server, "Alpha"), "A01", "first upload")
        proxy.slow("GET", "/api/saves", 3)
        Server(server).put_save("Alpha", 20)
        app.play("Alpha")
        expect(app.saves(), {f"{app.home()}/1": "A21"}, "local save after another device saved")
        eventually(lambda: newest(server, "Alpha"), "A21", "server save", seconds=40)
        proxy.stop()
        app.play("Alpha")
        proxy.restore()
        Server(server).put_save("Alpha", 40)
        answer(app, "Keep This Device")
        expect(app.saves(), {f"{app.home()}/1": "A23"}, "local save after the answer")
        eventually(lambda: newest(server, "Alpha"), "A23", "server save after the answer", seconds=40)
        expect("A40" in app.backups(), True, "backup of the server save")


def answers_while_playing(app, server, gone, back):
    home = begin(app, server)
    app.play("Alpha")
    eventually(lambda: newest(server, "Alpha"), "A01", "first upload")
    Server(server).put_save("Alpha", 20)
    servers(gone, server)
    try:
        app.do("launch", ("play", {"GAME": "Alpha"}))
    finally:
        servers(back, server)
    time.sleep(5)
    app.do("quit")
    time.sleep(10)
    expect(app.saves(), {f"{home}/1": "A02"}, "local save")
    expect(newest(server, "Alpha"), "A20", "the other device's save is still there")
    answer(app, "Keep This Device")
    expect(app.saves(), {f"{home}/1": "A03"}, "local save after the answer")
    eventually(lambda: newest(server, "Alpha"), "A03", "server save after the answer")
    expect("A20" in app.backups(), True, "backup of the server save")


@on_old_servers
def server_back_while_playing(app, server):
    answers_while_playing(app, server, "stop", "start")


@on_old_servers
def server_hangs_until_playing(app, server):
    answers_while_playing(app, server, "pause", "unpause")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--app")
    parser.add_argument("--old-app")
    parser.add_argument("--device", default="booted")
    parser.add_argument("--second")
    parser.add_argument("--evidence", default="/tmp/romm-e2e")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("scenario", nargs="*")
    options = parser.parse_args()
    if options.list:
        for name, function in SCENARIOS.items():
            print(f"{name:32}{(function.__doc__ or '').splitlines()[0] if function.__doc__ else ''}")
        return 0

    app = App(options.device, options.evidence)
    second = App(options.second, options.evidence) if options.second else None
    failed = 0
    for name in options.scenario or SCENARIOS:
        started = time.time()
        for device in filter(None, (app, second)):
            device.evidence = device.evidence.parent / name if device.evidence.name in SCENARIOS else device.evidence / name
            device.evidence.mkdir(parents=True, exist_ok=True)
            if options.app:
                device.install(options.app)
        servers("reset", *getattr(SCENARIOS[name], "servers", ("a", "b")))
        try:
            with app.sync_log():
                SCENARIOS[name](app, second=second, app_path=options.app, old_app=options.old_app)
            result = "ok"
        except Failure as failure:
            result, failed = f"FAILED  {failure}", failed + 1
        except Exception:
            result, failed = f"BROKEN  {traceback.format_exc()}", failed + 1
        if result != "ok":
            app.screenshot("failed")
            app.keep_files()
        print(f"{name:32}{time.time() - started:4.0f}s  {result}", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
