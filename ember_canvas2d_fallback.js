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
  let keyVerified = false;
  let keyError = '';
  let keyBusy = false;
  let heroClass = 0;
  let stageIndex = 0;
  let weaponId = 0;
  let localSlot = 1;
  let netRole = 'solo'; // 'solo' | 'host' | 'client'
  let roomId = '';
  let seat = '';
  let roomMaxPlayers = 4;
  let roomEpoch = 0;
  let roomRoute = 'auto'; // 'auto' | 'relay'
  let roomRetrySupported = false;
  let roomConnStatus = 'Idle';
  let peerEstablished = false;
  let roomPeers = new Map();
  let lastLobbyPeers = [];
  let guestPc = null;
  let guestGameChan = null;
  let guestOrderedChan = null;
  let guestChatChan = null;
  let guestEpoch = 0;
  let guestSig = '';
  let guestAppliedRemote = '';
  let guestPublishing = false;
  let pollTimer = null;
  let syncInFlight = false;
  let dirPollTimer = null;
  let dirInFlight = false;
  let lastIce = null;
  let iceExp = 0;
  let chatOpen = false;
  let arsenalOpen = false;
  let settingsOpen = false;
  let lobbyOpen = false;
  let chatMessages = [];
  let chatStatus = '';
  let roomStatus = 'Enter your playtest key (8–128 chars) to continue.';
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
  let pendingAutoJoinRoom = '';
  let lastPlayers = [];
  let lastEnemies = [];
  let lastStage = {
    width: 3200, height: 720, platforms: [], hazards: [],
    checkpointX: 160, checkpointY: 560, checkpointW: 48, checkpointH: 80, checkpointReached: false,
    portalX: 3040, portalY: 460, portalW: 64, portalH: 100, portalBottom: 560, portalOpen: false,
  };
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
        .ec-weapon-bar.with-touch {
          top: calc(env(safe-area-inset-top,0px) + 126px); bottom: auto;
        }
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
    const rawCpX = coreQ(0, 0, 3) / 1000;
    const rawCpY = coreQ(0, 0, 4) / 1000;
    const cpW = coreQ(0, 0, 29) / 1000 || 48;
    const cpH = coreQ(0, 0, 30) / 1000 || 80;
    const portalX = coreQ(0, 0, 6) / 1000;
    const portalY = coreQ(0, 0, 7) / 1000;
    const portalW = coreQ(0, 0, 27) / 1000 || 64;
    const portalH = coreQ(0, 0, 28) / 1000 || 100;
    lastStage = {
      width: coreQ(0, 0, 11) / 1000 || 3200,
      height: coreQ(0, 0, 12) / 1000 || 720,
      platforms, hazards,
      checkpointX: rawCpX > 0 ? rawCpX : 160,
      checkpointY: rawCpY > 0 ? rawCpY : 560,
      checkpointW: cpW,
      checkpointH: cpH,
      checkpointReached: coreQ(0, 0, 5) !== 0,
      portalX: portalX > 0 ? portalX : 3040,
      portalY: portalY > 0 ? portalY : 460,
      portalW,
      portalH,
      portalBottom: (portalY > 0 ? portalY : 460) + portalH,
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
        hurtTicks: coreQ(2, i, 16), phase: coreQ(2, i, 18),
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

  function framePacket(kind, payloadBytes) {
    const out = new Uint8Array(1 + payloadBytes.length);
    out[0] = kind & 0xFF;
    out.set(payloadBytes, 1);
    return out;
  }

  function sendGameplay(targetSlot, bytes) {
    const framed = framePacket(0x01, bytes);
    if (netRole === 'client' && guestGameChan && guestGameChan.readyState === 'open') {
      try { guestGameChan.send(framed); } catch { /* transient channel close */ }
    } else if (netRole === 'host') {
      for (const [slot, entry] of roomPeers.entries()) {
        if ((targetSlot === 0 || targetSlot === slot) && entry.gameChan && entry.gameChan.readyState === 'open') {
          try { entry.gameChan.send(framed); } catch { /* ignore */ }
        }
      }
    }
  }

  function sendChatPacket(msgObj) {
    const enc = new TextEncoder();
    const body = enc.encode(JSON.stringify(msgObj));
    const framed = framePacket(0x02, body);
    if (netRole === 'client' && guestChatChan && guestChatChan.readyState === 'open') {
      try { guestChatChan.send(framed); } catch { /* ignore */ }
    } else if (netRole === 'host') {
      for (const entry of roomPeers.values()) {
        if (entry.chatChan && entry.chatChan.readyState === 'open') {
          try { entry.chatChan.send(framed); } catch { /* ignore */ }
        }
      }
    }
  }

  function handleIncomingFramed(senderSlot, rawData) {
    let bytes;
    if (rawData instanceof ArrayBuffer) bytes = new Uint8Array(rawData);
    else if (rawData instanceof Uint8Array) bytes = rawData;
    else if (rawData && rawData.buffer) bytes = new Uint8Array(rawData.buffer, rawData.byteOffset || 0, rawData.byteLength || 0);
    else return;
    if (bytes.length < 2) return;
    const tag = bytes[0];
    const body = bytes.subarray(1);
    if (tag === 0x01) {
      receiveGameplay(senderSlot, body);
    } else if (tag === 0x02) {
      try {
        const txt = new TextDecoder().decode(body);
        const obj = JSON.parse(txt);
        const text = String(obj.text ?? obj.message ?? '').trim().slice(0, 200);
        if (!text) return;
        const fromSlot = Number(obj.slot) || senderSlot || 1;
        const name = String(obj.name || `P${fromSlot}`).slice(0, 24);
        chatMessages.push({ slot: fromSlot, name, text });
        if (chatMessages.length > 100) chatMessages.shift();
        renderChat();
        // Host relays chat to other connected guests
        if (netRole === 'host') {
          const relayBytes = framePacket(0x02, body);
          for (const [slot, entry] of roomPeers.entries()) {
            if (slot !== senderSlot && entry.chatChan && entry.chatChan.readyState === 'open') {
              try { entry.chatChan.send(relayBytes); } catch { /* ignore */ }
            }
          }
        }
      } catch { /* ignore malformed chat */ }
    }
  }

  function receiveGameplay(senderSlot, data) {
    const bytes = data instanceof ArrayBuffer ? new Uint8Array(data) : new Uint8Array(data.buffer || data, data.byteOffset || 0, data.byteLength || data.length || 0);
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

    // Platforms (textured stone brick ground + beveled one-way ledges)
    for (const pl of lastStage.platforms) {
      if (pl.kind === 1 || pl.h <= 34) {
        // Beveled one-way wooden/stone bridge platform with brackets
        const pGrad = ctx.createLinearGradient(0, pl.y, 0, pl.y + pl.h);
        pGrad.addColorStop(0, theme.plat);
        pGrad.addColorStop(1, 'rgba(22,18,16,0.92)');
        ctx.fillStyle = pGrad;
        ctx.fillRect(pl.x, pl.y, pl.w, pl.h);
        // Top highlight lip (grass/snow/moss/ember trim)
        ctx.fillStyle = stageIndex === 1 ? 'rgba(224,236,255,0.65)' : stageIndex === 3 ? 'rgba(255,152,78,0.52)' : 'rgba(230,184,92,0.38)';
        ctx.fillRect(pl.x, pl.y, pl.w, 4);
        // Plank / slab joints
        ctx.strokeStyle = 'rgba(0,0,0,0.32)';
        ctx.lineWidth = 1.5;
        for (let bx = pl.x + 28; bx < pl.x + pl.w; bx += 28) {
          ctx.beginPath(); ctx.moveTo(bx, pl.y + 3); ctx.lineTo(bx, pl.y + pl.h); ctx.stroke();
        }
        // Underside brackets
        ctx.fillStyle = 'rgba(18,14,12,0.65)';
        ctx.fillRect(pl.x + 8, pl.y + pl.h, 8, 8);
        ctx.fillRect(pl.x + pl.w - 16, pl.y + pl.h, 8, 8);
        ctx.strokeStyle = 'rgba(0,0,0,0.45)';
        ctx.strokeRect(pl.x, pl.y, pl.w, pl.h);
      } else {
        // Textured stone brick ground
        const gGrad = ctx.createLinearGradient(0, pl.y, 0, pl.y + pl.h);
        gGrad.addColorStop(0, theme.tileBody);
        gGrad.addColorStop(1, '#121012');
        ctx.fillStyle = gGrad;
        ctx.fillRect(pl.x, pl.y, pl.w, pl.h);
        // Staggered stone bricks
        const bh = 22, bw = 44;
        ctx.strokeStyle = 'rgba(0,0,0,0.34)';
        ctx.lineWidth = 1;
        for (let row = 0; row * bh < Math.min(pl.h, 176); row++) {
          const ry = pl.y + 14 + row * bh;
          const off = (row % 2) * (bw * 0.5);
          ctx.beginPath(); ctx.moveTo(pl.x, ry); ctx.lineTo(pl.x + pl.w, ry); ctx.stroke();
          for (let bx = pl.x - off; bx < pl.x + pl.w; bx += bw) {
            if (bx > pl.x) {
              ctx.beginPath(); ctx.moveTo(bx, ry); ctx.lineTo(bx, Math.min(pl.y + pl.h, ry + bh)); ctx.stroke();
            }
          }
          // Subtle brick face sheen on alternating blocks
          if (row < 4) {
            ctx.fillStyle = 'rgba(255,255,255,0.03)';
            for (let bx = pl.x + (row % 2 ? 12 : 34); bx < pl.x + pl.w - 20; bx += bw * 2) {
              ctx.fillRect(bx, ry + 2, bw - 8, bh - 5);
            }
          }
        }
        // Stage-specific top ledge (grass / snow / moss / ember crust)
        ctx.fillStyle = theme.tileTop;
        ctx.fillRect(pl.x, pl.y, pl.w, 15);
        ctx.fillStyle = stageIndex === 0 ? '#789e64' : stageIndex === 1 ? '#dce6f5' : stageIndex === 2 ? '#6f856e' : '#d66838';
        ctx.fillRect(pl.x, pl.y, pl.w, 4);
        // Hanging trim tufts/drifts along ledge edge
        for (let tx = pl.x + 8; tx < pl.x + pl.w - 8; tx += 18) {
          const drop = 4 + ((Math.round(tx) * 7) % 6);
          ctx.fillStyle = stageIndex === 0 ? '#4e6f43' : stageIndex === 1 ? '#b7c7de' : stageIndex === 2 ? '#4d5c50' : '#a13f22';
          ctx.fillRect(tx, pl.y + 4, 8, drop);
        }
      }
    }

    // Hazards (distinct visuals by hz.kind: 0 spikes, 1 acid/lava, 2 timed spikes, 3 flame vent)
    for (const hz of lastStage.hazards) {
      const cx = hz.x + hz.w * 0.5, cy = hz.y + hz.h * 0.5;
      if (hz.kind === 1) {
        // Bubbling acid / molten lava pool
        const isLava = stageIndex === 1 || stageIndex === 3;
        const glow = ctx.createRadialGradient(cx, hz.y, 4, cx, hz.y, Math.max(hz.w * 0.7, 36));
        glow.addColorStop(0, isLava ? 'rgba(255,112,48,0.34)' : 'rgba(96,232,128,0.32)');
        glow.addColorStop(1, 'rgba(0,0,0,0)');
        ctx.fillStyle = glow;
        ctx.fillRect(hz.x - 20, hz.y - 34, hz.w + 40, hz.h + 34);
        const lGrad = ctx.createLinearGradient(0, hz.y, 0, hz.y + hz.h);
        lGrad.addColorStop(0, isLava ? '#ff9438' : '#7ef26d');
        lGrad.addColorStop(0.28, isLava ? '#d93f1e' : '#35a654');
        lGrad.addColorStop(1, isLava ? '#4a120a' : '#143b24');
        ctx.fillStyle = lGrad;
        ctx.fillRect(hz.x, hz.y + 3, hz.w, Math.max(4, hz.h - 3));
        // Animated surface waves & rising bubbles
        ctx.fillStyle = isLava ? '#ffdf8c' : '#d2ffba';
        const bubCount = Math.max(3, Math.floor(hz.w / 18));
        for (let i = 0; i < bubCount; i++) {
          const phase = (clockSec * 1.9 + i * 1.7) % 1;
          const bx = hz.x + 8 + ((i + 0.5) / bubCount) * Math.max(8, hz.w - 16);
          const by = hz.y + 8 - phase * 12;
          const br = 2 + Math.sin(phase * Math.PI) * 3.2;
          ctx.globalAlpha = 1 - phase * 0.7;
          ctx.beginPath(); ctx.arc(bx, by, br, 0, Math.PI * 2); ctx.fill();
        }
        ctx.globalAlpha = 1;
      } else if (hz.kind === 3) {
        // Pulsing flame vent grate + layered fire plumes
        ctx.fillStyle = '#2d282c';
        ctx.fillRect(hz.x, hz.y + hz.h - 10, hz.w, 10);
        ctx.strokeStyle = '#6c646a'; ctx.lineWidth = 1.5;
        ctx.strokeRect(hz.x, hz.y + hz.h - 10, hz.w, 10);
        if (hz.active) {
          const fGrad = ctx.createRadialGradient(cx, hz.y + hz.h * 0.4, 4, cx, hz.y + hz.h * 0.4, Math.max(hz.w, 42));
          fGrad.addColorStop(0, 'rgba(255,152,48,0.42)');
          fGrad.addColorStop(1, 'rgba(0,0,0,0)');
          ctx.fillStyle = fGrad;
          ctx.beginPath(); ctx.arc(cx, hz.y + hz.h * 0.4, Math.max(hz.w, 42), 0, Math.PI * 2); ctx.fill();
          const cols = Math.max(3, Math.round(hz.w / 14));
          for (let i = 0; i < cols; i++) {
            const fx = hz.x + (i + 0.5) * (hz.w / cols);
            const fh = (hz.h + 18) * (0.72 + 0.28 * Math.sin(clockSec * 18 + i * 2.1));
            ctx.fillStyle = '#e84824';
            ctx.beginPath(); ctx.moveTo(fx - 7, hz.y + hz.h - 8); ctx.lineTo(fx, hz.y + hz.h - 8 - fh); ctx.lineTo(fx + 7, hz.y + hz.h - 8); ctx.closePath(); ctx.fill();
            ctx.fillStyle = '#ffd966';
            ctx.beginPath(); ctx.moveTo(fx - 3.5, hz.y + hz.h - 8); ctx.lineTo(fx, hz.y + hz.h - 8 - fh * 0.58); ctx.lineTo(fx + 3.5, hz.y + hz.h - 8); ctx.closePath(); ctx.fill();
          }
        } else {
          ctx.fillStyle = '#8c3d23';
          ctx.fillRect(hz.x + 4, hz.y + hz.h - 9, Math.max(4, hz.w - 8), 3);
        }
      } else {
        // Static (0) & timed retracting (2) iron spikes
        const isTimed = hz.kind === 2;
        const ext = (!isTimed || hz.active) ? 1 : 0.22;
        // Metal mounting plate
        ctx.fillStyle = '#2d2d34';
        ctx.fillRect(hz.x, hz.y + hz.h - 5, hz.w, 5);
        const spikes = Math.max(3, Math.round(hz.w / 14));
        const sw = hz.w / spikes;
        for (let i = 0; i < spikes; i++) {
          const bx = hz.x + i * sw;
          const tipY = hz.y + hz.h - 4 - (hz.h - 4) * ext;
          ctx.fillStyle = hz.active ? '#c8d0dc' : '#6c707a';
          ctx.beginPath();
          ctx.moveTo(bx + 1, hz.y + hz.h - 4);
          ctx.lineTo(bx + sw * 0.5, tipY);
          ctx.lineTo(bx + sw - 1, hz.y + hz.h - 4);
          ctx.closePath();
          ctx.fill();
          // Shaded right facet for 3D chisel look
          ctx.fillStyle = hz.active ? '#6c7585' : '#40444d';
          ctx.beginPath();
          ctx.moveTo(bx + sw * 0.5, tipY);
          ctx.lineTo(bx + sw - 1, hz.y + hz.h - 4);
          ctx.lineTo(bx + sw * 0.5, hz.y + hz.h - 4);
          ctx.closePath();
          ctx.fill();
          if (hz.active && !isTimed) {
            ctx.fillStyle = 'rgba(220,64,48,0.65)';
            ctx.beginPath(); ctx.moveTo(bx + sw * 0.35, tipY + 6); ctx.lineTo(bx + sw * 0.5, tipY); ctx.lineTo(bx + sw * 0.65, tipY + 6); ctx.closePath(); ctx.fill();
          }
        }
      }
    }

    // Checkpoint banner (flush on floor at checkpointY)
    const cpX = lastStage.checkpointX;
    const cpFloor = lastStage.checkpointY;
    const cpWave = Math.sin(clockSec * 5.2) * 3;
    if (lastStage.checkpointReached) {
      const cpGlow = ctx.createRadialGradient(cpX, cpFloor - 54, 4, cpX, cpFloor - 54, 46);
      cpGlow.addColorStop(0, 'rgba(255,212,107,0.42)');
      cpGlow.addColorStop(1, 'rgba(255,212,107,0)');
      ctx.fillStyle = cpGlow;
      ctx.beginPath(); ctx.arc(cpX, cpFloor - 54, 46, 0, Math.PI * 2); ctx.fill();
    }
    ctx.fillStyle = '#3f3a3e';
    ctx.fillRect(cpX - 12, cpFloor - 7, 24, 7);
    ctx.fillStyle = lastStage.checkpointReached ? '#e6c26e' : '#7f92a3';
    ctx.fillRect(cpX - 3, cpFloor - 62, 6, 56);
    ctx.fillStyle = lastStage.checkpointReached ? '#e66c28' : '#7a3333';
    ctx.beginPath();
    ctx.moveTo(cpX + 3, cpFloor - 59);
    ctx.lineTo(cpX + 30, cpFloor - 52 + cpWave);
    ctx.lineTo(cpX + 24, cpFloor - 41 + cpWave * 0.7);
    ctx.lineTo(cpX + 3, cpFloor - 38);
    ctx.closePath();
    ctx.fill();
    ctx.fillStyle = lastStage.checkpointReached ? '#ffe999' : '#aebcc9';
    ctx.beginPath(); ctx.arc(cpX, cpFloor - 64, 4.5, 0, Math.PI * 2); ctx.fill();

    // Stage portal (anchored flush on floor at portalBottom = portalY + portalH)
    const pW = lastStage.portalW || 64;
    const pH = lastStage.portalH || 100;
    const pBottom = lastStage.portalBottom ?? (lastStage.portalY + pH);
    const pCX = lastStage.portalX + pW * 0.5;
    const pCY = pBottom - pH * 0.5;
    const pulse = 1 + 0.1 * Math.sin(clockSec * 4);
    // Atmospheric portal light pool
    const ptGlow = ctx.createRadialGradient(pCX, pCY, 6, pCX, pCY, 68 * pulse);
    ptGlow.addColorStop(0, lastStage.portalOpen ? theme.torch : 'rgba(130,140,160,0.28)');
    ptGlow.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.globalAlpha = lastStage.portalOpen ? 0.34 : 0.14;
    ctx.fillStyle = ptGlow;
    ctx.beginPath(); ctx.arc(pCX, pCY, 68 * pulse, 0, Math.PI * 2); ctx.fill();
    ctx.globalAlpha = 1;
    // Stone plinth & arch frame
    ctx.fillStyle = '#36323c';
    ctx.fillRect(pCX - pW * 0.56, pBottom - 10, pW * 1.12, 10);
    ctx.strokeStyle = '#5c5566';
    ctx.lineWidth = 7;
    ctx.beginPath();
    ctx.ellipse(pCX, pBottom - pH * 0.46, pW * 0.42, pH * 0.42, 0, Math.PI, Math.PI * 2);
    ctx.stroke();
    ctx.fillStyle = '#484252';
    ctx.fillRect(pCX - pW * 0.48, pBottom - pH * 0.46, 9, pH * 0.46 - 8);
    ctx.fillRect(pCX + pW * 0.48 - 9, pBottom - pH * 0.46, 9, pH * 0.46 - 8);
    // Inner energy vortex
    ctx.globalAlpha = lastStage.portalOpen ? 0.92 : 0.36;
    ctx.fillStyle = theme.torch;
    ctx.beginPath(); ctx.ellipse(pCX, pCY, pW * 0.31 * pulse, pH * 0.38, 0, 0, Math.PI * 2); ctx.fill();
    ctx.globalAlpha = lastStage.portalOpen ? 0.85 : 0.25;
    ctx.strokeStyle = '#ffffff'; ctx.lineWidth = 2.5;
    ctx.beginPath(); ctx.ellipse(pCX, pCY, pW * 0.18, pH * 0.26, Math.sin(clockSec * 2) * 0.2, 0, Math.PI * 2); ctx.stroke();
    ctx.globalAlpha = 1;

    // Enemies (all 5 distinct archetypes with hurt flash, windup telegraph, trailing HP & poise)
    const warnLeft = [], warnRight = [];
    const vl = camX - viewW * 0.5, vr = camX + viewW * 0.5;
    for (const en of lastEnemies) {
      if (!en.alive) continue;
      if (en.warnTicks > 0 && (en.x < vl || en.x > vr)) {
        (en.x < vl ? warnLeft : warnRight).push(en.y);
      }
      const fl = Math.max(0, (enemyFlash.get(en.id) || 0) - dt);
      enemyFlash.set(en.id, fl);
      const isHurtFlash = fl > 0 || (en.hurtTicks || 0) > 0;
      const isWindup = en.fsm === 3;
      const tr = Math.max(en.hp, (enemyTrail.get(en.id) || en.hp) - en.maxHp * dt * 1.1);
      enemyTrail.set(en.id, tr);

      const isBoss = en.archetype === 4;
      const isBrute = en.archetype === 2;
      const bw = en.w, bh = en.h;
      const f = en.facing >= 0 ? 1 : -1;
      const walkBob = Math.sin(clockSec * 9 + en.id * 1.3) * 2.5;
      ctx.save();
      ctx.translate(en.x, en.y);

      // Amber windup telegraph (#fsm == 3)
      if (isWindup) {
        ctx.save();
        ctx.strokeStyle = '#ffbb38';
        ctx.fillStyle = 'rgba(255,176,40,0.18)';
        ctx.lineWidth = 2.5;
        ctx.beginPath(); ctx.ellipse(0, -bh * 0.5, bw * 0.72, bh * 0.62, 0, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        // Exclamation / flash spark above head
        ctx.fillStyle = '#ffe169';
        ctx.fillRect(-2, -bh - 32, 4, 10);
        ctx.fillRect(-2, -bh - 20, 4, 4);
        ctx.restore();
      }

      if (en.archetype === 1) {
        // Winged Drone
        const flap = Math.sin(clockSec * 16 + en.id) * 9;
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#4f3a7a';
        ctx.beginPath(); ctx.moveTo(-6, -bh * 0.55); ctx.lineTo(-bw * 0.85, -bh * 0.9 + flap); ctx.lineTo(-bw * 0.45, -bh * 0.25); ctx.closePath(); ctx.fill();
        ctx.beginPath(); ctx.moveTo(6, -bh * 0.55); ctx.lineTo(bw * 0.85, -bh * 0.9 + flap); ctx.lineTo(bw * 0.45, -bh * 0.25); ctx.closePath(); ctx.fill();
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#7e5cc7';
        ctx.beginPath(); ctx.ellipse(0, -bh * 0.5, bw * 0.48, bh * 0.34, 0, 0, Math.PI * 2); ctx.fill();
        ctx.fillStyle = isWindup ? '#ffcf48' : '#ff5e6c';
        ctx.beginPath(); ctx.arc(f * 6, -bh * 0.52, 5.5, 0, Math.PI * 2); ctx.fill();
        ctx.fillStyle = '#fff3d6';
        ctx.beginPath(); ctx.arc(f * 7, -bh * 0.54, 2, 0, Math.PI * 2); ctx.fill();
      } else if (en.archetype === 2) {
        // Horned Flaming Brute
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#3a221d';
        ctx.fillRect(-bw * 0.38, -16, 11, 16);
        ctx.fillRect(bw * 0.38 - 11, -16, 11, 16);
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#a83e22';
        ctx.fillRect(-bw * 0.52, -bh + 14 + walkBob * 0.5, bw * 1.04, bh - 26);
        // Ember core cracks
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#ff9b38';
        ctx.fillRect(-bw * 0.2, -bh * 0.62, bw * 0.4, 5);
        ctx.fillRect(-bw * 0.1, -bh * 0.48, bw * 0.2, 4);
        // Head & curved horns
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#7d2a1b';
        ctx.fillRect(-bw * 0.28, -bh + 2, bw * 0.56, 18);
        ctx.fillStyle = '#d9c5a0';
        ctx.beginPath(); ctx.moveTo(-bw * 0.24, -bh + 6); ctx.lineTo(-bw * 0.52, -bh - 10); ctx.lineTo(-bw * 0.12, -bh + 2); ctx.closePath(); ctx.fill();
        ctx.beginPath(); ctx.moveTo(bw * 0.24, -bh + 6); ctx.lineTo(bw * 0.52, -bh - 10); ctx.lineTo(bw * 0.12, -bh + 2); ctx.closePath(); ctx.fill();
        // Glowing magma eyes & fists
        ctx.fillStyle = '#ffd24d';
        ctx.fillRect(f * 5 - 3, -bh + 8, 6, 4);
        ctx.fillStyle = '#ff7b29';
        ctx.fillRect(f * bw * 0.42 - 6, -bh * 0.45 + (isWindup ? -14 : 0), 12, 12);
      } else if (en.archetype === 3) {
        // Hooded Caster / Necromancer
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#263a42';
        ctx.beginPath(); ctx.moveTo(-bw * 0.45, 0); ctx.lineTo(-bw * 0.28, -bh + 14); ctx.lineTo(bw * 0.28, -bh + 14); ctx.lineTo(bw * 0.45, 0); ctx.closePath(); ctx.fill();
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#3d6e6c';
        ctx.beginPath(); ctx.moveTo(-bw * 0.3, -bh + 18); ctx.lineTo(0, -bh - 4); ctx.lineTo(bw * 0.3, -bh + 18); ctx.closePath(); ctx.fill();
        // Skull mask & glowing eyes
        ctx.fillStyle = '#e4dfd3';
        ctx.fillRect(-7, -bh + 12, 14, 12);
        ctx.fillStyle = isWindup ? '#ffcf48' : '#7ef2df';
        ctx.fillRect(f * 2 - 2, -bh + 16, 4, 3);
        // Staff + floating orb
        ctx.fillStyle = '#6c5240';
        ctx.fillRect(f * 16, -bh + 6, 4, bh - 8);
        ctx.fillStyle = isWindup ? '#ffcf48' : '#7ff5e6';
        ctx.beginPath(); ctx.arc(f * 18, -bh + 2 + Math.sin(clockSec * 6) * 2, 5.5, 0, Math.PI * 2); ctx.fill();
      } else if (isBoss) {
        // Crowned multi-phase Boss
        const phaseCol = en.phase >= 3 ? '#c92e4e' : en.phase === 2 ? '#a8346a' : '#8f2e42';
        if (en.phase >= 2) {
          ctx.fillStyle = en.phase >= 3 ? 'rgba(255,90,60,0.22)' : 'rgba(186,96,255,0.2)';
          ctx.beginPath(); ctx.ellipse(0, -bh * 0.52, bw * 0.78, bh * 0.62, 0, 0, Math.PI * 2); ctx.fill();
        }
        // Cape
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#2d1624';
        ctx.fillRect(-bw * 0.56, -bh + 22, bw * 1.12, bh - 26);
        // Armored body
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : phaseCol;
        ctx.fillRect(-bw * 0.44, -bh + 18, bw * 0.88, bh - 22);
        // Floating pauldrons
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#d4a648';
        ctx.fillRect(-bw * 0.62, -bh + 18 + walkBob * 0.4, 16, 16);
        ctx.fillRect(bw * 0.62 - 16, -bh + 18 - walkBob * 0.4, 16, 16);
        // Helm & ornate crown
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#402634';
        ctx.fillRect(-bw * 0.26, -bh + 2, bw * 0.52, 20);
        ctx.fillStyle = '#ffd46b';
        ctx.beginPath();
        ctx.moveTo(-bw * 0.28, -bh + 4); ctx.lineTo(-bw * 0.28, -bh - 12);
        ctx.lineTo(-bw * 0.12, -bh - 2); ctx.lineTo(0, -bh - 16);
        ctx.lineTo(bw * 0.12, -bh - 2); ctx.lineTo(bw * 0.28, -bh - 12);
        ctx.lineTo(bw * 0.28, -bh + 4); ctx.closePath(); ctx.fill();
        ctx.fillStyle = isWindup ? '#ffea66' : '#ff7b47';
        ctx.fillRect(f * 6 - 5, -bh + 10, 10, 4);
        // Greatblade
        ctx.fillStyle = '#dfe6f2';
        ctx.fillRect(f * (bw * 0.48) - (f < 0 ? 10 : 0), -bh * 0.72 + (isWindup ? -18 : 0), 10, bh * 0.68);
      } else {
        // Armored Orc Walker (0)
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#404842';
        ctx.fillRect(-10, -14 + walkBob * 0.5, 8, 14);
        ctx.fillRect(2, -14 - walkBob * 0.5, 8, 14);
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#5e7e67';
        ctx.fillRect(-bw * 0.42, -bh + 16, bw * 0.84, bh - 28);
        // Leather belt & pauldron
        ctx.fillStyle = '#4a3525';
        ctx.fillRect(-bw * 0.42, -bh * 0.36, bw * 0.84, 5);
        ctx.fillStyle = '#6c7480';
        ctx.fillRect(-bw * 0.48, -bh + 16, 12, 10);
        // Orc head, tusks & eye
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : '#7ea884';
        ctx.fillRect(-11, -bh + 2, 22, 16);
        ctx.fillStyle = '#f2ead7';
        ctx.fillRect(f * 6, -bh + 14, 3, 4);
        ctx.fillStyle = '#ff6b4a';
        ctx.fillRect(f * 4 - 2, -bh + 8, 5, 3);
        // Iron axe
        ctx.fillStyle = '#8b95a5';
        ctx.fillRect(f * 14, -bh + 14 + (isWindup ? -10 : 0), 6, 20);
      }

      // Trailing gold HP bar (#124)
      const hbw = isBoss ? 88 : isBrute ? 62 : 44, hby = -bh - 14;
      ctx.fillStyle = 'rgba(22,14,25,0.88)'; ctx.fillRect(-hbw * 0.5 - 1, hby - 1, hbw + 2, 7);
      ctx.fillStyle = '#f5b947'; ctx.fillRect(-hbw * 0.5, hby, hbw * Math.max(0, Math.min(1, tr / en.maxHp)), 5);
      ctx.fillStyle = isBoss ? '#ff6e4a' : '#e05353'; ctx.fillRect(-hbw * 0.5, hby, hbw * Math.max(0, Math.min(1, en.hp / en.maxHp)), 5);
      if (isBoss || isBrute) {
        const pm = Math.max(1, en.poiseMax || 1);
        ctx.fillStyle = en.staggerTicks > 0 ? '#ffdd55' : '#77c7ff';
        ctx.fillRect(-hbw * 0.5, hby + 7, hbw * Math.max(0, Math.min(1, en.poise / pm)), 3);
      }
      ctx.restore();
    }

    // Heroes (layered multi-part art for Knight, Mage, Rogue, Saber)
    for (const p of lastPlayers) {
      const hc = p.heroClass % 4;
      const h = HEROES[hc] || HEROES[0];
      const rim = SLOT_COLORS[(p.slot - 1) % 4] || '#ffd46b';
      const f = p.facing >= 0 ? 1 : -1;
      const moving = Math.abs(p.vx) > 0.3 && p.grounded;
      const stride = moving ? Math.sin(clockSec * 16) * 6 : 0;
      const bob = moving ? Math.abs(Math.cos(clockSec * 16)) * -3 : Math.sin(clockSec * 3.5) * -1;
      const sxS = p.grounded ? 1 : 0.89, syS = p.grounded ? 1 : 1.11;
      const atk = p.attackTicks > 0;
      ctx.save();
      ctx.translate(p.x, p.y);
      if (!p.alive) ctx.globalAlpha = 0.38;
      // Ground shadow
      if (p.grounded) {
        ctx.fillStyle = 'rgba(0,0,0,0.3)';
        ctx.beginPath(); ctx.ellipse(0, -1, 15, 4, 0, 0, Math.PI * 2); ctx.fill();
      }
      ctx.scale(sxS, syS);

      // Flowing cape / scarf behind hero
      const sway = Math.sin(clockSec * 8 + p.slot) * 3 + (moving ? -f * 6 : 0);
      ctx.fillStyle = h.cape;
      ctx.beginPath();
      ctx.moveTo(-f * 4, -44 + bob);
      ctx.lineTo(-f * 18 + sway, -12 + bob);
      ctx.lineTo(-f * 2, -16 + bob);
      ctx.closePath();
      ctx.fill();

      // Animated boots / legs
      ctx.fillStyle = '#2c2628';
      ctx.fillRect(-8 + stride * 0.6, -14, 7, 14);
      ctx.fillRect(1 - stride * 0.6, -14, 7, 14);

      if (hc === 0) {
        // Knight: plate cuirass, horned steel helm, shield, broadsword
        ctx.fillStyle = '#8b95a5';
        ctx.fillRect(-12, -44 + bob, 24, 30);
        ctx.fillStyle = '#cbd4e2';
        ctx.fillRect(-8, -42 + bob, 16, 12);
        // Helm & horns
        ctx.fillStyle = '#9aa4b4';
        ctx.fillRect(-10, -61 + bob, 20, 18);
        ctx.fillStyle = '#1b1d24';
        ctx.fillRect(f * 2 - 4, -55 + bob, 8, 4);
        ctx.fillStyle = '#e8dec5';
        ctx.beginPath(); ctx.moveTo(-8, -59 + bob); ctx.lineTo(-16, -70 + bob); ctx.lineTo(-4, -61 + bob); ctx.closePath(); ctx.fill();
        ctx.beginPath(); ctx.moveTo(8, -59 + bob); ctx.lineTo(16, -70 + bob); ctx.lineTo(4, -61 + bob); ctx.closePath(); ctx.fill();
        // Heater shield
        ctx.fillStyle = '#b03e2c';
        ctx.fillRect(-f * 14 - 4, -38 + bob, 8, 18);
        ctx.strokeStyle = '#e8b954'; ctx.lineWidth = 1.5;
        ctx.strokeRect(-f * 14 - 4, -38 + bob, 8, 18);
        // Broadsword
        ctx.fillStyle = '#e8eef5';
        if (atk) ctx.fillRect(f > 0 ? 12 : -36, -34 + bob, 24, 6);
        else ctx.fillRect(f > 0 ? 11 : -16, -42 + bob, 5, 24);
      } else if (hc === 1) {
        // Mage: flowing arcane robe, pointed hat, glowing crystal staff
        ctx.fillStyle = '#2d4b8a';
        ctx.beginPath(); ctx.moveTo(-14, -4 + bob * 0.4); ctx.lineTo(-10, -44 + bob); ctx.lineTo(10, -44 + bob); ctx.lineTo(14, -4 + bob * 0.4); ctx.closePath(); ctx.fill();
        ctx.fillStyle = '#68c4d8';
        ctx.fillRect(-10, -28 + bob, 20, 4);
        // Face & pointed hat
        ctx.fillStyle = '#f0d8be';
        ctx.fillRect(-8, -57 + bob, 16, 14);
        ctx.fillStyle = '#233b6e';
        ctx.fillRect(-16, -59 + bob, 32, 5);
        ctx.beginPath(); ctx.moveTo(-11, -59 + bob); ctx.lineTo(0, -78 + bob); ctx.lineTo(11, -59 + bob); ctx.closePath(); ctx.fill();
        // Glowing crystal staff
        ctx.fillStyle = '#6e4e35';
        ctx.fillRect(f * 14, -56 + bob, 4, 48);
        ctx.fillStyle = '#7ef6ff';
        ctx.beginPath(); ctx.arc(f * 16, -58 + bob, atk ? 7 : 5, 0, Math.PI * 2); ctx.fill();
        if (atk) {
          ctx.strokeStyle = 'rgba(104,196,216,0.75)'; ctx.lineWidth = 2.5;
          ctx.beginPath(); ctx.arc(f * 16, -58 + bob, 14, 0, Math.PI * 2); ctx.stroke();
        }
      } else if (hc === 2) {
        // Rogue: leather tunic, dark hood, scarf, twin daggers
        ctx.fillStyle = '#3c3138';
        ctx.fillRect(-11, -44 + bob, 22, 30);
        ctx.fillStyle = '#e07b5a';
        ctx.fillRect(-11, -44 + bob, 22, 6);
        // Head & pointed hood
        ctx.fillStyle = '#f0d8be';
        ctx.fillRect(-7, -56 + bob, 14, 12);
        ctx.fillStyle = '#2e2630';
        ctx.beginPath(); ctx.moveTo(-11, -46 + bob); ctx.lineTo(-9, -64 + bob); ctx.lineTo(10, -61 + bob); ctx.lineTo(9, -48 + bob); ctx.closePath(); ctx.fill();
        // Twin curved daggers
        ctx.fillStyle = '#dce6f2';
        ctx.fillRect(f > 0 ? 11 : -23, -34 + bob + (atk ? -4 : 0), 12, 4);
        ctx.fillRect(f > 0 ? -18 : 6, -28 + bob, 12, 4);
      } else {
        // Saber: sleek visor helm, armored mantle, glowing energy blade
        ctx.fillStyle = '#2a5954';
        ctx.fillRect(-11, -44 + bob, 22, 30);
        ctx.fillStyle = '#8cd47e';
        ctx.fillRect(-11, -42 + bob, 22, 5);
        // Visor helm & crest fin
        ctx.fillStyle = '#39464d';
        ctx.fillRect(-9, -60 + bob, 18, 17);
        ctx.fillStyle = '#9ef58e';
        ctx.fillRect(f * 2 - 5, -54 + bob, 10, 4);
        ctx.fillStyle = '#8cd47e';
        ctx.beginPath(); ctx.moveTo(-2, -60 + bob); ctx.lineTo(-f * 8, -71 + bob); ctx.lineTo(4, -60 + bob); ctx.closePath(); ctx.fill();
        // Energy blade
        ctx.fillStyle = '#c8ffd1';
        ctx.shadowColor = '#8cd47e';
        ctx.shadowBlur = lowFlash ? 0 : 8;
        if (atk) ctx.fillRect(f > 0 ? 12 : -40, -34 + bob, 28, 5);
        else ctx.fillRect(f > 0 ? 12 : -16, -48 + bob, 4, 28);
        ctx.shadowBlur = 0;
      }

      // Subtle slot rim outline at feet & attack arc
      ctx.strokeStyle = rim; ctx.lineWidth = 2;
      ctx.beginPath(); ctx.ellipse(0, -1, 14, 3.5, 0, 0, Math.PI * 2); ctx.stroke();
      if (atk) {
        ctx.strokeStyle = h.color; ctx.lineWidth = 3.5;
        ctx.beginPath(); ctx.arc(f * 12, -30 + bob, 34, f >= 0 ? -1.1 : 2.0, f >= 0 ? 0.7 : 4.1); ctx.stroke();
      }
      if (p.slot === localSlot && netRole !== 'solo') {
        ctx.fillStyle = rim;
        ctx.beginPath(); ctx.moveTo(-6, -82); ctx.lineTo(6, -82); ctx.lineTo(0, -74); ctx.closePath(); ctx.fill();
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
          el('button', { className: 'ec-btn', text: 'Private Rooms', onClick: () => { openLobbyModal(); } }),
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
    dom.lobbyTitle = el('div', { style: { fontSize: '18px', fontWeight: '700', color: '#e6b85c' }, text: 'Private Rooms' });
    dom.lobbyCloseBtn = el('button', { className: 'ec-btn', text: 'Close', onClick: () => { closeLobbyModal(); } });
    dom.lobbyBody = el('div', { style: { display: 'flex', flexDirection: 'column', gap: '8px' } });
    dom.lobbyOverlay = el('div', { className: 'ec-overlay', style: { display: 'none' } }, [
      el('div', { className: 'ec-card' }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '6px', gap: '8px' } }, [
          dom.lobbyTitle,
          dom.lobbyCloseBtn,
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
    keyInput.addEventListener('input', () => {
      const next = keyInput.value.trim();
      if (next !== playtestKey) { playtestKey = next; keyVerified = false; keyError = ''; }
    });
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
    const msg = { slot: localSlot, name: playerName, text };
    chatMessages.push(msg);
    if (chatMessages.length > 100) chatMessages.shift();
    if (netRole !== 'solo') sendChatPacket(msg);
    renderChat();
  }

  function encodeSignalEnvelope(obj) {
    const json = JSON.stringify(obj);
    const bytes = new TextEncoder().encode(json);
    let bin = '';
    for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin);
  }

  function decodeSignalEnvelope(code) {
    if (typeof code !== 'string') return null;
    const trimmed = code.trim();
    if (!trimmed || trimmed.length > 65536 || trimmed.length % 4 !== 0) return null;
    if (!/^[A-Za-z0-9+/]+={0,2}$/.test(trimmed)) return null;
    try {
      const bin = atob(trimmed);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      const data = JSON.parse(new TextDecoder().decode(bytes));
      if (!data || typeof data !== 'object') return null;
      if (data.game !== 'ember-coop' || data.version !== 2 || data.protocol !== 3) return null;
      if (data.type !== 'offer' && data.type !== 'answer') return null;
      if (typeof data.session !== 'string' || !/^[0-9a-f]{32}$/.test(data.session)) return null;
      if (typeof data.sdp !== 'string' || !data.sdp.startsWith('v=0') || data.sdp.length > 32768) return null;
      if (!Array.isArray(data.ice) || !data.ice.length || data.ice.length > 64) return null;
      for (const c of data.ice) {
        if (!Array.isArray(c) || c.length !== 3) return null;
        if (typeof c[0] !== 'string' || c[0].length > 256) return null;
        if (typeof c[1] !== 'number' || !Number.isInteger(c[1]) || c[1] < 0 || c[1] > 65535) return null;
        if (typeof c[2] !== 'string' || !c[2].startsWith('candidate:') || c[2].length > 4096) return null;
      }
      return data;
    } catch {
      return null;
    }
  }

  async function postLobby(payload) {
    if (playtestKey.length < 8) return { status: 0, code: 'missing_key', error: 'Enter a valid playtest key (8–128 chars).' };
    try {
      const resp = await fetch(LOBBY_ENDPOINT, {
        method: 'POST',
        headers: { Authorization: `Bearer ${playtestKey}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ version: 1, retryCapable: true, ...payload }),
      });
      const json = await resp.json().catch(() => ({}));
      if (!resp.ok) {
        const code = typeof json.error === 'string' ? json.error : 'unknown_error';
        return { status: resp.status, code, error: `Room error (HTTP ${resp.status} · ${code})` };
      }
      return { status: resp.status, ...json };
    } catch {
      return { status: 0, code: 'unreachable', error: 'Room service unreachable.' };
    }
  }

  async function fetchIceServers(force = false) {
    const now = Date.now();
    if (!force && lastIce && now < iceExp - 30000) return lastIce;
    try {
      // /v1/ice CORS preflight only allows Authorization (no Content-Type).
      const resp = await fetch(ICE_ENDPOINT, {
        method: 'POST',
        headers: { Authorization: `Bearer ${playtestKey}` },
      });
      if (!resp.ok) return null;
      const payload = await resp.json().catch(() => null);
      if (!payload || !Array.isArray(payload.iceServers)) return null;
      const servers = payload.iceServers.filter((s) => s && (Array.isArray(s.urls) ? s.urls.length : typeof s.urls === 'string'));
      if (!servers.length) return null;
      lastIce = servers;
      iceExp = Number(payload.expiresAt) ? Number(payload.expiresAt) * 1000 : now + 300000;
      return lastIce;
    } catch {
      return null;
    }
  }

  function randomHex32() {
    const buf = new Uint8Array(16);
    crypto.getRandomValues(buf);
    return Array.from(buf, (b) => b.toString(16).padStart(2, '0')).join('');
  }

  function stopDirPolling() {
    if (dirPollTimer) { clearInterval(dirPollTimer); dirPollTimer = null; }
  }

  function startDirPolling() {
    stopDirPolling();
    if (!lobbyOpen || !keyVerified || roomId) return;
    dirPollTimer = setInterval(() => {
      if (!lobbyOpen || !keyVerified || roomId) { stopDirPolling(); return; }
      refreshRooms();
    }, 5000);
  }

  function stopSyncPolling() {
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
  }

  function startSyncPolling() {
    stopSyncPolling();
    if (!roomId || !seat) return;
    pollTimer = setInterval(() => {
      if (!roomId || !seat) { stopSyncPolling(); return; }
      syncRoomTick();
    }, 2000);
  }

  function closePeerEntry(entry) {
    if (!entry) return;
    try { entry.gameChan?.close(); } catch { /* ignore */ }
    try { entry.orderedChan?.close(); } catch { /* ignore */ }
    try { entry.chatChan?.close(); } catch { /* ignore */ }
    try { entry.pc?.close(); } catch { /* ignore */ }
  }

  function teardownRtc() {
    for (const entry of roomPeers.values()) closePeerEntry(entry);
    roomPeers.clear();
    try { guestGameChan?.close(); } catch { /* ignore */ }
    try { guestOrderedChan?.close(); } catch { /* ignore */ }
    try { guestChatChan?.close(); } catch { /* ignore */ }
    try { guestPc?.close(); } catch { /* ignore */ }
    guestGameChan = null; guestOrderedChan = null; guestChatChan = null; guestPc = null;
    guestSig = ''; guestAppliedRemote = ''; guestPublishing = false;
  }

  function openLobbyModal() {
    lobbyOpen = true;
    if (keyVerified && !roomId) {
      refreshRooms();
      startDirPolling();
    }
    renderLobby();
    renderUI();
  }

  function closeLobbyModal() {
    lobbyOpen = false;
    stopDirPolling();
    renderUI();
  }

  function changePlaytestKey() {
    stopDirPolling();
    playtestKey = '';
    keyVerified = false;
    keyError = '';
    openRooms = [];
    lastIce = null;
    iceExp = 0;
    roomStatus = 'Enter your playtest key (8–128 chars) to continue.';
    renderLobby();
  }

  async function verifyKeyAndContinue(rawKey) {
    const k = String(rawKey ?? playtestKey).trim();
    playtestKey = k;
    if (k.length < 8 || k.length > 128) {
      keyVerified = false;
      keyError = 'Playtest key must be 8–128 characters.';
      renderLobby();
      return false;
    }
    keyBusy = true;
    keyError = '';
    renderLobby();
    const res = await postLobby({ action: 'list' });
    keyBusy = false;
    if (res.status === 401 || res.status === 403) {
      keyVerified = false;
      keyError = 'Playtest key invalid or expired';
      openRooms = [];
      renderLobby();
      return false;
    }
    if (res.error) {
      keyVerified = false;
      keyError = res.error;
      openRooms = [];
      renderLobby();
      return false;
    }
    keyVerified = true;
    keyError = '';
    openRooms = Array.isArray(res.rooms) ? res.rooms : [];
    roomStatus = openRooms.length ? 'Select an open room or create one.' : 'No open rooms · create yours.';
    if (pendingAutoJoinRoom) {
      const target = pendingAutoJoinRoom;
      pendingAutoJoinRoom = '';
      await joinRoomById(target);
      return true;
    }
    startDirPolling();
    renderLobby();
    return true;
  }

  async function refreshRooms() {
    if (dirInFlight || !keyVerified) return;
    dirInFlight = true;
    const r = await postLobby({ action: 'list' });
    dirInFlight = false;
    if (r.status === 401 || r.status === 403) {
      keyVerified = false;
      keyError = 'Playtest key invalid or expired';
      openRooms = [];
      stopDirPolling();
    } else if (r.error) {
      roomStatus = r.error;
      openRooms = [];
    } else {
      openRooms = Array.isArray(r.rooms) ? r.rooms : [];
      roomStatus = openRooms.length ? 'Select an open room or create one.' : 'No open rooms · create yours.';
    }
    if (lobbyOpen && !roomId) renderLobby();
  }

  function gatherIceEnvelope(pc, type, sessionId) {
    return new Promise((resolve) => {
      const collected = [];
      let settleTimer = null;
      let hardTimer = null;
      let finished = false;
      const done = () => {
        if (finished) return;
        finished = true;
        if (settleTimer) clearTimeout(settleTimer);
        if (hardTimer) clearTimeout(hardTimer);
        pc.removeEventListener('icecandidate', onCand);
        pc.removeEventListener('icegatheringstatechange', onState);
        const sdp = pc.localDescription?.sdp || '';
        if (!sdp.startsWith('v=0') || !collected.length) {
          resolve('');
          return;
        }
        resolve(encodeSignalEnvelope({
          game: 'ember-coop',
          version: 2,
          protocol: 3,
          type,
          session: sessionId,
          sdp,
          ice: collected.slice(0, 64),
        }));
      };
      const onCand = (ev) => {
        const c = ev.candidate;
        if (c && c.candidate && collected.length < 64) {
          collected.push([c.sdpMid || '0', c.sdpMLineIndex ?? 0, c.candidate]);
          if (!settleTimer) settleTimer = setTimeout(done, 2500);
        }
      };
      const onState = () => {
        if (pc.iceGatheringState === 'complete') done();
      };
      pc.addEventListener('icecandidate', onCand);
      pc.addEventListener('icegatheringstatechange', onState);
      if (pc.iceGatheringState === 'complete') { done(); return; }
      hardTimer = setTimeout(done, 8000);
    });
  }

  function attachNegotiatedChannels(pc, remoteSlot, onOpen) {
    // Godot 4 WebRTCMultiplayerPeer creates id:1 (reliable), id:2 (ordered unreliable),
    // and id:3 (unordered unreliable) and waits for all three before peer_connected.
    const chatChan = pc.createDataChannel('chat', { id: 1, negotiated: true, ordered: true });
    const orderedChan = pc.createDataChannel('ordered', { id: 2, negotiated: true, ordered: true, maxRetransmits: 0 });
    const gameChan = pc.createDataChannel('gameplay', { id: 3, negotiated: true, ordered: false, maxRetransmits: 0 });
    chatChan.binaryType = 'arraybuffer';
    orderedChan.binaryType = 'arraybuffer';
    gameChan.binaryType = 'arraybuffer';
    chatChan.addEventListener('message', (e) => handleIncomingFramed(remoteSlot, e.data));
    orderedChan.addEventListener('message', (e) => handleIncomingFramed(remoteSlot, e.data));
    gameChan.addEventListener('message', (e) => handleIncomingFramed(remoteSlot, e.data));
    gameChan.addEventListener('open', () => {
      peerEstablished = true;
      roomConnStatus = 'Connected';
      if (onOpen) onOpen();
      if (lobbyOpen) renderLobby();
    });
    gameChan.addEventListener('close', () => {
      if (netRole === 'host') {
        const entry = roomPeers.get(remoteSlot);
        if (entry) entry.connected = false;
      }
      if (lobbyOpen) renderLobby();
    });
    return { chatChan, orderedChan, gameChan };
  }

  async function ensureHostOffer(slot, epoch) {
    if (typeof RTCPeerConnection === 'undefined') { roomConnStatus = 'WebRTC unavailable'; return; }
    let entry = roomPeers.get(slot);
    if (entry && entry.epoch === epoch && (entry.publishing || entry.offerSig)) return;
    if (entry) closePeerEntry(entry);
    const session = randomHex32();
    entry = { slot, epoch, session, pc: null, gameChan: null, orderedChan: null, chatChan: null, offerSig: '', appliedAnswer: '', connected: false, slotActivated: false, publishing: true };
    roomPeers.set(slot, entry);
    roomConnStatus = `Preparing connection for P${slot}…`;
    if (lobbyOpen) renderLobby();

    const servers = await fetchIceServers(epoch === 1);
    if (!servers || roomId === '' || roomPeers.get(slot) !== entry) { entry.publishing = false; return; }
    const policy = (roomRoute === 'relay' || epoch === 1) ? 'relay' : 'all';
    const pc = new RTCPeerConnection({ iceServers: servers, iceTransportPolicy: policy });
    entry.pc = pc;
    const markHostPeerConnected = () => {
      entry.connected = true;
      peerEstablished = true;
      roomConnStatus = 'Connected';
      if (!entry.slotActivated) {
        entry.slotActivated = true;
        coreCmd(3, slot, 1);
        sendChatPacket({ slot: 1, name: playerName, text: `${playerName} joined.` });
      }
      if (lobbyOpen) renderLobby();
    };
    const { chatChan, orderedChan, gameChan } = attachNegotiatedChannels(pc, slot, markHostPeerConnected);
    entry.chatChan = chatChan;
    entry.orderedChan = orderedChan;
    entry.gameChan = gameChan;
    pc.addEventListener('connectionstatechange', () => {
      if (pc.connectionState === 'connected') { markHostPeerConnected(); }
      else if (pc.connectionState === 'failed' && !entry.connected) { roomConnStatus = `P${slot} connection failed`; }
      if (lobbyOpen) renderLobby();
    });
    try {
      const offer = await pc.createOffer();
      const gatherPromise = gatherIceEnvelope(pc, 'offer', session);
      await pc.setLocalDescription(offer);
      const env = await gatherPromise;
      if (!env || roomPeers.get(slot) !== entry) { entry.publishing = false; return; }
      entry.offerSig = env;
      entry.publishing = false;
      await postLobby({ action: 'sync', id: roomId, seat, targetSlot: slot, epoch, signal: env, ready: entry.connected });
    } catch {
      entry.publishing = false;
      roomConnStatus = `P${slot} offer failed`;
    }
  }

  async function applyHostAnswer(slot, answerCode) {
    const entry = roomPeers.get(slot);
    if (!entry || !entry.pc || !answerCode || entry.appliedAnswer === answerCode) return;
    const env = decodeSignalEnvelope(answerCode);
    if (!env || env.type !== 'answer' || env.session !== entry.session) return;
    entry.appliedAnswer = answerCode;
    if (!entry.connected && !peerEstablished) roomConnStatus = `Connecting to P${slot}…`;
    try {
      await entry.pc.setRemoteDescription({ type: 'answer', sdp: env.sdp });
      for (const [mid, mIdx, cand] of env.ice) {
        try { await entry.pc.addIceCandidate({ sdpMid: mid, sdpMLineIndex: mIdx, candidate: cand }); } catch { /* ignore */ }
      }
    } catch {
      if (!entry.connected) roomConnStatus = `P${slot} answer rejected`;
    }
  }

  async function handleGuestOffer(offerCode, epoch) {
    if (typeof RTCPeerConnection === 'undefined') { roomConnStatus = 'WebRTC unavailable'; return; }
    if (!offerCode || guestPublishing || (guestAppliedRemote === offerCode && guestEpoch === epoch)) return;
    const env = decodeSignalEnvelope(offerCode);
    if (!env || env.type !== 'offer') return;
    teardownRtc();
    guestEpoch = epoch;
    guestAppliedRemote = offerCode;
    guestPublishing = true;
    roomConnStatus = 'Connecting to host…';
    if (lobbyOpen) renderLobby();

    const servers = await fetchIceServers(epoch === 1);
    if (!servers || !roomId || netRole !== 'client') { guestPublishing = false; return; }
    const policy = (roomRoute === 'relay' || epoch === 1) ? 'relay' : 'all';
    const pc = new RTCPeerConnection({ iceServers: servers, iceTransportPolicy: policy });
    guestPc = pc;
    const { chatChan, orderedChan, gameChan } = attachNegotiatedChannels(pc, 1, () => {
      peerEstablished = true;
      roomConnStatus = 'Connected';
      screen = isControllerSuppressed() ? 'controller' : 'playing';
      renderUI();
    });
    guestChatChan = chatChan;
    guestOrderedChan = orderedChan;
    guestGameChan = gameChan;
    pc.addEventListener('connectionstatechange', () => {
      if (pc.connectionState === 'connected') {
        peerEstablished = true;
        roomConnStatus = 'Connected';
      } else if (pc.connectionState === 'failed' && !peerEstablished) {
        roomConnStatus = 'Connection failed';
      }
      if (lobbyOpen) renderLobby();
    });
    try {
      await pc.setRemoteDescription({ type: 'offer', sdp: env.sdp });
      for (const [mid, mIdx, cand] of env.ice) {
        try { await pc.addIceCandidate({ sdpMid: mid, sdpMLineIndex: mIdx, candidate: cand }); } catch { /* ignore */ }
      }
      const answer = await pc.createAnswer();
      const gatherPromise = gatherIceEnvelope(pc, 'answer', env.session);
      await pc.setLocalDescription(answer);
      const ansEnv = await gatherPromise;
      guestPublishing = false;
      if (!ansEnv || guestPc !== pc) return;
      guestSig = ansEnv;
      await postLobby({ action: 'sync', id: roomId, seat, epoch, signal: ansEnv, ready: peerEstablished });
    } catch {
      guestPublishing = false;
      roomConnStatus = 'Guest answer failed';
    }
  }

  async function syncRoomTick() {
    if (syncInFlight || !roomId || !seat) return;
    syncInFlight = true;
    const payload = { action: 'sync', id: roomId, seat, epoch: roomEpoch, ready: peerEstablished };
    const res = await postLobby(payload);
    syncInFlight = false;
    if (res.status === 404 || res.code === 'room_not_found' || res.code === 'not_found') {
      // Sticky establishment: room cleanup 404 after connecting never drops active gameplay!
      if (peerEstablished) {
        stopSyncPolling();
        roomConnStatus = 'Connected (room closed)';
        if (lobbyOpen) renderLobby();
        return;
      }
      stopSyncPolling();
      teardownRtc();
      roomId = ''; seat = ''; netRole = 'solo';
      roomConnStatus = 'Room expired';
      roomStatus = 'Room expired or closed.';
      if (lobbyOpen) { startDirPolling(); renderLobby(); }
      return;
    }
    if (res.error) return;
    if (typeof res.epoch === 'number') roomEpoch = res.epoch;
    if (typeof res.retrySupported === 'boolean') roomRetrySupported = res.retrySupported;
    if (Array.isArray(res.peers)) lastLobbyPeers = res.peers;

    if (netRole === 'host') {
      for (const p of lastLobbyPeers) {
        if (!p || p.slot < 2 || !p.occupied) continue;
        const peerEntry = roomPeers.get(p.slot);
        if (peerEntry && peerEntry.connected && !p.connected) {
          await postLobby({ action: 'sync', id: roomId, seat, targetSlot: p.slot, epoch: p.epoch ?? roomEpoch, ready: true });
        } else if (!p.connected) {
          await ensureHostOffer(p.slot, p.epoch ?? roomEpoch);
          if (p.signal) await applyHostAnswer(p.slot, p.signal);
        }
      }
    } else if (netRole === 'client') {
      if (res.signal && !peerEstablished) {
        await handleGuestOffer(res.signal, roomEpoch);
      }
    }
    if (lobbyOpen) renderLobby();
  }

  async function createRoom() {
    if (!keyVerified) { roomStatus = 'Verify your playtest key first.'; renderLobby(); return; }
    stopDirPolling();
    seat = randomHex32();
    const res = await postLobby({
      action: 'create',
      name: `${(playerName || 'Adventurer').slice(0, 18)} Party`,
      seat,
      maxPlayers: roomMaxPlayers,
      mode: playMode,
    });
    if (res.error) {
      roomStatus = res.error;
      startDirPolling();
      renderLobby();
      return;
    }
    roomId = res.id;
    netRole = 'host';
    roomEpoch = 0;
    peerEstablished = false;
    roomRetrySupported = !!res.retrySupported;
    lastLobbyPeers = [{ slot: 1, occupied: true, connected: true }];
    roomConnStatus = 'Waiting for players…';
    initCore(1, 1, stageIndex);
    screen = isControllerSuppressed() ? 'controller' : 'playing';
    roomStatus = `Room ${roomId} created (host P1). Waiting for players…`;
    startSyncPolling();
    renderLobby();
    renderUI();
  }

  async function joinRoomById(rawId) {
    const rid = String(rawId || '').trim().toUpperCase();
    if (!/^[A-F0-9]{8}$/.test(rid)) {
      roomStatus = 'Enter an 8-hex-char Room ID.';
      renderLobby();
      return;
    }
    stopDirPolling();
    seat = randomHex32();
    const res = await postLobby({ action: 'join', id: rid, seat, controllerOnly: isControllerSuppressed() });
    if (res.error) {
      roomStatus = res.error;
      startDirPolling();
      renderLobby();
      return;
    }
    roomId = rid;
    netRole = 'client';
    roomEpoch = 0;
    peerEstablished = false;
    roomRetrySupported = !!res.retrySupported;
    roomMaxPlayers = res.maxPlayers || 4;
    if (res.mode === 'shared_screen') playMode = 'shared_screen';
    const mySlot = res.slot || 2;
    initCore(2, mySlot, stageIndex);
    screen = isControllerSuppressed() ? 'controller' : 'playing';
    roomConnStatus = 'Waiting for host offer…';
    roomStatus = `Joined ${rid} as P${mySlot}.`;
    startSyncPolling();
    syncRoomTick();
    renderLobby();
    renderUI();
  }

  async function leaveCurrentRoom() {
    const rid = roomId, oldSeat = seat;
    stopSyncPolling();
    teardownRtc();
    roomId = ''; seat = ''; netRole = 'solo'; peerEstablished = false;
    lastLobbyPeers = []; roomConnStatus = 'Idle';
    if (rid && oldSeat) await postLobby({ action: 'leave', id: rid, seat: oldSeat });
    initCore(1, 1, stageIndex);
    roomStatus = 'Left room.';
    if (lobbyOpen && keyVerified) { refreshRooms(); startDirPolling(); }
    renderLobby();
    renderUI();
  }

  function renderLobby() {
    if (!dom.lobbyBody) return;
    dom.lobbyBody.innerHTML = '';

    // Active Room Card (when inside a room)
    if (roomId) {
      if (dom.lobbyCloseBtn) dom.lobbyCloseBtn.style.display = '';
      if (dom.lobbyTitle) dom.lobbyTitle.textContent = `Room ${roomId}`;
      const seatPills = [];
      for (let s = 1; s <= roomMaxPlayers; s++) {
        const peerInfo = lastLobbyPeers.find((p) => p.slot === s);
        const isLocal = s === localSlot;
        const occupied = s === 1 || isLocal || (peerInfo && peerInfo.occupied);
        const connected = isLocal || (peerInfo && peerInfo.connected) || (s === 1 && peerEstablished);
        seatPills.push(el('span', {
          className: 'ec-pill',
          text: `P${s}${isLocal ? ' (You)' : connected ? ' · Ready' : occupied ? ' · Joining' : ' · Open'}`,
          style: {
            borderColor: occupied ? SLOT_COLORS[(s - 1) % 4] : 'rgba(230,184,92,0.22)',
            background: isLocal ? 'rgba(216,107,40,0.34)' : connected ? 'rgba(92,184,120,0.22)' : 'rgba(26,22,20,0.7)',
            color: occupied ? '#f3ead7' : '#8f8472',
          },
        }));
      }
      dom.lobbyBody.append(
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '6px' } }, [
          el('div', { style: { fontSize: '13px', fontWeight: '700', color: '#ffd46b' }, text: `Room ID: ${roomId}` }),
          el('span', { className: 'ec-pill', text: roomConnStatus }),
        ]),
        el('div', { style: { display: 'flex', flexWrap: 'wrap', gap: '6px', margin: '4px 0' } }, seatPills),
        el('div', { style: { fontSize: '12px', color: '#b8aa92' }, text: roomStatus }),
        el('div', { className: 'ec-grid2', style: { marginTop: '6px' } }, [
          el('button', { className: 'ec-btn primary', text: 'Play', onClick: () => closeLobbyModal() }),
          el('button', { className: 'ec-btn', text: 'Leave Room', onClick: () => leaveCurrentRoom() }),
        ]),
      );
      return;
    }

    // Step 1: Playtest Key Gate
    if (!keyVerified) {
      if (dom.lobbyTitle) dom.lobbyTitle.textContent = 'Private Rooms · Playtest Key';
      if (dom.lobbyCloseBtn) dom.lobbyCloseBtn.style.display = 'none';
      const keyInput = el('input', {
        className: 'ec-input',
        type: 'password',
        autocomplete: 'off',
        maxlength: '128',
        placeholder: 'Enter playtest key (memory only)',
        value: playtestKey,
      });
      keyInput.addEventListener('input', () => { playtestKey = keyInput.value.trim(); });
      keyInput.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') verifyKeyAndContinue(keyInput.value);
      });
      dom.lobbyBody.append(
        el('div', { style: { fontSize: '12px', color: '#b8aa92' }, text: pendingAutoJoinRoom ? `Enter your playtest key to join room ${pendingAutoJoinRoom}.` : 'Enter the playtest key to browse or host private rooms. Never saved to browser storage.' }),
        keyInput,
        ...(keyError ? [el('div', { style: { fontSize: '12px', color: '#ff7a6b', fontWeight: '600' }, text: keyError })] : []),
        el('div', { className: 'ec-grid2', style: { marginTop: '4px' } }, [
          el('button', { className: 'ec-btn primary', text: keyBusy ? 'Verifying…' : 'Continue', onClick: () => verifyKeyAndContinue(keyInput.value) }),
          el('button', { className: 'ec-btn', text: 'Back', onClick: () => closeLobbyModal() }),
        ]),
      );
      return;
    }

    // Step 2: Open Rooms Directory
    if (dom.lobbyCloseBtn) dom.lobbyCloseBtn.style.display = '';
    if (dom.lobbyTitle) dom.lobbyTitle.textContent = 'Private Rooms · Open Rooms';
    const nameInput = el('input', { className: 'ec-input', maxlength: '24', placeholder: 'Player name', value: playerName });
    nameInput.addEventListener('input', () => { const t = nameInput.value.trim(); if (t) playerName = t.slice(0, 24); });
    const roomInput = el('input', { className: 'ec-input', maxlength: '8', placeholder: 'Room ID (8 hex)', value: prefillRoom });
    const capBtns = [2, 3, 4].map((cap) => el('button', {
      className: `ec-btn${roomMaxPlayers === cap ? ' active' : ''}`,
      style: { minWidth: '48px', padding: '4px 8px' },
      text: `${cap}P`,
      onClick: () => { roomMaxPlayers = cap; renderLobby(); },
    }));
    const modeBtns = [
      el('button', { className: `ec-btn${playMode === 'direct' ? ' active' : ''}`, text: 'Direct', onClick: () => { playMode = 'direct'; renderLobby(); renderUI(); } }),
      el('button', { className: `ec-btn${playMode === 'shared_screen' ? ' active' : ''}`, text: 'Shared Screen', onClick: () => { playMode = 'shared_screen'; renderLobby(); renderUI(); } }),
    ];

    const listWrap = el('div', { style: { display: 'flex', flexDirection: 'column', gap: '6px', maxHeight: '180px', overflowY: 'auto' } });
    if (openRooms.length) {
      for (const r of openRooms) {
        listWrap.append(el('button', {
          className: 'ec-btn',
          style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '8px', textAlign: 'left' },
          text: `Join ${r.id} · ${r.players}/${r.capacity || r.maxPlayers || 4} · ${r.mode === 'shared_screen' ? 'Shared Screen' : 'Direct'} · ${r.name || 'Party'}`,
          onClick: () => joinRoomById(r.id),
        }));
      }
    } else {
      listWrap.append(el('div', { style: { fontSize: '12px', color: '#8f8472', padding: '8px 4px' }, text: 'No open rooms right now. Create one below!' }));
    }

    dom.lobbyBody.append(
      el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '6px', flexWrap: 'wrap' } }, [
        el('div', { style: { fontSize: '12px', color: '#b8aa92' }, text: roomStatus }),
        el('button', { className: 'ec-btn', style: { minHeight: '34px', fontSize: '11px' }, text: 'Change Key', onClick: changePlaytestKey }),
      ]),
      el('div', { style: { fontSize: '11px', color: '#e6b85c', fontWeight: '700' }, text: 'PLAYER NAME' }),
      nameInput,
      el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginTop: '4px' } }, [
        el('div', { style: { fontSize: '11px', color: '#e6b85c', fontWeight: '700' }, text: 'OPEN ROOMS' }),
        el('button', { className: 'ec-btn', style: { minHeight: '32px', fontSize: '11px' }, text: 'Refresh', onClick: refreshRooms }),
      ]),
      listWrap,
      el('div', { style: { fontSize: '11px', color: '#e6b85c', fontWeight: '700', marginTop: '6px' }, text: 'CREATE ROOM' }),
      el('div', { style: { display: 'flex', gap: '6px', flexWrap: 'wrap', alignItems: 'center' } }, [
        ...capBtns,
        ...modeBtns,
        el('button', { className: 'ec-btn primary', style: { flex: '1', minWidth: '120px' }, text: `Create ${roomMaxPlayers}P Room`, onClick: createRoom }),
      ]),
      el('div', { style: { display: 'flex', gap: '6px', marginTop: '4px' } }, [
        roomInput,
        el('button', { className: 'ec-btn', text: 'Join ID', onClick: () => joinRoomById(roomInput.value) }),
      ]),
    );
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
    if (/^[A-F0-9]{8}$/.test(r)) {
      prefillRoom = r;
      pendingAutoJoinRoom = r;
    }
    if (params.get('controller') === '1' || params.get('controller') === 'true') {
      playMode = 'shared_screen';
      sharedRole = 'controller';
    }

    active = true;
    resizeCanvas();
    initCore(1, 1, 0);
    buildUI();
    screen = isControllerSuppressed() ? 'controller' : 'title';
    if (pendingAutoJoinRoom) {
      lobbyOpen = true;
      renderLobby();
    }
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
