#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
CACHE=".cache"
mkdir -p "${CACHE}"

if [ ! -d "${CACHE}/node_modules/happy-dom" ] || [ ! -d "${CACHE}/node_modules/jsdom" ]; then
  echo "== Installing happy-dom & jsdom into bench/vs_v8_dom/.cache =="
  printf '{"name":"v8-dom-bench","private":true,"dependencies":{"happy-dom":"latest","jsdom":"latest"}}\n' > "${CACHE}/package.json"
  if command -v bun >/dev/null 2>&1; then
    (cd "${CACHE}" && bun install --silent)
  else
    (cd "${CACHE}" && npm install --silent)
  fi
fi

echo "=== Level 2 DOM Benchmark: z-run + z-dom vs Node.js (V8) happy-dom & jsdom ==="
node --version
node bench_node.mjs

if command -v z-run >/dev/null 2>&1; then
  ZAPP="${CACHE}/zrun-bench-app"
  mkdir -p "${ZAPP}"
  cp bench_zrun.js "${ZAPP}/app.js"
  (
    cd "${ZAPP}"
    if [ ! -f zrun.toml ]; then
      z-run sdk init zdom-bench >/dev/null
    fi
    z-run sdk check build-static >/dev/null
    ./bin/zdom-bench
  )
fi
