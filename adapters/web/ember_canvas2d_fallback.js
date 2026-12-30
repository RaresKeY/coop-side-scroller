// Dependency-free Canvas 2D compatibility runtime for devices without WebGL2.
// Drives the exact same portable C++ ec_v2_* Wasm core (EmberCoreV2Web) at 60 Hz;
// contains zero duplicated physics/combat rules, zero npm deps, zero localStorage secrets.
(() => {
  'use strict';

  const ABI_V2 = 0x00020000;
  const MAX_PLAYERS = 4;
  const MAX_ENEMIES = 24;
  const MAX_PROJECTILES = 48;
  const FLAG_JUMP = 1 << 0;
  const FLAG_MELEE = 1 << 1;
  const FLAG_FIRE = 1 << 2;
  const FLAG_PING = 1 << 5;
  const DEAD_ZONE = 0.16;
  const LOBBY_ENDPOINT = 'https://ember-coop-credentials.ember-bridge-playtests.workers.dev/v1/lobby';
  const ICE_ENDPOINT = 'https://ember-coop-credentials.ember-bridge-playtests.workers.dev/v1/ice';

  const HEROES = [
    { id: 0, name: 'Knight', role: 'Vanguard', tag: 'KNT', color: '#e8b954', cape: '#b03e2c' },
    { id: 1, name: 'Mage', role: 'Arcanist', tag: 'MAG', color: '#68c4d8', cape: '#3a5fa8' },
    { id: 2, name: 'Rogue', role: 'Skirmisher', tag: 'ROG', color: '#e07b5a', cape: '#4a3f52' },
    { id: 3, name: 'Saber', role: 'Duelist', tag: 'SBR', color: '#8cd47e', cape: '#2f6a64' },
  ];
  const SLOT_COLORS = ['#ffd46b', '#72e0ff', '#7ee88f', '#ff8fa3'];
  const STAGES = [
    { name: 'Verdant Ruins', boss: 'Verdant Warden', skyTop: '#15211c', skyBot: '#29392f', m1: '#233128', m2: '#1b2620', tileTop: '#5f7358', tileBody: '#303b31', plat: '#6d5c45', haze: 'rgba(31,44,38,0.28)', mote: '#c7ffbe', torch: '#9bff95' },
    { name: 'Mountain Pass', boss: 'Iron Peak Colossus', skyTop: '#181e2c', skyBot: '#303950', m1: '#272f44', m2: '#1f2536', tileTop: '#6b758c', tileBody: '#363c4d', plat: '#786652', haze: 'rgba(36,40,56,0.28)', mote: '#dce8ff', torch: '#ffcf7d' },
    { name: 'Catacomb Depths', boss: 'Crypt Sovereign', skyTop: '#120d1a', skyBot: '#241a33', m1: '#1d1529', m2: '#161020', tileTop: '#5e506e', tileBody: '#2b2436', plat: '#63536d', haze: 'rgba(26,20,36,0.32)', mote: '#b896ff', torch: '#7fe8ff' },
    { name: 'Ember Citadel', boss: 'Ember Archon', skyTop: '#1b0d0e', skyBot: '#381917', m1: '#2c1414', m2: '#210e10', tileTop: '#7a4d42', tileBody: '#38221e', plat: '#82553a', haze: 'rgba(40,19,18,0.32)', mote: '#ff9e5e', torch: '#ff8c38' },
  ];

  // Exact 60 weapon tuples mirrored from src/weapons/recipes.gd: [id, name, category, [5 hex]]
  const WEAPONS = [[0,"Original spectral","Original homing",["#bffaff","#52ebff","#14b3ff","#0840cc","#0630d9"]],[1,"Solar flame","Original homing",["#fff4da","#fff1a0","#ff8c24","#bd2442","#ec4918"]],[2,"Ember spray","Original homing",["#fff1ad","#ffdd6e","#ff7d29","#b22538","#ff4621"]],[3,"Plasma braid","Original homing",["#efffff","#61ffe0","#55cfff","#d249ff","#683bde"]],[4,"Aurora veil","Original homing",["#e4ffce","#c8ff93","#43ffc4","#7879ff","#265ba8"]],[5,"Toxic wisp","Original homing",["#f5ffcf","#f5ff9c","#acff35","#078c77","#4fad1d"]],[6,"Prismatic pulse","Original homing",["#ffffff","#ffb6ee","#68f6ff","#9965ff","#5348c9"]],[7,"Ion arc","Original homing",["#ffffff","#f2e2ff","#a890ff","#4768ff","#7356cf"]],[8,"Silk lance","Original homing",["#fff1dd","#ffdbc9","#ff72af","#723fde","#732f9e"]],[9,"Vortex rings","Original homing",["#e4fcff","#b0fff1","#46dbed","#6750e7","#1951a1"]],[10,"Nebula orb","Original homing",["#ffdfaa","#ffe9b1","#ff9568","#8d50b5","#732f9e"]],[11,"Orbit comet","Original homing",["#eaffdd","#fff1a6","#51e4ac","#2980cd","#126e85"]],[12,"Seeking starburst","Split from one",["#bffaff","#fff6bd","#61dbff","#6954d9","#255ca5"]],[13,"Prism fork","Split from one",["#bffaff","#52ebff","#14b3ff","#0840cc","#0630d9"]],[14,"Rail lance","Straight / volley",["#bffaff","#fff1fc","#d58bff","#483db4","#7037a8"]],[15,"Cinder mortar","Ballistic arc",["#ffe5a9","#ffdc88","#e88032","#a92d29","#b83b20"]],[16,"Falling star","Overhead rain",["#fff4d9","#fff0bd","#ffbe68","#da5b55","#a84926"]],[17,"Glacial rain","Overhead rain",["#e2ffff","#c7ffff","#6ecbe0","#3d5a99","#357ba9"]],[18,"Earth uprising","Ground eruption",["#ecc38a","#d6af70","#93603d","#382a28","#94602e"]],[19,"Ice garden","Ground eruption",["#e5ffff","#c4f4f3","#5ab9d2","#294d80","#356ba6"]],[20,"Void bloom","Ground eruption",["#f8deff","#f4a6ff","#a855e5","#271c46","#5d2d99"]],[21,"Skipping cinder","Ground skipping",["#ffe6b2","#ffd27a","#dc793b","#843e32","#a74b22"]],[22,"Returning glaive","Returning glaive",["#e8f1d6","#d5edb8","#73b996","#385f72","#397f70"]],[23,"Seismic surge","Seismic surge",["#e2c99b","#cbaa74","#926d48","#43362f","#80562b"]],[24,"Storm lattice","Storm lattice",["#edf5ff","#cbdfff","#769fd7","#405281","#526da0"]],[25,"Gravity snare","Gravity snare",["#ead5f3","#cfa5e3","#8d63b6","#3c305c","#68468e"]],[26,"Firefly swarm","Firefly swarm",["#fff1c7","#efd58a","#bcaa5c","#52754d","#8c8740"]],[27,"Basalt roller","Basalt roller",["#d0b292","#ba9871","#80654e","#3c332d","#6f5238"]],[28,"Pressure geyser","Pressure geyser",["#d8f4ed","#b2e6de","#62bdb9","#386c85","#38858a"]],[29,"Drifting flare","Drifting flare",["#f2d8b4","#e6b587","#b96f50","#6d3d40","#984c35"]],[30,"Tether lash","Tether lash",["#daf4ed","#b2e7dc","#5ab6b1","#32637d","#337d86"]],[31,"Repulsor bloom","Repulsor bloom",["#f1d6e7","#d8a8cc","#ae719f","#553b6d","#80517e"]],[32,"Magnetic braid","Magnetic braid",["#e2ecd2","#bedcba","#76afcc","#a3ba69","#4e8293"]],[33,"Flamethrower","Flamethrower",["#fff0cb","#ffd296","#dd813c","#7e3e32","#a75b28"]],[34,"Dragon breath","Flamethrower",["#f2e0ae","#dcbc7b","#b7754c","#633d43","#84502e"]],[35,"Pulse flame","Flamethrower",["#fff1da","#ffd5a9","#d78d6d","#714953","#a35d4b"]],[36,"Water cannon","Water cannon",["#e0f4f0","#bde8df","#71b7be","#3b6486","#408992"]],[37,"Mist fan","Water cannon",["#e2f1f3","#c0dfe5","#8ebbc5","#57788f","#719ca7"]],[38,"Heavy slurry","Water cannon",["#e7ddc4","#c8bc8c","#979567","#4a6154","#6e7a52"]],[39,"Sweeping beam","Sweeping beam",["#f0e5fa","#dcb4ed","#a97bc5","#554a82","#80639e"]],[40,"Scissor beams","Sweeping beam",["#e6f5e7","#b6dfbe","#6eaf9f","#416b82","#578a7d"]],[41,"Pulse drill","Sweeping beam",["#ffeed5","#e9cb93","#c19e5d","#775d48","#9c793d"]],[42,"Chain lightning","Chain lightning",["#eef4ff","#c8d9f8","#83a5da","#485c8c","#5d7ba8"]],[43,"Forked chain","Chain lightning",["#f1e7ff","#d6b9ec","#ac88c6","#624f87","#8868a1"]],[44,"Storm relay","Chain lightning",["#e6f2eb","#b8ddd6","#7eb8b5","#466579","#5c8b94"]],[45,"Sticky charges","Sticky charges",["#f3ddbf","#e0b78b","#b17e5c","#6b4b42","#8d5d3d"]],[46,"Spore mines","Sticky charges",["#e8edd3","#c8d3a3","#95b47d","#506f64","#719355"]],[47,"Cluster charges","Sticky charges",["#f2d9cd","#dcac98","#ba7f70","#6d4958","#955d59"]],[48,"Orbit sentries","Orbit sentries",["#edf1dd","#d4deb3","#a6bb7c","#557d72","#7b995d"]],[49,"Counter orbit","Orbit sentries",["#e0edf4","#b7d4e2","#7aafc3","#505e85","#65899f"]],[50,"Halo salvo","Orbit sentries",["#f0e3f2","#d8b9d7","#ae8cb6","#655a88","#8c71a1"]],[51,"Ricochet shards","Ricochet shards",["#e8f0ed","#c3ddd8","#86b8bc","#426d87","#5e969f"]],[52,"Pinball core","Ricochet shards",["#f0e4cc","#dcc09b","#b78f6b","#695447","#9a724b"]],[53,"Scatter rebound","Ricochet shards",["#f0dbdf","#ddb0be","#b982a3","#655078","#976687"]],[54,"Spiral barrage","Spiral barrage",["#f2ebce","#ddcb98","#bdad6c","#607a66","#938749"]],[55,"Counter spiral","Spiral barrage",["#e7e4f4","#c3bbe4","#9697ce","#505d8e","#7375a6"]],[56,"Spiral seekers","Spiral barrage",["#e5f0de","#bfdfb4","#88b89e","#486f7a","#638f76"]],[57,"Tidal wash","Tidal wash",["#e2f0e7","#bdddcf","#79b2ad","#406c7c","#528c86"]],[58,"Ember carpet","Tidal wash",["#f4dfbd","#dfb37c","#b77c4d","#67473e","#9b6434"]],[59,"Frost front","Tidal wash",["#edf4ef","#cde8e8","#91c3cf","#577596","#709cae"]]];

  let active = false;
  let coreApi = null;
  let handle = 0;
  let reason = 'no_webgl2';
  let canvas = null;
  let ctx = null;
  let uiRoot = null;
  let screen = 'title'; // 'title' | 'playing' | 'controller'
  let playMode = 'direct'; // 'direct' | 'shared_screen'
  let sharedRole = 'host'; // 'host' | 'controller'
  let touchMode = 'auto'; // 'auto' | 'on' | 'off'
  let shakeEnabled = true;
  let lowFlash = false;
  let playerName = 'Adventurer';
  let playtestKey = ''; // strictly memory-only
  let heroClass = 0;
  let stageIndex = 0;
  let weaponId = 0;
  let localSlot = 1;
  let netRole = 'solo'; // 'solo' | 'host' | 'client'
  let roomId = '';
  let seat = '';
  let roomEpoch = 0;
  let roomPeers = new Map();
  let guestPc = null;
  let guestChan = null;
  let guestSigDone = false;
  let guestSig = '';
  let guestAccepted = false;
  let guestPub = false;
  let pollTimer = null;
  let lastIce = null;
  let iceExp = 0;
  let chatOpen = false;
  let arsenalOpen = false;
  let settingsOpen = false;
  let lobbyOpen = false;
  let chatMessages = [];
  let chatStatus = '';
  let roomStatus = 'Enter your playtest key (8–128 chars) to browse or host rooms.';
  let openRooms = [];
  let activeCategory = 'all';
  let camX = 480;
  let camY = 270;
  let lookAhead = 0;
  let shakeStr = 0;
  let shakeDirX = 1;
  let shakeDirY = 0;
  let tickAcc = 0;
  let lastFrameMs = 0;
  let simTick = 0;
  let clockSec = 0;
  let rafId = 0;

  // Presentation state (#123 flash, #124 trailing HP, trails, impacts, dmg numbers)
  const enemyTrail = new Map();
  const enemyLastHp = new Map();
  const enemyFlash = new Map();
  const projTrails = new Map();
  const dmgNums = [];
  const impacts = [];
  const motes = Array.from({ length: 28 }, (_, i) => ({
    x: (i * 137) % 960,
    y: (i * 89) % 540,
    vy: -12 - (i % 5) * 6,
    vx: Math.sin(i) * 8,
    r: 1.2 + (i % 3) * 0.7,
  }));

  // Input state
  const keys = new Set();
  let stickId = null;
  let stickVec = { x: 0, y: 0 };
  const btnOwners = new Map();
  const btnHeld = { jump: 0, melee: 0, fire: 0, ping: 0 };
  let touchDetected = false;
  let touchParam = '';
  let prefillRoom = '';
  let lastPlayers = [];
  let lastEnemies = [];
  let lastStage = { width: 3200, height: 720, platforms: [], hazards: [], checkpointX: 1600, checkpointY: 640, checkpointReached: false, portalX: 3000, portalY: 640, portalOpen: false };
  let lastProjectiles = [];
  let dom = {};

  function el(tag, attrs = {}, children = []) {
    const node = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) {
      if (k === 'style' && typeof v === 'object') Object.assign(node.style, v);
      else if (k === 'text') node.textContent = v;
      else if (k === 'className') node.className = v;
      else if (k.startsWith('on') && typeof v === 'function') node.addEventListener(k.slice(2).toLowerCase(), v);
      else node.setAttribute(k, String(v));
    }
    for (const ch of children) {
      if (ch == null) continue;
      node.append(typeof ch === 'string' ? document.createTextNode(ch) : ch);
    }
    return node;
  }

  function injectStyles() {
    if (document.getElementById('ember-c2d-style')) return;
    const style = el('style', { id: 'ember-c2d-style', text: `
      #ember-c2d-ui {
        position: fixed; inset: 0; z-index: 20; pointer-events: none;
        font-family: system-ui, -apple-system, Segoe UI, sans-serif; color: #f3ead7;
        padding: env(safe-area-inset-top,0px) env(safe-area-inset-right,0px) env(safe-area-inset-bottom,0px) env(safe-area-inset-left,0px);
        box-sizing: border-box;
      }
      .ec-btn {
        background: rgba(26,22,20,0.92); color: #f3ead7; border: 1px solid rgba(230,184,92,0.34);
        border-radius: 8px; min-height: 44px; min-width: 44px; padding: 6px 10px;
        font: 600 13px/1.15 system-ui, sans-serif; cursor: pointer; touch-action: manipulation;
      }
      .ec-btn:hover, .ec-btn:active { border-color: #e6b85c; }
      .ec-btn.primary { background: #d86b28; border: 2px solid #e6b85c; }
      .ec-btn.active { background: rgba(230,184,92,0.22); border: 2px solid #e6b85c; }
      .ec-card {
        pointer-events: auto; background: rgba(14,12,12,0.92); border: 2px solid rgba(230,184,92,0.34);
        border-radius: 14px; padding: 14px; box-sizing: border-box; max-width: 560px; width: calc(100vw - 24px);
        max-height: calc(100dvh - 24px); overflow-y: auto;
      }
      .ec-overlay {
        position: fixed; inset: 0; background: rgba(6,5,5,0.62); display: flex; align-items: center;
        justify-content: center; pointer-events: auto; z-index: 40; padding: 12px; box-sizing: border-box;
      }
      .ec-pill {
        display: inline-block; font-size: 11px; padding: 3px 8px; border-radius: 999px;
        background: rgba(216,107,40,0.22); border: 1px solid rgba(230,184,92,0.45); color: #f3ead7;
      }
      .ec-grid2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 6px; }
      .ec-grid4 { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 6px; }
      @media (max-width: 500px) { .ec-grid4 { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
      @media (max-height: 430px) {
        .ec-card { padding: 10px; }
        .ec-btn { min-height: 40px; font-size: 12px; padding: 4px 8px; }
      }
      .ec-hud-box {
        background: rgba(14,12,12,0.78); border: 1px solid rgba(230,184,92,0.30); border-radius: 8px;
        padding: 5px 8px; pointer-events: none;
      }
      .ec-bar-bg { position: relative; height: 7px; background: rgba(36,24,22,0.92); border-radius: 3px; overflow: hidden; }
      .ec-bar-trail { position: absolute; inset: 0 auto 0 0; background: #f2c65e; }
      .ec-bar-fill { position: absolute; inset: 0 auto 0 0; background: #c83e37; }
      .ec-swatches { display: flex; gap: 2px; height: 6px; margin-top: 2px; }
      .ec-swatches > span { flex: 1; border-radius: 1px; }
      .ec-input {
        width: 100%; box-sizing: border-box; min-height: 44px; padding: 8px 10px; font-size: 14px;
        background: #171311; color: #f3ead7; border: 1px solid rgba(230,184,92,0.35); border-radius: 8px;
      }
      .ec-touch-pad {
        position: fixed; inset: 0; pointer-events: none; z-index: 25;
      }
      .ec-stick-zone {
        position: fixed; left: calc(env(safe-area-inset-left,0px) + 18px); bottom: calc(env(safe-area-inset-bottom,0px) + 22px);
        width: 124px; height: 124px; border-radius: 50%; pointer-events: auto; touch-action: none;
        background: rgba(20,17,15,0.55); border: 2.5px solid rgba(230,184,92,0.62);
      }
      .ec-stick-knob {
        position: absolute; left: 50%; top: 50%; width: 50px; height: 50px; margin: -25px 0 0 -25px;
        border-radius: 50%; background: rgba(36,28,23,0.85); border: 2.5px solid rgba(250,217,133,0.85);
        pointer-events: none;
      }
      .ec-act-cluster {
        position: fixed; right: calc(env(safe-area-inset-right,0px) + 18px); bottom: calc(env(safe-area-inset-bottom,0px) + 22px);
        display: grid; grid-template-columns: repeat(2, 62px); gap: 10px; pointer-events: none;
      }
      .ec-act-btn {
        width: 62px; height: 62px; border-radius: 50%; pointer-events: auto; touch-action: none;
        background: rgba(20,17,15,0.62); color: #f3ead7; font: 700 12px system-ui, sans-serif;
        border: 2.5px solid #e6b85c; display: flex; align-items: center; justify-content: center; user-select: none;
      }
      .ec-act-btn.down { background: rgba(216,107,40,0.82); }
      .ec-stage-box {
        position: fixed; left: 50%; transform: translateX(-50%); top: calc(env(safe-area-inset-top,0px) + 8px);
        min-width: 164px; max-width: 250px;
      }
      .ec-weapon-bar {
        position: fixed; left: 50%; transform: translateX(-50%); bottom: calc(env(safe-area-inset-bottom,0px) + 12px);
        display: flex; align-items: center; gap: 6px; background: rgba(14,12,12,0.88);
        border: 1px solid rgba(230,184,92,0.34); border-radius: 10px; padding: 5px 7px;
        pointer-events: auto; max-width: calc(100vw - 16px);
      }
      @media (max-width: 600px) and (orientation: portrait) {
        .ec-stage-box {
          left: calc(env(safe-area-inset-left,0px) + 8px); transform: none;
          top: calc(env(safe-area-inset-top,0px) + 60px); max-width: calc(100vw - 16px);
        }
        .ec-weapon-bar.with-touch { bottom: calc(env(safe-area-inset-bottom,0px) + 176px); }
      }
      .ec-drawer {
        pointer-events: auto; background: rgba(14,12,12,0.96); border: 2px solid rgba(230,184,92,0.34);
        border-radius: 12px; width: min(520px, calc(100vw - 24px)); max-height: min(82dvh, 620px);
        display: flex; flex-direction: column; gap: 8px; padding: 12px; box-sizing: border-box;
      }
      .ec-pills { display: flex; gap: 6px; overflow-x: auto; padding-bottom: 4px; flex-shrink: 0; }
      .ec-wgrid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 6px; overflow-y: auto; flex: 1; }
      @media (max-width: 340px) { .ec-wgrid { grid-template-columns: 1fr; } }
      .ec-wcard {
        text-align: left; padding: 8px; background: #1a1614; border: 1px solid rgba(230,184,92,0.28);
        border-radius: 8px; color: #f3ead7; cursor: pointer; min-height: 58px;
      }
      .ec-wcard.sel { background: #332516; border: 2px solid #e6b85c; }
    ` });
    document.head.append(style);
  }

  function isControllerSuppressed() {
    return playMode === 'shared_screen' && sharedRole === 'controller';
  }

  function isTouchVisible() {
    if (screen === 'controller') return touchMode !== 'off';
    if (screen !== 'playing') return false;
    if (touchMode === 'on') return true;
    if (touchMode === 'off') return false;
    return touchParam === '1' || touchParam === 'on' || touchDetected;
  }

  function coreCmd(op, a = 0, b = 0) {
    return coreApi && handle ? coreApi.command(handle, op, a | 0, b | 0) : -1;
  }

  function coreQ(kind, idx = 0, field = 0) {
    return coreApi && handle ? coreApi.query(handle, kind, idx | 0, field | 0) : 0;
  }

  function initCore(role = 1, slot = 1, stIdx = stageIndex) {
    if (coreApi && handle) coreApi.destroy(handle);
    handle = coreApi.create(role, slot);
    if (!handle) throw new Error('EmberCoreV2Web.create() failed');
    localSlot = slot;
    coreCmd(0, role, slot);
    if (role === 1) {
      coreCmd(1, stIdx, 0);
      coreCmd(3, 1, 1);
      coreCmd(15, 1, heroClass);
    }
    drainEvents();
    readCoreState();
    enemyTrail.clear(); enemyLastHp.clear(); enemyFlash.clear(); projTrails.clear(); dmgNums.length = 0; impacts.length = 0;
  }

  function readCoreState() {
    simTick = coreQ(0, 0, 0);
    stageIndex = Math.max(0, Math.min(3, coreQ(0, 0, 1)));
    const pcount = Math.max(0, coreQ(0, 0, 17));
    const platforms = [];
    for (let i = 0; i < pcount; i++) {
      platforms.push({ x: coreQ(4, i, 0) / 1000, y: coreQ(4, i, 1) / 1000, w: coreQ(4, i, 2) / 1000, h: coreQ(4, i, 3) / 1000, kind: coreQ(4, i, 4) });
    }
    const hcount = Math.max(0, coreQ(0, 0, 18));
    const hazards = [];
    for (let i = 0; i < hcount; i++) {
      hazards.push({ x: coreQ(5, i, 0) / 1000, y: coreQ(5, i, 1) / 1000, w: coreQ(5, i, 2) / 1000, h: coreQ(5, i, 3) / 1000, kind: coreQ(5, i, 4), active: coreQ(5, i, 9) !== 0 });
    }
    lastStage = {
      width: coreQ(0, 0, 11) / 1000 || 3200,
      height: coreQ(0, 0, 12) / 1000 || 720,
      platforms, hazards,
      checkpointX: coreQ(0, 0, 3) / 1000, checkpointY: coreQ(0, 0, 4) / 1000,
      checkpointReached: coreQ(0, 0, 5) !== 0,
      portalX: coreQ(0, 0, 6) / 1000, portalY: coreQ(0, 0, 7) / 1000,
      portalOpen: coreQ(0, 0, 8) !== 0,
    };
    const players = [];
    for (let s = 1; s <= MAX_PLAYERS; s++) {
      if (!coreQ(1, s, 1)) continue;
      players.push({
        slot: coreQ(1, s, 0), heroClass: coreQ(1, s, 2),
        x: coreQ(1, s, 3) / 1000, y: coreQ(1, s, 4) / 1000,
        vx: coreQ(1, s, 5) / 1000, vy: coreQ(1, s, 6) / 1000,
        facing: coreQ(1, s, 7) || 1, hp: coreQ(1, s, 8), maxHp: coreQ(1, s, 9) || 100,
        alive: coreQ(1, s, 10) !== 0, respawnTicks: coreQ(1, s, 11),
        attackTicks: coreQ(1, s, 13), weaponId: coreQ(1, s, 16),
        anim: coreQ(1, s, 17), grounded: coreQ(1, s, 18) !== 0,
      });
    }
    lastPlayers = players;
    const enemies = [];
    for (let i = 0; i < MAX_ENEMIES; i++) {
      if (!coreQ(2, i, 0)) continue;
      const hp = coreQ(2, i, 8), maxHp = coreQ(2, i, 9) || 1;
      const prev = enemyLastHp.get(i);
      if (prev !== undefined && hp < prev) {
        enemyFlash.set(i, lowFlash ? 0.04 : 0.06);
        dmgNums.push({ x: coreQ(2, i, 3) / 1000 + (Math.random() - 0.5) * 16, y: coreQ(2, i, 4) / 1000 - 68, text: String(prev - hp), age: 0, life: 0.65 });
        if (dmgNums.length > 16) dmgNums.shift();
      }
      enemyLastHp.set(i, hp);
      if (!enemyTrail.has(i) || hp >= enemyTrail.get(i)) enemyTrail.set(i, hp);
      enemies.push({
        id: i, archetype: coreQ(2, i, 1), fsm: coreQ(2, i, 2),
        x: coreQ(2, i, 3) / 1000, y: coreQ(2, i, 4) / 1000,
        facing: coreQ(2, i, 7) || -1, hp, maxHp,
        alive: coreQ(2, i, 10) !== 0,
        poise: coreQ(2, i, 11), poiseMax: coreQ(2, i, 12),
        staggerTicks: coreQ(2, i, 13), warnTicks: coreQ(2, i, 14),
        w: coreQ(2, i, 19) / 1000 || 36, h: coreQ(2, i, 20) / 1000 || 56,
      });
    }
    lastEnemies = enemies;
    const projs = [];
    const seen = new Set();
    for (let i = 0; i < MAX_PROJECTILES; i++) {
      if (!coreQ(3, i, 0)) continue;
      const id = coreQ(3, i, 1), wid = coreQ(3, i, 2);
      const x = coreQ(3, i, 5) / 1000, y = coreQ(3, i, 6) / 1000;
      seen.add(id);
      let tr = projTrails.get(id);
      if (!tr) { tr = []; projTrails.set(id, tr); }
      tr.push({ x, y, wid });
      if (tr.length > 12) tr.shift();
      projs.push({ id, weaponId: wid, x, y, r: Math.max(4, coreQ(3, i, 9) / 1000) });
    }
    for (const [id, tr] of projTrails.entries()) {
      if (!seen.has(id)) {
        const last = tr[tr.length - 1];
        if (last) {
          const w = WEAPONS[last.wid] || WEAPONS[0];
          impacts.push({ x: last.x, y: last.y, color: w[3][2], ring: w[3][0], age: 0, life: 0.36 });
          if (impacts.length > 12) impacts.shift();
        }
        projTrails.delete(id);
      }
    }
    lastProjectiles = projs;
  }

  function drainEvents() {
    while (coreCmd(12, 0, 0) > 0) {
      const t = coreCmd(12, 0, 0);
      coreCmd(13, 0, 0);
      if (shakeEnabled) {
        if (t === 7) { shakeDirX = 1; shakeDirY = 0; shakeStr = Math.min(6, shakeStr + 4.5); }
        else if (t === 8) { shakeDirX = 0; shakeDirY = 1; shakeStr = Math.min(6, shakeStr + 3.5); }
        else if (t === 15) { shakeDirX = -1; shakeDirY = 0; shakeStr = Math.min(6, shakeStr + 5.0); }
      }
    }
  }

  function drainOutgoing() {
    while (true) {
      const sz = coreCmd(7, 0, 0);
      if (sz <= 0) break;
      const target = coreCmd(16, 0, 0);
      const bytes = new Uint8Array(sz);
      for (let i = 0; i < sz; i++) bytes[i] = coreCmd(8, i, 0) & 0xFF;
      coreCmd(9, 0, 0);
      sendGameplay(target, bytes);
    }
  }

  function sendGameplay(targetSlot, bytes) {
    if (netRole === 'client' && guestChan && guestChan.readyState === 'open') {
      try { guestChan.send(bytes); } catch { /* transient channel close */ }
    } else if (netRole === 'host') {
      for (const [slot, entry] of roomPeers.entries()) {
        if ((targetSlot === 0 || targetSlot === slot) && entry.gameChan && entry.gameChan.readyState === 'open') {
          try { entry.gameChan.send(bytes); } catch { /* ignore */ }
        }
      }
    }
  }

  function receiveGameplay(senderSlot, data) {
    const bytes = data instanceof ArrayBuffer ? new Uint8Array(data) : new Uint8Array(data.buffer || data);
    if (bytes.length < 12 || bytes.length > 1400) return;
    if (coreCmd(4, senderSlot, bytes.length) !== 0) return;
    for (let i = 0; i < bytes.length; i++) coreCmd(5, i, bytes[i]);
    coreCmd(6, 0, 0);
    drainEvents();
  }

  function gatherInput() {
    if (chatOpen || settingsOpen || arsenalOpen || lobbyOpen || screen === 'title') {
      return { axis: 0, aimY: 0, flags: 0 };
    }
    let axis = 0, aimY = 0, flags = 0;
    if (keys.has('KeyA') || keys.has('ArrowLeft')) axis -= 1;
    if (keys.has('KeyD') || keys.has('ArrowRight')) axis += 1;
    if (keys.has('KeyW') || keys.has('ArrowUp')) { aimY -= 1; flags |= FLAG_JUMP; }
    if (keys.has('KeyS') || keys.has('ArrowDown')) aimY += 1;
    if (keys.has('Space')) flags |= FLAG_JUMP;
    if (keys.has('KeyJ') || keys.has('KeyF') || keys.has('KeyZ')) flags |= FLAG_MELEE;
    if (keys.has('KeyK') || keys.has('KeyL') || keys.has('KeyX')) flags |= FLAG_FIRE;
    if (keys.has('KeyP')) flags |= FLAG_PING;
    if (Math.abs(stickVec.x) > Math.abs(axis)) axis = stickVec.x;
    if (Math.abs(stickVec.y) > Math.abs(aimY)) aimY = stickVec.y;
    if (btnHeld.jump > 0) flags |= FLAG_JUMP;
    if (btnHeld.melee > 0) flags |= FLAG_MELEE;
    if (btnHeld.fire > 0) flags |= FLAG_FIRE;
    if (btnHeld.ping > 0) flags |= FLAG_PING;
    return { axis: Math.max(-1, Math.min(1, axis)), aimY: Math.max(-1, Math.min(1, aimY)), flags };
  }

  function stepSim() {
    const inp = gatherInput();
    const axisM = Math.round(inp.axis * 1000);
    const aimM = Math.round(inp.aimY * 1000);
    coreCmd(10, localSlot, weaponId);
    coreCmd(11, axisM, ((aimM + 1000) & 0xFFF) | ((inp.flags & 0xFF) << 12));
    coreCmd(2, 0, 0);
    drainOutgoing();
    drainEvents();
    readCoreState();
  }

  function resizeCanvas() {
    if (!canvas) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = Math.max(1, window.innerWidth);
    const h = Math.max(1, window.innerHeight);
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
    canvas.style.width = `${w}px`;
    canvas.style.height = `${h}px`;
    if (ctx) ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  function renderWorld(dt) {
    if (!ctx || !canvas) return;
    const vw = window.innerWidth, vh = window.innerHeight;
    if (isControllerSuppressed()) {
      ctx.fillStyle = '#0d0a09';
      ctx.fillRect(0, 0, vw, vh);
      return;
    }
    const theme = STAGES[stageIndex] || STAGES[0];
    const scale = Math.min(Math.max(0.65, vh / 540), vw < 500 ? 0.92 : 1.35);
    const viewW = vw / scale, viewH = vh / scale;

    // Camera (#49 dead zone, #50 look-ahead, #121 shake, portrait clamp)
    let avgX = 0, avgVx = 0, count = 0;
    for (const p of lastPlayers) if (p.alive) { avgX += p.x; avgVx += p.vx; count++; }
    if (count > 0) {
      avgX /= count; avgVx /= count;
      const halfDead = viewW * 0.1;
      let targetX = camX;
      if (avgX > camX + halfDead) targetX = avgX - halfDead;
      else if (avgX < camX - halfDead) targetX = avgX + halfDead;
      lookAhead += (Math.max(-64, Math.min(64, avgVx * 0.35)) - lookAhead) * Math.min(1, dt * 4.5);
      targetX += lookAhead;
      const minX = Math.min(lastStage.width * 0.5, viewW * 0.5);
      const maxX = Math.max(minX, lastStage.width - viewW * 0.5);
      const clamped = Math.max(minX, Math.min(maxX, targetX));
      camX = Math.abs(camX - clamped) > viewW * 0.45 ? clamped : camX + (clamped - camX) * Math.min(1, dt * 7);
      camY = lastStage.height - viewH * 0.5;
    }
    let sx = 0, sy = 0;
    if (shakeStr > 0.05 && shakeEnabled) {
      const osc = Math.sin(clockSec * 58);
      sx = shakeDirX * osc * shakeStr; sy = shakeDirY * osc * shakeStr;
      shakeStr = Math.max(0, shakeStr - dt * 24);
    } else shakeStr = 0;

    // Sky gradient + parallax silhouettes
    const grad = ctx.createLinearGradient(0, 0, 0, vh);
    grad.addColorStop(0, theme.skyTop);
    grad.addColorStop(1, theme.skyBot);
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, vw, vh);

    const drawMountains = (speed, color, amp, baseFrac, seed) => {
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.moveTo(0, vh);
      const shift = (camX * speed) % 240;
      for (let x = -240; x <= vw + 240; x += 60) {
        const px = x - shift;
        const h = vh * baseFrac - Math.abs(Math.sin((x + seed * 31) * 0.008)) * amp - Math.sin((x + seed * 17) * 0.022) * amp * 0.35;
        ctx.lineTo(px, h);
      }
      ctx.lineTo(vw, vh);
      ctx.closePath();
      ctx.fill();
    };
    drawMountains(0.12, theme.m1, vh * 0.34, 0.72, 3);
    drawMountains(0.28, theme.m2, vh * 0.24, 0.80, 9);

    ctx.save();
    ctx.translate(vw * 0.5 - (camX + sx) * scale, vh * 0.5 - (camY + sy) * scale);
    ctx.scale(scale, scale);

    // Platforms
    for (const pl of lastStage.platforms) {
      if (pl.kind === 1 || pl.h <= 34) {
        ctx.fillStyle = theme.plat;
        ctx.fillRect(pl.x, pl.y, pl.w, pl.h);
        ctx.fillStyle = 'rgba(230,184,92,0.28)';
        ctx.fillRect(pl.x, pl.y, pl.w, 4);
      } else {
        ctx.fillStyle = theme.tileBody;
        ctx.fillRect(pl.x, pl.y, pl.w, pl.h);
        ctx.fillStyle = theme.tileTop;
        ctx.fillRect(pl.x, pl.y, pl.w, 16);
        ctx.strokeStyle = 'rgba(0,0,0,0.24)';
        ctx.lineWidth = 1;
        for (let gx = pl.x; gx < pl.x + pl.w; gx += 32) {
          ctx.beginPath(); ctx.moveTo(gx, pl.y); ctx.lineTo(gx, pl.y + Math.min(pl.h, 96)); ctx.stroke();
        }
      }
    }

    // Hazards
    for (const hz of lastStage.hazards) {
      const col = hz.active ? '#e65133' : '#55322e';
      ctx.fillStyle = hz.active ? 'rgba(255,107,53,0.26)' : 'rgba(90,50,45,0.12)';
      ctx.beginPath(); ctx.arc(hz.x + hz.w * 0.5, hz.y + hz.h * 0.5, 28, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = col;
      const spikes = Math.max(2, Math.round(hz.w / 14));
      for (let i = 0; i < spikes; i++) {
        const bx = hz.x + (i * hz.w) / spikes;
        ctx.beginPath();
        ctx.moveTo(bx, hz.y + hz.h);
        ctx.lineTo(bx + hz.w / (spikes * 2), hz.y + (hz.active ? 0 : hz.h * 0.65));
        ctx.lineTo(bx + hz.w / spikes, hz.y + hz.h);
        ctx.closePath();
        ctx.fill();
      }
    }

    // Checkpoint banner
    ctx.fillStyle = lastStage.checkpointReached ? '#ffd46b' : '#8aa4b8';
    ctx.fillRect(lastStage.checkpointX - 3, lastStage.checkpointY - 56, 6, 56);
    ctx.fillStyle = lastStage.checkpointReached ? '#d86b28' : '#7a3333';
    ctx.fillRect(lastStage.checkpointX + 3, lastStage.checkpointY - 54, 22, 18);

    // Stage portal
    const pulse = 1 + 0.14 * Math.sin(clockSec * 4);
    ctx.fillStyle = theme.torch;
    ctx.globalAlpha = 0.22;
    ctx.beginPath(); ctx.ellipse(lastStage.portalX, lastStage.portalY - 38, 34 * pulse, 48 * pulse, 0, 0, Math.PI * 2); ctx.fill();
    ctx.globalAlpha = lastStage.portalOpen ? 0.92 : 0.45;
    ctx.strokeStyle = theme.torch; ctx.lineWidth = 4;
    ctx.beginPath(); ctx.ellipse(lastStage.portalX, lastStage.portalY - 38, 22, 36, 0, 0, Math.PI * 2); ctx.stroke();
    ctx.globalAlpha = 1;

    // Enemies
    const warnLeft = [], warnRight = [];
    const vl = camX - viewW * 0.5, vr = camX + viewW * 0.5;
    for (const en of lastEnemies) {
      if (!en.alive) continue;
      if (en.warnTicks > 0 && (en.x < vl || en.x > vr)) {
        (en.x < vl ? warnLeft : warnRight).push(en.y);
      }
      const fl = Math.max(0, (enemyFlash.get(en.id) || 0) - dt);
      enemyFlash.set(en.id, fl);
      const tr = Math.max(en.hp, (enemyTrail.get(en.id) || en.hp) - en.maxHp * dt * 1.1);
      enemyTrail.set(en.id, tr);

      const isBoss = en.archetype === 4;
      const isBrute = en.archetype === 2;
      const bodyCol = fl > 0 ? '#fff5dc' : (isBoss ? '#a8364a' : isBrute ? '#b84b2a' : en.archetype === 1 ? '#8c6ad9' : en.archetype === 3 ? '#589b92' : '#7ea892');
      const bw = en.w, bh = en.h;
      ctx.save();
      ctx.translate(en.x, en.y);
      ctx.fillStyle = bodyCol;
      if (en.archetype === 1) {
        ctx.beginPath(); ctx.ellipse(0, -bh * 0.5, bw * 0.55, bh * 0.35, 0, 0, Math.PI * 2); ctx.fill();
        ctx.fillStyle = '#ff6b6b'; ctx.fillRect(en.facing * 5 - 3, -bh * 0.5 - 3, 6, 6);
      } else {
        ctx.fillRect(-bw * 0.5, -bh, bw, bh);
        if (isBoss) { ctx.fillStyle = '#ffd46b'; ctx.fillRect(-bw * 0.35, -bh - 10, 10, 12); ctx.fillRect(bw * 0.35 - 10, -bh - 10, 10, 12); }
        ctx.fillStyle = '#190f14'; ctx.fillRect(en.facing * 6 - 3, -bh + 12, 6, 5);
      }
      // Trailing gold HP bar (#124)
      const hbw = isBoss ? 84 : isBrute ? 62 : 44, hby = -bh - 14;
      ctx.fillStyle = 'rgba(22,14,25,0.85)'; ctx.fillRect(-hbw * 0.5 - 1, hby - 1, hbw + 2, 7);
      ctx.fillStyle = '#f5b947'; ctx.fillRect(-hbw * 0.5, hby, hbw * Math.max(0, Math.min(1, tr / en.maxHp)), 5);
      ctx.fillStyle = isBoss ? '#ff6e4a' : '#e05353'; ctx.fillRect(-hbw * 0.5, hby, hbw * Math.max(0, Math.min(1, en.hp / en.maxHp)), 5);
      if (isBoss || isBrute) {
        const pm = Math.max(1, en.poiseMax || 1);
        ctx.fillStyle = en.staggerTicks > 0 ? '#ffdd55' : '#77c7ff';
        ctx.fillRect(-hbw * 0.5, hby + 7, hbw * Math.max(0, Math.min(1, en.poise / pm)), 3);
      }
      ctx.restore();
    }

    // Heroes
    for (const p of lastPlayers) {
      const h = HEROES[p.heroClass % 4] || HEROES[0];
      const rim = SLOT_COLORS[(p.slot - 1) % 4] || '#ffd46b';
      ctx.save();
      ctx.translate(p.x, p.y);
      if (!p.alive) ctx.globalAlpha = 0.38;
      const bob = Math.abs(p.vx) > 0.3 && p.grounded ? Math.sin(clockSec * 16) * 2.5 : 0;
      const sxS = p.grounded ? 1 : 0.88, syS = p.grounded ? 1 : 1.12;
      ctx.scale(sxS, syS);
      ctx.fillStyle = h.cape;
      ctx.fillRect(-14, -46 + bob, 28, 34);
      ctx.strokeStyle = rim; ctx.lineWidth = 2.5;
      ctx.strokeRect(-14, -46 + bob, 28, 44);
      ctx.fillStyle = '#f0d8be';
      ctx.fillRect(-9, -60 + bob, 18, 16);
      ctx.fillStyle = h.color;
      ctx.fillRect(-12, -66 + bob, 24, 10); // helm / hood
      ctx.fillStyle = '#e8eef5';
      const swordX = p.facing >= 0 ? 14 : -28;
      ctx.fillRect(swordX, -38 + bob - (p.attackTicks > 0 ? 10 : 0), p.attackTicks > 0 ? 22 : 12, p.attackTicks > 0 ? 8 : 22);
      if (p.attackTicks > 0) {
        ctx.strokeStyle = h.color; ctx.lineWidth = 3;
        ctx.beginPath(); ctx.arc(p.facing * 12, -30, 34, p.facing >= 0 ? -1.1 : 2.0, p.facing >= 0 ? 0.7 : 4.1); ctx.stroke();
      }
      if (p.slot === localSlot && netRole !== 'solo') {
        ctx.fillStyle = rim;
        ctx.beginPath(); ctx.moveTo(-6, -78); ctx.lineTo(6, -78); ctx.lineTo(0, -70); ctx.closePath(); ctx.fill();
      }
      ctx.restore();
    }

    // Projectiles + fading trails
    for (const [id, tr] of projTrails.entries()) {
      if (tr.length < 2) continue;
      const w = WEAPONS[tr[0].wid] || WEAPONS[0];
      ctx.strokeStyle = w[3][2];
      ctx.lineWidth = lowFlash ? 2 : 4;
      ctx.globalAlpha = lowFlash ? 0.45 : 0.7;
      ctx.beginPath();
      ctx.moveTo(tr[0].x, tr[0].y);
      for (let i = 1; i < tr.length; i++) ctx.lineTo(tr[i].x, tr[i].y);
      ctx.stroke();
      ctx.globalAlpha = 1;
    }
    for (const pr of lastProjectiles) {
      const w = WEAPONS[pr.weaponId] || WEAPONS[0];
      ctx.fillStyle = w[3][4];
      ctx.globalAlpha = lowFlash ? 0.28 : 0.42;
      ctx.beginPath(); ctx.arc(pr.x, pr.y, pr.r * 2.4, 0, Math.PI * 2); ctx.fill();
      ctx.globalAlpha = 1;
      ctx.fillStyle = w[3][0];
      ctx.beginPath(); ctx.arc(pr.x, pr.y, pr.r, 0, Math.PI * 2); ctx.fill();
    }

    // Impact bursts
    for (let i = impacts.length - 1; i >= 0; i--) {
      const im = impacts[i];
      im.age += dt;
      const t = im.age / im.life;
      if (t >= 1) { impacts.splice(i, 1); continue; }
      ctx.globalAlpha = (1 - t) * (lowFlash ? 0.45 : 0.85);
      ctx.strokeStyle = im.ring; ctx.lineWidth = 3 * (1 - t);
      ctx.beginPath(); ctx.arc(im.x, im.y, 10 + t * 38, 0, Math.PI * 2); ctx.stroke();
      ctx.globalAlpha = 1;
    }

    // Damage numbers
    ctx.font = 'bold 14px system-ui, sans-serif';
    ctx.textAlign = 'center';
    for (let i = dmgNums.length - 1; i >= 0; i--) {
      const dn = dmgNums[i];
      dn.age += dt; dn.y -= 32 * dt;
      if (dn.age >= dn.life) { dmgNums.splice(i, 1); continue; }
      ctx.globalAlpha = 1 - dn.age / dn.life;
      ctx.fillStyle = '#fff4d4';
      ctx.fillText(dn.text, dn.x, dn.y);
      ctx.globalAlpha = 1;
    }

    ctx.restore();

    // Offscreen enemy edge chevrons (#12)
    ctx.fillStyle = 'rgba(242,143,56,0.9)';
    for (const wy of warnLeft) {
      const sy2 = Math.max(64, Math.min(vh - 64, vh * 0.5 + (wy - camY) * scale));
      ctx.beginPath(); ctx.moveTo(8, sy2); ctx.lineTo(20, sy2 - 9); ctx.lineTo(20, sy2 + 9); ctx.closePath(); ctx.fill();
    }
    for (const wy of warnRight) {
      const sy2 = Math.max(64, Math.min(vh - 64, vh * 0.5 + (wy - camY) * scale));
      ctx.beginPath(); ctx.moveTo(vw - 8, sy2); ctx.lineTo(vw - 20, sy2 - 9); ctx.lineTo(vw - 20, sy2 + 9); ctx.closePath(); ctx.fill();
    }

    // Ambient motes + ground mist
    ctx.fillStyle = theme.mote;
    for (const m of motes) {
      m.x = (m.x + m.vx * dt + 960) % 960;
      m.y = (m.y + m.vy * dt + 540) % 540;
      ctx.globalAlpha = 0.25 + 0.15 * Math.sin(clockSec * 2.5 + m.x * 0.05);
      ctx.beginPath(); ctx.arc((m.x / 960) * vw, (m.y / 540) * vh, m.r, 0, Math.PI * 2); ctx.fill();
    }
    ctx.globalAlpha = 1;
    ctx.fillStyle = theme.haze;
    ctx.fillRect(0, vh * 0.78, vw, vh * 0.22);
  }

  function renderUI() {
    if (!uiRoot) return;
    if (dom.titleLayer) dom.titleLayer.style.display = screen === 'title' ? 'flex' : 'none';
    if (dom.hudLayer) dom.hudLayer.style.display = (screen === 'playing' || screen === 'controller') ? 'block' : 'none';
    if (dom.touchPad) dom.touchPad.style.display = isTouchVisible() ? 'block' : 'none';
    if (dom.weaponBar) dom.weaponBar.classList.toggle('with-touch', isTouchVisible());
    if (dom.ctrlReticle) dom.ctrlReticle.style.display = screen === 'controller' ? 'block' : 'none';
    if (dom.arsenalOverlay) dom.arsenalOverlay.style.display = arsenalOpen ? 'flex' : 'none';
    if (dom.settingsOverlay) dom.settingsOverlay.style.display = settingsOpen ? 'flex' : 'none';
    if (dom.lobbyOverlay) dom.lobbyOverlay.style.display = lobbyOpen ? 'flex' : 'none';
    if (dom.chatBox) dom.chatBox.style.display = chatOpen ? 'flex' : 'none';

    const w = WEAPONS[weaponId] || WEAPONS[0];
    if (dom.weaponLabel) dom.weaponLabel.textContent = `#${String(w[0]).padStart(2, '0')} ${w[1]}`;
    if (dom.weaponSwatches) {
      dom.weaponSwatches.innerHTML = '';
      for (const c of w[3]) dom.weaponSwatches.append(el('span', { style: { background: c } }));
    }
    const st = STAGES[stageIndex] || STAGES[0];
    if (dom.stageName) dom.stageName.textContent = st.name;
    if (dom.stageNum) dom.stageNum.textContent = `Stage ${stageIndex + 1}/4`;
    const boss = lastEnemies.find((e) => e.archetype === 4 && e.alive);
    if (dom.bossWrap) dom.bossWrap.style.display = boss ? 'block' : 'none';
    if (boss && dom.bossFill) {
      dom.bossName.textContent = st.boss;
      dom.bossFill.style.width = `${Math.max(0, Math.min(100, (boss.hp / boss.maxHp) * 100))}%`;
      const tr = enemyTrail.get(boss.id) ?? boss.hp;
      dom.bossTrail.style.width = `${Math.max(0, Math.min(100, (tr / boss.maxHp) * 100))}%`;
      dom.bossPoise.style.width = `${Math.max(0, Math.min(100, (boss.poise / Math.max(1, boss.poiseMax)) * 100))}%`;
    }
    if (dom.partyStrip) {
      dom.partyStrip.innerHTML = '';
      for (const p of lastPlayers) {
        const h = HEROES[p.heroClass % 4] || HEROES[0];
        const pct = Math.max(0, Math.min(100, (p.hp / Math.max(1, p.maxHp)) * 100));
        dom.partyStrip.append(el('div', { className: 'ec-hud-box', style: { minWidth: '88px' } }, [
          el('div', { style: { display: 'flex', justifyContent: 'space-between', fontSize: '11px', gap: '6px' } }, [
            el('span', { text: `P${p.slot} ${h.tag}`, style: { color: SLOT_COLORS[(p.slot - 1) % 4], fontWeight: '700' } }),
            el('span', { text: p.alive ? String(p.hp) : `${(p.respawnTicks / 60).toFixed(1)}s`, style: { color: '#b8aa92' } }),
          ]),
          el('div', { className: 'ec-bar-bg', style: { marginTop: '2px' } }, [
            el('div', { className: 'ec-bar-fill', style: { width: `${pct}%` } }),
          ]),
        ]));
      }
    }
    if (dom.modeBadge) {
      dom.modeBadge.textContent = playMode === 'shared_screen'
        ? (sharedRole === 'controller' ? 'Mode: Shared Screen · Phone Controller' : 'Mode: Shared Screen · Host Display')
        : 'Mode: Direct on Device (Default)';
    }
  }

  function releaseAllTouch() {
    stickId = null;
    stickVec = { x: 0, y: 0 };
    if (dom.stickKnob) dom.stickKnob.style.transform = 'translate(0px, 0px)';
    btnOwners.clear();
    btnHeld.jump = 0; btnHeld.melee = 0; btnHeld.fire = 0; btnHeld.ping = 0;
    if (dom.actBtns) for (const b of Object.values(dom.actBtns)) b.classList.remove('down');
  }

  function buildUI() {
    injectStyles();
    uiRoot = el('div', { id: 'ember-c2d-ui' });

    // Title overlay
    const heroBtns = HEROES.map((h) => el('button', {
      className: `ec-btn${h.id === heroClass ? ' active' : ''}`,
      text: `${h.name}\n${h.role}`,
      onClick: () => {
        heroClass = h.id;
        coreCmd(15, 1, heroClass);
        heroBtns.forEach((b, i) => b.classList.toggle('active', i === heroClass));
      },
    }));
    const stageBtns = STAGES.map((s, idx) => el('button', {
      className: `ec-btn${idx === stageIndex ? ' primary' : ''}`,
      text: `${idx + 1}. ${s.name}`,
      onClick: () => {
        stageIndex = idx;
        coreCmd(1, stageIndex, 0);
        readCoreState();
        stageBtns.forEach((b, i) => b.classList.toggle('primary', i === stageIndex));
      },
    }));
    dom.modeBadge = el('div', { style: { fontSize: '11px', color: '#b8aa92', margin: '4px 0 8px' }, text: 'Mode: Direct on Device (Default)' });
    dom.titleLayer = el('div', { className: 'ec-overlay' }, [
      el('div', { className: 'ec-card' }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '8px' } }, [
          el('div', { style: { fontSize: '21px', fontWeight: '800', color: '#e6b85c', letterSpacing: '0.03em' }, text: 'EMBER BRIDGE' }),
          el('button', { className: 'ec-btn', text: 'Settings', onClick: () => { settingsOpen = true; renderUI(); } }),
        ]),
        el('div', { style: { display: 'flex', flexWrap: 'wrap', gap: '6px', marginTop: '6px', alignItems: 'center' } }, [
          el('span', { className: 'ec-pill', text: '2D Compatibility Mode (No WebGL2)' }),
          dom.modeBadge,
        ]),
        el('div', { style: { fontSize: '11px', fontWeight: '700', color: '#e6b85c', margin: '8px 0 4px' }, text: 'CHOOSE HERO' }),
        el('div', { className: 'ec-grid4' }, heroBtns),
        el('div', { style: { fontSize: '11px', fontWeight: '700', color: '#e6b85c', margin: '10px 0 4px' }, text: 'CHOOSE STAGE' }),
        el('div', { className: 'ec-grid2' }, stageBtns),
        el('div', { className: 'ec-grid2', style: { marginTop: '10px' } }, [
          el('button', { className: 'ec-btn primary', text: 'Play Solo', onClick: () => {
            netRole = 'solo';
            initCore(1, 1, stageIndex);
            screen = isControllerSuppressed() ? 'controller' : 'playing';
            renderUI();
          } }),
          el('button', { className: 'ec-btn', text: 'Private Rooms', onClick: () => { lobbyOpen = true; renderLobby(); renderUI(); } }),
        ]),
      ]),
    ]);

    // HUD
    dom.partyStrip = el('div', { style: { position: 'fixed', left: 'calc(env(safe-area-inset-left,0px) + 8px)', top: 'calc(env(safe-area-inset-top,0px) + 8px)', display: 'flex', gap: '6px', flexWrap: 'wrap', maxWidth: '42vw' } });
    dom.stageName = el('span', { style: { color: '#e6b85c', fontWeight: '700', fontSize: '12px' } });
    dom.stageNum = el('span', { style: { color: '#b8aa92', fontSize: '11px' } });
    dom.bossName = el('div', { style: { fontSize: '10px', marginTop: '2px' } });
    dom.bossTrail = el('div', { className: 'ec-bar-trail' });
    dom.bossFill = el('div', { className: 'ec-bar-fill' });
    dom.bossPoise = el('div', { style: { position: 'absolute', inset: '0 auto 0 0', background: '#d98c2b' } });
    dom.bossWrap = el('div', {}, [
      dom.bossName,
      el('div', { className: 'ec-bar-bg', style: { height: '7px' } }, [dom.bossTrail, dom.bossFill]),
      el('div', { className: 'ec-bar-bg', style: { height: '4px', marginTop: '2px' } }, [dom.bossPoise]),
    ]);
    const stageBox = el('div', { className: 'ec-hud-box ec-stage-box' }, [
      el('div', { style: { display: 'flex', justifyContent: 'space-between', gap: '8px' } }, [dom.stageName, dom.stageNum]),
      dom.bossWrap,
    ]);
    const actions = el('div', { style: { position: 'fixed', right: 'calc(env(safe-area-inset-right,0px) + 8px)', top: 'calc(env(safe-area-inset-top,0px) + 8px)', display: 'flex', gap: '6px', pointerEvents: 'auto' } }, [
      el('button', { className: 'ec-btn', text: 'Chat', onClick: () => { chatOpen = !chatOpen; renderChat(); renderUI(); } }),
      el('button', { className: 'ec-btn', text: 'Menu', onClick: () => { settingsOpen = true; renderUI(); } }),
    ]);
    dom.weaponLabel = el('div', { style: { fontSize: '12px', textAlign: 'center', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' } });
    dom.weaponSwatches = el('div', { className: 'ec-swatches' });
    const weaponBar = el('div', { className: 'ec-weapon-bar' }, [
      el('button', { className: 'ec-btn', text: '<', onClick: () => { weaponId = (weaponId + 59) % 60; renderUI(); } }),
      el('div', { style: { minWidth: '132px', maxWidth: '180px' } }, [dom.weaponLabel, dom.weaponSwatches]),
      el('button', { className: 'ec-btn', text: '>', onClick: () => { weaponId = (weaponId + 1) % 60; renderUI(); } }),
      el('button', { className: 'ec-btn primary', text: 'Arsenal', onClick: () => { arsenalOpen = true; renderArsenal(); renderUI(); } }),
    ]);
    dom.weaponBar = weaponBar;
    dom.ctrlReticle = el('div', { style: { position: 'fixed', left: '50%', top: '42%', width: '112px', height: '112px', margin: '-56px 0 0 -56px', borderRadius: '50%', border: '2px solid rgba(230,184,92,0.28)', display: 'none', pointerEvents: 'none' } }, [
      el('div', { style: { position: 'absolute', left: '50%', top: '50%', width: '14px', height: '14px', margin: '-7px 0 0 -7px', borderRadius: '50%', background: '#e6b85c' } }),
    ]);
    dom.hudLayer = el('div', { style: { display: 'none' } }, [dom.partyStrip, stageBox, actions, weaponBar, dom.ctrlReticle]);

    // Multi-touch virtual stick + action buttons
    dom.stickKnob = el('div', { className: 'ec-stick-knob' });
    const stickZone = el('div', { className: 'ec-stick-zone' }, [dom.stickKnob]);
    const updateStick = (e) => {
      const r = stickZone.getBoundingClientRect();
      const cx = r.left + r.width * 0.5, cy = r.top + r.height * 0.5, rad = r.width * 0.44;
      const dx = e.clientX - cx, dy = e.clientY - cy, dist = Math.hypot(dx, dy);
      const norm = dist / rad;
      if (norm <= DEAD_ZONE) stickVec = { x: 0, y: 0 };
      else {
        const m = Math.min(1, (norm - DEAD_ZONE) / (1 - DEAD_ZONE));
        stickVec = { x: (dx / dist) * m, y: (dy / dist) * m };
      }
      dom.stickKnob.style.transform = `translate(${stickVec.x * rad * 0.72}px, ${stickVec.y * rad * 0.72}px)`;
    };
    stickZone.addEventListener('pointerdown', (e) => { if (stickId !== null) return; stickId = e.pointerId; stickZone.setPointerCapture?.(e.pointerId); updateStick(e); e.preventDefault(); });
    stickZone.addEventListener('pointermove', (e) => { if (e.pointerId === stickId) { updateStick(e); e.preventDefault(); } });
    const endStick = (e) => { if (e.pointerId === stickId) { stickId = null; stickVec = { x: 0, y: 0 }; dom.stickKnob.style.transform = 'translate(0px, 0px)'; } };
    stickZone.addEventListener('pointerup', endStick);
    stickZone.addEventListener('pointercancel', endStick);

    dom.actBtns = {};
    const makeAct = (key, label, ring) => {
      const b = el('div', { className: 'ec-act-btn', text: label, style: { borderColor: ring } });
      b.addEventListener('pointerdown', (e) => { btnOwners.set(e.pointerId, key); btnHeld[key]++; b.classList.add('down'); b.setPointerCapture?.(e.pointerId); e.preventDefault(); });
      const rel = (e) => { if (btnOwners.get(e.pointerId) !== key) return; btnOwners.delete(e.pointerId); btnHeld[key] = Math.max(0, btnHeld[key] - 1); if (!btnHeld[key]) b.classList.remove('down'); };
      b.addEventListener('pointerup', rel);
      b.addEventListener('pointercancel', rel);
      dom.actBtns[key] = b;
      return b;
    };
    const actCluster = el('div', { className: 'ec-act-cluster' }, [
      makeAct('ping', 'PING', '#68c4d8'), makeAct('fire', 'FIRE', '#d86b28'),
      makeAct('melee', 'ATK', '#e07b5a'), makeAct('jump', 'JUMP', '#e6b85c'),
    ]);
    dom.touchPad = el('div', { className: 'ec-touch-pad', style: { display: 'none' } }, [stickZone, actCluster]);

    // Arsenal Drawer
    dom.arsenalPills = el('div', { className: 'ec-pills' });
    dom.arsenalGrid = el('div', { className: 'ec-wgrid' });
    dom.arsenalOverlay = el('div', { className: 'ec-overlay', style: { display: 'none' } }, [
      el('div', { className: 'ec-drawer' }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center' } }, [
          el('div', { style: { fontSize: '18px', fontWeight: '700', color: '#e6b85c' }, text: 'Arsenal · 60 Weapons' }),
          el('button', { className: 'ec-btn', text: 'Close', onClick: () => { arsenalOpen = false; renderUI(); } }),
        ]),
        dom.arsenalPills,
        dom.arsenalGrid,
      ]),
    ]);

    // Settings modal
    dom.settingsBody = el('div', { style: { display: 'flex', flexDirection: 'column', gap: '8px' } });
    dom.settingsOverlay = el('div', { className: 'ec-overlay', style: { display: 'none' } }, [
      el('div', { className: 'ec-card' }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '8px' } }, [
          el('div', { style: { fontSize: '18px', fontWeight: '700', color: '#e6b85c' }, text: 'Settings' }),
          el('button', { className: 'ec-btn primary', text: 'Done', onClick: () => { settingsOpen = false; renderUI(); } }),
        ]),
        dom.settingsBody,
      ]),
    ]);
    renderSettings();

    // Lobby modal
    dom.lobbyBody = el('div', { style: { display: 'flex', flexDirection: 'column', gap: '8px' } });
    dom.lobbyOverlay = el('div', { className: 'ec-overlay', style: { display: 'none' } }, [
      el('div', { className: 'ec-card' }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '6px' } }, [
          el('div', { style: { fontSize: '18px', fontWeight: '700', color: '#e6b85c' }, text: 'Private Rooms (Up to 4P)' }),
          el('button', { className: 'ec-btn', text: 'Close', onClick: () => { lobbyOpen = false; renderUI(); } }),
        ]),
        dom.lobbyBody,
      ]),
    ]);

    // Chat box (literal text only via textContent)
    dom.chatLog = el('div', { style: { flex: '1', overflowY: 'auto', fontSize: '13px', maxHeight: '140px', display: 'flex', flexDirection: 'column', gap: '3px' } });
    dom.chatInput = el('input', { className: 'ec-input', maxlength: '200', placeholder: 'Message…' });
    dom.chatInput.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter') { sendChatMessage(dom.chatInput.value); dom.chatInput.value = ''; }
      if (e.key === 'Escape') { chatOpen = false; renderUI(); }
    });
    dom.chatBox = el('div', { style: { position: 'fixed', right: '12px', top: '62px', width: 'min(300px, calc(100vw - 24px))', background: 'rgba(14,12,12,0.90)', border: '1px solid rgba(230,184,92,0.34)', borderRadius: '10px', padding: '8px', display: 'none', flexDirection: 'column', gap: '6px', pointerEvents: 'auto', zIndex: 35 } }, [
      dom.chatLog,
      el('div', { style: { display: 'flex', gap: '6px' } }, [
        dom.chatInput,
        el('button', { className: 'ec-btn primary', text: 'Send', onClick: () => { sendChatMessage(dom.chatInput.value); dom.chatInput.value = ''; } }),
      ]),
    ]);

    uiRoot.append(dom.titleLayer, dom.hudLayer, dom.touchPad, dom.arsenalOverlay, dom.settingsOverlay, dom.lobbyOverlay, dom.chatBox);
    document.body.append(uiRoot);
  }

  function renderArsenal() {
    if (!dom.arsenalPills || !dom.arsenalGrid) return;
    const cats = new Map([['all', WEAPONS.length]]);
    for (const w of WEAPONS) cats.set(w[2], (cats.get(w[2]) || 0) + 1);
    dom.arsenalPills.innerHTML = '';
    for (const [cat, cnt] of cats.entries()) {
      dom.arsenalPills.append(el('button', {
        className: `ec-btn${activeCategory === cat ? ' primary' : ''}`,
        style: { whiteSpace: 'nowrap', flexShrink: '0' },
        text: `${cat === 'all' ? 'All' : cat} (${cnt})`,
        onClick: () => { activeCategory = cat; renderArsenal(); },
      }));
    }
    dom.arsenalGrid.innerHTML = '';
    for (const w of WEAPONS) {
      if (activeCategory !== 'all' && w[2] !== activeCategory) continue;
      dom.arsenalGrid.append(el('button', {
        className: `ec-wcard${weaponId === w[0] ? ' sel' : ''}`,
        onClick: () => { weaponId = w[0]; arsenalOpen = false; renderUI(); },
      }, [
        el('div', { style: { fontSize: '12px', fontWeight: '700' }, text: `#${String(w[0]).padStart(2, '0')} ${w[1]}` }),
        el('div', { style: { fontSize: '10px', color: '#b8aa92', marginTop: '2px' }, text: w[2] }),
        el('div', { className: 'ec-swatches' }, w[3].map((c) => el('span', { style: { background: c } }))),
      ]));
    }
  }

  function renderSettings() {
    if (!dom.settingsBody) return;
    dom.settingsBody.innerHTML = '';
    const keyInput = el('input', { className: 'ec-input', type: 'password', autocomplete: 'off', maxlength: '128', placeholder: '8–128 chars (memory only)', value: playtestKey });
    keyInput.addEventListener('input', () => { playtestKey = keyInput.value.trim(); });
    const nameInput = el('input', { className: 'ec-input', maxlength: '24', value: playerName });
    nameInput.addEventListener('input', () => { const t = nameInput.value.trim(); if (t) playerName = t.slice(0, 24); });
    const modeRow = el('div', { className: 'ec-grid2' }, [
      el('button', { className: `ec-btn${playMode === 'direct' ? ' primary' : ''}`, text: 'Direct on Device (Default)', onClick: () => { playMode = 'direct'; if (screen === 'controller') screen = 'playing'; renderSettings(); renderUI(); } }),
      el('button', { className: `ec-btn${playMode === 'shared_screen' ? ' primary' : ''}`, text: 'Shared Screen + Phone', onClick: () => { playMode = 'shared_screen'; if (screen === 'playing' && sharedRole === 'controller') screen = 'controller'; renderSettings(); renderUI(); } }),
    ]);
    dom.settingsBody.append(
      el('div', { style: { fontSize: '11px', color: '#e6b85c', fontWeight: '700' }, text: 'PLAY MODE' }),
      modeRow,
    );
    if (playMode === 'shared_screen') {
      dom.settingsBody.append(el('div', { className: 'ec-grid2' }, [
        el('button', { className: `ec-btn${sharedRole === 'host' ? ' active' : ''}`, text: 'Host Display', onClick: () => { sharedRole = 'host'; if (screen === 'controller') screen = 'playing'; renderSettings(); renderUI(); } }),
        el('button', { className: `ec-btn${sharedRole === 'controller' ? ' active' : ''}`, text: 'Phone Controller', onClick: () => { sharedRole = 'controller'; if (screen === 'playing') screen = 'controller'; renderSettings(); renderUI(); } }),
      ]));
    }
    dom.settingsBody.append(
      el('div', { style: { fontSize: '11px', color: '#e6b85c', fontWeight: '700', marginTop: '4px' }, text: 'CONTROLS & ACCESSIBILITY' }),
      el('div', { style: { display: 'flex', gap: '6px', flexWrap: 'wrap' } }, [
        el('button', { className: `ec-btn${touchMode === 'auto' ? ' active' : ''}`, text: 'Touch: Auto', onClick: () => { touchMode = 'auto'; renderSettings(); renderUI(); } }),
        el('button', { className: `ec-btn${touchMode === 'on' ? ' active' : ''}`, text: 'Touch: On', onClick: () => { touchMode = 'on'; renderSettings(); renderUI(); } }),
        el('button', { className: `ec-btn${touchMode === 'off' ? ' active' : ''}`, text: 'Touch: Off', onClick: () => { touchMode = 'off'; releaseAllTouch(); renderSettings(); renderUI(); } }),
        el('button', { className: `ec-btn${shakeEnabled ? ' active' : ''}`, text: shakeEnabled ? 'Shake: On' : 'Shake: Off', onClick: () => { shakeEnabled = !shakeEnabled; renderSettings(); } }),
        el('button', { className: `ec-btn${lowFlash ? ' active' : ''}`, text: lowFlash ? 'Low-Flash: On' : 'Low-Flash: Off', onClick: () => { lowFlash = !lowFlash; renderSettings(); } }),
      ]),
      el('div', { style: { fontSize: '11px', color: '#b8aa92' }, text: 'Player Name' }),
      nameInput,
      el('div', { style: { fontSize: '11px', color: '#b8aa92' }, text: 'Playtest Key (memory only · never saved)' }),
      keyInput,
    );
  }

  function renderChat() {
    if (!dom.chatLog) return;
    dom.chatLog.innerHTML = '';
    for (const m of chatMessages.slice(-40)) {
      dom.chatLog.append(el('div', {}, [
        el('span', { text: `${m.name}: `, style: { color: SLOT_COLORS[(m.slot - 1) % 4], fontWeight: '700' } }),
        el('span', { text: m.text }),
      ]));
    }
    if (chatStatus) dom.chatLog.append(el('div', { text: chatStatus, style: { fontSize: '11px', color: '#b8aa92' } }));
    dom.chatLog.scrollTop = dom.chatLog.scrollHeight;
  }

  function sendChatMessage(raw) {
    const text = String(raw || '').trim().slice(0, 200);
    if (!text) return;
    chatMessages.push({ slot: localSlot, name: playerName, text });
    if (chatMessages.length > 100) chatMessages.shift();
    renderChat();
  }

  async function postLobby(payload) {
    if (playtestKey.length < 8) return { error: 'Enter a valid playtest key (8–128 chars) in Settings first.' };
    try {
      const resp = await fetch(LOBBY_ENDPOINT, {
        method: 'POST',
        headers: { Authorization: `Bearer ${playtestKey}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ version: 1, retryCapable: true, ...payload }),
      });
      const json = await resp.json().catch(() => ({}));
      if (!resp.ok) return { error: `Room error (HTTP ${resp.status} · ${json.error || 'unknown'})` };
      return json;
    } catch {
      return { error: 'Room service unreachable.' };
    }
  }

  function randomHex32() {
    const buf = new Uint8Array(16);
    crypto.getRandomValues(buf);
    return Array.from(buf, (b) => b.toString(16).padStart(2, '0')).join('');
  }

  async function refreshRooms() {
    const r = await postLobby({ action: 'list' });
    if (r.error) { roomStatus = r.error; openRooms = []; }
    else { openRooms = Array.isArray(r.rooms) ? r.rooms : []; roomStatus = openRooms.length ? 'Select a room or create one.' : 'No open rooms · create yours.'; }
    renderLobby();
  }

  function renderLobby() {
    if (!dom.lobbyBody) return;
    dom.lobbyBody.innerHTML = '';
    const keyInput = el('input', { className: 'ec-input', type: 'password', autocomplete: 'off', placeholder: 'Playtest key (memory only)', value: playtestKey });
    keyInput.addEventListener('input', () => { playtestKey = keyInput.value.trim(); });
    const roomInput = el('input', { className: 'ec-input', maxlength: '8', placeholder: 'Room ID (8 hex chars)', value: prefillRoom });
    dom.lobbyBody.append(
      el('div', { style: { fontSize: '12px', color: '#b8aa92' }, text: roomStatus }),
      keyInput,
      el('div', { className: 'ec-grid2' }, [
        el('button', { className: 'ec-btn primary', text: 'Create 4P Room', onClick: async () => {
          seat = randomHex32();
          const res = await postLobby({ action: 'create', name: `${playerName.slice(0, 18)} Party`, seat, maxPlayers: 4, mode: playMode });
          if (res.error) roomStatus = res.error;
          else { roomId = res.id; netRole = 'host'; initCore(1, 1, stageIndex); roomStatus = `Room ${roomId} created (host P1). Waiting for players…`; }
          renderLobby();
        } }),
        el('button', { className: 'ec-btn', text: 'Refresh List', onClick: refreshRooms }),
      ]),
      el('div', { style: { display: 'flex', gap: '6px' } }, [
        roomInput,
        el('button', { className: 'ec-btn', text: 'Join ID', onClick: async () => {
          const rid = roomInput.value.trim().toUpperCase();
          if (!/^[A-F0-9]{8}$/.test(rid)) { roomStatus = 'Enter an 8-hex-char Room ID.'; renderLobby(); return; }
          seat = randomHex32();
          const res = await postLobby({ action: 'join', id: rid, seat, controllerOnly: isControllerSuppressed() });
          if (res.error) roomStatus = res.error;
          else { roomId = rid; netRole = 'client'; initCore(2, res.slot || 2, stageIndex); roomStatus = `Joined ${rid} as P${res.slot || 2}.`; }
          renderLobby();
        } }),
      ]),
    );
    for (const r of openRooms) {
      dom.lobbyBody.append(el('button', {
        className: 'ec-btn',
        text: `Join ${r.id} · ${r.players}/${r.capacity || 4} · ${r.mode === 'shared_screen' ? 'TV' : 'Direct'} · ${r.name}`,
        onClick: async () => {
          seat = randomHex32();
          const res = await postLobby({ action: 'join', id: r.id, seat, controllerOnly: isControllerSuppressed() });
          if (res.error) roomStatus = res.error;
          else { roomId = r.id; netRole = 'client'; initCore(2, res.slot || 2, stageIndex); roomStatus = `Joined ${r.id} as P${res.slot || 2}.`; }
          renderLobby();
        },
      }));
    }
    if (roomId) {
      dom.lobbyBody.append(el('button', { className: 'ec-btn', text: `Leave ${roomId}`, onClick: async () => {
        await postLobby({ action: 'leave', id: roomId, seat });
        roomId = ''; seat = ''; netRole = 'solo'; initCore(1, 1, stageIndex); roomStatus = 'Left room.'; renderLobby();
      } }));
    }
  }

  function frame(now) {
    if (!active) return;
    const dt = Math.min(0.05, Math.max(0, (now - (lastFrameMs || now)) / 1000));
    lastFrameMs = now;
    clockSec += dt;
    if (screen === 'playing' || screen === 'controller') {
      tickAcc += dt;
      while (tickAcc >= 1 / 60) {
        stepSim();
        tickAcc -= 1 / 60;
      }
      if (simTick % 3 === 0) renderUI();
    }
    renderWorld(dt);
    rafId = requestAnimationFrame(frame);
  }

  function start(opts = {}) {
    if (active) return snapshot();
    coreApi = globalThis.EmberCoreV2Web || null;
    if (!coreApi) throw new Error('EmberCoreV2Web is required for 2D fallback mode.');
    reason = String(opts.reason || 'no_webgl2');
    canvas = opts.canvas || document.getElementById('canvas');
    if (!canvas) { canvas = el('canvas', { id: 'canvas' }); document.body.prepend(canvas); }
    ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('Canvas 2D context unavailable.');

    const params = new URLSearchParams(globalThis.location?.search || '');
    touchDetected = !!globalThis.matchMedia?.('(pointer: coarse)').matches || (navigator.maxTouchPoints || 0) > 0;
    touchParam = (params.get('touch') || '').toLowerCase();
    const r = (params.get('room') || '').toUpperCase();
    if (/^[A-F0-9]{8}$/.test(r)) prefillRoom = r;
    if (params.get('controller') === '1' || params.get('controller') === 'true') {
      playMode = 'shared_screen';
      sharedRole = 'controller';
    }

    active = true;
    resizeCanvas();
    initCore(1, 1, 0);
    buildUI();
    screen = isControllerSuppressed() ? 'controller' : 'title';
    renderUI();

    window.addEventListener('resize', () => { releaseAllTouch(); resizeCanvas(); });
    window.addEventListener('blur', releaseAllTouch);
    document.addEventListener('visibilitychange', () => { if (document.hidden) releaseAllTouch(); });
    window.addEventListener('keydown', (e) => {
      if (document.activeElement && ['INPUT', 'TEXTAREA'].includes(document.activeElement.tagName)) return;
      if (e.code === 'KeyQ' || e.code === 'BracketLeft') { weaponId = (weaponId + 59) % 60; renderUI(); return; }
      if (e.code === 'KeyE' || e.code === 'BracketRight') { weaponId = (weaponId + 1) % 60; renderUI(); return; }
      if (e.code === 'Enter' && (screen === 'playing' || screen === 'controller')) { chatOpen = true; renderChat(); renderUI(); dom.chatInput?.focus(); e.preventDefault(); return; }
      if (['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Space'].includes(e.code)) e.preventDefault();
      keys.add(e.code);
    });
    window.addEventListener('keyup', (e) => keys.delete(e.code));

    lastFrameMs = performance.now();
    rafId = requestAnimationFrame(frame);
    return snapshot();
  }

  function snapshot() {
    return Object.freeze({
      active,
      reason,
      screen,
      playMode,
      sharedRole,
      worldRenderSuppressed: isControllerSuppressed(),
      stageIndex,
      heroClass,
      weaponId,
      weaponCount: WEAPONS.length,
      tick: simTick,
      players: lastPlayers.length,
      enemies: lastEnemies.length,
      projectiles: lastProjectiles.length,
    });
  }

  globalThis.EmberCanvas2DFallback = Object.freeze({
    start,
    isActive: () => active,
    snapshot,
  });
})();
