"""Drives the app in a simulator and reads the files it keeps."""
import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "server"))
from romm import BASE, Server, describe, password, save_bytes  # noqa: E402

APP_ID = "de.ilyashallak.rommanagerplus"
SERVERS = ROOT / "server" / "servers.sh"


class Failure(Exception):
    pass


def servers(*arguments):
    subprocess.run([SERVERS, *arguments], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def digest(data):
    return hashlib.sha256(data).hexdigest()[:16]


class App:
    def __init__(self, device, evidence):
        self.device, self.evidence = device, Path(evidence)
        self.evidence.mkdir(parents=True, exist_ok=True)

    def simctl(self, *arguments):
        done = subprocess.run(["xcrun", "simctl", *arguments], check=True, capture_output=True, text=True)
        return done.stdout.strip()

    def install(self, app):
        self.simctl("install", self.device, str(app))

    # Screens

    def do(self, *steps):
        """Runs subflows in one go. A step is a name, a name with variables, or
        a dictionary holding a plain Maestro command."""
        commands = [f"appId: {APP_ID}", "---"]
        for step in steps:
            if isinstance(step, dict):
                commands.append(f"- {json.dumps(step)}")
                continue
            name, variables = (step, {}) if isinstance(step, str) else step
            command = {"file": str(ROOT / "subflows" / f"{name}.yaml"), "env": variables}
            commands.append(f"- runFlow: {json.dumps(command)}")
        with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False) as flow:
            flow.write("\n".join(commands) + "\n")
        try:
            done = self.maestro(flow.name)
            if done.returncode and "MaestroSessionManager.createMaestro" in done.stdout:
                # Maestro itself did not start, so no step has touched the app yet.
                print("Maestro did not start, trying once more", flush=True)
                done = self.maestro(flow.name)
        finally:
            os.unlink(flow.name)
        if done.returncode:
            log = done.stdout.replace(password(), "***")
            self.screenshot("failed")
            raise Failure("the flow stopped:\n" + "\n".join(log.strip().splitlines()[-14:]))

    def maestro(self, flow):
        return subprocess.run(
            ["maestro", "--device", self.device, "test", "--test-output-dir", str(self.evidence), flow],
            # The default start timeout is too short while something else builds.
            env={"MAESTRO_DRIVER_STARTUP_TIMEOUT": "180000", **os.environ, "MAESTRO_ROMM_PASSWORD": password()},
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )

    def screenshot(self, name):
        path = self.evidence / f"{name}.png"
        subprocess.run(["xcrun", "simctl", "io", self.device, "screenshot", str(path)], capture_output=True)
        return path

    def sign_in(self, server, user="anna", address=None, fresh=False, **launch):
        wipe = [{"clearState": APP_ID}, {"clearKeychain": {}}] if fresh else []
        self.do(*wipe, ("launch", launch), ("sign-in", {"ROMM_URL": address or BASE[server], "ROMM_USER": user}))

    def download(self, game):
        self.do(("download", {"GAME": game}))
        rom = self.data / f"Documents/ROMs/gb/E2E {game}/E2E {game}.gb"
        eventually(rom.exists, True, f"download of {game}")

    def play(self, game, *extra, start="New Game", **launch):
        """Starts a downloaded game in the native engine, runs `extra`, quits."""
        self.do(("launch", launch), ("play", {"GAME": game, "START": start}), *extra, "quit")

    def play_on_web(self, game, user="anna"):
        self.do(("launch", {"ENGINE": "web"}), ("web-play", {"GAME": game, "ROMM_USER": user}), "web-quit")

    def log_out(self, choice):
        self.do("launch", ("log-out", {"CHOICE": choice}))

    def answer_questions(self):
        """Claims old saves if the app asks, which depends on the version."""
        self.do("launch", {"extendedWaitUntil": {"visible": "Home|Are These Your Saves.*", "timeout": 20000}},
                {"runFlow": {"when": {"visible": "Yes, They Are Mine"}, "commands": [{"tapOn": "Yes, They Are Mine"}]}})

    @contextmanager
    def sync_log(self):
        """What the app says about syncing. Its details are not kept on the
        device, so they have to be recorded as they come."""
        with open(self.evidence / "sync.log", "w") as log:
            stream = subprocess.Popen(
                ["xcrun", "simctl", "spawn", self.device, "log", "stream", "--level", "debug", "--style", "compact",
                 "--predicate", f'subsystem == "{APP_ID}" AND category == "Sync"'],
                stdout=log, stderr=subprocess.DEVNULL)
            try:
                yield
            finally:
                stream.terminate()

    # Files

    def keep_files(self):
        """Copies saves and markers with their dates, the next scenario wipes them."""
        copy = self.evidence / "Documents"
        shutil.rmtree(copy, ignore_errors=True)
        shutil.copytree(self.data / "Documents", copy)

    @property
    def data(self):
        return Path(self.simctl("get_app_container", self.device, APP_ID, "data"))

    def saves(self):
        """Every battery save on the device, by path below Documents/Saves."""
        root = self.data / "Documents/Saves"
        return {str(file.parent.relative_to(root)): describe(file.read_bytes()) for file in root.rglob("battery.sav")}

    def states(self):
        root = self.data / "Documents/Saves"
        return {str(file.relative_to(root)): digest(file.read_bytes()) for file in root.rglob("*.dltastate")}

    def backups(self):
        root = self.data / "Documents/Saves"
        return sorted(describe(file.read_bytes()) for file in root.glob("**/backups/*") if file.is_file())

    def files(self):
        root = self.data / "Documents"
        return {str(file.relative_to(root)): digest(file.read_bytes()) for file in root.rglob("*") if file.is_file()}

    def retroarch_folder(self, game, number):
        """A save folder as RetroArch would leave it, returned as a bookmark."""
        folder = self.data / "Library/RetroArch"
        (folder / "saves").mkdir(parents=True, exist_ok=True)
        (folder / "saves" / f"E2E {game}.srm").write_bytes(save_bytes(game, number))
        tool = Path(tempfile.gettempdir()) / "romm-e2e-bookmark"
        subprocess.run(["xcrun", "-sdk", "iphonesimulator", "swiftc", "-target", "arm64-apple-ios18.0-simulator",
                        str(ROOT / "saves/bookmark.swift"), "-o", str(tool)], check=True)
        return self.simctl("spawn", self.device, str(tool), str(folder))

    def saved_files(self):
        """Everything a player made: saves, save states, the cores' own files."""
        return {path: value for path, value in self.files().items()
                if not path.endswith((".gb", ".metadata.json", ".confirmed", ".baseline.json", ".owner"))}

    def remove_games(self):
        shutil.rmtree(self.data / "Documents/ROMs")

    def index(self):
        file = self.data / "Library/Application Support/server-data.json"
        return json.loads(file.read_text()) if file.exists() else None

    def home(self):
        """The folder the saves of the signed in account go to."""
        index = self.index()
        return index.get("currentAccountId") or index["currentServerId"]

    def defaults(self):
        file = self.data / f"Library/Preferences/{APP_ID}.plist"
        return plistlib.loads(file.read_bytes()) if file.exists() else {}


def server_saves(server, game, user="anna"):
    """What the server has for a game, newest first."""
    found = list(Server(server, user).files("saves", game))
    found.sort(key=lambda entry: (entry[0]["updated_at"], entry[0]["id"]), reverse=True)
    return [describe(data) for _, data in found]


def server_states(server, game, user="anna"):
    return [digest(data) for _, data in Server(server, user).files("states", game)]


def expect(actual, wanted, what):
    if actual != wanted:
        raise Failure(f"{what}: expected {wanted}, found {actual}")


def eventually(read, wanted, what, seconds=20):
    """For uploads, which go on after the player has closed."""
    end = time.time() + seconds
    while (actual := read()) != wanted and time.time() < end:
        time.sleep(1)
    expect(actual, wanted, what)
