import { assert, assertEquals, assertMatch } from "jsr:@std/assert@1";

const SRC_PATH = new URL("../adapters/web/ember_canvas2d_fallback.js", import.meta.url);
const SRC = await Deno.readTextFile(SRC_PATH);

function stripComments(code) {
  return code
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/(^|[^:])\/\/.*$/gm, "$1");
}

function makeFakeElement(tag) {
  const listeners = new Map();
  const children = [];
  const classSet = new Set();
  const attrs = new Map();
  let rawHtml = "";
  const node = {
    tagName: String(tag || "div").toUpperCase(),
    style: {},
    value: "",
    textContent: "",
    scrollTop: 0,
    scrollHeight: 0,
    children,
    classList: {
      add: (...cs) => cs.forEach((c) => classSet.add(c)),
      remove: (...cs) => cs.forEach((c) => classSet.delete(c)),
      toggle: (c, force) => {
        if (force === undefined) {
          if (classSet.has(c)) { classSet.delete(c); return false; }
          classSet.add(c); return true;
        }
        if (force) classSet.add(c); else classSet.delete(c);
        return !!force;
      },
      contains: (c) => classSet.has(c),
    },
    setAttribute(k, v) {
      attrs.set(k, String(v));
      if (k === "value") node.value = String(v);
      if (k === "type") node.type = String(v);
      if (k === "placeholder") node.placeholder = String(v);
    },
    getAttribute(k) { return attrs.get(k) ?? null; },
    append(...nodes) {
      for (const n of nodes) children.push(n);
    },
    prepend(...nodes) {
      for (let i = nodes.length - 1; i >= 0; i--) children.unshift(nodes[i]);
    },
    querySelector(sel) {
      const cls = sel.startsWith(".") ? sel.slice(1) : null;
      const walk = (cur) => {
        for (const ch of cur.children || []) {
          if (cls && ch.classList?.contains(cls)) return ch;
          const found = walk(ch);
          if (found) return found;
        }
        return null;
      };
      return walk(node);
    },
    addEventListener(type, fn) {
      if (!listeners.has(type)) listeners.set(type, []);
      listeners.get(type).push(fn);
    },
    removeEventListener(type, fn) {
      const arr = listeners.get(type);
      if (!arr) return;
      const idx = arr.indexOf(fn);
      if (idx >= 0) arr.splice(idx, 1);
    },
    dispatchEvent(ev) {
      const arr = listeners.get(ev.type) || [];
      for (const fn of arr) fn(ev);
    },
    click() {
      node.dispatchEvent({ type: "click", preventDefault() {}, stopPropagation() {} });
    },
    getBoundingClientRect() { return { left: 0, top: 0, width: 124, height: 124 }; },
    focus() {},
  };
  Object.defineProperty(node, "innerHTML", {
    get() { return rawHtml; },
    set(v) {
      rawHtml = String(v ?? "");
      if (rawHtml === "") children.length = 0;
    },
  });
  return node;
}

function collectNodes(root, out = []) {
  if (!root || typeof root !== "object") return out;
  out.push(root);
  if (Array.isArray(root.children)) {
    for (const ch of root.children) collectNodes(ch, out);
  }
  return out;
}

function createFakeCtx() {
  const ops = [];
  const noop = () => {};
  const grad = { addColorStop: noop };
  const target = {
    ops,
    fillStyle: "",
    strokeStyle: "",
    lineWidth: 1,
    globalAlpha: 1,
    font: "",
    textAlign: "",
    shadowColor: "",
    shadowBlur: 0,
    setTransform: noop,
    save: noop,
    restore: noop,
    translate: noop,
    scale: noop,
    fillRect(x, y, w, h) { ops.push({ op: "fillRect", x, y, w, h, fill: target.fillStyle }); },
    strokeRect: noop,
    beginPath: noop,
    closePath: noop,
    moveTo: noop,
    lineTo: noop,
    arc: noop,
    ellipse(x, y, rx, ry) { ops.push({ op: "ellipse", x, y, rx, ry, fill: target.fillStyle }); },
    fill: noop,
    stroke: noop,
    fillText: noop,
    createLinearGradient: () => grad,
    createRadialGradient: () => grad,
  };
  return target;
}

function hasSvgIcon(node, expectedName) {
  return collectNodes(node).some((n) =>
    n.tagName === "SVG" && (!expectedName || n.getAttribute("data-icon") === expectedName)
  );
}

