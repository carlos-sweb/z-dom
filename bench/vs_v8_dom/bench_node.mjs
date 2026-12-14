import { performance } from "node:perf_hooks";

function makeHtml(cards) {
  let parts = [
    '<!DOCTYPE html><html><head><style>:root{--accent:rgb(255,99,71);--base:100px;}.card.featured{color:var(--accent);width:calc(var(--base) + 24px);}</style></head><body><main id="app">'
  ];
  for (let i = 0; i < cards; i++) {
    const cls = i % 5 === 0 ? "card featured" : "card";
    parts.push(`<section class="${cls}" data-idx="${i}"><h2 class="title">Item ${i}</h2><p class="desc">Desc ${i}</p><a href="/item/${i}" class="link">Open</a></section>`);
  }
  parts.push("</main></body></html>");
  return parts.join("");
}

function median(arr) {
  const s = [...arr].sort((a, b) => a - b);
  return s.length % 2 ? s[(s.length - 1) / 2] : 0.5 * (s[s.length / 2 - 1] + s[s.length / 2]);
}

const HTML = makeHtml(500);
const WARMUP = 2;
const ITERS = 8;

async function benchEngine(name, runOnce) {
  const times = [];
  let check = null;
  for (let i = 0; i < WARMUP + ITERS; i++) {
    const t0 = performance.now();
    check = runOnce();
    const dt = performance.now() - t0;
    if (i >= WARMUP) times.push(dt);
  }
  console.log(`${name.padEnd(28)} median: ${median(times).toFixed(2).padStart(7)} ms | matches=${check.matches} len=${check.len}`);
}

const { Window } = await import("./.cache/node_modules/happy-dom/lib/index.js");
await benchEngine("Node.js (V8) + happy-dom", () => {
  const win = new Window();
  win.document.write(HTML);
  const doc = win.document;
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
  const out = doc.documentElement.outerHTML;
  win.close();
  return { matches: m1 + m2 + m3, len: out.length };
});

const { JSDOM } = await import("./.cache/node_modules/jsdom/lib/api.js");
await benchEngine("Node.js (V8) + jsdom", () => {
  const dom = new JSDOM(HTML);
  const doc = dom.window.document;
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
  const out = doc.documentElement.outerHTML;
  dom.window.close();
  return { matches: m1 + m2 + m3, len: out.length };
});
