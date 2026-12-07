#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/arm64-osx"
LIB_DIR="$ROOT_DIR/webrtc/lib/arm64-osx"
OPENSSL_ROOT_DIR="${OPENSSL_ROOT_DIR:-$(brew --prefix openssl@3)}"
# Homebrew's OpenSSL bottles require macOS 15 or newer.
export MACOSX_DEPLOYMENT_TARGET=15.0

cmake -S "$ROOT_DIR/deps/libdatachannel" -B "$BUILD_DIR" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
  -DBUILD_SHARED_LIBS=OFF \
  -DBUILD_SHARED_DEPS_LIBS=OFF \
  -DUSE_GNUTLS=OFF \
  -DNO_MEDIA=ON \
  -DNO_EXAMPLES=ON \
  -DNO_TESTS=ON \
  -DWARNINGS_AS_ERRORS=ON \
  -DOPENSSL_USE_STATIC_LIBS=ON \
  -DOPENSSL_ROOT_DIR="$OPENSSL_ROOT_DIR"

cmake --build "$BUILD_DIR" --target datachannel --parallel "$(sysctl -n hw.ncpu)"

# CMake's static target does not embed its dependencies. Combine them so
# Defold can link the extension without any external libraries at runtime.
mkdir -p "$LIB_DIR"
xcrun libtool -static -o "$LIB_DIR/libdatachannel.a" \
  "$BUILD_DIR/libdatachannel.a" \
  "$BUILD_DIR/deps/libjuice/libjuice.a" \
  "$BUILD_DIR/deps/usrsctp/usrsctplib/libusrsctp.a" \
  "$OPENSSL_ROOT_DIR/lib/libssl.a" \
  "$OPENSSL_ROOT_DIR/lib/libcrypto.a"

test "$(lipo -archs "$LIB_DIR/libdatachannel.a")" = arm64

# Link against the packaged archive and the extension's headers, rather than
# CMake targets, to catch missing dependencies in the shipped library.
cat > "$BUILD_DIR/test-capi.cpp" <<'EOF'
#include <rtc/rtc.h>
int test_capi_connectivity_main();
int main() {
    int result = test_capi_connectivity_main();
    rtcCleanup();
    return result;
}
EOF
xcrun clang++ -arch arm64 -std=c++17 -DRTC_STATIC -DRTC_ENABLE_MEDIA=0 \
  -I"$ROOT_DIR/webrtc/include" \
  "$BUILD_DIR/test-capi.cpp" \
  "$ROOT_DIR/deps/libdatachannel/test/capi_connectivity.cpp" \
  "$LIB_DIR/libdatachannel.a" \
  -o "$BUILD_DIR/test-capi"
"$BUILD_DIR/test-capi"
