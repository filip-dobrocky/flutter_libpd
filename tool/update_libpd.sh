#!/bin/sh
# Vendor libpd at tag $1 into third_party/libpd: only what src/CMakeLists.txt
# compiles, plus licenses. Vendored, not a submodule, because pub does not
# fetch submodules for git dependencies.
set -e
TAG="${1:?usage: tool/update_libpd.sh <libpd tag>}"
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
git clone -q --depth 1 --branch "$TAG" --recurse-submodules --shallow-submodules \
  https://github.com/libpd/libpd.git "$TMP/libpd"
rm -rf third_party/libpd
mkdir -p third_party/libpd/pure-data
cd "$TMP/libpd"
cp LICENSE.txt "$OLDPWD/third_party/libpd/"
cp pure-data/LICENSE.txt "$OLDPWD/third_party/libpd/pure-data/"
find libpd_wrapper pure-data/src pure-data/extra -name '*.[ch]' \
  -exec cp --parents {} "$OLDPWD/third_party/libpd/" \;
cd "$OLDPWD"
echo "libpd $TAG (pure-data $(git -C "$TMP/libpd/pure-data" describe --tags --always))" \
  > third_party/libpd/VERSION
rm -rf "$TMP"
