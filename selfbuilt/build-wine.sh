#!/bin/bash
# Builds the self-built NotProton runner: Wine from CodeWeavers' LGPL CrossOver 26.3.0
# sources, FreeType, and Apple's D3DMetal from the Game Porting Toolkit evaluation
# environment. Contains no CrossOver binaries.
#
#   ./build-wine.sh <path to Evaluation_environment_for_Windows_games_*.dmg>
#
# Output: $WORK/Wine NotProton.app, laid out like a CrossOver bundle. Move it to
# /Applications and NotProton offers "Wine 26.3 Self-built + D3DMetal".
#
# The ntdll and loader hashes pinned in SupportedRunner.swift are those of the build
# this script produced on macOS 27.2 / Xcode 27.2 / mingw-w64 from Homebrew. A
# different toolchain gives different hashes: run ../ntdll-patch/resolve.py and
# update SupportedRunner.swift and NtdllPatcher.swift as described in README.md.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
WORK=${WORK:-$repo/wine-build}
DMG=${1:-}

CX_VERSION=26.3.0
CX_URL=https://media.codeweavers.com/pub/crossover/source/crossover-sources-$CX_VERSION.tar.gz
CX_SHA256=ac99c8ca4b3848f3e81784135f023df266b61c2345726ea55a50b3e030dd6872

say() { echo "==> $*"; }

[ "$(uname -m)" = arm64 ] || { echo "needs an Apple Silicon Mac" >&2; exit 1; }
[ -n "$DMG" ] && [ -f "$DMG" ] || {
    echo "usage: $0 <Evaluation_environment_for_Windows_games_*.dmg>" >&2
    echo "  download it from https://developer.apple.com/games/game-porting-toolkit/ (free Apple ID)" >&2
    exit 2
}
xcrun --find xcstringstool >/dev/null 2>&1 || {
    echo "Xcode is required: export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer" >&2
    exit 1
}

say "Homebrew tools"
brew install mingw-w64 pkgconf meson ninja bison llvm lld freetype
python3 -c 'import capstone' 2>/dev/null || python3 -m pip install --user --break-system-packages capstone
export PATH="/opt/homebrew/opt/bison/bin:/opt/homebrew/opt/llvm/bin:/opt/homebrew/opt/lld/bin:$PATH"

mkdir -p "$WORK/download"
tarball="$WORK/download/crossover-sources-$CX_VERSION.tar.gz"
if [ ! -f "$tarball" ]; then
    say "downloading $CX_URL"
    curl -fL -o "$tarball" "$CX_URL"
fi
echo "$CX_SHA256  $tarball" | shasum -a 256 -c -

src="$WORK/src/sources/wine"
if [ ! -d "$src" ]; then
    say "extracting"
    mkdir -p "$WORK/src"
    tar -xzf "$tarball" -C "$WORK/src"
    patch -d "$src" -p1 < "$here/patches/0001-win32u-vulkan-soname-fallback.patch"
fi

# The Command Line Tools have no x86_64 slice on macOS 27, so nothing runs under
# Rosetta: build native tools first, then cross-compile the x86_64 Wine.
say "native Wine tools"
mkdir -p "$WORK/tools/nls"
ln -sf "$src/nls/locale.nls" "$WORK/tools/nls/locale.nls"
(cd "$WORK/tools" && CC=/usr/bin/clang "$src/configure" --without-x --without-gnutls --disable-tests >configure.log \
    && make -j"$(sysctl -n hw.ncpu)" __tooldeps__ >make.log)

say "FreeType x86_64"
cat > "$WORK/x86_64-darwin.cross" <<'CROSS'
[binaries]
c = ['/usr/bin/clang', '-arch', 'x86_64']
cpp = ['/usr/bin/clang++', '-arch', 'x86_64']
ar = '/usr/bin/ar'
strip = '/usr/bin/strip'
pkg-config = '/usr/bin/false'

[host_machine]
system = 'darwin'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
CROSS
ft="$WORK/ft-install"
if [ ! -f "$ft/lib/libfreetype.6.dylib" ]; then
    rm -rf "$WORK/ft-build"
    meson setup "$WORK/ft-build" "$WORK/src/sources/freetype" --cross-file "$WORK/x86_64-darwin.cross" \
        --prefix="$ft" --default-library=shared -Dpng=disabled -Dbzip2=disabled -Dbrotli=disabled \
        -Dharfbuzz=disabled -Dzlib=internal --wrap-mode=nodownload >/dev/null
    ninja -C "$WORK/ft-build" install >/dev/null
    install_name_tool -id @rpath/libfreetype.6.dylib "$ft/lib/libfreetype.6.dylib"
    codesign -f -s - "$ft/lib/libfreetype.6.dylib"
