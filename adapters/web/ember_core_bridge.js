// Dependency-free, classic-script boot for the Godot Web reference adapter.
// Core readiness is awaited before starting Godot; failures reach its loading notice.
(() => {
  // Bounded ICE metadata for successful and failed attempts. No addresses/SDP/URLs.
  let diagnosticPeer = null, diagnosticEvents = [], previousTraffic = null, previousTransport = null;
  let nextSample = 0, completedSample = 0;
  const bounded = n => Number.isFinite(n) ? Math.min(2147483647, Math.max(0, Math.round(n))) : 0;
  const candidateType = value => ['host','srflx','prflx','relay'].includes(value) ? value : 'unknown';
  const protocol = value => ['udp','tcp'].includes(value) ? value : 'unknown';
  const enqueue = (peer, event) => {
    if (peer !== diagnosticPeer) return;
    diagnosticEvents.push(event);
    if (diagnosticEvents.length > 64) diagnosticEvents.shift();
  };
  const stateEvent = peer => ({event:'ice_state',
    gathering:['new','gathering','complete'].includes(peer.iceGatheringState)?peer.iceGatheringState:'unknown',
    ice:['new','checking','connected','completed','disconnected','failed','closed'].includes(peer.iceConnectionState)?peer.iceConnectionState:'unknown'});
  const BrowserRTC = globalThis.RTCPeerConnection;
  if (BrowserRTC) globalThis.RTCPeerConnection = class extends BrowserRTC {
    constructor(...args) {
      super(...args);
      diagnosticPeer = this;
      diagnosticEvents = [];
      previousTraffic = null;
      previousTransport = null;
      enqueue(this,stateEvent(this));
      const candidates={host:0,srflx:0,prflx:0,relay:0};
      this.addEventListener('icecandidate',event=>{
        if(this!==diagnosticPeer)return;
        const type=candidateType(event.candidate?.type);
        if(type!=='unknown')candidates[type]=bounded(candidates[type]+1);
        enqueue(this,{event:'ice_candidates',...candidates});
      });
      for (const name of ['icegatheringstatechange','iceconnectionstatechange'])
        this.addEventListener(name,()=>enqueue(this,stateEvent(this)));
      this.addEventListener('icecandidateerror',event=>{
        // Keep only the scheme; URL, errorText, address and port may contain private data.
        const scheme = /^(stun|turn|turns):/.exec(typeof event.url==='string'?event.url:'')?.[1] || 'unknown';
        enqueue(this,{event:'ice_error',server:scheme,code:Math.min(65535,bounded(event.errorCode))});
      });
    }
  };
  globalThis.EmberConnectionDiagnostics = Object.freeze({
    context: () => {
      const b=globalThis.EmberBuildInfo||{},host=globalThis.location?.hostname||'';
      return JSON.stringify({commit:typeof b.commit==='string' && /^[a-f0-9]{40}$/.test(b.commit)?b.commit:'unknown',
        payload:typeof b.payload==='string' && /^[a-f0-9]{64}$/.test(b.payload)?b.payload:'unknown',dirty:b.dirty===true,
        built:typeof b.built==='string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(b.built)?b.built:'unknown',
        site:['ember-bridge-playtest.web.app','ember-bridge-playtest.firebaseapp.com'].includes(host)?'firebase':host==='rareskey.github.io'?'pages':['localhost','127.0.0.1'].includes(host)?'local':'other',
        test:['runpod','browser'].includes(globalThis.EmberDiagnosticTest)?globalThis.EmberDiagnosticTest:'none'});
    },
    reset: () => { diagnosticPeer = null; diagnosticEvents = []; previousTraffic = null; previousTransport = null; },
    drain: () => { const events=diagnosticEvents;diagnosticEvents=[];return JSON.stringify(events); },
    sample: async finish => {
      const peer=diagnosticPeer, sequence=++nextSample;
      let result=null;
      if (!peer) { finish("null"); return; }
      try {
        const stats=await peer.getStats();
        if (peer!==diagnosticPeer || sequence<completedSample) return;
        completedSample=sequence;
        const summary={event:'ice_stats',host:0,srflx:0,prflx:0,relay:0,pairs:0,failed:0,checking:0,succeeded:0,requests:0,responses:0};
        for (const stat of stats.values()) {
          if (stat.type==='local-candidate' && candidateType(stat.candidateType)!=='unknown') summary[stat.candidateType]++;
          if (stat.type==='candidate-pair') {
            summary.pairs++;
            if (stat.state==='failed') summary.failed++;
            if (['waiting','in-progress','frozen'].includes(stat.state)) summary.checking++;
            if (stat.state==='succeeded') summary.succeeded++;
            summary.requests=bounded(summary.requests+bounded(stat.requestsSent));
            summary.responses=bounded(summary.responses+bounded(stat.responsesReceived));
          }
        }
        enqueue(peer,summary);
        const transport=[...stats.values()].find(x=>x.type==='transport'&&x.selectedCandidatePairId);
        const pair=stats.get(transport?.selectedCandidatePairId);
        if (!pair) return;
        const local=stats.get(pair.localCandidateId),remote=stats.get(pair.remoteCandidateId);
        result={local:candidateType(local?.candidateType),remote:candidateType(remote?.candidateType),protocol:protocol(local?.protocol),
          relayProtocol:['udp','tcp','tls'].includes(local?.relayProtocol)?local.relayProtocol:'unknown',
          relayPort:local?.candidateType==='relay' && /^turns:turn\.cloudflare\.com:443(?:\?transport=tcp)?$/.test(local?.url||'')?443:0,
          rtt:Number.isFinite(pair.currentRoundTripTime)?bounded(pair.currentRoundTripTime*1000):-1};
        for (const [stat,previous,prefix] of [[pair,previousTraffic,''],[transport,previousTransport,'transport']]) {
          if (!stat) continue;
          const current={id:stat.id,time:stat.timestamp};
          for (const field of ['bytesSent','bytesReceived','packetsSent','packetsReceived']) {
            const key=prefix?prefix+field[0].toUpperCase()+field.slice(1):field;
            current[field]=stat[field];
            result[key]=Number.isFinite(stat[field])?bounded(stat[field]):-1;
            const elapsed=previous && (current.time-previous.time)/1000;
            result[key+'PerSecond']=previous?.id===current.id && elapsed>0 &&
              Number.isFinite(stat[field]) && Number.isFinite(previous[field]) && stat[field]>=previous[field]
              ?bounded((stat[field]-previous[field])/elapsed):-1;
          }
          // Keep pair and transport baselines distinct, including route changes.
          if (!previous || previous.id!==current.id || current.time>previous.time) {
            if(prefix)previousTransport=current;else previousTraffic=current;
          }
        }
      } catch {
        if(sequence>=completedSample) {
          completedSample=sequence;
          enqueue(peer,{event:'ice_stats_unavailable'});
        }
      } finally {
        finish(JSON.stringify(result));
      }
    },
  });
  const wasmURL = new URL('ember_core.wasm', document.currentScript.src);
  globalThis.EmberCoreWebReady = (async () => {
    const response = await fetch(wasmURL);
    if (!response.ok) throw new Error(`Portable core download failed: ${response.status}`);
    const {module, instance} = await WebAssembly.instantiate(await response.arrayBuffer(), {});
    if (WebAssembly.Module.imports(module).length !== 0) throw new Error('Unexpected portable core imports');
    const api = instance.exports;
    if (api.ec_v1_abi_version() !== 0x10000) throw new Error('Portable core ABI mismatch');
    const handles = new Set();
    let calls = 0;
    globalThis.EmberCoreWeb = Object.freeze({
      create: () => { const h = api.ec_v1_create(0x10000, 1, 1); if (h) handles.add(h); return h; },
      command: (handle, operation, a=0, b=0) => {
        if (!handles.has(handle)) return -1;
        if (![operation,a,b].every(n => Number.isInteger(n) && n >= -2147483648 && n <= 2147483647)) return -2;
        calls++;
        return api.ec_v1_command(handle, operation, a, b);
      },
      destroy: (handle) => {
        if (!handles.has(handle)) return;
        api.ec_v1_destroy(handle);
        handles.delete(handle);
      },
      diagnostics: () => ({calls, live: handles.size, views: [...handles].map(h => ({tick: api.ec_v1_command(h,10,0,0), x: api.ec_v1_command(h,10,3,1), guestX: api.ec_v1_command(h,10,3,2), actors: api.ec_v1_command(h,10,2,1) + api.ec_v1_command(h,10,2,2), hp: api.ec_v1_command(h,10,1,0)}))}),
    });
    return globalThis.EmberCoreWeb;
  })();
})();

