#!/usr/bin/env python3
"""Talks to a throwaway RomM server, see servers.sh.

romm.py a setup | wait | roms
romm.py a saves <user> <game>         one line per save: id, slot, sha256, number
romm.py a states <user> <game>
romm.py a put-save <user> <game> <n>  replaces the save, like this app on another device
romm.py a add-save <user> <game> <n>  adds a save, like other RomM clients
"""
import base64
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

from make_roms import write_game

HOME = Path(os.environ.get("E2E_HOME", Path.home() / ".cache/romm-e2e"))
BASE = {
    "a": "http://127.0.0.1:18180", "b": "http://127.0.0.1:18181",
    "461": "http://127.0.0.1:18186", "481": "http://127.0.0.1:18188",
}
GAMES = {"a": ["Alpha", "Bravo", "Timer"], "b": ["Bravo", "Charlie"], "461": ["Alpha"], "481": ["Alpha"]}
OLD = ("461", "481")
USERS = {"anna": "admin", "ben": "viewer"}


def password():
    for line in (HOME / "env").read_text().splitlines():
        if line.startswith("E2E_PASSWORD="):
            return line.split("=", 1)[1]
    raise SystemExit("no servers set up, run servers.sh up")


class Server:
    def __init__(self, name, user="anna"):
        self.name, self.base, self.user = name, BASE[name], user

    def call(self, method, path, body=None, headers=None, raw=False):
        token = base64.b64encode(f"{self.user}:{password()}".encode()).decode()
        headers = {"Authorization": f"Basic {token}", **(headers or {})}
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(self.base + path, body, headers, method=method)
        with urllib.request.urlopen(request, timeout=20) as response:
            data = response.read()
        return data if raw else json.loads(data or b"null")

    def wait(self):
        for _ in range(120):
            try:
                with urllib.request.urlopen(self.base + "/api/heartbeat", timeout=5) as response:
                    return response.read()
            except (OSError, ValueError):
                time.sleep(1)
        raise SystemExit(f"{self.base} did not come up")

    def roms(self):
        answer = self.call("GET", "/api/roms?limit=50&order_by=id")
        return answer["items"] if isinstance(answer, dict) else answer

    def setup(self):
        self.wait()
        for user, role in USERS.items():
            fields = {"username": user, "email": f"{user}@example.com", "password": password(), "role": role}
            try:
                # Without this header the server asks for a CSRF token, even
                # for the first user, who cannot be signed in yet.
                self.call("POST", "/api/users", fields)
            except urllib.error.HTTPError as error:
                if b"already exists" not in error.read():
                    raise
        # Ids are handed out in the order the games show up, so they are added
        # one by one. Id 1 and 2 are then a different game on each server.
        for number, game in enumerate(GAMES[self.name], start=1):
            write_game(HOME / f"library-{self.name}/roms/gb", game)
            self.scan_until(number)
            if self.name in OLD:  # they name a game after its whole file name
                self.call("PUT", f"/api/roms/{number}", urllib.parse.urlencode({"name": f"E2E {game}"}).encode(),
                          {"Content-Type": "application/x-www-form-urlencoded"})

    def scan_until(self, count):
        if self.name in OLD:
            subprocess.run([Path(__file__).with_name("servers.sh"), "scan", self.name], check=True, capture_output=True)
        for attempt in range(90):
            if len(self.roms()) == count:
                return
            if attempt % 15 == 0 and self.name not in OLD:
                try:
                    self.call("POST", "/api/tasks/scan", {})
                except urllib.error.HTTPError as error:
                    if error.code != 409:  # one is running
                        raise
            time.sleep(1)
        raise SystemExit(f"the scan did not find game {count}")

    def rom_id(self, game):
        return next(rom["id"] for rom in self.roms() if rom["fs_name"] == f"E2E {game}.gb")

    def files(self, kind, game):
        for item in self.call("GET", f"/api/{kind}?rom_id={self.rom_id(game)}"):
            path = f"/api/{kind}/{item['id']}/content"
            if self.name == "461":  # serves the bare file only
                path = urllib.parse.quote(item["download_path"].split("?timestamp=")[0])
            yield item, self.call("GET", path, raw=True)

    def upload(self, method, path, query, game, number, file_name=None):
        boundary = uuid.uuid4().hex
        file_name = file_name or f"E2E {game}.sav"
        body = (
            f'--{boundary}\r\nContent-Disposition: form-data; name="saveFile"; filename="{file_name}"\r\n'
            "Content-Type: application/octet-stream\r\n\r\n"
        ).encode() + save_bytes(game, number) + f"\r\n--{boundary}--\r\n".encode()
        return self.call(method, f"{path}?{urllib.parse.urlencode(query)}", body,
                         {"Content-Type": f"multipart/form-data; boundary={boundary}"})

    def put_save(self, game, number):
        """What this app does on a second device: replaces the save in place."""
        if self.name in OLD:
            return self.put_save_without_plan(game, number)
        device = self.call("POST", "/api/devices", {
            "name": f"second device {uuid.uuid4().hex[:6]}", "platform": "ios", "client": "romm-ios", "sync_mode": "api",
        })["device_id"]
        rom_id = self.rom_id(game)
        plan = self.call("POST", "/api/sync/negotiate", {"device_id": device, "rom_ids": [rom_id], "saves": []})
        for step in plan["operations"]:
            self.call("GET", f"/api/saves/{step['save_id']}/content?device_id={device}", raw=True)
            return self.upload("PUT", f"/api/saves/{step['save_id']}", {"device_id": device, "emulator": "delta-ios"},
                               game, number)
        return self.upload("POST", "/api/saves", {
            "rom_id": rom_id, "device_id": device, "slot": "battery", "emulator": "delta-ios", "autocleanup": "true",
        }, game, number)

    def put_save_without_plan(self, game, number):
        rom_id = self.rom_id(game)
        saves = self.call("GET", f"/api/saves?rom_id={rom_id}")
        if not saves:
            return self.upload("POST", "/api/saves", {"rom_id": rom_id, "emulator": "delta-ios"}, game, number)
        save = max(saves, key=lambda item: item["updated_at"])
        return self.upload("PUT", f"/api/saves/{save['id']}", {}, game, number, save["file_name"])

    def add_save(self, game, number):
        """What other clients do: a new row in the slot, no device named."""
        return self.upload("POST", "/api/saves", {"rom_id": self.rom_id(game), "slot": "battery"}, game, number)


def save_bytes(game, number):
    head = b"E2E" + game[0].encode() + bytes([int(str(number), 16)])
    return head.ljust(0x2000, b"\xff")  # the rest of the memory is never written


def describe(data):
    """The game and number inside a save, `?` for anything else."""
    if data[:3] == b"E2E" and len(data) >= 5:
        return f"{chr(data[3])}{data[4]:02x}"
    return "?"


if __name__ == "__main__":
    name, command, *rest = sys.argv[1:]
    if command in ("setup", "wait"):
        getattr(Server(name), command)()
    elif command == "roms":
        for rom in Server(name).roms():
            print(rom["id"], rom["platform_slug"], rom["fs_name"])
    elif command in ("saves", "states"):
        for item, data in Server(name, rest[0]).files(command, rest[1]):
            print(item["id"], item.get("slot"), item["file_name"], hashlib.sha256(data).hexdigest()[:16],
                  describe(data), item["updated_at"])
    elif command in ("put-save", "add-save"):
        print(getattr(Server(name, rest[0]), command.replace("-", "_"))(rest[1], int(rest[2]))["id"])
    else:
        raise SystemExit(__doc__)
