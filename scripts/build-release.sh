#!/usr/bin/env bash
set -euo pipefail

VERSION="0.1.0"
TAG="v${VERSION}"
DIST_DIR="dist/${TAG}"
STAGE_DIR="${DIST_DIR}/stage"
DEPS_DIR="${DIST_DIR}/deps"
ARCHIVE="libzdom-${TAG}.tar.gz"

ZHTML_TAG="${ZHTML_TAG:-v0.1.1}"
ZCSS_TAG="${ZCSS_TAG:-v1.0.1}"

STATIC_UNIX_TARGETS=(
  "x86_64-linux-musl"
  "aarch64-linux-musl"
  "riscv64-linux-musl"
  "aarch64-macos"
  "x86_64-macos"
  "x86_64-freebsd"
  "aarch64-freebsd"
)

DYNAMIC_LINUX_TARGETS=(
  "x86_64-linux-gnu"
  "aarch64-linux-gnu"
  "riscv64-linux-gnu"
)

WINDOWS_TARGETS=(
  "x86_64-windows-gnu"
  "aarch64-windows-gnu"
)

fetch_dep() {
  local repo="$1"
  local tag="$2"
  local base="$3"
  local dest="$4"
  local tar_name="${base}-${tag}.tar.gz"
  local local_path="../${repo}/dist/${tag}/${tar_name}"
  mkdir -p "${dest}"
  if [ -f "${local_path}" ]; then
    echo "--> Copying ${local_path}..."
    tar -xzf "${local_path}" -C "${dest}"
  else
    local url="https://github.com/carlos-sweb/${repo}/releases/download/${tag}/${tar_name}"
    echo "--> Downloading ${url}..."
    curl -fsSL "${url}" | tar -xz -C "${dest}"
  fi
}

rm -rf "${DIST_DIR}"
mkdir -p "${STAGE_DIR}/include" "${STAGE_DIR}/lib" "${DEPS_DIR}"
cp include/zdom.h "${STAGE_DIR}/include/"
cp LICENSE README.md "${STAGE_DIR}/"

echo "=== Collecting precompiled libzhtml (${ZHTML_TAG}) & libzcss (${ZCSS_TAG}) for Windows DLL linking ==="
fetch_dep "z-html" "${ZHTML_TAG}" "libzhtml" "${DEPS_DIR}/zhtml"
fetch_dep "z-css" "${ZCSS_TAG}" "libzcss" "${DEPS_DIR}/zcss"

echo ""
echo "=== Building libzdom ${TAG} (9 static zero-libc + 5 dynamic targets, ReleaseFast) ==="

for target in "${STATIC_UNIX_TARGETS[@]}"; do
  echo "--> [${target}] Building libzdom.a..."
  rm -rf zig-out
  zig build lib -Dlinkage=static -Doptimize=ReleaseFast -Dtarget="${target}"
  mkdir -p "${STAGE_DIR}/lib/${target}"
  cp zig-out/lib/libzdom.a "${STAGE_DIR}/lib/${target}/"
done

for target in "${DYNAMIC_LINUX_TARGETS[@]}"; do
  echo "--> [${target}] Building libzdom.so..."
  rm -rf zig-out
  zig build lib -Dlinkage=dynamic -Doptimize=ReleaseFast -Dtarget="${target}"
  mkdir -p "${STAGE_DIR}/lib/${target}"
  cp -a zig-out/lib/libzdom.so* "${STAGE_DIR}/lib/${target}/"
done

for target in "${WINDOWS_TARGETS[@]}"; do
  echo "--> [${target}] Building static zdom.lib..."
  rm -rf zig-out
  zig build lib -Dlinkage=static -Doptimize=ReleaseFast -Dtarget="${target}"
  mkdir -p "${STAGE_DIR}/lib/${target}"
  cp zig-out/lib/zdom.lib "${STAGE_DIR}/lib/${target}/"

  echo "--> [${target}] Building dynamic zdom.dll..."
  rm -rf zig-out
  zig build lib -Dlinkage=dynamic -Doptimize=ReleaseFast -Dtarget="${target}" \
    -Dzhtml-lib-dir="$(pwd)/${DEPS_DIR}/zhtml/lib/${target}-shared" \
    -Dzcss-lib-dir="$(pwd)/${DEPS_DIR}/zcss/lib/${target}-shared"
  mkdir -p "${STAGE_DIR}/lib/${target}-shared"
  cp zig-out/bin/zdom.dll "${STAGE_DIR}/lib/${target}-shared/"
  cp zig-out/lib/zdom.lib "${STAGE_DIR}/lib/${target}-shared/"
done

tar -czf "${DIST_DIR}/${ARCHIVE}" -C "${STAGE_DIR}" .
rm -rf "${STAGE_DIR}" "${DEPS_DIR}"

echo ""
echo "=== Generating SHA256SUMS.txt ==="
(cd "${DIST_DIR}" && sha256sum "${ARCHIVE}" > SHA256SUMS.txt)
cat "${DIST_DIR}/SHA256SUMS.txt"

SIZE=$(du -h "${DIST_DIR}/${ARCHIVE}" | cut -f1)
echo ""
echo "OK: ${DIST_DIR}/${ARCHIVE} (${SIZE})"