// Optional 4-player ec_v2 Wasm loader (ABI 0x20000, zero imports).
// Gracefully resolves to null when ember_core_v2.wasm is absent so v1 still boots.
(() => {
  const scriptSrc = globalThis.document?.currentScript?.src;
  const wasmV2URL = scriptSrc ? new URL('ember_core_v2.wasm', scriptSrc) : null;
  globalThis.EmberCoreV2WebReady = (async () => {
    if (!wasmV2URL) return null;
    try {
      const response = await fetch(wasmV2URL);
      if (!response.ok) return null;
      const {module, instance} = await WebAssembly.instantiate(await response.arrayBuffer(), {});
      if (WebAssembly.Module.imports(module).length !== 0) {
        console.warn('ember_core_v2.wasm rejected: unexpected imports');
        return null;
      }
      const api = instance.exports;
      if (typeof api.ec_v2_abi_version !== 'function' || api.ec_v2_abi_version() !== 0x20000) {
        console.warn('ember_core_v2.wasm rejected: ABI mismatch');
        return null;
      }
      const handles = new Set();
      let calls = 0;
      const isI32 = n => Number.isInteger(n) && n >= -2147483648 && n <= 2147483647;
      globalThis.EmberCoreV2Web = Object.freeze({
        create: (role = 1, localSlot = 1) => {
          const h = api.ec_v2_create(0x20000, role | 0, localSlot | 0);
          if (h) handles.add(h);
          return h;
        },
        destroy: handle => {
          if (!handles.has(handle)) return;
          api.ec_v2_destroy(handle);
          handles.delete(handle);
        },
        command: (handle, op, a = 0, b = 0) => {
          if (!handles.has(handle) || ![op, a, b].every(isI32)) return -1;
          calls++;
          return api.ec_v2_command(handle, op, a, b);
        },
        query: (handle, kind, index = 0, field = 0) => {
          if (!handles.has(handle) || ![kind, index, field].every(isI32)) return -1;
          calls++;
          return api.ec_v2_query(handle, kind, index, field);
        },
        diagnostics: () => ({calls, live: handles.size, abi: 0x20000}),
      });
      return globalThis.EmberCoreV2Web;
    } catch (err) {
      console.warn('ember_core_v2.wasm unavailable, continuing with v1:', err);
      return null;
    }
  })();
})();

