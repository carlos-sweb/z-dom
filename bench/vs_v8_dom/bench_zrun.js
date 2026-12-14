function makeHtml(cards) {
  const parts = [
    '<!DOCTYPE html><html><head><style>:root{--accent:rgb(255,99,71);--base:100px;}.card.featured{color:var(--accent);width:calc(var(--base) + 24px);}</style></head><body><main id="app">'
  ];
  for (let i = 0; i < cards; i++) {
    const cls = i % 5 === 0 ? "card featured" : "card";
    parts.push('<section class="' + cls + '" data-idx="' + i + '"><h2 class="title">Item ' + i + '</h2><p class="desc">Desc ' + i + '</p><a href="/item/' + i + '" class="link">Open</a></section>');
  }
  parts.push("</main></body></html>");
  return parts.join("");
}

function median(arr) {
  const s = arr.slice().sort((a, b) => a - b);
  return s.length % 2 ? s[(s.length - 1) / 2] : 0.5 * (s[s.length / 2 - 1] + s[s.length / 2]);
}

const HTML = makeHtml(500);
const WARMUP = 2;
const ITERS = 8;

const times = [];
let check = { matches: 0, len: 0 };
for (let it = 0; it < WARMUP + ITERS; it++) {
  const t0 = Date.now();
  const doc = DOM.parse(HTML);
  const m1 = doc.querySelectorAll("section.card.featured").length;
  const m2 = doc.querySelectorAll("section.card > h2.title").length;
  const m3 = doc.querySelectorAll("a.link[href]").length;
  const app = doc.getElementById("app");
  for (let i = 0; i < 200; i++) {
    const li = doc.createElement("div");
    li.setAttribute("class", "row active");
    li.textContent = "Row " + i;
    app.appendChild(li);
  }
  const out = doc.toString();
  const dt = Date.now() - t0;
  check = { matches: m1 + m2 + m3, len: out.length };
  if (it >= WARMUP) times.push(dt);
}

console.log("z-run + z-dom (native Zig)   median: " + median(times).toFixed(2).padStart(7) + " ms | matches=" + check.matches + " len=" + check.len);
