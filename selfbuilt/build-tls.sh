#!/bin/bash
# Builds GnuTLS and what it needs (GMP, Nettle, libtasn1) for x86_64, so Wine's bcrypt and
# schannel (HTTPS, TLS) work under Rosetta. Called by build-wine.sh.
#
#   ./build-tls.sh            installs into $WORK/tls-install
#
# Every dylib gets an @rpath install name and @loader_path/ as rpath, so they all
# load from lib/wine/x86_64-unix beside Wine's unix libraries.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
WORK=${WORK:-$repo/wine-build}
P="$WORK/tls-install"
jobs=$(sysctl -n hw.ncpu)

# name, url, sha256 (the versions Homebrew pins)
sources=(
    "gmp-6.3.0.tar.xz https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898"
    "libtasn1-4.21.0.tar.gz https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.21.0.tar.gz 1d8a444a223cc5464240777346e125de51d8e6abf0b8bac742ac84609167dc87"
    "nettle-4.0.tar.gz https://ftp.gnu.org/gnu/nettle/nettle-4.0.tar.gz 3addbc00da01846b232fb3bc453538ea5468da43033f21bb345cb1e9073f5094"
    "gnutls-3.8.14.tar.xz https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.14.tar.xz 7e2d258071f5db9620aa7ff34259331d004f7beafa3eb18560cfaf60acfbf02a"
)

say() { echo "==> $*"; }

mkdir -p "$WORK/download" "$WORK/tls-src" "$WORK/tls-build"
for s in "${sources[@]}"; do
    read -r name url sum <<<"$s"
    [ -f "$WORK/download/$name" ] || curl -fL -o "$WORK/download/$name" "$url"
    echo "$sum  $WORK/download/$name" | shasum -a 256 -c -
    dir=${name%.tar.*}
    [ -d "$WORK/tls-src/$dir" ] || tar -xf "$WORK/download/$name" -C "$WORK/tls-src"
done

export CC="/usr/bin/clang -arch x86_64"
export CXX="/usr/bin/clang++ -arch x86_64"
export CFLAGS="-O2 -mmacosx-version-min=15.0"
export CPPFLAGS="-I$P/include"
export LDFLAGS="-L$P/lib -Wl,-rpath,@loader_path/ -mmacosx-version-min=15.0"
export PKG_CONFIG_LIBDIR="$P/lib/pkgconfig"
export PKG_CONFIG_PATH=
host=(--host=x86_64-apple-darwin --build=aarch64-apple-darwin --prefix="$P" --disable-static --enable-shared)

build() {
    local dir=$1; shift
    say "$dir"
    rm -rf "$WORK/tls-build/$dir"
    mkdir -p "$WORK/tls-build/$dir"
    (
        cd "$WORK/tls-build/$dir"
        "$WORK/tls-src/$dir/configure" "${host[@]}" "$@" >configure.log 2>&1 || { tail -20 configure.log; exit 1; }
        make -j"$jobs" >make.log 2>&1 || { grep -E "error" make.log | head -20; exit 1; }
        make install >install.log 2>&1 || { tail -20 install.log; exit 1; }
    )
}

[ -f "$P/lib/libgmp.10.dylib" ] || build gmp-6.3.0
[ -f "$P/lib/libnettle.9.dylib" ] || ls "$P"/lib/libnettle.*.dylib >/dev/null 2>&1 \
    || build nettle-4.0 --disable-documentation --disable-openssl
ls "$P"/lib/libtasn1.*.dylib >/dev/null 2>&1 || build libtasn1-4.21.0 --disable-doc
ls "$P"/lib/libgnutls.*.dylib >/dev/null 2>&1 || build gnutls-3.8.14 \
    --with-included-unistring --without-p11-kit --without-idn \
    --without-brotli --without-zstd --without-zlib --without-tpm --without-tpm2 --without-leancrypto \
    --disable-doc --disable-tests --disable-tools --disable-cxx --disable-guile --disable-nls \
    --disable-libdane --disable-heartbeat-support

say "rpath install names"
for lib in "$P"/lib/*.dylib; do
    [ -L "$lib" ] && continue
    # Keep the id's own name (libhogweed.7.dylib, not .7.0), which is what dependents load.
    install_name_tool -id "@rpath/$(basename "$(otool -D "$lib" | tail -1)")" "$lib" 2>/dev/null
    for dep in $(otool -L "$lib" | awk 'NR>1 {print $1}' | grep "^$P/lib/" || true); do
        install_name_tool -change "$dep" "@rpath/$(basename "$dep")" "$lib" 2>/dev/null
    done
done
for lib in "$P"/lib/*.dylib; do
    [ -L "$lib" ] || codesign -f -s - "$lib" 2>/dev/null
done
ls -l "$P"/lib/*.dylib