// Clipboard needs a trusted DOM click on some browsers; keep it in this adapter.
globalThis.EmberClipboard = (() => {
  let cancel = null;
  return Object.freeze({
    cancel: () => { if (cancel) cancel(); },
    paste: (titleText, finish, initial = "", limit = 65536, secret = false) => {
      if (cancel) return;
      const previous = document.activeElement;
      const overlay = document.createElement('div');
      overlay.setAttribute('role', 'dialog');
      overlay.setAttribute('aria-modal', 'true');
      overlay.setAttribute('aria-label', titleText);
      overlay.style.cssText = 'position:fixed;inset:0;z-index:10000;background:rgba(8,14,22,.65);color:#fff;display:grid;place-items:center;font:16px sans-serif;';
      const panel = document.createElement('div');
      panel.style.cssText = 'box-sizing:border-box;width:min(560px,calc(100vw - 32px));max-height:calc(100dvh - 32px);overflow:auto;padding:24px;background:#17212d;border:1px solid #43545d;border-radius:8px;';
      const title = document.createElement('h2');
      title.textContent = titleText;
      const hint = document.createElement('p');
      hint.textContent = limit <= 128 ? 'Type or paste below, then press Enter or Continue.' : 'Paste your partner’s entire code below, then Continue.';
      const field = document.createElement(limit <= 128 ? 'input' : 'textarea');
      if (field.tagName === 'INPUT') field.type = secret ? 'password' : 'text';
      field.autocomplete = 'off';
      field.setAttribute('autocapitalize', 'off');
      field.setAttribute('aria-label', titleText);
      field.dataset.emberPaste = '';
      field.maxLength = limit;
      field.value = initial.slice(0, limit);
      field.spellcheck = false;
      field.style.cssText = 'box-sizing:border-box;width:100%;min-height:44px;font:16px monospace;';
      if (field.tagName === 'TEXTAREA') field.style.height = '140px';
      const accept = document.createElement('button');
      accept.textContent = 'Continue';
      accept.dataset.emberAccept = '';
      accept.disabled = !field.value.trim();
      const close = document.createElement('button');
      close.textContent = 'Cancel';
      for (const button of [accept, close]) button.style.cssText = 'min-height:44px;padding:8px 20px;margin:12px 12px 0 0;';
      field.oninput = () => { accept.disabled = !field.value.trim(); };
      const done = value => {
        field.value = '';
        overlay.remove();
        cancel = null;
        previous?.focus();
        finish(value);
      };
      cancel = () => done('');
      accept.onclick = () => done(field.value.trim());
      close.onclick = cancel;
      overlay.onkeydown = event => {
        event.stopPropagation();
        if (event.key === 'Enter' && event.target === field && !event.isComposing && field.tagName === 'INPUT' && !accept.disabled) { event.preventDefault(); done(field.value.trim()); }
        if (event.key === 'Escape') { event.preventDefault(); done(''); }
        if (event.key === 'Tab') {
          event.preventDefault();
          const focus = [field, accept, close].filter(x => !x.disabled);
          const next = (focus.indexOf(document.activeElement) + (event.shiftKey ? focus.length - 1 : 1)) % focus.length;
          focus[next].focus();
        }
      };
      panel.append(title, hint, field, accept, close);
      overlay.append(panel);
      document.body.append(overlay);
      field.focus();
      field.select();
    },
    copy: (text, finish) => {
      if (typeof text !== 'string' || !text || text.length > 65536 || cancel) { finish(false); return; }
      let settled = false, overlay = null, timer = null, codeField = null;
      const previous = document.activeElement;
      const done = success => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (codeField) codeField.value = '';
        overlay?.remove();
        overlay = null;
        text = '';
        cancel = null;
        previous?.focus();
        finish(success);
      };
      cancel = () => done(false);
      const fallback = () => {
        if (settled || overlay) return;
        clearTimeout(timer);
        overlay = document.createElement('div');
        overlay.setAttribute('role', 'dialog');
        overlay.setAttribute('aria-modal', 'true');
        overlay.setAttribute('aria-label', 'Copy connection code');
        overlay.style.cssText = 'position:fixed;inset:0;z-index:10000;background:rgba(8,14,22,.65);color:#fff;display:grid;place-items:center;font:16px sans-serif;';
        const panel = document.createElement('div');
        panel.style.cssText = 'box-sizing:border-box;width:min(560px,calc(100vw - 32px));max-height:calc(100dvh - 32px);overflow:auto;padding:24px;background:#17212d;border:1px solid #43545d;border-radius:8px;';
        const title = document.createElement('h2');
        title.textContent = 'Copy connection code';
        const hint = document.createElement('p');
        hint.textContent = 'Your browser needs a direct click to copy. Share the code privately with your partner.';
        const copy = document.createElement('button');
        copy.textContent = 'Copy code';
        copy.dataset.emberCopy = '';
        copy.style.cssText = 'min-height:44px;padding:8px 20px;margin-right:12px;';
        const close = document.createElement('button');
        close.textContent = 'Cancel';
        close.dataset.emberCancel = '';
        close.style.cssText = 'min-height:44px;padding:8px 20px;';
        const field = document.createElement('textarea');
        codeField = field;
        field.value = text;
        field.setAttribute('readonly', '');
        field.setAttribute('aria-label', 'Your connection code');
        field.style.cssText = 'box-sizing:border-box;width:100%;height:100px;margin-bottom:16px;';
        copy.onclick = () => {
          let copied = false;
          try { field.select(); copied = document.execCommand('copy'); }
          catch { copied = false; }
          if (copied) { field.value = ''; done(true); }
          else { hint.textContent = 'Select the code above and use Ctrl+C or your browser’s Copy command.'; field.focus(); field.select(); }
        };
        close.onclick = () => done(false);
        overlay.onkeydown = event => {
          event.stopPropagation();
          if (event.key === 'Escape') { event.preventDefault(); done(false); }
          if (event.key === 'Tab') {
            event.preventDefault();
            const focus = [field, copy, close];
            focus[(focus.indexOf(document.activeElement) + (event.shiftKey ? 2 : 1)) % 3].focus();
          }
        };
        panel.append(title, hint, field, copy, close);
        overlay.append(panel);
        document.body.append(overlay);
        copy.focus();
      };
      timer = setTimeout(fallback, 5000);
      try { Promise.resolve(navigator.clipboard.writeText(text)).then(() => { if (!overlay) done(true); }, fallback); }
      catch { fallback(); }
    },
  });
})();

