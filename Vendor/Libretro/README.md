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
