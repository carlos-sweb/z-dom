#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

CACHE="bench/vs_lexbor/.cache"
LXB_SRC="../z-css/bench/vs_lexbor/.cache/lexbor"
LXB_BUILD="../z-css/bench/vs_lexbor/.cache/lexbor-build"

if [ ! -f "${LXB_BUILD}/liblexbor_static.a" ]; then
  LXB_SRC="${CACHE}/lexbor"
  LXB_BUILD="${CACHE}/lexbor-build"
  if [ ! -f "${LXB_BUILD}/liblexbor_static.a" ]; then
    mkdir -p "${CACHE}"
    git clone --depth 1 --branch v2.6.0 https://github.com/lexbor/lexbor.git "${LXB_SRC}"
    cmake -S "${LXB_SRC}" -B "${LXB_BUILD}" -DCMAKE_BUILD_TYPE=Release \
      -DLEXBOR_BUILD_STATIC=ON -DLEXBOR_BUILD_SHARED=OFF -DLEXBOR_BUILD_TESTS=OFF
    cmake --build "${LXB_BUILD}" -j"$(nproc)"
  fi
fi

mkdir -p "${CACHE}/deps/zhtml" "${CACHE}/deps/zcss"
tar -xzf "../z-html/dist/v0.1.2/libzhtml-v0.1.2.tar.gz" -C "${CACHE}/deps/zhtml"
tar -xzf "../z-css/dist/v1.0.1/libzcss-v1.0.1.tar.gz" -C "${CACHE}/deps/zcss"

echo "== Building z-dom ReleaseFast (libzdom.a) =="
zig build lib -Dlinkage=static -Doptimize=ReleaseFast \
  -Dzhtml-lib-dir="${CACHE}/deps/zhtml/lib/x86_64-linux-musl" \
  -Dzcss-lib-dir="${CACHE}/deps/zcss/lib/x86_64-linux-musl"

echo "== Compiling harness (-O3 -DNDEBUG -Wall -Wextra -Werror) =="
gcc -O3 -DNDEBUG -Wall -Wextra -Werror \
  -Iinclude \
  -I"${LXB_SRC}/source" \
  bench/vs_lexbor/main.c \
  zig-out/lib/libzdom.a \
  "${CACHE}/deps/zhtml/lib/x86_64-linux-musl/libzhtml.a" \
  "${CACHE}/deps/zcss/lib/x86_64-linux-musl/libzcss.a" \
  "${LXB_BUILD}/liblexbor_static.a" \
  -lm -o "${CACHE}/vs_lexbor"

echo ""
"${CACHE}/vs_lexbor"