// Mobile capability, URL query (?room=&controller=&touch=), safe-area CSS insets,
// visualViewport sizing, AudioContext unlock, and optional vibration feedback.
(() => {
  const safeRoom = raw => typeof raw === 'string' && /^[A-Fa-f0-9]{8}$/.test(raw) ? raw.toUpperCase() : '';
  const readSafeArea = () => {
    const out = {top: 0, right: 0, bottom: 0, left: 0};
    try {
      const style = globalThis.getComputedStyle?.(document.documentElement);
      if (!style) return out;
      for (const [k, cssVar] of [['top','--sat'],['right','--sar'],['bottom','--sab'],['left','--sal']]) {
        const val = parseFloat(style.getPropertyValue(cssVar));
        out[k] = Number.isFinite(val) && val > 0 ? Math.round(val) : 0;
      }
    } catch { /* Non-DOM environments return zero insets. */ }
    return out;
  };
  let audioUnlocked = false;
  const resumeAudio = () => {
    if (audioUnlocked) return true;
    try {
      const Ctx = globalThis.AudioContext || globalThis.webkitAudioContext;
      if (Ctx) {
        const ctx = new Ctx();
        if (ctx.state === 'suspended' && typeof ctx.resume === 'function') ctx.resume().catch(() => {});
      }
      audioUnlocked = true;
    } catch { /* Ignore audio unlock errors on restricted browsers. */ }
    return audioUnlocked;
  };
  if (typeof globalThis.addEventListener === 'function') {
    const once = () => { resumeAudio(); globalThis.removeEventListener('pointerdown', once); globalThis.removeEventListener('touchstart', once); };
    globalThis.addEventListener('pointerdown', once, {passive: true});
    globalThis.addEventListener('touchstart', once, {passive: true});
  }
  globalThis.EmberMobile = Object.freeze({
    query: () => {
      const params = new URLSearchParams(globalThis.location?.search || '');
      const coarse = !!globalThis.matchMedia?.('(pointer: coarse)').matches;
      const maxTouch = Number(globalThis.navigator?.maxTouchPoints || 0);
      const touchCap = coarse || maxTouch > 0 || (typeof globalThis.ontouchstart !== 'undefined');
      const vv = globalThis.visualViewport;
      const width = Math.round(vv?.width || globalThis.innerWidth || 0);
      const height = Math.round(vv?.height || globalThis.innerHeight || 0);
      const scale = Number.isFinite(vv?.scale) ? vv.scale : 1;
      const touchParam = ['1','0','on','off','auto'].includes((params.get('touch') || '').toLowerCase())
        ? params.get('touch').toLowerCase() : '';
      return JSON.stringify({
        room: safeRoom(params.get('room') || ''),
        controller: params.get('controller') === '1' || params.get('controller') === 'true',
        touchParam,
        touch: touchCap,
        coarsePointer: coarse,
        maxTouchPoints: maxTouch,
        safeArea: readSafeArea(),
        viewport: {width, height, scale},
        isMobile: coarse || (Math.min(width, height) > 0 && Math.min(width, height) <= 600),
      });
    },
    vibrate: ms => {
      const dur = Number.isFinite(ms) ? Math.min(200, Math.max(0, Math.round(ms))) : 0;
      if (dur <= 0 || typeof globalThis.navigator?.vibrate !== 'function') return false;
      try { return !!globalThis.navigator.vibrate(dur); } catch { return false; }
    },
    resumeAudio,
  });
})();

