#!/bin/bash
# Puts the license texts and the source notice into a built "Wine NotProton.app".
#   ./licenses.sh <Wine NotProton.app> [mounted GPTK DMG]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$(cd "$here/.." && pwd)/wine-build}
app=$1; mnt=${2:-}
lic="$app/Contents/SharedSupport/CrossOver/share/licenses"
mkdir -p "$lic"
cp "$WORK/src/sources/wine/COPYING.LIB" "$lic/wine-COPYING.LIB"
cp "$WORK/src/sources/freetype/LICENSE.TXT" "$lic/freetype-LICENSE.TXT"
for p in gmp-6.3.0 nettle-4.0 libtasn1-4.21.0 gnutls-3.8.14; do
    for f in "$WORK/tls-src/$p"/COPYING*; do cp "$f" "$lic/${p%-*}-${f##*/}"; done
done
cp "$here/SOURCE.txt" "$lic/SOURCE.txt"
if [ -n "$mnt" ]; then
    # Apple's license requires its notices to travel with D3DMetal.
    cp "$mnt/License.rtf" "$mnt/Acknowledgements.rtf" "$app/Contents/SharedSupport/CrossOver/lib64/apple_gptk/"
fi
