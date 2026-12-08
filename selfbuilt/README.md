# NotProton with a self-built Wine + D3DMetal (no CrossOver)

This repository is a modified version of [NotProton 1.3.0](https://github.com/NotProtonNot/NotProton)
that works with a **self-built Wine** instead of a purchased CrossOver install. Windows games
launch straight from macOS Steam, the way Steam Play works on Linux, via
Properties → Compatibility → **"Wine 26.3 Self-built + D3DMetal"**.

**No CrossOver license is bypassed** and **no CrossOver binary is used**:

| Part | Source | License |
|---|---|---|
| Wine 11.0 (CrossOver 26.3.0) | [crossover-sources-26.3.0.tar.gz](https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.3.0.tar.gz) from CodeWeavers | LGPL |
| FreeType 2.13.3 | same source package | FreeType License |
| GnuTLS 3.8.14, Nettle 4.0, GMP 6.3.0, libtasn1 4.21.0 | GNU / GnuPG download servers (see [`build-tls.sh`](build-tls.sh)) | LGPL |
| D3DMetal | [Game Porting Toolkit – Evaluation environment for Windows games](https://developer.apple.com/games/game-porting-toolkit/), free Apple ID required | Apple, **not in the source tree**; the prebuilt release carries it unmodified under Apple's license (non-commercial only) |
| NotProton components (dylib, lsteamclient, steam.exe shim, fonts) | official [v1.3.0 release](https://github.com/NotProtonNot/NotProton/releases/tag/v1.3.0) | see `LICENSE*`, `NOTICE` |

The CrossOver license check is unchanged. It is skipped only when the Wine loader has exactly
the hash of this self-built runner, which a real CrossOver install never has.

## Prebuilt download

The [Releases](../../releases) page has both apps ready to use:
`NotProton-selfbuilt.zip` and `Wine-NotProton.zip`. Unzip both into `/Applications`, then
follow **Setup** below. They are signed ad hoc, so on first open right-click → **Open**
(or allow them under System Settings → Privacy & Security).

The runner includes Apple's D3DMetal, which Apple allows to be passed on for non-commercial
use only (`lib64/apple_gptk/License.rtf` in the bundle). The license and source notices for
Wine and the other libraries are in `share/licenses` inside the bundle.

## Building it yourself

### Requirements

- Apple Silicon Mac, macOS 15 or later (tested on macOS 27.2)
- Xcode (App Store) and Homebrew
- Steam for macOS
- Apple's "Evaluation environment for Windows games" DMG (tested with 4.0 beta 3; 3.0 should work too)

### Build

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
selfbuilt/build-wine.sh ~/Downloads/Evaluation_environment_for_Windows_games_4.0_beta_3.dmg
selfbuilt/build-app.sh
```

Output in `wine-build/`:
- `Wine NotProton.app`: the runner (about 1.5 GB). Move it to `/Applications`.
- `app-out/NotProton.app`: the modified NotProton app, English only. Move it to `/Applications` and open it.

## Setup

1. Open NotProton. If installing fails with a permission error, allow NotProton under
   System Settings → Privacy & Security → App Management.
2. Click **Download Valve binaries**, then **Install** (or **Update**) for NotProton in Steam.
3. Under CrossOver, set up (or **Repair**) **Wine NotProton**.
4. In Steam, pick **"Wine 26.3 Self-built + D3DMetal"** for a game under Properties → Compatibility.

## What was changed

NotProton source:
- [`SupportedRunner.swift`](../app/Sources/NotProtonApp/Model/SupportedRunner.swift): new runner entry `26.3.0.0-selfbuilt` pinned to the self-built hashes, `selfBuilt` flag
- [`NtdllPatcher.swift`](../app/Sources/NotProtonApp/Model/NtdllPatcher.swift): hook sites for the self-built `ntdll.dll` (x86_64 and i386)
- [`CrossOverLicense.swift`](../app/Sources/NotProtonApp/Model/CrossOverLicense.swift): no license check for the self-built runner (matched by loader hash)
- [`CrossOverSource.swift`](../app/Sources/NotProtonApp/Model/CrossOverSource.swift): finds `Wine NotProton.app` in `/Applications`
- [`Package.swift`](../app/Package.swift) and `Resources/detour2-selfbuilt.bin`, `detour32-selfbuilt.bin`: patch payloads built with `ntdll-patch/build.sh` and `build32.sh`

Wine:
- [`patches/0001-win32u-vulkan-soname-fallback.patch`](patches/0001-win32u-vulkan-soname-fallback.patch): without MoltenVK, CrossOver's `vulkan.c` does not compile otherwise
- FreeType and GnuTLS are loaded through `@rpath` (see `build-wine.sh`); GnuTLS and its dependencies are built by [`build-tls.sh`](build-tls.sh), so HTTPS, schannel and bcrypt work (needed for online features in games)
- The loader is signed with [`wine-loader.entitlements`](wine-loader.entitlements), the same kind of entitlements CrossOver's loader carries. NotProton adds the dyld entitlement on top.

## If the hashes don't match

A different compiler or mingw version produces different files. In that case:

```bash
R="wine-build/Wine NotProton.app/Contents/SharedSupport/CrossOver/lib/wine"
python3 ntdll-patch/resolve.py "$R/x86_64-windows/ntdll.dll" "$R/i386-windows/ntdll.dll"
sh ntdll-patch/build.sh   "$R/x86_64-windows/ntdll.dll" selfbuilt
sh ntdll-patch/build32.sh "$R/i386-windows/ntdll.dll"   selfbuilt
python3 ntdll-patch/apply.py <ntdll.dll> <output.dll> <detour*.bin>
```

Put the new values (hook RVA, cave, payload hash, clean and patched ntdll hashes, loader hash)
into `SupportedRunner.swift` and `NtdllPatcher.swift`, and copy the `.bin` files to
`app/Sources/NotProtonApp/Resources/`.

## Status and limits

- Tested: Wine starts, 32- and 64-bit programs run, FreeType loads, a D3D11 test program creates a device through D3DMetal (feature level 11_0), an HTTPS request through WinHTTP returns 200. All 618 app tests pass.
- Rosetta (x86_64) only, **no FEX**. The CrossOver preview builds have no published source.
- Built without Vulkan (so no DXVK/MoltenVK). DirectX 9/10 and 32-bit games use WineD3D (OpenGL).
- Valve Anti-Cheat is not supported, same as upstream.
- Automatic updates are turned off in the app, since the official update does not know the self-built runner.

Unofficial. Not a project of NotProton, CodeWeavers or Apple.
