# Libretro Cores

Hier landen libretro-Cores als `.dylib` oder `.framework`, die zur App
gelinkt werden. Sie werden zur Laufzeit via `dlopen` aus `LibretroFrontend`
geladen.

## Lookup-Reihenfolge (`LibretroSession.locateCoreDylib`)

1. `Bundle.main/Frameworks/<name>.framework/<name>`
2. `Bundle.main/Frameworks/<name>.dylib`
3. `~/Documents/LibretroCores/<name>.dylib` (manueller Sideload via Files-App,
   nur für lokales Testen brauchbar)

## Aktuell erwartete Dylibs

| Core              | Erwarteter Dateiname              | Plattform |
| ----------------- | --------------------------------- | --------- |
| PCSX ReARMed (PS1)| `pcsx_rearmed_libretro_ios.dylib` | iOS arm64 |

## Bezugsquellen

- Libretro Buildbot: <https://buildbot.libretro.com/nightly/apple/ios-arm64/latest/>
- Provenance baut eigene Dylibs in `CoresRetro/RetroArch/` – die können wir
  perspektivisch wiederverwenden, sind aber auf `PVThinLibretroFrontend`
  angepasst (Code-Signing, Embedded-Frameworks-Layout).

## BIOS

PS1 braucht `scph5500.bin`, `scph5501.bin`, `scph5502.bin` in
`~/Documents/LibretroSystem/`. Das Verzeichnis wird beim ersten Start
automatisch angelegt; BIOS-Dateien selbst nicht eingecheckt.

## Embedding ins Xcode-Projekt

1. Dylib oder XCFramework nach `Vendor/Libretro/` legen.
2. In Xcode unter Target `romm` → General → Frameworks, Libraries, and
   Embedded Content hinzufügen.
3. Embed-Modus: **Embed & Sign**.

Solange das nicht passiert, fällt der Lookup auf den Documents-Pfad zurück
und zeigt einen Fehler in der UI, wenn dort nichts liegt.

## tvOS

tvOS-Cores kommen als `<core>_libretro_tvos.xcframework` aus
`scripts/fetch-tvos-core.sh <core> [sha256]`. Der Buildbot hält nur "latest"
vor, deshalb steht hier, welcher Stand eingecheckt ist. Mit dem Hash als
zweitem Argument verweigert das Skript jeden anderen Stand.

Der Buildbot liefert nur Geräte-Binaries. Der Simulator-Slice ist derselbe
arm64-Code mit umgeschriebener Plattform (`vtool`), nur für die Entwicklung auf
Apple Silicon gedacht.

| Core | Quelle | Last-Modified | SHA-256 (zip) |
| ---- | ------ | ------------- | ------------- |
| pcsx_rearmed | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/pcsx_rearmed_libretro_tvos.dylib.zip` | Thu, 10 Dec 2026 07:06:30 GMT | `549d6b85ec887c7005fe86ece27c7cfe901ad82f2b9fb5ff6becf67e9942fcee` |
| gambatte | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/gambatte_libretro_tvos.dylib.zip` | Thu, 10 Dec 2026 08:09:26 GMT | `bb76cb9d838ea52b0fdc7bbf1578f21e518ea9c44c8133c70ce71990fa0dfbd5` |
| fceumm | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/fceumm_libretro_tvos.dylib.zip` | Thu, 10 Dec 2026 06:50:04 GMT | `ddfec4c23efb0438f1152c46c5b4a92a5d22232ce679f627fd6eb49188c7e9f4` |
| snes9x | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/snes9x_libretro_tvos.dylib.zip` | Thu, 10 Dec 2026 06:55:34 GMT | `2b523ded9da6a6c8f108a1aa07a6fd602162855cdb378a82a9082c288a59858f` |
| genesis_plus_gx | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/genesis_plus_gx_libretro_tvos.dylib.zip` | Thu, 10 Dec 2026 08:09:30 GMT | `fa0f613230cd14db1eb488583077d11839bbfa7b17c2c6f5dbf945e19d78dd94` |
| mednafen_pce_fast | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/mednafen_pce_fast_libretro_tvos.dylib.zip` | Thu, 10 Dec 2026 08:13:04 GMT | `d0b652e338373616fb975689c10b243694761eb4acd11d78bd709b553e382b2e` |
| mgba (GBA) | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/mgba_libretro.dylib.zip` | Thu, 10 Dec 2026 07:50:22 GMT | `36f6588d2a065d4642e627dd761d79d7ad688c8b6fa8e8aaf4aa391b74e22d46` |
| ppsspp (PSP) | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/ppsspp_libretro.dylib.zip` | Fri, 11 Dec 2026 11:48:46 GMT | `8df3efac059b97c7eb384b4b2275688f69e5c3554c64b0cbaa5d37850b931b8f` |
| mednafen_ngp (NGP/NGPC) | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/mednafen_ngp_libretro_tvos.dylib.zip` | Fri, 11 Dec 2026 09:25:02 GMT | `0c1e37a07941c5bc77479ada95a42cd02fe0543d34ea2ab4b92983520a5c028b` |
| mednafen_wswan (WonderSwan/Color) | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/mednafen_wswan_libretro_tvos.dylib.zip` | Fri, 11 Dec 2026 09:24:44 GMT | `45a7a159370f97c86246055b6f517311dd54c8f8a10aaed0eebf875d24bc54cb` |
| stella (Atari 2600) | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/stella_libretro_tvos.dylib.zip` | Fri, 11 Dec 2026 06:45:10 GMT | `8edfb64247d49c797e19ec5ffcbdb9ddcba39a0ee1ad51ef6876435a2f4ac317` |
| prosystem (Atari 7800) | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/prosystem_libretro_tvos.dylib.zip` | Fri, 11 Dec 2026 09:22:34 GMT | `e4d3d51ce0eb273323220447879c9e0ef674b1f519faf9eeea28e25144626ac8` |
| handy (Atari Lynx) | `https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/handy_libretro_tvos.dylib.zip` | Fri, 11 Dec 2026 09:17:30 GMT | `c9030c6360fe6c97f4408b0887238931b095dd05b63c654aa5f1ea6688ecbc8c` |

