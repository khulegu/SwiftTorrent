#!/usr/bin/env bash
#
# Build the native dependencies (OpenSSL + Boost + libtorrent) from source as
# STATIC libraries into ./Vendor, so the app links them in and needs no Homebrew
# at build or run time. We control the arch (arm64) and the minimum macOS (14.0),
# unlike Homebrew's bottles (arm64-only AND minos 26).
#
# Run once (or in CI). Outputs:
#   Vendor/include/{openssl,boost,libtorrent}   headers for the app to compile against
#   Vendor/lib/{libcrypto,libssl,libtorrent-rasterbar,...}.a   static libs to link
#
# Idempotent: each stage is skipped if its output already exists. Re-run a single
# stage with FORCE=1 (rebuilds everything) after deleting Vendor/ or .deps-build/.
#
# Usage:  scripts/build-deps.sh

set -euo pipefail

ARCH=arm64
MIN_MACOS=14.0
OPENSSL_VER=3.6.2
BOOST_VER=1.90.0
LIBTORRENT_VER=2.0.13

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
VENDOR="$ROOT/Vendor"
WORK="$ROOT/.deps-build"
JOBS="$(sysctl -n hw.ncpu)"
BOOST_USCORE="${BOOST_VER//./_}"

bold() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die()  { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }
fetch() { # url dest
  [[ -f "$2" ]] && { echo "have $(basename "$2")"; return; }
  echo "downloading $(basename "$2")"; curl -L --fail --retry 3 -o "$2" "$1"
}

mkdir -p "$WORK" "$VENDOR/include" "$VENDOR/lib"

# --- OpenSSL (static) ------------------------------------------------------
if [[ "${FORCE:-0}" != 1 && -f "$VENDOR/lib/libssl.a" && -f "$VENDOR/lib/libcrypto.a" ]]; then
  bold "OpenSSL — already built, skipping"
else
  bold "OpenSSL $OPENSSL_VER (static, $ARCH, min $MIN_MACOS)"
  cd "$WORK"
  fetch "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER/openssl-$OPENSSL_VER.tar.gz" "openssl-$OPENSSL_VER.tar.gz"
  rm -rf "openssl-$OPENSSL_VER"; tar xf "openssl-$OPENSSL_VER.tar.gz"
  cd "openssl-$OPENSSL_VER"
  ./Configure darwin64-arm64-cc no-shared no-tests no-docs \
    --prefix="$VENDOR" --libdir=lib -mmacosx-version-min="$MIN_MACOS"
  make -j"$JOBS"
  make install_sw
fi

# --- Boost (system component -> CMake config; + full headers) --------------
BOOST_SRC="$WORK/boost_$BOOST_USCORE"
if [[ "${FORCE:-0}" != 1 && -d "$VENDOR/include/boost" && -n "$(find "$VENDOR/lib/cmake" -name 'BoostConfig.cmake' 2>/dev/null)" ]]; then
  bold "Boost — already staged, skipping"
else
  bold "Boost $BOOST_VER (header tree + system component for CMake config)"
  cd "$WORK"
  fetch "https://archives.boost.io/release/$BOOST_VER/source/boost_$BOOST_USCORE.tar.bz2" "boost_$BOOST_USCORE.tar.bz2"
  rm -rf "$BOOST_SRC"; tar xf "boost_$BOOST_USCORE.tar.bz2"
  cd "$BOOST_SRC"
  ./bootstrap.sh --prefix="$VENDOR" --with-libraries=system
  ./b2 install --with-system link=static variant=release cxxstd=17 \
    architecture=arm address-model=64 \
    cxxflags="-mmacosx-version-min=$MIN_MACOS" -j"$JOBS"
  # b2 --with-system installs only a subset of headers; the app + libtorrent need
  # the full (header-only) tree (asio, etc.), so overlay it.
  rsync -a "$BOOST_SRC/boost" "$VENDOR/include/"
fi

# --- libtorrent (static) ---------------------------------------------------
if [[ "${FORCE:-0}" != 1 && -f "$VENDOR/lib/libtorrent-rasterbar.a" ]]; then
  bold "libtorrent — already built, skipping"
else
  bold "libtorrent $LIBTORRENT_VER (static, $ARCH, min $MIN_MACOS)"
  cd "$WORK"
  fetch "https://github.com/arvidn/libtorrent/releases/download/v$LIBTORRENT_VER/libtorrent-rasterbar-$LIBTORRENT_VER.tar.gz" "libtorrent-rasterbar-$LIBTORRENT_VER.tar.gz"
  rm -rf "libtorrent-rasterbar-$LIBTORRENT_VER"; tar xf "libtorrent-rasterbar-$LIBTORRENT_VER.tar.gz"
  rm -rf "$WORK/lt-build"
  cmake -S "libtorrent-rasterbar-$LIBTORRENT_VER" -B "$WORK/lt-build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_MACOS" \
    -DCMAKE_CXX_STANDARD=17 \
    -DCMAKE_PREFIX_PATH="$VENDOR" \
    -DOPENSSL_ROOT_DIR="$VENDOR" \
    -DOPENSSL_USE_STATIC_LIBS=ON \
    -DCMAKE_INSTALL_PREFIX="$VENDOR" \
    -Dencryption=ON
  cmake --build "$WORK/lt-build" -j"$JOBS"
  cmake --install "$WORK/lt-build"
fi

bold "Done — Vendor/ populated"
echo "libs:"; ls -1 "$VENDOR/lib"/*.a 2>/dev/null | sed 's#.*/#  #'
echo "checking arch + min-OS of the static libs:"
for a in "$VENDOR"/lib/libcrypto.a "$VENDOR"/lib/libtorrent-rasterbar.a; do
  [[ -f "$a" ]] || continue
  obj="$(ar t "$a" | grep -m1 '\.o$' || true)"
  echo "  $(basename "$a"): $(lipo -archs "$a" 2>/dev/null || echo '?')"
done
