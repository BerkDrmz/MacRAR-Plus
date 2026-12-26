#!/bin/zsh
# Extraction only. Keep the stock UnRAR binary for listings and fallback.
set -euo pipefail
sourceDir="${0:A:h}"
destination="${1:A}"
archive="$sourceDir/../tools/unrarsrc-7.3.3.tar.gz"
sha=d4221a218c58be33154e0aba4249b6f5eb022e9f72fa7ba3d61906f63be8c970
work=$(mktemp -d "${TMPDIR:-/tmp}/macrar-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
if [[ -f "$archive" ]]; then
  cp "$archive" source.tar.gz
else
  curl --proto '=https' --proto-redir '=https' -fsSL https://www.rarlab.com/rar/unrarsrc-7.3.3.tar.gz -o source.tar.gz
fi
echo "$sha  source.tar.gz" | shasum -a 256 -c -
tar -xzf source.tar.gz
cd unrar
patch -F0 -p1 < "$sourceDir/decoder.patch"
flags="-arch arm64 -mmacosx-version-min=13.0 -flto=thin"
make -s -j4 CXXFLAGS="$flags -O3 -mcpu=apple-m1 -std=c++11 -Wno-logical-op-parentheses -Wno-switch -Wno-dangling-else" LDFLAGS="$flags -pthread"
codesign --force --sign - unrar
install -m 755 unrar "$destination"