function loadFallback({ search = "", fetchImpl, coreQueryImpl, clipboardText = "" } = {}) {
  const storageWrites = [];
  const fakeLocalStorage = {
    getItem: () => null,
    setItem: (k, v) => storageWrites.push([k, v]),
    removeItem: () => {},
  };
  const body = makeFakeElement("body");
  const head = makeFakeElement("head");
  const ctx = createFakeCtx();
  const canvas = makeFakeElement("canvas");
  canvas.getContext = () => ctx;
  const byId = new Map();
  const doc = {
    body,
    head,
    hidden: false,
    activeElement: null,
    createElement: (t) => makeFakeElement(t),
    createTextNode: (t) => ({ nodeType: 3, textContent: String(t) }),
    createElementNS: (_ns, t) => makeFakeElement(t),
    getElementById: (id) => {
      if (id === "canvas") return canvas;
      return byId.get(id) || null;
    },
    addEventListener: () => {},
  };
  const prevAppend = head.append.bind(head);
  head.append = (...nodes) => {
    for (const n of nodes) if (n?.getAttribute?.("id")) byId.set(n.getAttribute("id"), n);
    prevAppend(...nodes);
  };

  let rafCallback = null;
  const timers = [];
  const coreApi = {
    create: () => 1,
    destroy: () => {},
    command: () => 0,
    query: coreQueryImpl || ((kind, _idx, field) => {
      if (kind === 0) {
        if (field === 11) return 3200000;
        if (field === 12) return 720000;
        if (field === 3) return 160000;
        if (field === 4) return 560000;
        if (field === 6) return 3040000;
        if (field === 7) return 460000;
        if (field === 27) return 64000;
        if (field === 28) return 100000;
        if (field === 29) return 48000;
        if (field === 30) return 80000;
      }
      return 0;
    }),
  };

  const sandbox = {
    EmberCoreV2Web: coreApi,
    document: doc,
    window: {
      innerWidth: 960,
      innerHeight: 540,
      devicePixelRatio: 1,
      addEventListener: () => {},
    },
    navigator: {
      maxTouchPoints: 0,
      clipboard: {
        readText: async () => clipboardText,
        writeText: async () => {},
      },
    },
    location: { search, origin: "https://example.invalid", pathname: "/" },
    localStorage: fakeLocalStorage,
    fetch: fetchImpl || (() => Promise.resolve({ ok: true, status: 200, json: async () => ({ rooms: [] }) })),
    requestAnimationFrame: (cb) => { rafCallback = cb; return 1; },
    cancelAnimationFrame: () => {},
    setInterval: (fn, ms) => { const id = timers.length + 1; timers.push({ fn, ms, id }); return id; },
    clearInterval: () => {},
    setTimeout,
    clearTimeout,
    performance: { now: () => 1000 },
    URLSearchParams,
    TextEncoder,
    TextDecoder,
    Uint8Array,
    ArrayBuffer,
    Math,
    Map,
    Set,
    JSON,
    Object,
    Array,
    String,
    Number,
    Promise,
    Error,
    RegExp,
    btoa,
    atob,
    crypto: globalThis.crypto,
    matchMedia: () => ({ matches: false }),
  };

  const fn = new Function(
    "globalThis", "document", "window", "navigator", "localStorage",
    "fetch", "requestAnimationFrame", "cancelAnimationFrame",
    "setInterval", "clearInterval", "setTimeout", "clearTimeout",
    "performance", "URLSearchParams", "TextEncoder", "TextDecoder",
    "btoa", "atob", "crypto", "Event",
    SRC,
  );
  fn(
    sandbox, sandbox.document, sandbox.window, sandbox.navigator, sandbox.localStorage,
    sandbox.fetch, sandbox.requestAnimationFrame, sandbox.cancelAnimationFrame,
    sandbox.setInterval, sandbox.clearInterval, sandbox.setTimeout, sandbox.clearTimeout,
    sandbox.performance, sandbox.URLSearchParams, sandbox.TextEncoder, sandbox.TextDecoder,
    sandbox.btoa, sandbox.atob, sandbox.crypto,
    class FakeEvent { constructor(type) { this.type = type; } },
  );
  return {
    api: sandbox.EmberCanvas2DFallback,
    canvas,
    ctx,
    body,
    storageWrites,
    runFrame: (ms) => rafCallback && rafCallback(ms),
    timers,
  };
}