// Read-only client-side observations for the player controller and finite checks.
// Supports 2-4 players. No chat transmission, DOM markup, persistent storage or diagnostic upload here.
(() => {
  let state = Object.freeze({localSlot: 1, names: Object.freeze([]), messages: Object.freeze([]), composing: false, available: false});
  globalThis.EmberSocialObserver = Object.freeze({
    publish(json) {
      if (typeof json !== 'string' || json.length > 150000) return;
      try {
        const value = JSON.parse(json);
        if (![1, 2, 3, 4].includes(value.localSlot) || !Array.isArray(value.names) || value.names.length < 2 || value.names.length > 4 ||
            value.names.some(name => typeof name !== 'string' || name.length > 96) ||
            !Array.isArray(value.messages) || value.messages.length > 100 || typeof value.composing !== 'boolean' || typeof value.available !== 'boolean') return;
        for (const message of value.messages) {
          if (![1, 2, 3, 4].includes(message.slot) || !Number.isSafeInteger(message.id) || message.id < 1 ||
              typeof message.name !== 'string' || message.name.length > 96 || typeof message.text !== 'string' || message.text.length > 800) return;
          Object.freeze(message);
        }
        state = Object.freeze({...value, names: Object.freeze(value.names), messages: Object.freeze(value.messages)});
      } catch { /* Incomplete observations never replace the last valid state. */ }
    },
    snapshot: () => state,
  });
})();

