# NotProton mit eigenem Wine + D3DMetal (ohne CrossOver)

Dieses Repository ist eine angepasste Version von [NotProton 1.3.0](https://github.com/NotProtonNot/NotProton).
Mit ihr funktioniert NotProton mit einem **selbst gebauten Wine** statt mit einer gekauften
CrossOver-Installation. Windows-Spiele starten dann wie unter Linux direkt im macOS-Steam,
über Eigenschaften → Kompatibilität → **„Wine 26.3 Eigenbau + D3DMetal“**.

Es wird **keine CrossOver-Lizenz umgangen** und **keine CrossOver-Binärdatei** verwendet:

| Teil | Herkunft | Lizenz |
|---|---|---|
| Wine 11.0 (CrossOver 26.3.0) | [crossover-sources-26.3.0.tar.gz](https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.3.0.tar.gz) von CodeWeavers | LGPL |
| FreeType 2.13.3 | aus demselben Quellpaket | FreeType License |
| D3DMetal | [Game Porting Toolkit – Evaluation environment for Windows games](https://developer.apple.com/games/game-porting-toolkit/), kostenlose Apple-ID nötig | Apple, **nicht in diesem Repo enthalten** |
| NotProton-Komponenten (dylib, lsteamclient, steam.exe-Shim, Schriften) | offizielles [Release v1.3.0](https://github.com/NotProtonNot/NotProton/releases/tag/v1.3.0) | siehe `LICENSE*`, `NOTICE` |

Die Lizenzprüfung für CrossOver bleibt unverändert. Sie wird nur übersprungen, wenn der
Wine-Loader exakt den Hash dieses Eigenbaus hat. Ein echtes CrossOver hat diesen Hash nie.

## Voraussetzungen

- Mac mit Apple Silicon, macOS 15 oder neuer (getestet auf macOS 27.2)
- Xcode (App Store) und Homebrew
- Steam für macOS
- Die DMG „Evaluation environment for Windows games“ von Apple (getestet mit 4.0 beta 3; 3.0 sollte auch gehen)

## Bauen

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
selfbuilt/build-wine.sh ~/Downloads/Evaluation_environment_for_Windows_games_4.0_beta_3.dmg
selfbuilt/build-app.sh
```

Ergebnis in `wine-build/`:
- `Wine NotProton.app`: der Runner (ca. 1,5 GB), nach `/Applications` verschieben
- `app-out/NotProton.app`: die angepasste NotProton-App, nach `/Applications` verschieben und öffnen

Danach in NotProton Steam einrichten, den Runner „Wine 26.3 Eigenbau + D3DMetal“ einrichten
und ihn in Steam pro Spiel unter Eigenschaften → Kompatibilität auswählen.

## Was geändert wurde

Am NotProton-Quellcode:
- [`SupportedRunner.swift`](../app/Sources/NotProtonApp/Model/SupportedRunner.swift): neuer Runner-Eintrag `26.3.0.0-selfbuilt` mit den Hashes des Eigenbaus, Feld `selfBuilt`
- [`NtdllPatcher.swift`](../app/Sources/NotProtonApp/Model/NtdllPatcher.swift): Patch-Stellen für die eigene `ntdll.dll` (x86_64 und i386)
- [`CrossOverLicense.swift`](../app/Sources/NotProtonApp/Model/CrossOverLicense.swift): keine Lizenzprüfung für den Eigenbau (Erkennung über den Loader-Hash)
- [`CrossOverSource.swift`](../app/Sources/NotProtonApp/Model/CrossOverSource.swift): findet `Wine NotProton.app` in `/Applications`
- [`Package.swift`](../app/Package.swift) und `Resources/detour2-selfbuilt.bin`, `detour32-selfbuilt.bin`: die mit `ntdll-patch/build.sh` und `build32.sh` erzeugten Patch-Payloads

Am Wine-Quellcode: [`patches/0001-win32u-vulkan-soname-fallback.patch`](patches/0001-win32u-vulkan-soname-fallback.patch).
Ohne MoltenVK bricht CrossOvers `vulkan.c` sonst beim Kompilieren ab. Außerdem wird FreeType
über `@rpath` geladen (siehe `build-wine.sh`).

## Wenn die Hashes nicht passen

Ein anderer Compiler oder eine andere mingw-Version erzeugt andere Dateien. Dann:

```bash
python3 ntdll-patch/resolve.py "wine-build/Wine NotProton.app/Contents/SharedSupport/CrossOver/lib/wine/x86_64-windows/ntdll.dll" \
                               "wine-build/Wine NotProton.app/Contents/SharedSupport/CrossOver/lib/wine/i386-windows/ntdll.dll"
sh ntdll-patch/build.sh   <x86_64 ntdll.dll> selfbuilt
sh ntdll-patch/build32.sh <i386 ntdll.dll>   selfbuilt
python3 ntdll-patch/apply.py <ntdll.dll> <ausgabe.dll> <detour*.bin>
```

Die neuen Werte (Hook-RVA, Cave, Payload-Hash, Hashes von sauberer und gepatchter ntdll
sowie vom Loader) trägst du in `SupportedRunner.swift` und `NtdllPatcher.swift` ein und
kopierst die `.bin`-Dateien nach `app/Sources/NotProtonApp/Resources/`.

## Stand und Grenzen

- Getestet: Wine startet, 32- und 64-Bit-Programme laufen, FreeType lädt, ein D3D11-Testprogramm erstellt über D3DMetal ein Gerät (Feature-Level 11_0). Alle 618 App-Tests sind grün.
- Nur Rosetta (x86_64), **kein FEX**. Für die CrossOver-Preview-Versionen gibt es keinen Quellcode.
- Ohne GnuTLS und ohne Vulkan (also kein DXVK/MoltenVK). DirectX 9/10 und 32-Bit-Spiele laufen über WineD3D (OpenGL).
- Valve Anti-Cheat wird wie im Original nicht unterstützt.
- Automatische Updates sind in der App ausgeschaltet, weil das offizielle Update den Eigenbau nicht kennt.

Inoffiziell, kein Projekt von NotProton, CodeWeavers oder Apple.