Deno.test("JS syntax valid and zero localStorage/sessionStorage usage", () => {
  new Function(SRC);
  const codeOnly = stripComments(SRC);
  assert(!/\blocalStorage\b/.test(codeOnly), "Must not reference localStorage");
  assert(!/\bsessionStorage\b/.test(codeOnly), "Must not reference sessionStorage");
});

Deno.test("Frozen public API exposes start, isActive, snapshot", () => {
  const { api } = loadFallback();
  assert(Object.isFrozen(api), "EmberCanvas2DFallback must be frozen");
  assertEquals(Object.keys(api).sort(), ["isActive", "snapshot", "start"]);
  assertEquals(typeof api.start, "function");
  assertEquals(typeof api.isActive, "function");
  assertEquals(typeof api.snapshot, "function");
  assertEquals(api.isActive(), false);
});

Deno.test("All 60 weapon tuples have valid 5-color hex palettes", () => {
  const m = SRC.match(/const WEAPONS = (\[[\s\S]*?\]);/);
  assert(m, "WEAPONS array must be present");
  const weapons = JSON.parse(m[1]);
  assertEquals(weapons.length, 60);
  const seen = new Set();
  for (const w of weapons) {
    assert(Array.isArray(w) && w.length === 4, "Each weapon must be a 4-tuple");
    assert(!seen.has(w[0]), `Duplicate weapon id ${w[0]}`);
    seen.add(w[0]);
    assert(typeof w[1] === "string" && w[1].length > 0);
    assert(typeof w[2] === "string" && w[2].length > 0);
    assert(Array.isArray(w[3]) && w[3].length === 5, `Weapon ${w[0]} must have 5 palette colors`);
    for (const c of w[3]) assertMatch(c, /^#[0-9a-fA-F]{6}$/);
  }
});

Deno.test("Portal renders anchored to floor bottom (portalY + portalH)", () => {
  const { api, ctx, runFrame } = loadFallback({
    coreQueryImpl: (kind, _idx, field) => {
      if (kind === 0) {
        if (field === 11) return 3200000;
        if (field === 12) return 720000;
        if (field === 3) return 160000;
        if (field === 4) return 560000;
        if (field === 6) return 3040000;
        if (field === 7) return 460000; // TOP of portal rect
        if (field === 8) return 1;      // portal open
        if (field === 27) return 64000; // portal width
        if (field === 28) return 100000;// portal height -> bottom = 560
        if (field === 29) return 48000;
        if (field === 30) return 80000;
      }
      return 0;
    },
  });
  api.start();
  runFrame(1016);
  // Plinth rect is drawn at (pBottom - 10) with height 10 -> bottom = 560
  const plinth = ctx.ops.find((o) =>
    o.op === "fillRect" &&
    Math.abs(o.y - 550) < 0.01 &&
    Math.abs(o.h - 10) < 0.01 &&
    o.x > 3000
  );
  assert(plinth, "Portal stone plinth must sit flush on floor y=560 (portalY 460 + portalH 100)");
  assertEquals(Math.round(plinth.y + plinth.h), 560);
});

Deno.test("2-Step Private Rooms: 401/403 stays on key gate, 200 transitions to icon-first Open Rooms, zero localStorage", async () => {
  let nextStatus = 401;
  const calls = [];
  const { api, body, storageWrites } = loadFallback({
    clipboardText: "ember-pasted-key-98765",
    fetchImpl: async (url, opts) => {
      if (String(url).endsWith("ember_2d_pack.bin")) {
        return { ok: false, status: 404 };
      }
      calls.push({ url, method: opts.method, headers: opts.headers, body: opts.body });
      if (nextStatus !== 200) {
        return { ok: false, status: nextStatus, json: async () => ({ error: "unauthorized" }) };
      }
      return {
        ok: true,
        status: 200,
        json: async () => ({ rooms: [{ id: "ABCD1234", players: 1, capacity: 4, mode: "direct", name: "Test Party" }] }),
      };
    },
  });
  api.start();
  assert(Object.isFrozen(api.snapshot()));

  // Title screen icon-first Settings button & Rooms button
  const allInitial = collectNodes(body);
  const settingsBtn = allInitial.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Settings");
  assert(settingsBtn && hasSvgIcon(settingsBtn, "gear"), "Title must have icon-only gear Settings button");
  const roomsBtn = allInitial.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Private Rooms");
  assert(roomsBtn && hasSvgIcon(roomsBtn, "rooms"), "Title screen must have Private Rooms button with icon");
  roomsBtn.click();

  // Step 1: Compact Key Gate with zero-popup 1-tap Paste icon button
  let nodes = collectNodes(body);
  const keyInput = nodes.find((n) => n.tagName === "INPUT" && n.getAttribute("type") === "password" && n.getAttribute("placeholder")?.includes("Enter playtest key"));
  assert(keyInput, "Step 1 must show inline masked password input");
  const pasteBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Paste playtest key");
  assert(pasteBtn && hasSvgIcon(pasteBtn, "paste"), "Step 1 must show 1-tap Paste icon button");
  pasteBtn.click();
  await new Promise((r) => setTimeout(r, 15));
  assertEquals(keyInput.value, "ember-pasted-key-98765", "1-tap Paste must populate inline input directly with zero popup");
  const contBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Continue");
  assert(contBtn && hasSvgIcon(contBtn, "key"), "Step 1 must show Continue button with key icon");
  const backBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Back");
  assert(backBtn && hasSvgIcon(backBtn, "back"), "Step 1 must show icon-only Back button");
  assert(!nodes.some((n) => n.textContent === "null"), "Step 1 must never render literal 'null' text");

  // 401 invalid key stays on Step 1 with clear error
  keyInput.value = "bad-key-12345";
  keyInput.dispatchEvent({ type: "input" });
  contBtn.click();
  await new Promise((r) => setTimeout(r, 15));
  nodes = collectNodes(body);
  assert(nodes.some((n) => n.textContent === "Playtest key invalid or expired"), "401 must show invalid/expired error");
  assert(nodes.some((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Continue"), "401 must stay on Step 1");

  // 200 valid key transitions to Step 2 (icon-first Open Rooms Directory)
  nextStatus = 200;
  const keyInput2 = nodes.find((n) => n.tagName === "INPUT" && n.getAttribute("type") === "password" && n.getAttribute("placeholder")?.includes("Enter playtest key"));
  keyInput2.value = "ember-valid-key-12345";
  keyInput2.dispatchEvent({ type: "input" });
  nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Continue").click();
  await new Promise((r) => setTimeout(r, 15));
  nodes = collectNodes(body);
  const swapBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Change Key");
  assert(swapBtn && hasSvgIcon(swapBtn, "key_swap"), "Step 2 must show icon-only Change Key button");
  const refreshBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Refresh");
  assert(refreshBtn && hasSvgIcon(refreshBtn, "refresh"), "Step 2 must show icon-only Refresh button");
  const joinBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Join ABCD1234");
  assert(joinBtn && hasSvgIcon(joinBtn, "enter"), "Step 2 must list open room with Join icon button");
  assert(nodes.some((n) => n.tagName === "BUTTON" && n.textContent === "2P"), "Step 2 must show 2P button");
  assert(nodes.some((n) => n.tagName === "BUTTON" && n.textContent === "3P"), "Step 2 must show 3P button");
  assert(nodes.some((n) => n.tagName === "BUTTON" && n.textContent === "4P"), "Step 2 must show 4P button");
  const tvBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Shared Screen");
  assert(tvBtn && hasSvgIcon(tvBtn, "tv"), "Step 2 must show TV Shared Screen icon toggle");
  const pasteIdBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Paste Room ID");
  assert(pasteIdBtn && hasSvgIcon(pasteIdBtn, "paste"), "Step 2 must show Paste Room ID icon button");
  const createBtn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === "Create Room");
  assert(createBtn && hasSvgIcon(createBtn, "plus"), "Step 2 must show icon-only + Create Room button");
  assertEquals(storageWrites.length, 0, "Playtest key must never be written to localStorage");
  assert(calls.length >= 2, "Continue must verify live via /v1/lobby");
});

Deno.test("Icon-only HUD & circular touch buttons use SVG icons with aria-label and zero text clutter", () => {
  const { api, body } = loadFallback({ search: "?touch=1" });
  api.start();
  const nodes = collectNodes(body);
  for (const [label, icon] of [["Chat", "chat"], ["Menu", "gear"], ["Arsenal", "arsenal"], ["Ping", "ping"], ["Fire", "fire"], ["Melee", "melee"], ["Jump", "jump"]]) {
    const btn = nodes.find((n) => n.tagName === "BUTTON" && n.getAttribute("aria-label") === label);
    assert(btn, `Expected icon-only button with aria-label="${label}"`);
    assert(hasSvgIcon(btn, icon), `Button "${label}" must render SVG icon "${icon}"`);
    assertEquals(btn.textContent, "", `Button "${label}" must be icon-only (no text)`);
  }
});

Deno.test("E2DP binary pack parser validates magic, manifest length, JSON, and entry bounds", () => {
  const m = SRC.match(/function parseE2DPPack\(buffer\)\s*\{[\s\S]*?\n  \}/);
  assert(m, "parseE2DPPack helper must exist");
  const parse = new Function("TextDecoder", "Uint8Array", "DataView", "ArrayBuffer", "JSON", "Object", `${m[0]}; return parseE2DPPack;`)(
    TextDecoder, Uint8Array, DataView, ArrayBuffer, JSON, Object,
  );
  const build = (magic, manifestStr, payloadBytes) => {
    const mBytes = new TextEncoder().encode(manifestStr);
    const out = new Uint8Array(8 + mBytes.length + payloadBytes.length);
    out.set(magic, 0);
    new DataView(out.buffer).setUint32(4, mBytes.length, true);
    out.set(mBytes, 8);
    out.set(payloadBytes, 8 + mBytes.length);
    return out.buffer;
  };
  const validPng = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 1, 2, 3]);
  const valid = build(
    new Uint8Array([0x45, 0x32, 0x44, 0x50]),
    JSON.stringify({ version: 1, entries: { "portraits/hero_0.png": { off: 0, len: validPng.length } }, meta: { heroes: {} } }),
    validPng,
  );
  const parsed = parse(valid);
  assert(parsed, "Valid E2DP pack must parse");
  assertEquals(parsed.payload.length, validPng.length);
  assertEquals(parsed.manifest.entries["portraits/hero_0.png"].len, validPng.length);
  assertEquals(parse(build(new Uint8Array([0, 0, 0, 0]), "{}", new Uint8Array(0))), null, "Bad magic rejected");
  assertEquals(parse(new ArrayBuffer(4)), null, "Truncated header rejected");
  const badBounds = build(
    new Uint8Array([0x45, 0x32, 0x44, 0x50]),
    JSON.stringify({ version: 1, entries: { "x.png": { off: 0, len: 99 } }, meta: {} }),
    validPng,
  );
  assertEquals(parse(badBounds), null, "Out-of-bounds entry rejected");
});

Deno.test("WebRTC signaling contract: negotiated DataChannels, ConnectionCodes envelope, /v1/ice headers", () => {
  assert(SRC.includes("id: 1, negotiated: true, ordered: true"), "Chat channel must be id:1 negotiated ordered");
  assert(SRC.includes("id: 2, negotiated: true, ordered: true, maxRetransmits: 0"), "Ordered channel must be id:2 negotiated ordered unreliable");
  assert(SRC.includes("id: 3, negotiated: true, ordered: false, maxRetransmits: 0"), "Gameplay channel must be id:3 negotiated unordered");
  assert(SRC.includes("game: 'ember-coop'"), "Envelope must include game: ember-coop");
  assert(SRC.includes("version: 2"), "Envelope must include version: 2");
  assert(SRC.includes("protocol: 3"), "Envelope must include protocol: 3");
  assert(SRC.includes("iceTransportPolicy: policy"), "Must set iceTransportPolicy");
  assert(SRC.includes("epoch === 1) ? 'relay' : 'all'"), "Must enforce relay policy on epoch 1");
  const offerGather = SRC.indexOf("const gatherPromise = gatherIceEnvelope(pc, 'offer', session);");
  const offerSetLocal = SRC.indexOf("await pc.setLocalDescription(offer);");
  assert(offerGather > 0 && offerSetLocal > offerGather, "Host must attach gatherIceEnvelope before setLocalDescription");
  const ansGather = SRC.indexOf("const gatherPromise = gatherIceEnvelope(pc, 'answer', env.session);");
  const ansSetLocal = SRC.indexOf("await pc.setLocalDescription(answer);");
  assert(ansGather > 0 && ansSetLocal > ansGather, "Guest must attach gatherIceEnvelope before setLocalDescription");
  assert(SRC.includes("targetSlot: p.slot, epoch: p.epoch ?? roomEpoch, ready: true"), "Host must report targetSlot ready:true on sync");
});