NES: `fceumm` statt `nestopia`, weil es auf dem libretro-Buildbot der aktiver
gepflegte Core mit dem breiteren Mapper-Set ist. Save-State-Kompatibilität zu
Delta's eingebettetem NES-Core ist hier nicht geprüft (siehe
`docs/tvos-durchstich.md` Abschnitt 9), beide Cores sind unabhängig vom
iOS-Pfad.

GBA: Ilyas hat sich für `mgba` entschieden (nicht `vbam`, das Delta auf iOS
nutzt), siehe `docs/tvos-durchstich.md` Abschnitt 9.1 zur Save-State-Frage, die
separat angegangen wird. Der Buildbot veröffentlicht diesen Core ohne
`_tvos`-Suffix im Dateinamen (`mgba_libretro.dylib.zip`), deshalb der dritte
Skript-Parameter:

```
scripts/fetch-tvos-core.sh mgba "" mgba_libretro
```

Lokal heißt die xcframework trotzdem `mgba_libretro_tvos`, wie jeder andere
Core auch.

PSP: `ppsspp` (GPLv2) kommt wie mgba ohne `_tvos`-Suffix und rendert über
denselben OpenGL-ES-Pfad wie auf iOS (`LibretroHWRender`). Die Laufzeit-Assets
in `PPSSPPAssets/` teilen sich iOS und tvOS, sie gehören zum Core und nicht
zum Server.

```
scripts/fetch-tvos-core.sh ppsspp "" ppsspp_libretro
```

Jede Device-Slice wurde per `vtool -show` gegen `platform TVOS` geprüft, jede
Simulator-Slice gegen `platform TVOSSIMULATOR`. Nur die Device-Slice ist ein
unverändertes Buildbot-Binary, die Simulator-Slice ist dieselbe arm64-Datei mit
umgeschriebenem Plattform-Flag (siehe oben) und darf nie an ein Gerät gehen.

N64: `mupen64plus_next` kommt nicht vom Buildbot, sondern wird mit
`tools/build-mupen64plus.sh` aus einem festen Upstream-Commit gebaut
(Cached Interpreter statt JIT, GLideN64 auf GLES3). Experimentell, nur im
romm-tv-Target und hinter dem Schalter "N64 (Experimental)".

Neo Geo Pocket (Color) und WonderSwan (Color) laufen über die "Beetle"-Forks
von Mednafen (`mednafen_ngp`/`mednafen_wswan`), nicht über den langsameren
Original-Mednafen-Core.

## Lizenzen

Jeder Core bleibt unverändert und ungebündelt mit App-Code, nur zur Laufzeit
per `dlopen` geladen. Lizenztexte liegen jeweils im verlinkten Repo.

| Core | Lizenz | Quelle |
| ---- | ------ | ------ |
| pcsx_rearmed | GPLv2 | <https://github.com/libretro/pcsx_rearmed> |
| genesis_plus_gx | Non-commercial | <https://github.com/libretro/Genesis-Plus-GX> |
| mednafen_pce_fast | GPLv2 | <https://github.com/libretro/beetle-pce-fast-libretro> |
| flycast | GPLv2 | <https://github.com/flyinghead/flycast> |
| ppsspp | GPLv2 | <https://github.com/hrydgard/ppsspp> |
| gambatte | GPLv2 | <https://github.com/libretro/gambatte-libretro> |
| fceumm | GPLv2 | <https://github.com/libretro/libretro-fceumm> |
| snes9x | Non-commercial | <https://github.com/libretro/snes9x> |
| mgba | MPL 2.0 | <https://github.com/libretro/mgba> |
| mednafen_ngp | GPLv2 | <https://github.com/libretro/beetle-ngp-libretro> |
| mednafen_wswan | GPLv2 | <https://github.com/libretro/beetle-wswan-libretro> |
| stella | GPLv2 | <https://github.com/stella-emu/stella> |
| prosystem | GPLv2 | <https://github.com/libretro/prosystem-libretro> |
| handy | zlib | <https://sourceforge.net/projects/handy/> |
| mupen64plus_next | GPLv2 | <https://github.com/libretro/mupen64plus-libretro-nx> |

snes9x und genesis_plus_gx sind nicht frei kommerziell nutzbar (jeweils eigene
"Non-commercial"-Lizenz, siehe deren `License.txt`); für RomM unproblematisch,
da die App selbst nicht verkauft wird, aber relevant, falls das je ändern sollte.