fi

say "GnuTLS x86_64"
WORK="$WORK" "$here/build-tls.sh" >/dev/null
tls="$WORK/tls-install"

say "Wine x86_64 + i386 (wow64)"
mkdir -p "$WORK/build64"
(
    cd "$WORK/build64"
    PKG_CONFIG_LIBDIR=/nonexistent \
    CC="/usr/bin/clang -arch x86_64" CXX="/usr/bin/clang++ -arch x86_64" OBJC="/usr/bin/clang -arch x86_64" \
    FREETYPE_CFLAGS="-I$ft/include/freetype2" FREETYPE_LIBS="-L$ft/lib -lfreetype" \
    GNUTLS_CFLAGS="-I$tls/include" GNUTLS_LIBS="-L$tls/lib -lgnutls" \
        "$src/configure" --host=x86_64-apple-darwin --with-wine-tools=../tools \
        --prefix="$WORK/install" --enable-archs=i386,x86_64 --without-x --disable-tests \
        >configure.log
    grep -q '^#define SONAME_LIBGNUTLS' include/config.h || { echo "configure found no GnuTLS" >&2; exit 1; }
    # Wine dlopens a bare name, which dyld doesn't resolve against @rpath. FreeType
    # and GnuTLS sit beside the unix libraries, whose rpath is @loader_path/.
    sed -i '' -E 's,#define SONAME_LIB(FREETYPE|GNUTLS) "(lib[^"/]*)",#define SONAME_LIB\1 "@rpath/\2",' include/config.h
    make -j"$(sysctl -n hw.ncpu)" >make.log
    rm -rf "$WORK/install"
    make install -j"$(sysctl -n hw.ncpu)" >install.log
)
cp "$ft/lib/libfreetype.6.dylib" "$WORK/install/lib/wine/x86_64-unix/"
for l in libgnutls.30 libtasn1.6 libhogweed.7 libnettle.9 libgmp.10; do
    cp -L "$tls/lib/$l.dylib" "$WORK/install/lib/wine/x86_64-unix/"
done
# NotProton extends the loader's entitlements with the dyld one, so it has to carry
# CrossOver's set to begin with.
codesign -f -s - --entitlements "$here/wine-loader.entitlements" "$WORK/install/lib/wine/x86_64-unix/wine"

say "bundle"
app="$WORK/Wine NotProton.app"
root="$app/Contents/SharedSupport/CrossOver"
rm -rf "$app"
mkdir -p "$root" "$app/Contents/Resources"
cp -cR "$WORK/install/" "$root/"
cp "$here/Info.plist" "$app/Contents/Info.plist"

say "D3DMetal from $DMG"
mnt=$(mktemp -d)
hdiutil attach -readonly -nobrowse -mountpoint "$mnt" "$DMG" >/dev/null
trap 'hdiutil detach "$mnt" >/dev/null 2>&1 || true' EXIT
mkdir -p "$root/lib64/apple_gptk" "$root/lib64/wine-original/x86_64-windows"
ditto "$mnt/redist/lib/" "$root/lib64/apple_gptk/"
(
    # Symlinks, so libd3dshared is loaded once whether Wine or d3d11.so asks for it.
    cd "$root/lib/wine"
    for f in ../../lib64/apple_gptk/wine/x86_64-windows/*.dll; do
        n=${f##*/}
        [ -f "x86_64-windows/$n" ] && [ ! -L "x86_64-windows/$n" ] && mv "x86_64-windows/$n" ../../lib64/wine-original/x86_64-windows/
        ln -sf "../../../lib64/apple_gptk/wine/x86_64-windows/$n" "x86_64-windows/$n"
    done
    for f in ../../lib64/apple_gptk/wine/x86_64-unix/*.so; do
        n=${f##*/}
        ln -sf "../../../lib64/apple_gptk/wine/x86_64-unix/$n" "x86_64-unix/$n"
    done
    ln -sf ../../../lib64/apple_gptk/external/libd3dshared.dylib x86_64-unix/libd3dshared.dylib
    ln -sf ../../../lib64/apple_gptk/external/D3DMetal.framework x86_64-unix/D3DMetal.framework
)

say "licenses"
WORK="$WORK" "$here/licenses.sh" "$app" "$mnt"

say "hashes (compare with SupportedRunner.swift, entry 26.3.0.0-selfbuilt)"
shasum -a 256 "$root/lib/wine/x86_64-unix/wine" \
    "$root/lib/wine/x86_64-windows/ntdll.dll" "$root/lib/wine/i386-windows/ntdll.dll"
say "done: $app"