// Inline browser input keeps IME/paste native while Godot draws the RPG history.
(() => {
  let field = null, previous = null, bounds = null;
  const place = () => {
    if (!field || !bounds) return;
    const canvas = document.querySelector('canvas');
    if (!canvas) return;
    const rect = canvas.getBoundingClientRect();
    const [x, y, w, h, vw, vh] = bounds;
    Object.assign(field.style, {left: `${rect.left+x*rect.width/vw}px`, top: `${rect.top+y*rect.height/vh}px`,
      width: `${w*rect.width/vw}px`, height: `${h*rect.height/vh}px`, fontSize: `${14*rect.height/vh}px`, visibility: 'visible'});
    if (!field.dataset.placed) { field.dataset.placed = 'true'; field.focus(); }
  };
  globalThis.EmberChatComposer = Object.freeze({
    open(finish, limit) {
      if (field || typeof finish !== 'function' || limit !== 200) return;
      previous = document.activeElement;
      field = document.createElement('input');
      field.type = 'text'; field.maxLength = limit; field.autocomplete = 'off';
      field.setAttribute('aria-label', 'Chat message'); field.dataset.emberChat = '';
      field.placeholder = 'Message…';
      field.style.cssText = 'position:fixed;z-index:9000;visibility:hidden;box-sizing:border-box;color:#e6e6e6;background:#191b20;border:1px solid #777;border-radius:2px;padding:3px 6px;font-family:sans-serif;';
      field.onkeydown = event => {
        event.stopPropagation();
        if (event.isComposing) return;
        if (event.key === 'Enter') { event.preventDefault(); finish('send', field.value); }
        if (event.key === 'Escape') { event.preventDefault(); finish('cancel', ''); }
      };
      document.body.append(field); place();
    },
    place(x, y, w, h, vw, vh) {
      if (![x,y,w,h,vw,vh].every(Number.isFinite) || w<=0 || h<=0 || vw<=0 || vh<=0) return;
      bounds = [x,y,w,h,vw,vh]; place();
    },
    focus() { field?.focus(); },
    close() {
      if (field) { field.value = ''; field.remove(); field = null; }
      bounds = null; previous?.focus(); previous = null;
    },
  });
  globalThis.addEventListener?.('resize', place);
})();

