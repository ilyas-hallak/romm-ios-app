#!/usr/bin/env python3
"""Writes the Game Boy test games the save flows play.

Each game shows a two digit number and adds one every time it is started, and
one per press of A or B. The number lives in battery backed RAM, so it tells
which save a session picked up. Starting is enough to change a save, which
matters because the simulator reports a gamepad and hides the touch buttons.
All of it is our own code, and the logo area of the header is left empty.

The game called Timer has a real time clock in its cartridge.

Save layout: "E2E", one letter per game, the number as BCD.
"""
import sys
from pathlib import Path

DIGITS = [
    "01110 10001 10001 10001 10001 10001 01110", "00100 01100 00100 00100 00100 00100 01110",
    "01110 10001 00001 00110 01000 10000 11111", "11110 00001 00001 01110 00001 00001 11110",
    "00010 00110 01010 10010 11111 00010 00010", "11111 10000 11110 00001 00001 10001 01110",
    "01110 10000 10000 11110 10001 10001 01110", "11111 00001 00010 00100 01000 01000 01000",
    "01110 10001 10001 01110 10001 10001 01110", "01110 10001 10001 01111 00001 00001 01110",
]


class Code:
    """Just enough of an assembler: bytes, labels and relative jumps."""

    def __init__(self, origin):
        self.origin, self.data, self.labels, self.fixups = origin, bytearray(), {}, []

    def label(self, name):
        self.labels[name] = self.origin + len(self.data)

    def emit(self, *values):
        self.data += bytes(values)

    def jr(self, opcode, name):
        self.emit(opcode, 0)
        self.fixups.append((len(self.data) - 1, name, True))

    def abs(self, opcode, name):
        self.emit(opcode, 0, 0)
        self.fixups.append((len(self.data) - 2, name, False))

    def build(self):
        for at, name, relative in self.fixups:
            target = self.labels[name]
            if relative:
                self.data[at] = (target - (self.origin + at + 1)) & 0xFF
            else:
                self.data[at:at + 2] = target.to_bytes(2, "little")
        return bytes(self.data)


def program(letter):
    c = Code(0x150)
    c.emit(0xF3, 0x31, 0xFE, 0xFF)              # di; ld sp,FFFE
    c.abs(0xCD, "lcd_off")
    c.emit(0x21, 0x00, 0x80, 0x01, 0x00, 0x20)  # clear all video memory
    c.label("clear")
    c.emit(0xAF, 0x22, 0x0B, 0x78, 0xB1)
    c.jr(0x20, "clear")
    c.emit(0x21, 0x10, 0x80, 0x06, 0x10, 0x3E, 0xFF)  # tile 1 is solid
    c.label("tile")
    c.emit(0x22, 0x05)
    c.jr(0x20, "tile")
    c.emit(0x3E, 0xE4, 0xE0, 0x47)              # palette
    c.emit(0x3E, 0x0A, 0xEA, 0x00, 0x00)        # turn the cartridge RAM on
    for offset, byte in enumerate(b"E2E" + letter):
        c.emit(0xFA, offset, 0xA0, 0xFE, byte)
        c.jr(0x20, "fresh")
    c.jr(0x18, "ready")
    c.label("fresh")
    for offset, byte in enumerate(b"E2E" + letter + b"\0"):
        c.emit(0x3E, byte, 0xEA, offset, 0xA0)
    c.label("ready")
    c.emit(0x3E, 0xFF, 0xEA, 0x00, 0xC0)        # treat buttons as held at start
    c.abs(0xCD, "add")

    c.label("loop")
    c.abs(0xCD, "vblank")
    c.emit(0x3E, 0x10, 0xE0, 0x00, 0xF0, 0x00, 0xF0, 0x00, 0xF0, 0x00)
    c.emit(0x2F, 0xE6, 0x03, 0x47)              # b = A or B held
    c.emit(0xFA, 0x00, 0xC0, 0x4F, 0x78, 0xEA, 0x00, 0xC0)  # c = held before
    c.emit(0xB7)
    c.jr(0x28, "loop")
    c.emit(0x79, 0xB7)
    c.jr(0x20, "loop")
    c.abs(0xCD, "add")
    c.jr(0x18, "loop")

    c.label("vblank")                           # waits for the start of one
    c.emit(0xF0, 0x44, 0xFE, 0x90)
    c.jr(0x28, "vblank")
    c.label("vblank_start")
    c.emit(0xF0, 0x44, 0xFE, 0x90)
    c.jr(0x20, "vblank_start")
    c.emit(0xC9)

    c.label("lcd_off")
    c.emit(0xF0, 0x40, 0x07, 0xD0)              # already off: ret nc
    c.abs(0xCD, "vblank")
    c.emit(0xAF, 0xE0, 0x40, 0xC9)

    c.label("add")                              # number + 1, then draws it
    c.emit(0xFA, 0x04, 0xA0, 0xC6, 0x01, 0x27, 0xEA, 0x04, 0xA0)
    c.label("draw")
    c.abs(0xCD, "lcd_off")
    c.emit(0xFA, 0x04, 0xA0, 0xCB, 0x37)        # swap a: tens
    c.emit(0x11, 0xA4, 0x98)
    c.abs(0xCD, "digit")
    c.emit(0xFA, 0x04, 0xA0, 0x11, 0xAB, 0x98)  # ones
    c.abs(0xCD, "digit")
    c.emit(0x3E, 0x91, 0xE0, 0x40, 0xC9)        # screen on

    c.label("digit")                            # a = digit, de = map position
    c.emit(0xE6, 0x0F, 0x6F, 0x26, 0x00, 0x29, 0x29, 0x29, 0x29, 0x29, 0x29)  # hl = a * 64
    c.abs(0x01, "font")
    c.emit(0x09, 0x0E, 0x07)
    c.label("row")
    c.emit(0x06, 0x05)
    c.label("cell")
    c.emit(0x2A, 0x12, 0x13, 0x05)
    c.jr(0x20, "cell")
    c.emit(0x7B, 0xC6, 0x1B, 0x5F, 0x7A, 0xCE, 0x00, 0x57, 0x0D)  # de += 27
    c.jr(0x20, "row")
    c.emit(0xC9)

    c.label("font")
    for digit in DIGITS:
        c.emit(*(int(bit) for bit in digit.replace(" ", "")))
        c.emit(*[0] * 29)
    return c.build()


def rom(letter, title, has_clock):
    image = bytearray(0x8000)
    image[0x100:0x104] = bytes([0x00, 0xC3, 0x50, 0x01])
    image[0x134:0x134 + len(title)] = title
    # MBC1 with a battery, or MBC3 with a battery and a clock. 8 KB of RAM.
    image[0x147:0x14A] = bytes([0x10 if has_clock else 0x03, 0x00, 0x02])
    code = program(letter)
    image[0x150:0x150 + len(code)] = code
    image[0x14D] = (-sum(image[0x134:0x14D]) - 25) & 0xFF
    image[0x14E:0x150] = (sum(image) & 0xFFFF).to_bytes(2, "big")
    return bytes(image)


def write_game(folder, name):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / f"E2E {name}.gb").write_bytes(rom(name[0].encode(), b"E2E" + name.upper().encode(), name == "Timer"))


if __name__ == "__main__":
    for game in sys.argv[2:]:
        write_game(Path(sys.argv[1]), game)
