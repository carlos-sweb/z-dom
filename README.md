# z-dom

Pure-Zig 0.17 **WHATWG DOM Engine** composing precompiled [`carlos-sweb/z-html`](https://github.com/carlos-sweb/z-html) (`libzhtml`) and [`carlos-sweb/z-css`](https://github.com/carlos-sweb/z-css) (`libzcss`) via C-ABI (0 C dependencies, zero-libc static builds).

## Features

- **Document & Stylesheet Engine:** HTML5 parsing (`Document.parse`, `Document.parseFragment`), automatic `<style>` extraction, external `addStylesheet()`, and lazy `CascadeIndex` caching.
- **Selectors API:** `querySelector`, `querySelectorAll`, `matches`, `closest`, `getElementsByTagName`, `getElementsByClassName` (zero-allocation DOM traversal via `zhtml_get_dom_vtable()`).
- **CSSOM `getComputedStyle`:** Full ancestor-chain inheritance (`:root` custom properties `--*`, `color`, `font-size`), automatic inline `style="..."`, `calc()`, `@media`, and `@layer`.
- **Full DOM Mutation:** `createElement`, `createTextNode`, `cloneNode`, `appendChild`, `insertBefore`, `removeChild`, `setAttribute`, `removeAttribute`, `classList` (`add`/`remove`/`toggle`/`contains`), `setTextContent`, `setInnerHtml` (re-parsing fragments via HTML5).
- **WHATWG `EventTarget` (§2.9):** `addEventListener`, `removeEventListener`, `dispatchEvent` with strict **Capture → At-Target → Bubble** propagation, `stopPropagation()`, `stopImmediatePropagation()`, and `preventDefault()`.
- **C-ABI v1 & 14 Targets:** Unified `libzdom-v0.1.0.tar.gz` covering 9 static zero-libc targets (Linux musl, macOS, FreeBSD, Windows x64/ARM64) + 5 dynamic targets (Linux GNU `.so` + Windows `.dll`).

## Building & Testing

```bash
# Run all 5 test layers (links precompiled libzhtml.a + libzcss.a)
zig build test \
  -Dzhtml-lib-dir=/path/to/libzhtml/lib/x86_64-linux-musl \
  -Dzcss-lib-dir=/path/to/libzcss/lib/x86_64-linux-musl

# Build unified release archive (9 static + 5 dynamic targets)
bash scripts/build-release.sh
```

## License

MIT — see [LICENSE](LICENSE).