// Zero-popup inline native DOM <input> overlay mapped 1:1 onto Godot LineEdit rects.
// Ctrl+V / Cmd+V / right-click Paste / middle-click Paste / mobile long-press Paste
// all work natively inline with zero modal dialog, zero backdrop, and strict cleanup.
(() => {
  const inputs = new Map(); // id -> {el, prev, bounds, secret}
  let pasteFallback = null;
  const applyRect = (entry) => {
    if (!entry || !entry.el || !entry.bounds) return;
    const canvas = document.querySelector('canvas');
    if (!canvas) return;
    const r = canvas.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) return;
    const [x, y, w, h, vw, vh] = entry.bounds;
    if (![x, y, w, h, vw, vh].every(Number.isFinite) || w <= 0 || h <= 0 || vw <= 0 || vh <= 0) return;
    const left = r.left + (x * r.width) / vw;
    const top = r.top + (y * r.height) / vh;
    const width = Math.max(44, (w * r.width) / vw);
    const height = Math.max(36, (h * r.height) / vh);
    Object.assign(entry.el.style, {
      left: `${left}px`,
      top: `${top}px`,
      width: `${width}px`,
      height: `${height}px`,
      visibility: 'visible',
    });
  };
  const unmountOne = (id) => {
    const key = String(id);
    const entry = inputs.get(key);
    if (!entry) return;
    inputs.delete(key);
    try { entry.el.value = ''; } catch { /* ignore */ }
    entry.el.remove();
    if (inputs.size === 0) {
      try { entry.prev?.focus?.(); } catch { /* ignore */ }
    }
  };
  const unmountAll = () => {
    for (const id of Array.from(inputs.keys())) unmountOne(id);
  };
  if (typeof globalThis.addEventListener === 'function') {
    globalThis.addEventListener('resize', () => {
      for (const entry of inputs.values()) applyRect(entry);
    });
  }
  if (typeof document !== 'undefined' && typeof document.addEventListener === 'function') {
    document.addEventListener('paste', (ev) => {
      if (typeof pasteFallback !== 'function') return;
      const ae = document.activeElement;
      if (ae && (ae.tagName === 'INPUT' || ae.tagName === 'TEXTAREA' || ae.isContentEditable)) return;
      const txt = ev.clipboardData?.getData?.('text') || '';
      if (txt) {
        ev.preventDefault();
        pasteFallback(txt);
      }
    });
  }
  globalThis.EmberNativeInput = Object.freeze({
    mount(id, x, y, w, h, vw, vh, value, placeholder, maxLength, secret, onInput, onSubmit, onBlur) {
      if (typeof document === 'undefined') return false;
      if (![x, y, w, h, vw, vh].every(Number.isFinite) || w <= 0 || h <= 0 || vw <= 0 || vh <= 0) return false;
      const key = String(id);
      const lim = Number.isInteger(maxLength) && maxLength > 0 ? Math.min(2048, maxLength) : 128;
      const existing = inputs.get(key);
      if (existing) {
        existing.bounds = [x, y, w, h, vw, vh];
        applyRect(existing);
        if (typeof value === 'string' && existing.el.value !== value) existing.el.value = value.slice(0, lim);
        existing.el.focus({ preventScroll: true });
        return true;
      }
      unmountAll();
      const prev = document.activeElement;
      const el = document.createElement('input');
      el.type = secret ? 'password' : 'text';
      el.value = typeof value === 'string' ? value.slice(0, lim) : '';
      el.placeholder = typeof placeholder === 'string' ? placeholder : '';
      el.maxLength = lim;
      el.autocomplete = 'off';
      el.spellcheck = false;
      el.setAttribute('autocapitalize', 'off');
      el.setAttribute('autocorrect', 'off');
      el.setAttribute('aria-label', el.placeholder || 'Text input');
      el.dataset.emberNativeInput = key;
      // font-size: 16px prevents iOS Safari auto-zoom on focus.
      el.style.cssText = 'position:fixed;z-index:9500;visibility:hidden;box-sizing:border-box;' +
        'margin:0;padding:0 12px;font:500 16px/1.2 system-ui,-apple-system,sans-serif;' +
        'color:#f3ead7;background:linear-gradient(180deg,#120e0c,#1b1512);' +
        'border:2px solid #e6b85c;border-radius:8px;outline:none;' +
        'box-shadow:0 0 0 1px rgba(230,184,92,0.22),inset 0 2px 6px rgba(0,0,0,0.65);';
      const entry = { el, prev, bounds: [x, y, w, h, vw, vh], secret: !!secret };
      inputs.set(key, entry);
      el.addEventListener('input', () => {
        if (typeof onInput === 'function') onInput(el.value);
      });
      el.addEventListener('keydown', (ev) => {
        ev.stopPropagation();
        if (ev.isComposing) return;
        if (ev.key === 'Enter') {
          ev.preventDefault();
          const val = el.value;
          unmountOne(key);
          if (typeof onSubmit === 'function') onSubmit(val);
        } else if (ev.key === 'Escape') {
          ev.preventDefault();
          const val = el.value;
          unmountOne(key);
          if (typeof onBlur === 'function') onBlur(val);
        }
      });
      el.addEventListener('blur', () => {
        if (!inputs.has(key)) return;
        const val = el.value;
        // Defer briefly so clicking Go/Paste reads the latest value before unmount.
        setTimeout(() => {
          if (inputs.has(key) && document.activeElement !== el) {
            unmountOne(key);
            if (typeof onBlur === 'function') onBlur(val);
          }
        }, 120);
      });
      document.body.append(el);
      applyRect(entry);
      el.focus({ preventScroll: true });
      try {
        const len = el.value.length;
        el.setSelectionRange(len, len);
      } catch { /* ignore */ }
      return true;
    },
    sync(id, x, y, w, h, vw, vh) {
      const entry = inputs.get(String(id));
      if (!entry) return false;
      if (![x, y, w, h, vw, vh].every(Number.isFinite) || w <= 0 || h <= 0 || vw <= 0 || vh <= 0) return false;
      entry.bounds = [x, y, w, h, vw, vh];
      applyRect(entry);
      return true;
    },
    setValue(id, value) {
      const entry = inputs.get(String(id));
      if (!entry) return false;
      entry.el.value = typeof value === 'string' ? value.slice(0, entry.el.maxLength || 128) : '';
      return true;
    },
    focus(id) {
      const entry = inputs.get(String(id));
      if (entry) { entry.el.focus({ preventScroll: true }); return true; }
      return false;
    },
    unmount: unmountOne,
    unmountAll,
    isMounted: (id) => id === undefined ? inputs.size > 0 : inputs.has(String(id)),
    setPasteFallback(cb) { pasteFallback = typeof cb === 'function' ? cb : null; },
    readClipboard(cb) {
      if (typeof cb !== 'function') return;
      try {
        if (globalThis.navigator?.clipboard?.readText) {
          Promise.resolve(globalThis.navigator.clipboard.readText()).then(
            (txt) => cb(typeof txt === 'string' ? txt : ''),
            () => cb(''),
          );
          return;
        }
      } catch { /* fallback below */ }
      cb('');
    },
  });
})();
