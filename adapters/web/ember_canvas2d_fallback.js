// Dependency-free Canvas 2D compatibility runtime for devices without WebGL2.
// Drives the exact same portable C++ ec_v2_* Wasm core (EmberCoreV2Web) at 60 Hz,
// renders the compiled E2DP CraftPix sprite/tile/parallax pack 1:1 with Godot,
// and ships zero duplicated physics/combat rules, zero npm deps, zero localStorage secrets.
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
  const TILE_SZ = 32;
  const LOBBY_ENDPOINT = 'https://ember-coop-credentials.ember-bridge-playtests.workers.dev/v1/lobby';
  const ICE_ENDPOINT = 'https://ember-coop-credentials.ember-bridge-playtests.workers.dev/v1/ice';

  const HEROES = [
    { id: 0, name: 'Knight', role: 'Vanguard', tag: 'KNT', color: '#e8b954', cape: '#b03e2c', scale: 1.0, ax: 64, ay: 110 },
    { id: 1, name: 'Mage', role: 'Arcanist', tag: 'MAG', color: '#68c4d8', cape: '#3a5fa8', scale: 1.05, ax: 64, ay: 111 },
    { id: 2, name: 'Rogue', role: 'Skirmisher', tag: 'ROG', color: '#e07b5a', cape: '#4a3f52', scale: 1.05, ax: 64, ay: 111 },
    { id: 3, name: 'Saber', role: 'Duelist', tag: 'SBR', color: '#8cd47e', cape: '#2f6a64', scale: 1.0, ax: 64, ay: 128 },
  ];
  const HERO_CLIP_NAMES = ['Idle', 'Run', 'Jump', 'Attack 1', 'Walk', 'Hurt', 'Dead', 'Attack 1'];
  const HERO_SPEEDS = { Idle: 7, Walk: 11, Run: 16, Jump: 12, 'Attack 1': 14, Hurt: 12, Dead: 9 };
  const SABER_SPEEDS = { Idle: 6, Walk: 12, Run: 24, Jump: 24, 'Attack 1': 12.5, Hurt: 14, Dead: 10 };
  const SABER_ATTACK_ENDS = [3, 8, 11, 15, 24];
  const SABER_ATTACK_REGIONS = [
    [0, 0, 148, 128],
    [148, 0, 108, 128],
    [256, 0, 128, 128],
    [384, 0, 148, 128],
    [536, 0, 128, 128],
  ];
  const SABER_JUMP_FEET = [128, 128, 128, 128, 128, 119, 108, 106, 109, 118, 117, 128, 128, 128, 128, 128, 128];
  const SABER_LANDING = [13, 14, 15, 16, 16, 14, 13, 12, 0];
  const ENEMY_KEYS = ['walker', 'drone', 'brute', 'caster', 'boss_0'];
  const ENEMY_SPEEDS = { Idle: 6, Walk: 10, Run: 14, Attack: 12, Anger: 10, Hurt: 12, Dead: 9 };
  const SLOT_COLORS = ['#ffd46b', '#72e0ff', '#7ee88f', '#ff8fa3'];

  // Exact STAGE_TINTS mirrored from src/world_renderer.gd
  const STAGES = [
    { name: 'Verdant Ruins', short: 'Verdant', boss: 'Verdant Warden', bg: '#90a899', fog: '#1f2c26', sky: '#1a2621', skyTop: '#15211c', skyBot: '#29392f', m1: '#233128', m2: '#1b2620', tileTop: '#5f7358', tileBody: '#303b31', plat: '#6d5c45', haze: 'rgba(31,44,38,0.22)', mote: '#c7ffbe', torch: '#a6ff9e' },
    { name: 'Mountain Pass', short: 'Mountain', boss: 'Iron Peak Colossus', bg: '#8b92a6', fog: '#242838', sky: '#1b1f2c', skyTop: '#181e2c', skyBot: '#303950', m1: '#272f44', m2: '#1f2536', tileTop: '#6b758c', tileBody: '#363c4d', plat: '#786652', haze: 'rgba(36,40,56,0.22)', mote: '#dce8ff', torch: '#ffcf7d' },
    { name: 'Catacomb Depths', short: 'Catacomb', boss: 'Crypt Sovereign', bg: '#7f6d8c', fog: '#1a1424', sky: '#140f1c', skyTop: '#120d1a', skyBot: '#241a33', m1: '#1d1529', m2: '#161020', tileTop: '#5e506e', tileBody: '#2b2436', plat: '#63536d', haze: 'rgba(26,20,36,0.24)', mote: '#b896ff', torch: '#7fe8ff' },
    { name: 'Ember Citadel', short: 'Citadel', boss: 'Ember Archon', bg: '#a8776e', fog: '#281312', sky: '#1c0e10', skyTop: '#1b0d0e', skyBot: '#381917', m1: '#2c1414', m2: '#210e10', tileTop: '#7a4d42', tileBody: '#38221e', plat: '#82553a', haze: 'rgba(40,19,18,0.24)', mote: '#ff9e5e', torch: '#ff8c38' },
  ];

  // Exact 60 weapon tuples mirrored from src/weapons/recipes.gd: [id, name, category, [5 hex]]
  const WEAPONS = [[0,"Original spectral","Original homing",["#bffaff","#52ebff","#14b3ff","#0840cc","#0630d9"]],[1,"Solar flame","Original homing",["#fff4da","#fff1a0","#ff8c24","#bd2442","#ec4918"]],[2,"Ember spray","Original homing",["#fff1ad","#ffdd6e","#ff7d29","#b22538","#ff4621"]],[3,"Plasma braid","Original homing",["#efffff","#61ffe0","#55cfff","#d249ff","#683bde"]],[4,"Aurora veil","Original homing",["#e4ffce","#c8ff93","#43ffc4","#7879ff","#265ba8"]],[5,"Toxic wisp","Original homing",["#f5ffcf","#f5ff9c","#acff35","#078c77","#4fad1d"]],[6,"Prismatic pulse","Original homing",["#ffffff","#ffb6ee","#68f6ff","#9965ff","#5348c9"]],[7,"Ion arc","Original homing",["#ffffff","#f2e2ff","#a890ff","#4768ff","#7356cf"]],[8,"Silk lance","Original homing",["#fff1dd","#ffdbc9","#ff72af","#723fde","#732f9e"]],[9,"Vortex rings","Original homing",["#e4fcff","#b0fff1","#46dbed","#6750e7","#1951a1"]],[10,"Nebula orb","Original homing",["#ffdfaa","#ffe9b1","#ff9568","#8d50b5","#732f9e"]],[11,"Orbit comet","Original homing",["#eaffdd","#fff1a6","#51e4ac","#2980cd","#126e85"]],[12,"Seeking starburst","Split from one",["#bffaff","#fff6bd","#61dbff","#6954d9","#255ca5"]],[13,"Prism fork","Split from one",["#bffaff","#52ebff","#14b3ff","#0840cc","#0630d9"]],[14,"Rail lance","Straight / volley",["#bffaff","#fff1fc","#d58bff","#483db4","#7037a8"]],[15,"Cinder mortar","Ballistic arc",["#ffe5a9","#ffdc88","#e88032","#a92d29","#b83b20"]],[16,"Falling star","Overhead rain",["#fff4d9","#fff0bd","#ffbe68","#da5b55","#a84926"]],[17,"Glacial rain","Overhead rain",["#e2ffff","#c7ffff","#6ecbe0","#3d5a99","#357ba9"]],[18,"Earth uprising","Ground eruption",["#ecc38a","#d6af70","#93603d","#382a28","#94602e"]],[19,"Ice garden","Ground eruption",["#e5ffff","#c4f4f3","#5ab9d2","#294d80","#356ba6"]],[20,"Void bloom","Ground eruption",["#f8deff","#f4a6ff","#a855e5","#271c46","#5d2d99"]],[21,"Skipping cinder","Ground skipping",["#ffe6b2","#ffd27a","#dc793b","#843e32","#a74b22"]],[22,"Returning glaive","Returning glaive",["#e8f1d6","#d5edb8","#73b996","#385f72","#397f70"]],[23,"Seismic surge","Seismic surge",["#e2c99b","#cbaa74","#926d48","#43362f","#80562b"]],[24,"Storm lattice","Storm lattice",["#edf5ff","#cbdfff","#769fd7","#405281","#526da0"]],[25,"Gravity snare","Gravity snare",["#ead5f3","#cfa5e3","#8d63b6","#3c305c","#68468e"]],[26,"Firefly swarm","Firefly swarm",["#fff1c7","#efd58a","#bcaa5c","#52754d","#8c8740"]],[27,"Basalt roller","Basalt roller",["#d0b292","#ba9871","#80654e","#3c332d","#6f5238"]],[28,"Pressure geyser","Pressure geyser",["#d8f4ed","#b2e6de","#62bdb9","#386c85","#38858a"]],[29,"Drifting flare","Drifting flare",["#f2d8b4","#e6b587","#b96f50","#6d3d40","#984c35"]],[30,"Tether lash","Tether lash",["#daf4ed","#b2e7dc","#5ab6b1","#32637d","#337d86"]],[31,"Repulsor bloom","Repulsor bloom",["#f1d6e7","#d8a8cc","#ae719f","#553b6d","#80517e"]],[32,"Magnetic braid","Magnetic braid",["#e2ecd2","#bedcba","#76afcc","#a3ba69","#4e8293"]],[33,"Flamethrower","Flamethrower",["#fff0cb","#ffd296","#dd813c","#7e3e32","#a75b28"]],[34,"Dragon breath","Flamethrower",["#f2e0ae","#dcbc7b","#b7754c","#633d43","#84502e"]],[35,"Pulse flame","Flamethrower",["#fff1da","#ffd5a9","#d78d6d","#714953","#a35d4b"]],[36,"Water cannon","Water cannon",["#e0f4f0","#bde8df","#71b7be","#3b6486","#408992"]],[37,"Mist fan","Water cannon",["#e2f1f3","#c0dfe5","#8ebbc5","#57788f","#719ca7"]],[38,"Heavy slurry","Water cannon",["#e7ddc4","#c8bc8c","#979567","#4a6154","#6e7a52"]],[39,"Sweeping beam","Sweeping beam",["#f0e5fa","#dcb4ed","#a97bc5","#554a82","#80639e"]],[40,"Scissor beams","Sweeping beam",["#e6f5e7","#b6dfbe","#6eaf9f","#416b82","#578a7d"]],[41,"Pulse drill","Sweeping beam",["#ffeed5","#e9cb93","#c19e5d","#775d48","#9c793d"]],[42,"Chain lightning","Chain lightning",["#eef4ff","#c8d9f8","#83a5da","#485c8c","#5d7ba8"]],[43,"Forked chain","Chain lightning",["#f1e7ff","#d6b9ec","#ac88c6","#624f87","#8868a1"]],[44,"Storm relay","Chain lightning",["#e6f2eb","#b8ddd6","#7eb8b5","#466579","#5c8b94"]],[45,"Sticky charges","Sticky charges",["#f3ddbf","#e0b78b","#b17e5c","#6b4b42","#8d5d3d"]],[46,"Spore mines","Sticky charges",["#e8edd3","#c8d3a3","#95b47d","#506f64","#719355"]],[47,"Cluster charges","Sticky charges",["#f2d9cd","#dcac98","#ba7f70","#6d4958","#955d59"]],[48,"Orbit sentries","Orbit sentries",["#edf1dd","#d4deb3","#a6bb7c","#557d72","#7b995d"]],[49,"Counter orbit","Orbit sentries",["#e0edf4","#b7d4e2","#7aafc3","#505e85","#65899f"]],[50,"Halo salvo","Orbit sentries",["#f0e3f2","#d8b9d7","#ae8cb6","#655a88","#8c71a1"]],[51,"Ricochet shards","Ricochet shards",["#e8f0ed","#c3ddd8","#86b8bc","#426d87","#5e969f"]],[52,"Pinball core","Ricochet shards",["#f0e4cc","#dcc09b","#b78f6b","#695447","#9a724b"]],[53,"Scatter rebound","Ricochet shards",["#f0dbdf","#ddb0be","#b982a3","#655078","#976687"]],[54,"Spiral barrage","Spiral barrage",["#f2ebce","#ddcb98","#bdad6c","#607a66","#938749"]],[55,"Counter spiral","Spiral barrage",["#e7e4f4","#c3bbe4","#9697ce","#505d8e","#7375a6"]],[56,"Spiral seekers","Spiral barrage",["#e5f0de","#bfdfb4","#88b89e","#486f7a","#638f76"]],[57,"Tidal wash","Tidal wash",["#e2f0e7","#bdddcf","#79b2ad","#406c7c","#528c86"]],[58,"Ember carpet","Tidal wash",["#f4dfbd","#dfb37c","#b77c4d","#67473e","#9b6434"]],[59,"Frost front","Tidal wash",["#edf4ef","#cde8e8","#91c3cf","#577596","#709cae"]]];

  // Crisp inline SVG path definitions matching all 6 forged UI imagegen references
  const ICONS = {
    gear: '<path d="M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z" stroke="currentColor" stroke-width="2" fill="none"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.77 1.01 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1Z" stroke="currentColor" stroke-width="1.8" fill="none"/>',
    chat: '<path d="M4 5h16a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H9l-5 4v-4H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2Z" stroke="currentColor" stroke-width="2" fill="none" stroke-linejoin="round"/><circle cx="8" cy="11.5" r="1.3" fill="currentColor"/><circle cx="12" cy="11.5" r="1.3" fill="currentColor"/><circle cx="16" cy="11.5" r="1.3" fill="currentColor"/>',
    close: '<path d="M6 6l12 12M18 6L6 18" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"/>',
    back: '<path d="M19 12H5M11 6l-6 6 6 6" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    check: '<path d="M5 12.5l4.5 4.5L19 7" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    play: '<path d="M7 5l12 7-12 7V5Z" fill="currentColor"/>',
    rooms: '<path d="M16 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6ZM8 12a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM2 20c0-3 2.7-5.5 6-5.5s6 2.5 6 5.5M15.5 14.5c3 0 6.5 1.8 6.5 5" stroke="currentColor" stroke-width="2" stroke-linecap="round" fill="none"/>',
    users: '<path d="M16 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6ZM8 12a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM2 20c0-3 2.7-5.5 6-5.5s6 2.5 6 5.5M15.5 14.5c3 0 6.5 1.8 6.5 5" stroke="currentColor" stroke-width="2" stroke-linecap="round" fill="none"/>',
    user: '<circle cx="12" cy="8" r="4" fill="currentColor"/><path d="M4 20c0-4 3.6-6.5 8-6.5s8 2.5 8 6.5" fill="currentColor"/>',
    key: '<circle cx="8" cy="12" r="4" stroke="currentColor" stroke-width="2.2" fill="none"/><path d="M12 12h9M18 12v3M21 12v2" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/>',
    key_swap: '<circle cx="7" cy="10" r="3.2" stroke="currentColor" stroke-width="2" fill="none"/><path d="M10.2 10H19M16 10v2.5M4 17h12M13 14.5l3 2.5-3 2.5" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    paste: '<rect x="5" y="5" width="14" height="16" rx="2" stroke="currentColor" stroke-width="2" fill="none"/><path d="M9 3h6v4H9z" fill="currentColor"/><path d="M9 12h6M9 16h4" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    copy: '<rect x="9" y="9" width="11" height="12" rx="2" stroke="currentColor" stroke-width="2" fill="none"/><path d="M6 15H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v1" stroke="currentColor" stroke-width="2" fill="none"/>',
    refresh: '<path d="M20 11a8 8 0 1 0 2 5.3M20 4v7h-7" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    plus: '<path d="M12 5v14M5 12h14" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"/>',
    leave: '<path d="M10 4H5a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h5M16 8l4 4-4 4M9 12h11" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    enter: '<path d="M14 4h5a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-5M10 8l4 4-4 4M3 12h11" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    phone: '<rect x="7" y="2.5" width="10" height="19" rx="2" stroke="currentColor" stroke-width="2" fill="none"/><circle cx="12" cy="18" r="1.2" fill="currentColor"/>',
    tv: '<rect x="2.5" y="4" width="19" height="13" rx="2" stroke="currentColor" stroke-width="2" fill="none"/><path d="M8 20h8M12 17v3" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    gamepad: '<rect x="2.5" y="7" width="19" height="11" rx="5" stroke="currentColor" stroke-width="2" fill="none"/><path d="M8 10.5v4M6 12.5h4" stroke="currentColor" stroke-width="2" stroke-linecap="round"/><circle cx="15.5" cy="11.5" r="1" fill="currentColor"/><circle cx="17.8" cy="13.5" r="1" fill="currentColor"/>',
    sound_on: '<path d="M4 9.5h4l5-4v13l-5-4H4z" fill="currentColor"/><path d="M16.5 8.5a5 5 0 0 1 0 7M19 6a8.5 8.5 0 0 1 0 12" stroke="currentColor" stroke-width="2" stroke-linecap="round" fill="none"/>',
    sound_off: '<path d="M4 9.5h4l5-4v13l-5-4H4z" fill="currentColor"/><path d="M16.5 9.5l5 5M21.5 9.5l-5 5" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    shake: '<rect x="7.5" y="4" width="9" height="16" rx="2" stroke="currentColor" stroke-width="2" fill="none"/><path d="M4 8l-1.5 2L4 12l-1.5 2L4 16M20 8l1.5 2-1.5 2 1.5 2-1.5 2" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    low_flash: '<path d="M3 3l18 18M10.6 10.6a3 3 0 0 0 4.2 4.2M6.7 6.7C4.5 8.2 3 10.2 2 12c2.2 4 6 6.5 10 6.5 1.8 0 3.5-.5 5-1.4M9.9 5.2A9.8 9.8 0 0 1 12 5c4 0 7.8 2.5 10 7a11.3 11.3 0 0 1-2.5 3.4" stroke="currentColor" stroke-width="2" stroke-linecap="round" fill="none"/>',
    touch: '<path d="M12 11V4.5a1.5 1.5 0 0 1 3 0V11l3.6.9a2 2 0 0 1 1.4 2.4l-1.2 5A2 2 0 0 1 16.9 21H11a2 2 0 0 1-1.6-.8L5.6 15a1.5 1.5 0 0 1 2.2-2L10 15V8.5" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    shield: '<path d="M12 3l8 3v6c0 4.8-3.4 8-8 9.5C7.4 20 4 16.8 4 12V6l8-3Z" stroke="currentColor" stroke-width="2" fill="currentColor" fill-opacity="0.18"/>',
    arsenal: '<path d="M4 20l5-5m-1-7l9 9M5 4l3 1 9 9-3 3-9-9-1-3Zm15 0l-3 1-3 3m-4 4l-3 3m0 0l-3 5m15-16l-1 3-3 3m-2 6l4 4" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    chevron_left: '<path d="M15 5l-7 7 7 7" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    chevron_right: '<path d="M9 5l7 7-7 7" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    star: '<path d="M12 2.5l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.4 6.1 20.5l1.2-6.5L2.5 9.4l6.6-.9L12 2.5Z" fill="currentColor"/>',
    skull: '<path d="M12 3a7 7 0 0 0-7 7c0 2.5 1.3 4.6 3.2 5.8V19a1.5 1.5 0 0 0 1.5 1.5h4.6A1.5 1.5 0 0 0 15.8 19v-3.2C17.7 14.6 19 12.5 19 10a7 7 0 0 0-7-7Z" stroke="currentColor" stroke-width="1.9" fill="currentColor" fill-opacity="0.2"/><circle cx="9.2" cy="10.2" r="1.5" fill="currentColor"/><circle cx="14.8" cy="10.2" r="1.5" fill="currentColor"/>',
    send: '<path d="M3 11.5l18-7-7 18-2.6-7.4L3 11.5Z" fill="currentColor"/>',
    stage_0: '<path d="M12 21V9M12 13c-4 0-7-3-7-7 4 0 7 3 7 7Zm0-2c4 0 7-3 7-7-4 0-7 3-7 7Z" stroke="currentColor" stroke-width="2" fill="currentColor" fill-opacity="0.35" stroke-linejoin="round"/>',
    stage_1: '<path d="M2 19l7-11 4 6 3-4 6 9H2Z" fill="currentColor" fill-opacity="0.8"/>',
    stage_2: '<path d="M12 3a7 7 0 0 0-7 7c0 2.5 1.3 4.6 3.2 5.8V19a1.5 1.5 0 0 0 1.5 1.5h4.6A1.5 1.5 0 0 0 15.8 19v-3.2C17.7 14.6 19 12.5 19 10a7 7 0 0 0-7-7Z" fill="currentColor" fill-opacity="0.3" stroke="currentColor" stroke-width="1.8"/><circle cx="9.3" cy="10.3" r="1.4" fill="currentColor"/><circle cx="14.7" cy="10.3" r="1.4" fill="currentColor"/>',
    stage_3: '<path d="M3 18h18l-1.5-10-4.5 4L12 5l-3 7-4.5-4L3 18Z" fill="currentColor"/>',
    jump: '<path d="M6 15l6-6 6 6M6 20l6-6 6 6" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
    melee: '<path d="M19 5l-9 9M14 4l6 6M7 11l6 6M5 19l4-4" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
    fire: '<path d="M12 2.5c1.5 4 6 5.5 6 10.5a6 6 0 1 1-12 0c0-2.7 1.4-4.8 3-6-.2 2.2 1 3.3 2 3.3 1.4-1.5 1-4.8 1-7.8Z" fill="currentColor"/>',
    ping: '<circle cx="12" cy="12" r="7" stroke="currentColor" stroke-width="2.2" fill="none"/><path d="M12 2v4M12 18v4M2 12h4M18 12h4" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/><circle cx="12" cy="12" r="1.8" fill="currentColor"/>',
    link: '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1.4 1.4M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1.4-1.4" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" fill="none"/>',
    grid: '<rect x="4" y="4" width="6.5" height="6.5" rx="1.5" fill="currentColor"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5" fill="currentColor"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5" fill="currentColor"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5" fill="currentColor"/>',
    homing: '<circle cx="12" cy="12" r="6" stroke="currentColor" stroke-width="2" fill="none"/><circle cx="12" cy="12" r="2" fill="currentColor"/><path d="M12 2v4M12 18v4M2 12h4M18 12h4" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    wave: '<path d="M2 14c3-5 6 5 9 0s6 5 11 0M4 9c3-3 5 3 8 0s5 3 8 0" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" fill="none"/>',
    arc: '<path d="M4 18C6 7 18 7 20 18M9 18l3-5 3 5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" fill="none"/>',
    storm: '<path d="M13 2L4 14h7l-1 8 10-12h-7l0-8Z" fill="currentColor"/>',
    chain: '<path d="M9 15l6-6M10 7.5a3.5 3.5 0 0 1 5 0l1.5 1.5a3.5 3.5 0 0 1 0 5M14 16.5a3.5 3.5 0 0 1-5 0L7.5 15a3.5 3.5 0 0 1 0-5" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" fill="none"/>',
    orbit: '<ellipse cx="12" cy="12" rx="9" ry="4.2" transform="rotate(-24 12 12)" stroke="currentColor" stroke-width="2" fill="none"/><circle cx="12" cy="12" r="2.6" fill="currentColor"/><circle cx="19" cy="9" r="1.8" fill="currentColor"/>',
  };

  function iconSvg(name, size = 20, color = '') {
    const body = ICONS[name] || ICONS.star;
    const svg = document.createElementNS
      ? document.createElementNS('http://www.w3.org/2000/svg', 'svg')
      : document.createElement('svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('width', String(size));
    svg.setAttribute('height', String(size));
    svg.setAttribute('aria-hidden', 'true');
    svg.setAttribute('data-icon', name);
    svg.style.display = 'block';
    svg.style.flexShrink = '0';
    if (color) svg.style.color = color;
    svg.innerHTML = body;
    return svg;
  }

  function weaponIconName(category) {
    const c = String(category || '').toLowerCase();
    if (c.includes('flame') || c.includes('ember') || c.includes('flare') || c.includes('dragon')) return 'fire';
    if (c.includes('water') || c.includes('tidal') || c.includes('wave') || c.includes('geyser') || c.includes('rain')) return 'wave';
    if (c.includes('arc') || c.includes('skip') || c.includes('glaive')) return 'arc';
    if (c.includes('storm') || c.includes('lightning') || c.includes('beam')) return 'storm';
    if (c.includes('chain') || c.includes('tether') || c.includes('snare')) return 'chain';
    if (c.includes('orbit') || c.includes('spiral')) return 'orbit';
    if (c.includes('homing') || c.includes('split')) return 'homing';
    return 'melee';
  }

  function shortWeaponName(name) {
    const first = String(name || '').replace(/^Original\s+/i, '').split(/\s+/)[0] || name;
    return first ? first.charAt(0).toUpperCase() + first.slice(1) : first;
  }

  function familyBucket(category) {
    const c = String(category || '').toLowerCase();
    if (c.includes('homing') || c.includes('split')) return 'Homing';
    if (c.includes('flame') || c.includes('flare') || c.includes('mortar')) return 'Flame';
    if (c.includes('water') || c.includes('tidal') || c.includes('rain') || c.includes('geyser')) return 'Wave';
    if (c.includes('glaive') || c.includes('skip') || c.includes('ricochet') || c.includes('straight')) return 'Arc';
    if (c.includes('chain') || c.includes('tether') || c.includes('snare')) return 'Chain';
    if (c.includes('orbit') || c.includes('spiral') || c.includes('swarm')) return 'Orbit';
    if (c.includes('storm') || c.includes('beam')) return 'Storm';
    return 'Other';
  }

  // Pure E2DP binary pack parser: [4B 'E2DP'][4B uint32 LE manifestLen][JSON][raw PNGs]
  function parseE2DPPack(buffer) {
    if (!(buffer instanceof ArrayBuffer) || buffer.byteLength < 8) return null;
    const bytes = new Uint8Array(buffer);
    if (bytes[0] !== 0x45 || bytes[1] !== 0x32 || bytes[2] !== 0x44 || bytes[3] !== 0x50) return null;
    const view = new DataView(buffer);
    const manifestLen = view.getUint32(4, true);
    const dataStart = 8 + manifestLen;
    if (manifestLen === 0 || dataStart > buffer.byteLength) return null;
    let manifest;
    try {
      const text = new TextDecoder().decode(bytes.subarray(8, dataStart));
      manifest = JSON.parse(text);
    } catch {
      return null;
    }
    if (!manifest || typeof manifest !== 'object' || !manifest.entries || typeof manifest.entries !== 'object') {
      return null;
    }
    const payloadLen = buffer.byteLength - dataStart;
    for (const info of Object.values(manifest.entries)) {
      if (!info || typeof info.off !== 'number' || typeof info.len !== 'number') return null;
      if (info.off < 0 || info.len < 0 || info.off + info.len > payloadLen) return null;
    }
    return { manifest, dataStart, payload: bytes.subarray(dataStart) };
  }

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
  let soundEnabled = true;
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
  let activeCategory = 'All';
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

  // Compiled CraftPix E2DP runtime pack state
  let packLoaded = false;
  let packMeta = { heroes: {}, enemies: {}, stages: {} };
  const packBitmaps = new Map();
  const bgTintCache = new Map();
  const portraitUrls = [null, null, null, null];

  // Presentation state (#123 flash, #124 trailing HP, pose clocks, trails, impacts, dmg numbers)
  const enemyTrail = new Map();
  const enemyLastHp = new Map();
  const enemyFlash = new Map();
  const enemyAnimState = new Map(); // id -> { state, age }
  const playerAnimState = new Map(); // slot -> { anim, atkId, age, grounded, landingTick, sqX, sqY, flash, lastHp }
  const projTrails = new Map();
  const dmgNums = [];
  const impacts = [];
  const motes = Array.from({ length: 28 }, (_, i) => ({
    x: (i * 137) % 960,
    y: (i * 89) % 540,
    vy: -14 - (i % 5) * 6,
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

  function makePortraitEl(hc, sizePx = 44) {
    const idx = ((hc | 0) % 4 + 4) % 4;
    const h = HEROES[idx] || HEROES[0];
    const url = portraitUrls[idx];
    if (url) {
      const img = el('img', {
        src: url,
        alt: h.name,
        className: 'ec-portrait-img',
        style: { width: `${sizePx}px`, height: `${sizePx}px` },
      });
      img.setAttribute('data-hero-portrait', String(idx));
      return img;
    }
    const badge = el('div', {
      className: 'ec-portrait-fb',
      style: { width: `${sizePx}px`, height: `${sizePx}px`, borderColor: h.color, color: h.color },
    }, [iconSvg(idx === 1 ? 'orbit' : idx === 2 ? 'shield' : idx === 3 ? 'arsenal' : 'melee', Math.round(sizePx * 0.56))]);
    badge.setAttribute('data-hero-portrait', String(idx));
    return badge;
  }

  function refreshPortraits() {
    if (dom.heroBtns) {
      dom.heroBtns.forEach((btn, i) => {
        const slot = btn.querySelector?.('.ec-portrait-slot');
        if (slot) {
          slot.innerHTML = '';
          slot.append(makePortraitEl(i, 56));
        }
      });
    }
    if (lobbyOpen) renderLobby();
    renderUI();
  }

  function bytesToDataUrl(bytes, mime = 'image/png') {
    let bin = '';
    const chunk = 0x8000;
    for (let i = 0; i < bytes.length; i += chunk) {
      bin += String.fromCharCode(...bytes.subarray(i, i + chunk));
    }
    return `data:${mime};base64,${btoa(bin)}`;
  }

  async function loadAssetPack() {
    if (typeof fetch !== 'function') return false;
    try {
      const resp = await fetch('ember_2d_pack.bin');
      if (!resp || !resp.ok || typeof resp.arrayBuffer !== 'function') return false;
      const buf = await resp.arrayBuffer();
      const parsed = parseE2DPPack(buf);
      if (!parsed) return false;
      packMeta = {
        heroes: parsed.manifest.meta?.heroes || {},
        enemies: parsed.manifest.meta?.enemies || {},
        stages: parsed.manifest.meta?.stages || {},
      };
      const entries = Object.entries(parsed.manifest.entries);
      if (typeof createImageBitmap === 'function' && typeof Blob === 'function') {
        await Promise.all(entries.map(async ([key, info]) => {
          const slice = parsed.payload.subarray(info.off, info.off + info.len);
          try {
            const blob = new Blob([slice], { type: 'image/png' });
            const bmp = await createImageBitmap(blob);
            packBitmaps.set(key, bmp);
            const pm = key.match(/^portraits\/hero_([0-3])\.png$/);
            if (pm) {
              const idx = Number(pm[1]);
              if (typeof URL !== 'undefined' && typeof URL.createObjectURL === 'function') {
                portraitUrls[idx] = URL.createObjectURL(blob);
              } else {
                portraitUrls[idx] = bytesToDataUrl(slice);
              }
            }
          } catch { /* ignore single corrupt image */ }
        }));
      } else {
        for (let i = 0; i < 4; i++) {
          const info = parsed.manifest.entries[`portraits/hero_${i}.png`];
          if (info) portraitUrls[i] = bytesToDataUrl(parsed.payload.subarray(info.off, info.off + info.len));
        }
      }
      packLoaded = packBitmaps.size > 0;
      bgTintCache.clear();
      refreshPortraits();
      return packLoaded;
    } catch {
      return false;
    }
  }

  function injectStyles() {
    if (document.getElementById('ember-c2d-style')) return;
    const style = el('style', { id: 'ember-c2d-style', text: `
      #ember-c2d-ui {
        position: fixed; inset: 0; z-index: 20; pointer-events: none;
        font-family: Georgia, "Times New Roman", serif, system-ui; color: #f3ead7;
        padding: env(safe-area-inset-top,0px) env(safe-area-inset-right,0px) env(safe-area-inset-bottom,0px) env(safe-area-inset-left,0px);
        box-sizing: border-box;
      }
      .ec-sans { font-family: system-ui, -apple-system, Segoe UI, sans-serif; }
      /* Forged dark-obsidian iron buttons with hammered-gold bevel */
      .ec-btn {
        display: inline-flex; align-items: center; justify-content: center; gap: 6px;
        background: linear-gradient(180deg, #323136 0%, #201f24 55%, #19181d 100%);
        color: #f4ebd8; border: 1.5px solid #8a6b39;
        box-shadow: inset 0 1px 0 rgba(255,224,148,0.22), inset 0 -1px 0 rgba(0,0,0,0.55), 0 2px 6px rgba(0,0,0,0.45);
        border-radius: 7px; min-height: 44px; min-width: 44px; padding: 6px 12px;
        font: 700 13px/1.1 system-ui, sans-serif; letter-spacing: 0.02em;
        cursor: pointer; touch-action: manipulation; box-sizing: border-box;
      }
      .ec-btn:hover { border-color: #e6b85c; color: #fff7e4; }
      .ec-btn:active { transform: translateY(1px); border-color: #ffd87d; }
      .ec-btn.primary {
        background: linear-gradient(180deg, #eb8630 0%, #c85b1b 52%, #983a10 100%);
        border: 2px solid #f2c464; color: #fff7e8;
        box-shadow: inset 0 1px 0 rgba(255,244,210,0.48), 0 0 14px rgba(235,118,38,0.42), 0 3px 8px rgba(0,0,0,0.55);
      }
      .ec-btn.active {
        background: linear-gradient(180deg, #4b351e 0%, #2e2012 100%);
        border: 2px solid #f0be5b; color: #ffe7a8;
        box-shadow: inset 0 0 10px rgba(238,176,72,0.26), 0 0 8px rgba(238,176,72,0.28);
      }
      .ec-btn.icon-btn { padding: 0; width: 44px; height: 44px; min-width: 44px; min-height: 44px; }
      .ec-btn.icon-btn.sm { width: 38px; height: 38px; min-width: 38px; min-height: 38px; }
      .ec-btn.icon-btn.danger { background: linear-gradient(180deg, #752a25 0%, #4b1815 100%); border-color: #b85b4a; }
      /* Forged obsidian panel with double gold bevel + brass corner studs */
      .ec-card {
        position: relative; pointer-events: auto;
        background:
          radial-gradient(circle at 8px 8px, #d9ae5a 2px, transparent 2.6px),
          radial-gradient(circle at calc(100% - 8px) 8px, #d9ae5a 2px, transparent 2.6px),
          radial-gradient(circle at 8px calc(100% - 8px), #d9ae5a 2px, transparent 2.6px),
          radial-gradient(circle at calc(100% - 8px) calc(100% - 8px), #d9ae5a 2px, transparent 2.6px),
          linear-gradient(180deg, #25272d 0%, #191a1f 100%);
        border: 2.5px solid #a87e3c;
        box-shadow: inset 0 0 0 2px #2c2419, inset 0 0 0 3px rgba(242,199,112,0.32), 0 14px 36px rgba(0,0,0,0.72);
        border-radius: 11px; padding: 16px; box-sizing: border-box;
        max-width: 560px; width: calc(100vw - 24px); max-height: calc(100dvh - 24px); overflow-y: auto;
      }
      .ec-crest {
        display: inline-flex; flex-direction: column; align-items: center; padding: 8px 18px 6px;
        background: linear-gradient(180deg, #322b23 0%, #1a1714 100%);
        border: 2px solid #c99949; border-radius: 10px;
        box-shadow: inset 0 0 0 1.5px rgba(255,220,140,0.38), 0 4px 12px rgba(0,0,0,0.55);
      }
      .ec-crest-title {
        font: 900 22px/0.98 Georgia, serif; letter-spacing: 0.05em;
        color: #f3c464; text-shadow: 0 2px 0 #3a230b, 0 0 12px rgba(243,196,100,0.35);
      }
      .ec-overlay {
        position: fixed; inset: 0; background: rgba(6,5,7,0.56); display: flex; align-items: center;
        justify-content: center; pointer-events: auto; z-index: 40; padding: 12px; box-sizing: border-box;
      }
      .ec-pill {
        display: inline-flex; align-items: center; gap: 5px; font: 700 11px/1 system-ui, sans-serif;
        padding: 4px 9px; border-radius: 999px;
        background: rgba(24,20,19,0.92); border: 1.5px solid #967139; color: #f3ead7;
      }
      .ec-grid2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
      .ec-grid4 { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 8px; }
      @media (max-width: 500px) { .ec-grid4 { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
      @media (max-height: 430px) {
        .ec-card { padding: 10px; }
        .ec-btn { min-height: 40px; font-size: 12px; padding: 4px 8px; }
      }
      /* Hero portrait cards */
      .ec-hero-card {
        position: relative; display: flex; flex-direction: column; align-items: center; gap: 4px;
        padding: 6px; background: linear-gradient(180deg, #2b2d34 0%, #191a20 100%);
        border: 2px solid #59555e; border-radius: 8px; cursor: pointer; color: #d8ccb4;
        font: 700 12px/1.1 system-ui, sans-serif;
        box-shadow: inset 0 0 0 1px rgba(255,255,255,0.08);
      }
      .ec-hero-card.active {
        border-color: #f5bf56; color: #fff4d8;
        background: linear-gradient(180deg, #3e2e1a 0%, #241910 100%);
        box-shadow: inset 0 0 0 1px rgba(255,232,165,0.45), 0 0 12px rgba(242,162,56,0.48);
      }
      .ec-hero-star {
        position: absolute; top: 3px; right: 3px; color: #ffd45e; filter: drop-shadow(0 1px 2px #000);
      }
      .ec-portrait-img {
        image-rendering: pixelated; object-fit: cover; border-radius: 5px;
        background: #141216; border: 1.5px solid rgba(255,220,145,0.28); display: block;
      }
      .ec-portrait-fb {
        display: flex; align-items: center; justify-content: center; border-radius: 5px;
        background: linear-gradient(180deg, #262328 0%, #141216 100%); border: 1.5px solid #8a6b39;
      }
      /* HUD plates & beveled HP bars */
      .ec-hud-box {
        background: linear-gradient(180deg, #27282e 0%, #17181d 100%);
        border: 2px solid #96723b;
        box-shadow: inset 0 0 0 1px rgba(255,222,150,0.22), 0 3px 10px rgba(0,0,0,0.55);
        border-radius: 8px; padding: 5px 8px; pointer-events: none;
      }
      .ec-party-plate {
        display: flex; align-items: center; gap: 7px; padding: 4px 8px 4px 4px; min-width: 118px;
      }
      .ec-party-plate.active-slot {
        border-color: #6ce4f8; box-shadow: inset 0 0 0 1px rgba(140,242,255,0.45), 0 0 10px rgba(96,220,250,0.42);
      }
      .ec-bar-bg {
        position: relative; height: 9px; background: #141112; border-radius: 4px; overflow: hidden;
        border: 1.5px solid #6e5938; box-shadow: inset 0 2px 3px rgba(0,0,0,0.75);
      }
      .ec-bar-trail { position: absolute; inset: 0 auto 0 0; background: linear-gradient(180deg, #ffe38e 0%, #d4962c 100%); }
      .ec-bar-fill { position: absolute; inset: 0 auto 0 0; background: linear-gradient(180deg, #e85447 0%, #9f1f1d 100%); }
      .ec-swatches { display: flex; gap: 3px; height: 7px; margin-top: 3px; }
      .ec-swatches > span {
        flex: 1; border-radius: 2px; border: 1px solid rgba(255,255,255,0.25);
        box-shadow: inset 0 1px 1px rgba(255,255,255,0.4);
      }
      .ec-input {
        width: 100%; box-sizing: border-box; min-height: 44px; padding: 8px 10px; font: 600 14px system-ui, sans-serif;
        background: #14151a; color: #f3ead7; border: 1.5px solid #6e5836; border-radius: 7px;
        box-shadow: inset 0 2px 4px rgba(0,0,0,0.65);
      }
      .ec-input:focus { outline: none; border-color: #e8b85c; }
      .ec-input-row { display: flex; align-items: center; gap: 6px; }
      .ec-input-wrap { position: relative; flex: 1; display: flex; align-items: center; gap: 6px; }
      /* Forged touch controls */
      .ec-touch-pad { position: fixed; inset: 0; pointer-events: none; z-index: 25; }
      .ec-stick-zone {
        position: fixed; left: calc(env(safe-area-inset-left,0px) + 18px); bottom: calc(env(safe-area-inset-bottom,0px) + 22px);
        width: 128px; height: 128px; border-radius: 50%; pointer-events: auto; touch-action: none;
        background: radial-gradient(circle, #2a2828 0%, #171618 72%);
        border: 3px solid #a88244;
        box-shadow: inset 0 0 16px rgba(0,0,0,0.85), 0 0 0 2px rgba(242,199,112,0.22), 0 6px 18px rgba(0,0,0,0.65);
      }
      .ec-stick-knob {
        position: absolute; left: 50%; top: 50%; width: 54px; height: 54px; margin: -27px 0 0 -27px;
        border-radius: 50%; pointer-events: none;
        background: radial-gradient(circle at 35% 32%, #4e4d52 0%, #242328 70%);
        border: 2.5px solid #e6be6c;
        box-shadow: 0 3px 8px rgba(0,0,0,0.75);
      }
      .ec-act-cluster {
        position: fixed; right: calc(env(safe-area-inset-right,0px) + 18px); bottom: calc(env(safe-area-inset-bottom,0px) + 22px);
        display: grid; grid-template-columns: repeat(2, 66px); gap: 10px; pointer-events: none;
      }
      .ec-act-btn {
        width: 66px; height: 66px; border-radius: 50%; pointer-events: auto; touch-action: none;
        background: radial-gradient(circle at 38% 30%, #3a3736 0%, #1b191b 78%);
        color: #f6e7c8; border: 3px solid #b88d48;
        box-shadow: inset 0 0 0 1.5px rgba(255,220,145,0.28), 0 4px 12px rgba(0,0,0,0.65);
        display: flex; align-items: center; justify-content: center; user-select: none; cursor: pointer;
      }
      .ec-act-btn.down {
        background: radial-gradient(circle, #ea812c 0%, #9b370d 85%);
        box-shadow: 0 0 16px rgba(242,132,48,0.65);
      }
      .ec-stage-box {
        position: fixed; left: 50%; transform: translateX(-50%); top: calc(env(safe-area-inset-top,0px) + 8px);
        min-width: 172px; max-width: 268px;
      }
      .ec-weapon-bar {
        position: fixed; left: 50%; transform: translateX(-50%); bottom: calc(env(safe-area-inset-bottom,0px) + 12px);
        display: flex; align-items: center; gap: 6px;
        background: linear-gradient(180deg, #27282e 0%, #16171c 100%);
        border: 2px solid #a87e3c;
        box-shadow: inset 0 0 0 1px rgba(255,222,150,0.24), 0 6px 18px rgba(0,0,0,0.65);
        border-radius: 10px; padding: 5px 7px; pointer-events: auto; max-width: calc(100vw - 16px);
      }
      .ec-weapon-slot {
        display: flex; align-items: center; gap: 8px; min-width: 146px; max-width: 210px;
        background: #14151a; border: 1.5px solid #6e5836; border-radius: 6px; padding: 4px 8px;
      }
      /* Phone controller forged plate & compass reticle */
      .ec-ctrl-reticle {
        position: fixed; left: 50%; top: 41%; width: 148px; height: 148px; margin: -74px 0 0 -74px;
        border-radius: 50%; pointer-events: none;
        background: radial-gradient(circle, rgba(242,174,66,0.18) 0%, rgba(24,20,16,0.72) 55%, transparent 72%);
        border: 2.5px solid #c99949;
        box-shadow: 0 0 22px rgba(235,162,56,0.38), inset 0 0 0 6px #1e1c1c, inset 0 0 0 8px rgba(242,199,112,0.32);
        display: flex; align-items: center; justify-content: center;
      }
      .ec-ctrl-reticle-core {
        width: 14px; height: 14px; border-radius: 50%;
        background: #ffd46b; box-shadow: 0 0 12px #ff9e38;
      }
      @media (max-width: 600px) and (orientation: portrait) {
        .ec-stage-box {
          left: calc(env(safe-area-inset-left,0px) + 8px); transform: none;
          top: calc(env(safe-area-inset-top,0px) + 64px); max-width: calc(100vw - 16px);
        }
        .ec-weapon-bar.with-touch {
          top: auto; bottom: calc(env(safe-area-inset-bottom,0px) + 174px);
        }
      }
      /* Arsenal Drawer */
      .ec-drawer {
        position: relative; pointer-events: auto;
        background: linear-gradient(180deg, #25272d 0%, #17181d 100%);
        border: 2.5px solid #a87e3c;
        box-shadow: inset 0 0 0 2px #2c2419, inset 0 0 0 3px rgba(242,199,112,0.32), 0 14px 36px rgba(0,0,0,0.78);
        border-radius: 12px; width: min(640px, calc(100vw - 24px)); max-height: min(84dvh, 640px);
        display: flex; flex-direction: column; gap: 10px; padding: 14px; box-sizing: border-box;
      }
      .ec-pills { display: flex; gap: 6px; overflow-x: auto; padding-bottom: 4px; flex-shrink: 0; scrollbar-width: thin; scrollbar-color: #8a6b39 transparent; }
      .ec-pills::-webkit-scrollbar, .ec-wgrid::-webkit-scrollbar { height: 5px; width: 6px; }
      .ec-pills::-webkit-scrollbar-track, .ec-wgrid::-webkit-scrollbar-track { background: transparent; }
      .ec-pills::-webkit-scrollbar-thumb, .ec-wgrid::-webkit-scrollbar-thumb { background: #705731; border-radius: 3px; }
      .ec-wgrid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 8px; overflow-y: auto; flex: 1; scrollbar-width: thin; scrollbar-color: #8a6b39 transparent; }
      @media (max-width: 580px) { .ec-wgrid { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
      @media (max-width: 340px) { .ec-wgrid { grid-template-columns: 1fr; } }
      .ec-wcard {
        position: relative; display: flex; gap: 8px; align-items: center; text-align: left; padding: 8px;
        background: linear-gradient(180deg, #212228 0%, #15161b 100%);
        border: 1.5px solid #4e5058; border-radius: 8px; color: #f3ead7; cursor: pointer; min-height: 62px;
      }
      .ec-wcard.sel {
        background: linear-gradient(180deg, #3f2d19 0%, #24190f 100%);
        border: 2px solid #f2be5c; box-shadow: 0 0 12px rgba(242,162,56,0.38);
      }
      .ec-wcard-ico {
        width: 38px; height: 38px; border-radius: 6px; flex-shrink: 0;
        display: flex; align-items: center; justify-content: center;
        background: #141418; border: 1.5px solid rgba(255,220,145,0.28);
      }
      /* Active Room 2x2 seat grid */
      .ec-seat-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
      .ec-seat-card {
        display: flex; align-items: center; gap: 8px; padding: 8px; border-radius: 8px;
        background: #18191e; border: 1.5px solid #4c4952; min-height: 62px; box-sizing: border-box;
      }
      .ec-seat-card.empty { border-style: dashed; border-color: #55525a; justify-content: center; color: #7e7a82; }
      .ec-room-row {
        display: flex; align-items: center; justify-content: space-between; gap: 8px;
        padding: 6px 8px; background: linear-gradient(180deg, #27282e 0%, #1a1b20 100%);
        border: 1.5px solid #6b5636; border-radius: 7px;
      }
      .ec-dot { width: 9px; height: 9px; border-radius: 50%; display: inline-block; background: #5ed87a; box-shadow: 0 0 6px #5ed87a; }
      .ec-toggle-tile {
        display: flex; align-items: center; justify-content: space-between; gap: 8px; padding: 10px 12px;
      }
      .ec-mode-tile {
        flex-direction: column; padding: 12px 10px; gap: 6px; min-height: 76px;
      }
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
    enemyTrail.clear(); enemyLastHp.clear(); enemyFlash.clear(); enemyAnimState.clear();
    playerAnimState.clear(); projTrails.clear(); dmgNums.length = 0; impacts.length = 0;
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

  // Sprite/tile helpers matching Godot WorldRenderer, CharacterView, EnemyView
  function getStageBmp(idx, name) {
    return packBitmaps.get(`stages/stage_${idx}/${name}.png`) || null;
  }

  function getTintedBg(idx, layerIdx, name) {
    const bmp = getStageBmp(idx, name);
    if (!bmp) return null;
    const key = `${idx}:${layerIdx}`;
    const cached = bgTintCache.get(key);
    if (cached) return cached;
    if (typeof document === 'undefined' || !document.createElement) return bmp;
    const w = bmp.width || 1, h = bmp.height || 1;
    const off = document.createElement('canvas');
    off.width = w; off.height = h;
    const octx = off.getContext && off.getContext('2d');
    if (!octx || !octx.drawImage) return bmp;
    octx.imageSmoothingEnabled = false;
    octx.drawImage(bmp, 0, 0);
    const st = STAGES[idx] || STAGES[0];
    octx.globalCompositeOperation = 'multiply';
    octx.fillStyle = layerIdx === 0 ? blendHex(st.bg, '#ffffff', 0.12) : st.bg;
    octx.fillRect(0, 0, w, h);
    octx.globalCompositeOperation = 'destination-in';
    octx.drawImage(bmp, 0, 0);
    bgTintCache.set(key, off);
    return off;
  }

  function blendHex(a, b, t) {
    const pa = parseInt(a.slice(1), 16), pb = parseInt(b.slice(1), 16);
    const r = Math.round(((pa >> 16) & 255) * (1 - t) + ((pb >> 16) & 255) * t);
    const g = Math.round(((pa >> 8) & 255) * (1 - t) + ((pb >> 8) & 255) * t);
    const bl = Math.round((pa & 255) * (1 - t) + (pb & 255) * t);
    return `rgb(${r},${g},${bl})`;
  }

  function stripMeta(idx, metaKey, bmp) {
    const md = packMeta.stages?.[String(idx)]?.[metaKey];
    if (md && md.frame_w && md.frame_h && md.frame_count) {
      return { count: Math.max(1, md.frame_count | 0), w: Math.max(1, md.frame_w), h: Math.max(1, md.frame_h) };
    }
    if (bmp) return { count: 1, w: Math.max(1, bmp.width || 32), h: Math.max(1, bmp.height || 32) };
    return { count: 1, w: 32, h: 32 };
  }

  function draw3SliceRow(x, y, w, h, tl, tm, tr, fallbackCol) {
    if (!tm) {
      ctx.fillStyle = fallbackCol;
      ctx.fillRect(x, y, w, h);
      ctx.strokeStyle = 'rgba(255,255,255,0.14)';
      ctx.lineWidth = 1;
      ctx.strokeRect(x + 1, y + 1, Math.max(0, w - 2), Math.max(0, h - 2));
      return;
    }
    const texL = tl || tm;
    const texR = tr || tm;
    const capW = Math.min(TILE_SZ, w * 0.5);
    const midL = x + capW;
    const midR = x + w - capW;
    ctx.drawImage(texL, 0, 0, texL.width, texL.height, x, y, capW, h);
    let cx = midL;
    while (cx < midR - 0.01) {
      const segW = Math.min(TILE_SZ, midR - cx);
      ctx.drawImage(tm, 0, 0, tm.width * (segW / TILE_SZ), tm.height, cx, y, segW, h);
      cx += TILE_SZ;
    }
    if (w > capW + 0.01) {
      ctx.drawImage(texR, 0, 0, texR.width, texR.height, midR, y, capW, h);
    }
  }

  function draw9SlicePlatform(idx, x, y, w, h) {
    const topL = getStageBmp(idx, 'tile_top_l');
    const topM = getStageBmp(idx, 'tile_top_m');
    const topR = getStageBmp(idx, 'tile_top_r');
    const fillL = getStageBmp(idx, 'tile_fill_l');
    const fillM = getStageBmp(idx, 'tile_fill_m') || topM;
    const fillR = getStageBmp(idx, 'tile_fill_r');
    const topH = Math.min(TILE_SZ, h);
    draw3SliceRow(x, y, w, topH, topL, topM, topR, STAGES[idx]?.tileTop || '#4b5a63');
    let ry = y + topH;
    while (ry < y + h - 0.01) {
      const rh = Math.min(TILE_SZ, y + h - ry);
      draw3SliceRow(x, ry, w, rh, fillL, fillM, fillR, STAGES[idx]?.tileBody || '#313a40');
      ry += TILE_SZ;
    }
  }

  function drawGlow(cx, cy, radius, color, alphaScale = 1) {
    const g = ctx.createRadialGradient(cx, cy, 2, cx, cy, radius);
    g.addColorStop(0, color);
    g.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.globalAlpha = 0.28 * alphaScale;
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(cx, cy, radius, 0, Math.PI * 2); ctx.fill();
    ctx.globalAlpha = 1;
  }

  function drawBottomAlignedStrip(idx, bmp, metaKey, footX, footY, targetH, fps, alpha = 1) {
    if (!bmp) return false;
    const md = stripMeta(idx, metaKey, bmp);
    const fidx = Math.floor(clockSec * fps) % md.count;
    const drawW = targetH * (md.w / Math.max(1, md.h));
    ctx.globalAlpha = alpha;
    ctx.drawImage(bmp, fidx * md.w, 0, md.w, md.h, footX - drawW * 0.5, footY - targetH, drawW, targetH);
    ctx.globalAlpha = 1;
    return true;
  }

  // Scratch offscreen canvas for silhouette-only hit flash (avoids tinting background box).
  let flashCanvas = null;
  let flashCtx = null;

  function drawSpriteFrame(bmp, sx, sy, sw, sh, ax, ay, flashAlpha) {
    if (flashAlpha <= 0 || typeof document === 'undefined' || !document.createElement) {
      ctx.drawImage(bmp, sx, sy, sw, sh, -ax, -ay, sw, sh);
      return;
    }
    const iw = Math.max(1, Math.ceil(sw));
    const ih = Math.max(1, Math.ceil(sh));
    if (!flashCanvas) {
      flashCanvas = document.createElement('canvas');
      flashCtx = flashCanvas.getContext ? flashCanvas.getContext('2d') : null;
    }
    if (!flashCtx || !flashCtx.drawImage) {
      ctx.drawImage(bmp, sx, sy, sw, sh, -ax, -ay, sw, sh);
      return;
    }
    if (flashCanvas.width !== iw) flashCanvas.width = iw;
    if (flashCanvas.height !== ih) flashCanvas.height = ih;
    flashCtx.globalCompositeOperation = 'source-over';
    flashCtx.clearRect(0, 0, iw, ih);
    flashCtx.imageSmoothingEnabled = false;
    flashCtx.drawImage(bmp, sx, sy, sw, sh, 0, 0, sw, sh);
    flashCtx.globalCompositeOperation = 'source-atop';
    flashCtx.fillStyle = `rgba(255,244,214,${flashAlpha})`;
    flashCtx.fillRect(0, 0, iw, ih);
    flashCtx.globalCompositeOperation = 'source-over';
    ctx.drawImage(flashCanvas, 0, 0, sw, sh, -ax, -ay, sw, sh);
  }

  function drawCraftPixHero(p, dt) {
    const hc = ((p.heroClass | 0) % 4 + 4) % 4;
    const h = HEROES[hc] || HEROES[0];
    const hmeta = packMeta.heroes?.[String(hc)] || {};
    const clips = hmeta.clips || {};
    let st = playerAnimState.get(p.slot);
    if (!st) {
      st = { anim: -1, atkId: -1, age: 0, grounded: true, landingTick: -99, sqX: 1, sqY: 1, flash: 0, lastHp: p.hp, tick: 0 };
      playerAnimState.set(p.slot, st);
    }
    st.tick++;
    if (p.hp < st.lastHp) st.flash = lowFlash ? 0.04 : 0.06;
    st.lastHp = p.hp;
    if (!p.grounded && st.grounded && p.vy < -1) { st.sqX = 0.84; st.sqY = 1.18; }
    else if (p.grounded && !st.grounded) { st.landingTick = st.tick; st.sqX = 1.2; st.sqY = 0.82; }
    st.sqX += (1 - st.sqX) * Math.min(1, dt * 14);
    st.sqY += (1 - st.sqY) * Math.min(1, dt * 14);
    st.flash = Math.max(0, st.flash - dt);

    const atkId = p.attackTicks > 0 ? 1 : 0;
    if (p.anim !== st.anim || atkId !== st.atkId) st.age = 0;
    else st.age++;
    st.anim = p.anim; st.atkId = atkId; st.grounded = p.grounded;

    let clip = HERO_CLIP_NAMES[Math.max(0, Math.min(HERO_CLIP_NAMES.length - 1, p.anim | 0))] || 'Idle';
    const landed = st.tick - st.landingTick;
    if (hc === 3 && p.anim === 0 && landed >= 0 && landed < SABER_LANDING.length && packBitmaps.has(`character/hero_3/Jump.png`)) {
      clip = 'Jump';
    }
    let bmp = packBitmaps.get(`character/hero_${hc}/${clip}.png`);
    if (!bmp) {
      clip = 'Idle';
      bmp = packBitmaps.get(`character/hero_${hc}/Idle.png`);
    }
    if (!bmp) return false;

    const cinfo = clips[clip] || {};
    const cw = hmeta.cell_w || 128;
    const ch = hmeta.cell_h || 128;
    const frames = Array.isArray(cinfo.frames) && cinfo.frames.length ? cinfo.frames : [0];
    const count = frames.length;
    const spdMap = hc === 3 ? SABER_SPEEDS : HERO_SPEEDS;
    const spd = spdMap[clip] || 10;
    let fi = 0;
    if (hc === 3 && p.anim === 0 && clip === 'Jump' && landed >= 0 && landed < SABER_LANDING.length) {
      fi = Math.min(count - 1, SABER_LANDING[landed]);
    } else if (p.anim === 3) {
      if (hc === 3 && count >= 5) {
        const attackAge = Math.max(0, Math.min(23, 24 - Math.round(p.attackTicks)));
        while (fi < SABER_ATTACK_ENDS.length - 1 && attackAge >= SABER_ATTACK_ENDS[fi]) fi++;
      } else {
        const t = Math.max(0, Math.min(0.999, 1 - p.attackTicks / 24));
        fi = Math.floor(t * count);
      }
    } else if (p.anim === 2 && hc === 3 && count >= 13) {
      if (st.age < 3 && p.vy < -4.5) fi = st.age;
      else if (p.vy < -0.3) fi = Math.max(3, Math.min(7, 3 + Math.floor(((p.vy + 4.8) / 4.8) * 5)));
      else if (p.vy <= 1.0) fi = 8;
      else fi = Math.max(9, Math.min(12, 9 + Math.floor(((p.vy - 1.0) / 6.5) * 4)));
    } else if (p.anim === 6) {
      fi = Math.min(count - 1, Math.floor(st.age * 0.16));
    } else {
      fi = Math.floor((st.age * spd) / 60) % count;
    }

    const cellIdx = frames[fi] | 0;
    let sx = cellIdx * cw, sy = 0, sw = cw, sh = ch;
    let ax = cinfo.anchor_x ?? hmeta.anchor_x ?? h.ax;
    let ay = cinfo.anchor_y ?? hmeta.anchor_y ?? h.ay;
    if (hc === 3) {
      if (clip === 'Attack 1' && cellIdx < SABER_ATTACK_REGIONS.length) {
        const r = SABER_ATTACK_REGIONS[cellIdx];
        sx = r[0]; sy = r[1]; sw = r[2]; sh = r[3];
        ax = cellIdx * 128 + 76 - sx;
        ay = 111;
      } else if (clip === 'Jump' && cellIdx < SABER_JUMP_FEET.length) {
        ay = SABER_JUMP_FEET[cellIdx];
      }
    }

    const f = p.facing >= 0 ? 1 : -1;
    const sc = hmeta.scale || h.scale || 1.0;
    const rim = SLOT_COLORS[(p.slot - 1) % 4] || '#ffd46b';
    ctx.save();
    ctx.translate(p.x, p.y);
    if (!p.alive) ctx.globalAlpha = 0.42;
    if (p.grounded) {
      ctx.fillStyle = 'rgba(0,0,0,0.34)';
      ctx.beginPath(); ctx.ellipse(0, -1, 15, 4, 0, 0, Math.PI * 2); ctx.fill();
    }
    ctx.scale(f * st.sqX * sc, st.sqY * sc);
    drawSpriteFrame(bmp, sx, sy, sw, sh, ax, ay, st.flash > 0 ? (lowFlash ? 0.42 : 0.78) : 0);
    ctx.restore();

    if (p.slot === localSlot && p.alive) {
      ctx.fillStyle = rim;
      ctx.beginPath(); ctx.moveTo(p.x - 6, p.y - 80); ctx.lineTo(p.x + 6, p.y - 80); ctx.lineTo(p.x, p.y - 72); ctx.closePath(); ctx.fill();
    }
    return true;
  }

  function drawCraftPixEnemy(en, isHurtFlash, isWindup) {
    const rig = en.archetype === 4 ? `boss_${Math.max(0, Math.min(2, stageIndex))}` : (ENEMY_KEYS[Math.max(0, Math.min(3, en.archetype))] || 'walker');
    const emeta = packMeta.enemies?.[rig] || {};
    const clips = emeta.clips || {};
    const isDead = en.hp <= 0 || en.fsm === 7;
    const isHurt = !isDead && (en.staggerTicks > 0 || en.hurtTicks > 0 || en.fsm === 6);
    const isAtk = !isDead && !isHurt && !isWindup && en.fsm === 4;
    const isWalk = !isDead && !isHurt && !isWindup && !isAtk && (en.fsm === 1 || en.fsm === 2);
    const stKey = isDead ? 7 : isHurt ? 6 : isWindup ? 3 : isAtk ? 4 : isWalk ? 1 : 0;
    let ast = enemyAnimState.get(en.id);
    if (!ast) { ast = { state: stKey, age: 0 }; enemyAnimState.set(en.id, ast); }
    if (ast.state !== stKey) { ast.state = stKey; ast.age = 0; }
    else ast.age++;

    let clip = isDead ? 'Dead' : isHurt ? 'Hurt' : (isWindup || isAtk) ? 'Attack' : isWalk ? 'Walk' : 'Idle';
    let bmp = packBitmaps.get(`enemies/${rig}/${clip}.png`);
    if (!bmp) { clip = 'Idle'; bmp = packBitmaps.get(`enemies/${rig}/Idle.png`); }
    if (!bmp) return false;

    const cinfo = clips[clip] || {};
    const cw = emeta.cell_w || 128;
    const ch = emeta.cell_h || 128;
    const frames = Array.isArray(cinfo.frames) && cinfo.frames.length ? cinfo.frames : [0];
    const spd = ENEMY_SPEEDS[clip] || 10;
    let fi = 0;
    if (isWindup) fi = 0;
    else if (clip === 'Dead') fi = Math.min(frames.length - 1, Math.floor((ast.age * spd) / 60));
    else fi = Math.floor((ast.age * spd) / 60) % frames.length;
    const cellIdx = frames[fi] | 0;
    const ax = cinfo.anchor_x ?? emeta.anchor_x ?? cw * 0.5;
    const ay = cinfo.anchor_y ?? emeta.anchor_y ?? ch;
    const sc = emeta.scale || 1.0;
    const f = en.facing >= 0 ? 1 : -1;

    ctx.save();
    ctx.translate(en.x, en.y);
    if (isWindup) {
      drawGlow(0, -en.h * 0.55, Math.max(en.w, en.h) * 0.72, '#ffb830', 1.15);
      ctx.strokeStyle = '#ffb830';
      ctx.lineWidth = 2.5;
      ctx.beginPath(); ctx.ellipse(0, -en.h * 0.5, en.w * 0.72, en.h * 0.58, 0, 0, Math.PI * 2); ctx.stroke();
    } else if (en.staggerTicks > 0) {
      drawGlow(0, -en.h * 0.5, Math.max(en.w, en.h) * 0.65, '#ffaa33', 1.0);
    }
    ctx.scale(f * sc, sc);
    drawSpriteFrame(bmp, cellIdx * cw, 0, cw, ch, ax, ay, isHurtFlash ? (lowFlash ? 0.44 : 0.8) : 0);
    ctx.restore();
    return true;
  }

  function renderWorld(dt) {
    if (!ctx || !canvas) return;
    const vw = window.innerWidth, vh = window.innerHeight;
    if (isControllerSuppressed()) {
      const g = ctx.createLinearGradient(0, 0, 0, vh);
      g.addColorStop(0, '#1e1c1c');
      g.addColorStop(1, '#100f10');
      ctx.fillStyle = g;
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
      // On portrait touch play, lift the floor above the bottom weapon bar & touch controls.
      const portraitLiftPx = (vh > vw && isTouchVisible() && !isControllerSuppressed()) ? 190 : 0;
      camY = lastStage.height - viewH * 0.5 + portraitLiftPx / scale;
    }
    let sx = 0, sy = 0;
    if (shakeStr > 0.05 && shakeEnabled) {
      const osc = Math.sin(clockSec * 58);
      sx = shakeDirX * osc * shakeStr; sy = shakeDirY * osc * shakeStr;
      shakeStr = Math.max(0, shakeStr - dt * 24);
    } else shakeStr = 0;

    ctx.imageSmoothingEnabled = false;

    // 4-layer parallax background (real CraftPix layers when pack loaded, else gradient mountains)
    const bgNames = ['bg_sky', 'bg_clouds', 'bg_far', 'bg_mid'];
    const bgSpeeds = [0.05, 0.14, 0.28, 0.45];
    const hasRealBg = packLoaded && bgNames.some((n) => !!getStageBmp(stageIndex, n));
    if (hasRealBg) {
      ctx.fillStyle = theme.sky;
      ctx.fillRect(0, 0, vw, vh);
      for (let li = 0; li < bgNames.length; li++) {
        const layer = getTintedBg(stageIndex, li, bgNames[li]);
        if (!layer) continue;
        // Preserve aspect ratio on tall portrait screens so mountains never spike vertically.
        const bgW = Math.max(vw, vh * ((layer.width || 16) / Math.max(1, layer.height || 9)));
        const viewLeftPx = (camX - viewW * 0.5) * scale;
        let offX = (viewLeftPx * bgSpeeds[li]) % bgW;
        if (offX < 0) offX += bgW;
        ctx.globalAlpha = 0.72 - li * 0.06;
        for (let ti = -1; ti <= 1; ti++) {
          ctx.drawImage(layer, -offX + ti * bgW, 0, bgW, vh);
        }
      }
      ctx.globalAlpha = 1;
    } else {
      const grad = ctx.createLinearGradient(0, 0, 0, vh);
      grad.addColorStop(0, theme.skyTop);
      grad.addColorStop(1, theme.skyBot);
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, vw, vh);
      const drawMountains = (speed, color, amp, baseFrac, seed) => {
        ctx.fillStyle = color;
        ctx.beginPath(); ctx.moveTo(0, vh);
        const shift = (camX * speed) % 240;
        for (let x = -240; x <= vw + 240; x += 60) {
          const h = vh * baseFrac - Math.abs(Math.sin((x + seed * 31) * 0.008)) * amp - Math.sin((x + seed * 17) * 0.022) * amp * 0.35;
          ctx.lineTo(x - shift, h);
        }
        ctx.lineTo(vw, vh); ctx.closePath(); ctx.fill();
      };
      drawMountains(0.12, theme.m1, vh * 0.34, 0.72, 3);
      drawMountains(0.28, theme.m2, vh * 0.24, 0.80, 9);
    }

    ctx.save();
    ctx.translate(vw * 0.5 - (camX + sx) * scale, vh * 0.5 - (camY + sy) * scale);
    ctx.scale(scale, scale);

    // Grounded decorative props behind actors & flush on solid platform tops
    const propDefs = [
      { key: 'prop_0', meta: 'prop_0', h: 54, fps: 1, isLamp: false },
      { key: 'lamp', meta: 'lamp_meta', h: 44, fps: 7, isLamp: true },
      { key: 'prop_1', meta: 'prop_1', h: 34, fps: 1, isLamp: false },
    ];
    if (packLoaded) {
      for (let pi = 0; pi < lastStage.platforms.length; pi++) {
        const pl = lastStage.platforms[pi];
        const isSolid = pl.kind === 0 && pl.h > 34;
        if (!isSolid || pl.w < 220) continue;
        let slotIdx = 0;
        let x = pl.x + 110 + ((pi * 37) % 60);
        while (x < pl.x + pl.w - 110) {
          if (Math.abs(x - lastStage.checkpointX) > 76 && Math.abs(x - lastStage.portalX) > 96) {
            const pd = propDefs[(pi + slotIdx) % propDefs.length];
            const bmp = getStageBmp(stageIndex, pd.key);
            if (bmp) {
              if (pd.isLamp) drawGlow(x, pl.y - pd.h * 0.7, 34 + 4 * Math.sin(clockSec * 5 + x * 0.03), theme.torch, 1.0);
              drawBottomAlignedStrip(stageIndex, bmp, pd.meta, x, pl.y, pd.h, pd.fps, 0.95);
            }
          }
          slotIdx++;
          x += 230 + ((pi * 53 + slotIdx * 41) % 70);
        }
      }
    }

    // Platforms (9-slice ground vs 3-slice one-way bridges)
    const platL = getStageBmp(stageIndex, 'tile_plat_l');
    const platM = getStageBmp(stageIndex, 'tile_plat_m');
    const platR = getStageBmp(stageIndex, 'tile_plat_r');
    for (const pl of lastStage.platforms) {
      const isOneWay = pl.kind === 1 || pl.h <= 34;
      if (packLoaded && (platM || getStageBmp(stageIndex, 'tile_top_m'))) {
        if (isOneWay) draw3SliceRow(pl.x, pl.y, pl.w, pl.h, platL, platM, platR, theme.plat);
        else draw9SlicePlatform(stageIndex, pl.x, pl.y, pl.w, pl.h);
      } else if (isOneWay) {
        const pGrad = ctx.createLinearGradient(0, pl.y, 0, pl.y + pl.h);
        pGrad.addColorStop(0, theme.plat);
        pGrad.addColorStop(1, 'rgba(22,18,16,0.92)');
        ctx.fillStyle = pGrad;
        ctx.fillRect(pl.x, pl.y, pl.w, pl.h);
        ctx.fillStyle = stageIndex === 1 ? 'rgba(224,236,255,0.65)' : stageIndex === 3 ? 'rgba(255,152,78,0.52)' : 'rgba(230,184,92,0.38)';
        ctx.fillRect(pl.x, pl.y, pl.w, 4);
      } else {
        const gGrad = ctx.createLinearGradient(0, pl.y, 0, pl.y + pl.h);
        gGrad.addColorStop(0, theme.tileBody);
        gGrad.addColorStop(1, '#121012');
        ctx.fillStyle = gGrad;
        ctx.fillRect(pl.x, pl.y, pl.w, pl.h);
        ctx.fillStyle = theme.tileTop;
        ctx.fillRect(pl.x, pl.y, pl.w, 15);
      }
    }

    // Subterranean bedrock below y=720 for tall portrait viewports
    const viewLeft = camX - viewW * 0.5;
    const viewBottom = camY + viewH * 0.5;
    if (viewBottom > 720) {
      const fillTex = packLoaded ? getStageBmp(stageIndex, 'tile_fill_m') : null;
      if (fillTex) {
        let fy = 720;
        while (fy < viewBottom - 0.01) {
          const segH = Math.min(TILE_SZ, viewBottom - fy);
          let fx = Math.floor(viewLeft / TILE_SZ) * TILE_SZ;
          while (fx < viewLeft + viewW + TILE_SZ) {
            ctx.drawImage(fillTex, 0, 0, fillTex.width, fillTex.height, fx, fy, TILE_SZ, segH);
            fx += TILE_SZ;
          }
          fy += TILE_SZ;
        }
        ctx.fillStyle = 'rgba(0,0,0,0.44)';
        ctx.fillRect(viewLeft, 720, viewW + TILE_SZ, viewBottom - 720);
      } else {
        ctx.fillStyle = '#191614';
        ctx.fillRect(viewLeft, 720, viewW + TILE_SZ, viewBottom - 720);
      }
    }

    // Hazards (CraftPix typed strips with retracting inactive state)
    for (const hz of lastStage.hazards) {
      let hkey = 'hazard_spikes', hfps = 3, gcol = '#ff6b35';
      if (hz.kind === 1) {
        hkey = 'hazard_liquid'; hfps = 6;
        gcol = stageIndex === 2 ? '#4ee48a' : (stageIndex === 0 ? '#5aaeff' : '#ff7b29');
      } else if (hz.kind === 3) {
        hkey = 'hazard_flame'; hfps = 10; gcol = '#ff8c38';
      }
      if (hz.active) drawGlow(hz.x + hz.w * 0.5, hz.y + hz.h * 0.5, 26, gcol, 1.0);
      const hbmp = packLoaded ? getStageBmp(stageIndex, hkey) : null;
      if (hbmp) {
        const md = stripMeta(stageIndex, hkey, hbmp);
        const fidx = hz.active ? (Math.floor(clockSec * hfps) % md.count) : 0;
        const hazH = hz.active ? hz.h : Math.max(6, hz.h * 0.28);
        const dy = hz.y + hz.h - hazH;
        const tileW = Math.max(12, hz.h * (md.w / Math.max(1, md.h)));
        const srcY = hz.active ? 0 : md.h * 0.65;
        const srcH = hz.active ? md.h : md.h * 0.35;
        ctx.globalAlpha = hz.active ? 1 : 0.55;
        let x = hz.x;
        while (x < hz.x + hz.w - 0.01) {
          const segW = Math.min(tileW, hz.x + hz.w - x);
          ctx.drawImage(hbmp, fidx * md.w, srcY, md.w * (segW / tileW), srcH, x, dy, segW, hazH);
          x += tileW;
        }
        ctx.globalAlpha = 1;
      } else {
        ctx.fillStyle = hz.active ? '#e65133' : 'rgba(92,51,44,0.53)';
        ctx.fillRect(hz.x, hz.y, hz.w, hz.h);
      }
    }

    // Checkpoint banner (bottom-aligned flush on floor)
    const cpX = lastStage.checkpointX, cpFloor = lastStage.checkpointY;
    drawGlow(cpX, cpFloor - 28, lastStage.checkpointReached ? 44 : 24, lastStage.checkpointReached ? '#ffd46b' : '#7799bb', 1.1);
    const cpBmp = packLoaded ? getStageBmp(stageIndex, 'checkpoint') : null;
    if (!drawBottomAlignedStrip(stageIndex, cpBmp, 'checkpoint_meta', cpX, cpFloor, 56, 6, lastStage.checkpointReached ? 1 : 0.88)) {
      ctx.fillStyle = lastStage.checkpointReached ? '#ffd46b' : '#8aa4b8';
      ctx.fillRect(cpX - 4, cpFloor - 52, 8, 52);
    }

    // Stage portal (bottom-aligned flush on floor at portalBottom = portalY + portalH)
    const pW = lastStage.portalW || 64;
    const pH = lastStage.portalH || 100;
    const pBottom = lastStage.portalBottom ?? (lastStage.portalY + pH);
    const pCX = lastStage.portalX + pW * 0.5;
    const pulse = 1 + 0.14 * Math.sin(clockSec * 4);
    drawGlow(pCX, pBottom - 40, (lastStage.portalOpen ? 56 : 28) * pulse, theme.torch, 1.2);
    const portalBmp = packLoaded ? getStageBmp(stageIndex, 'portal') : null;
    if (!drawBottomAlignedStrip(stageIndex, portalBmp, 'portal_meta', pCX, pBottom, 82, 1, lastStage.portalOpen ? 1 : 0.85)) {
      ctx.fillStyle = '#36323c';
      ctx.fillRect(pCX - pW * 0.56, pBottom - 10, pW * 1.12, 10);
      ctx.globalAlpha = lastStage.portalOpen ? 0.92 : 0.36;
      ctx.fillStyle = theme.torch;
      ctx.beginPath(); ctx.ellipse(pCX, pBottom - pH * 0.5, pW * 0.31 * pulse, pH * 0.38, 0, 0, Math.PI * 2); ctx.fill();
      ctx.globalAlpha = 1;
    }

    // Enemies (full-color CraftPix strips with windup telegraph, hurt flash, trailing HP & poise)
    const warnLeft = [], warnRight = [];
    const vl = camX - viewW * 0.5, vr = camX + viewW * 0.5;
    for (const en of lastEnemies) {
      if (!en.alive) continue;
      if (en.warnTicks > 0 && (en.x < vl || en.x > vr)) (en.x < vl ? warnLeft : warnRight).push(en.y);
      const fl = Math.max(0, (enemyFlash.get(en.id) || 0) - dt);
      enemyFlash.set(en.id, fl);
      const isHurtFlash = fl > 0 || (en.hurtTicks || 0) > 0;
      const isWindup = en.fsm === 3;
      const tr = Math.max(en.hp, (enemyTrail.get(en.id) || en.hp) - en.maxHp * dt * 1.1);
      enemyTrail.set(en.id, tr);

      const isBoss = en.archetype === 4;
      const isBrute = en.archetype === 2;
      if (!packLoaded || !drawCraftPixEnemy(en, isHurtFlash, isWindup)) {
        ctx.save();
        ctx.translate(en.x, en.y);
        if (isWindup) {
          ctx.strokeStyle = '#ffbb38';
          ctx.lineWidth = 2.5;
          ctx.beginPath(); ctx.ellipse(0, -en.h * 0.5, en.w * 0.72, en.h * 0.62, 0, 0, Math.PI * 2); ctx.stroke();
        }
        ctx.fillStyle = isHurtFlash ? '#fff5dc' : isBoss ? '#8f2e42' : isBrute ? '#a83e22' : en.archetype === 1 ? '#7e5cc7' : en.archetype === 3 ? '#3d6e6c' : '#5e7e67';
        ctx.fillRect(-en.w * 0.45, -en.h, en.w * 0.9, en.h);
        ctx.restore();
      }

      // Trailing gold HP & poise bars
      const hbw = isBoss ? 88 : isBrute ? 62 : 46;
      const hby = isBoss ? en.y - 124 : isBrute ? en.y - 92 : en.archetype === 1 ? en.y - 68 : en.y - 74;
      ctx.fillStyle = 'rgba(22,14,25,0.88)'; ctx.fillRect(en.x - hbw * 0.5 - 1, hby - 1, hbw + 2, 7);
      ctx.fillStyle = '#f5b947'; ctx.fillRect(en.x - hbw * 0.5, hby, hbw * Math.max(0, Math.min(1, tr / en.maxHp)), 5);
      ctx.fillStyle = isBoss ? '#ff6e4a' : '#e05353'; ctx.fillRect(en.x - hbw * 0.5, hby, hbw * Math.max(0, Math.min(1, en.hp / en.maxHp)), 5);
      if (isBoss || isBrute) {
        const pm = Math.max(1, en.poiseMax || 1);
        ctx.fillStyle = en.staggerTicks > 0 ? '#ffdd55' : '#77c7ff';
        ctx.fillRect(en.x - hbw * 0.5, hby + 7, hbw * Math.max(0, Math.min(1, en.poise / pm)), 3);
      }
    }

    // Heroes (real CraftPix animated sprite sheets with exact per-clip anchors)
    for (const p of lastPlayers) {
      if (!packLoaded || !drawCraftPixHero(p, dt)) {
        const h = HEROES[p.heroClass % 4] || HEROES[0];
        ctx.save();
        ctx.translate(p.x, p.y);
        if (!p.alive) ctx.globalAlpha = 0.38;
        ctx.fillStyle = h.color;
        ctx.fillRect(-12, -56, 24, 56);
        ctx.restore();
      }
    }

    // Projectiles + fading trails
    for (const [, tr] of projTrails.entries()) {
      if (tr.length < 2) continue;
      const w = WEAPONS[tr[0].wid] || WEAPONS[0];
      ctx.strokeStyle = w[3][2];
      ctx.lineWidth = lowFlash ? 2 : 4;
      ctx.globalAlpha = lowFlash ? 0.45 : 0.72;
      ctx.beginPath(); ctx.moveTo(tr[0].x, tr[0].y);
      for (let i = 1; i < tr.length; i++) ctx.lineTo(tr[i].x, tr[i].y);
      ctx.stroke();
      ctx.globalAlpha = 1;
    }
    for (const pr of lastProjectiles) {
      const w = WEAPONS[pr.weaponId] || WEAPONS[0];
      ctx.fillStyle = w[3][4];
      ctx.globalAlpha = lowFlash ? 0.28 : 0.44;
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

    // Floating damage numbers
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

    // Offscreen enemy edge chevrons
    ctx.fillStyle = 'rgba(242,143,56,0.92)';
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
      ctx.globalAlpha = 0.25 + 0.16 * Math.sin(clockSec * 2.5 + m.x * 0.05);
      ctx.beginPath(); ctx.arc((m.x / 960) * vw, (m.y / 540) * vh, m.r, 0, Math.PI * 2); ctx.fill();
    }
    ctx.globalAlpha = 1;
    ctx.fillStyle = theme.haze;
    ctx.fillRect(0, vh * 0.76, vw, vh * 0.24);
  }

  function renderUI() {
    if (!uiRoot) return;
    if (dom.titleLayer) dom.titleLayer.style.display = (screen === 'title' && !lobbyOpen && !settingsOpen) ? 'flex' : 'none';
    if (dom.hudLayer) dom.hudLayer.style.display = (screen === 'playing' || screen === 'controller') ? 'block' : 'none';
    if (dom.touchPad) dom.touchPad.style.display = isTouchVisible() ? 'block' : 'none';
    if (dom.weaponBar) dom.weaponBar.classList.toggle('with-touch', isTouchVisible());
    if (dom.ctrlReticle) dom.ctrlReticle.style.display = screen === 'controller' ? 'flex' : 'none';
    if (dom.arsenalOverlay) dom.arsenalOverlay.style.display = arsenalOpen ? 'flex' : 'none';
    if (dom.settingsOverlay) dom.settingsOverlay.style.display = settingsOpen ? 'flex' : 'none';
    if (dom.lobbyOverlay) dom.lobbyOverlay.style.display = lobbyOpen ? 'flex' : 'none';
    if (dom.chatBox) dom.chatBox.style.display = chatOpen ? 'flex' : 'none';

    const w = WEAPONS[weaponId] || WEAPONS[0];
    if (dom.weaponLabel) dom.weaponLabel.textContent = `#${String(w[0]).padStart(2, '0')} ${shortWeaponName(w[1])}`;
    if (dom.weaponIcon) {
      dom.weaponIcon.innerHTML = '';
      dom.weaponIcon.append(iconSvg(weaponIconName(w[2]), 20, w[3][1]));
    }
    if (dom.weaponSwatches) {
      dom.weaponSwatches.innerHTML = '';
      for (const c of w[3]) dom.weaponSwatches.append(el('span', { style: { background: c } }));
    }
    const st = STAGES[stageIndex] || STAGES[0];
    if (dom.stageIcon) {
      dom.stageIcon.innerHTML = '';
      dom.stageIcon.append(iconSvg(`stage_${stageIndex}`, 15, '#9ed28a'));
    }
    if (dom.stageNum) dom.stageNum.textContent = `${stageIndex + 1}/4`;
    const boss = lastEnemies.find((e) => e.archetype === 4 && e.alive);
    if (dom.bossWrap) dom.bossWrap.style.display = boss ? 'block' : 'none';
    if (boss && dom.bossFill) {
      dom.bossFill.style.width = `${Math.max(0, Math.min(100, (boss.hp / boss.maxHp) * 100))}%`;
      const tr = enemyTrail.get(boss.id) ?? boss.hp;
      dom.bossTrail.style.width = `${Math.max(0, Math.min(100, (tr / boss.maxHp) * 100))}%`;
      dom.bossPoise.style.width = `${Math.max(0, Math.min(100, (boss.poise / Math.max(1, boss.poiseMax)) * 100))}%`;
    }
    if (dom.partyStrip) {
      dom.partyStrip.innerHTML = '';
      for (const p of lastPlayers) {
        const pct = Math.max(0, Math.min(100, (p.hp / Math.max(1, p.maxHp)) * 100));
        const isLocal = p.slot === localSlot;
        dom.partyStrip.append(el('div', { className: `ec-hud-box ec-party-plate${isLocal ? ' active-slot' : ''}` }, [
          makePortraitEl(p.heroClass, 32),
          el('div', { style: { flex: '1', minWidth: '68px' } }, [
            el('div', { style: { display: 'flex', justifyContent: 'space-between', font: '800 11px/1 system-ui, sans-serif', gap: '4px' } }, [
              el('span', { text: `P${p.slot}`, style: { color: SLOT_COLORS[(p.slot - 1) % 4] } }),
              el('span', { text: p.alive ? String(p.hp) : `${(p.respawnTicks / 60).toFixed(1)}s`, style: { color: '#cfc1a6' } }),
            ]),
            el('div', { className: 'ec-bar-bg', style: { marginTop: '3px' } }, [
              el('div', { className: 'ec-bar-fill', style: { width: `${pct}%` } }),
            ]),
          ]),
        ]));
      }
    }
    if (dom.modeBadge) {
      dom.modeBadge.innerHTML = '';
      dom.modeBadge.append(
        iconSvg(playMode === 'shared_screen' ? 'tv' : 'phone', 13, '#e6b85c'),
        el('span', { text: playMode === 'shared_screen' ? (sharedRole === 'controller' ? 'Controller' : 'Shared') : 'Direct' }),
      );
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

  function pasteIntoInput(inputEl, onValue) {
    // Zero-popup native clipboard paste: populates inline input directly without any modal.
    const cb = navigator?.clipboard;
    if (cb && typeof cb.readText === 'function') {
      Promise.resolve(cb.readText()).then((txt) => {
        const clean = String(txt || '').trim();
        if (clean) {
          inputEl.value = clean;
          inputEl.dispatchEvent?.(new Event('input'));
          if (onValue) onValue(clean);
        }
        inputEl.focus?.();
      }).catch(() => { inputEl.focus?.(); });
    } else {
      inputEl.focus?.();
    }
  }

  function makePasteBtn(ariaLabel, inputEl, onValue) {
    return el('button', {
      className: 'ec-btn icon-btn',
      'aria-label': ariaLabel,
      title: 'Paste',
      onClick: () => pasteIntoInput(inputEl, onValue),
    }, [iconSvg('paste', 18)]);
  }

  function buildUI() {
    injectStyles();
    uiRoot = el('div', { id: 'ember-c2d-ui' });

    // Title overlay matching ui_ref_title
    dom.heroBtns = HEROES.map((h) => {
      const starBadge = el('span', { className: 'ec-hero-star', style: { display: h.id === heroClass ? 'block' : 'none' } }, [iconSvg('star', 14)]);
      const slot = el('div', { className: 'ec-portrait-slot' }, [makePortraitEl(h.id, 56)]);
      const btn = el('button', {
        className: `ec-hero-card${h.id === heroClass ? ' active' : ''}`,
        'aria-label': h.name,
        onClick: () => {
          heroClass = h.id;
          coreCmd(15, 1, heroClass);
          dom.heroBtns.forEach((b, i) => {
            b.classList.toggle('active', i === heroClass);
            const st = b.querySelector?.('.ec-hero-star');
            if (st) st.style.display = i === heroClass ? 'block' : 'none';
          });
        },
      }, [starBadge, slot, el('span', { text: h.name })]);
      return btn;
    });

    const stageBtns = STAGES.map((s, idx) => el('button', {
      className: `ec-btn${idx === stageIndex ? ' primary' : ''}`,
      style: { justifyContent: 'flex-start', paddingLeft: '12px' },
      onClick: () => {
        stageIndex = idx;
        coreCmd(1, stageIndex, 0);
        readCoreState();
        stageBtns.forEach((b, i) => b.classList.toggle('primary', i === stageIndex));
      },
    }, [iconSvg(`stage_${idx}`, 18, idx === stageIndex ? '#fff4d4' : '#e6b85c'), el('span', { text: `${idx + 1}. ${s.name}` })]));

    dom.modeBadge = el('span', { className: 'ec-pill' }, [iconSvg('phone', 13, '#e6b85c'), el('span', { text: 'Direct' })]);
    dom.titleLayer = el('div', { className: 'ec-overlay' }, [
      el('div', { className: 'ec-card', style: { maxWidth: '470px' } }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: '8px', marginBottom: '12px' } }, [
          el('div', { className: 'ec-crest' }, [
            el('div', { className: 'ec-crest-title', text: 'EMBER BRIDGE' }),
            el('div', { style: { marginTop: '4px' } }, [dom.modeBadge]),
          ]),
          el('button', {
            className: 'ec-btn icon-btn',
            'aria-label': 'Settings',
            title: 'Settings',
            onClick: () => { settingsOpen = true; renderSettings(); renderUI(); },
          }, [iconSvg('gear', 22, '#e6c27a')]),
        ]),
        el('div', { className: 'ec-grid4', style: { marginBottom: '10px' } }, dom.heroBtns),
        el('div', { className: 'ec-grid2', style: { marginBottom: '12px' } }, stageBtns),
        el('div', { className: 'ec-grid2' }, [
          el('button', {
            className: 'ec-btn primary',
            'aria-label': 'Play',
            onClick: () => {
              netRole = 'solo';
              initCore(1, 1, stageIndex);
              screen = isControllerSuppressed() ? 'controller' : 'playing';
              renderUI();
            },
          }, [iconSvg('melee', 19), el('span', { text: 'PLAY' })]),
          el('button', {
            className: 'ec-btn',
            'aria-label': 'Private Rooms',
            onClick: () => { openLobbyModal(); },
          }, [iconSvg('rooms', 19, '#e6c27a'), el('span', { text: 'ROOMS' })]),
        ]),
      ]),
    ]);

    // HUD matching ui_refs_ui_ref_hud
    dom.partyStrip = el('div', { style: { position: 'fixed', left: 'calc(env(safe-area-inset-left,0px) + 8px)', top: 'calc(env(safe-area-inset-top,0px) + 8px)', display: 'flex', gap: '6px', flexWrap: 'wrap', maxWidth: '46vw' } });
    dom.stageIcon = el('span', {}, [iconSvg('stage_0', 15, '#9ed28a')]);
    dom.stageNum = el('span', { style: { color: '#f3ead7', font: '800 12px/1 system-ui, sans-serif' } });
    dom.bossTrail = el('div', { className: 'ec-bar-trail' });
    dom.bossFill = el('div', { className: 'ec-bar-fill' });
    dom.bossPoise = el('div', { style: { position: 'absolute', inset: '0 auto 0 0', background: 'linear-gradient(180deg, #ffd46b, #c48422)' } });
    dom.bossWrap = el('div', { style: { flex: '1', minWidth: '88px' } }, [
      el('div', { style: { display: 'flex', alignItems: 'center', gap: '5px' } }, [
        iconSvg('skull', 13, '#e8d7bd'),
        el('div', { className: 'ec-bar-bg', style: { flex: '1', height: '8px' } }, [dom.bossTrail, dom.bossFill]),
      ]),
      el('div', { className: 'ec-bar-bg', style: { height: '4px', marginTop: '2px' } }, [dom.bossPoise]),
    ]);
    const stageBox = el('div', { className: 'ec-hud-box ec-stage-box' }, [
      el('div', { style: { display: 'flex', alignItems: 'center', gap: '8px' } }, [dom.stageIcon, dom.stageNum, dom.bossWrap]),
    ]);
    const actions = el('div', { style: { position: 'fixed', right: 'calc(env(safe-area-inset-right,0px) + 8px)', top: 'calc(env(safe-area-inset-top,0px) + 8px)', display: 'flex', gap: '6px', pointerEvents: 'auto' } }, [
      el('button', {
        className: 'ec-btn icon-btn',
        'aria-label': 'Chat',
        title: 'Chat',
        onClick: () => { chatOpen = !chatOpen; renderChat(); renderUI(); },
      }, [iconSvg('chat', 20, '#e6c27a')]),
      el('button', {
        className: 'ec-btn icon-btn',
        'aria-label': 'Menu',
        title: 'Settings',
        onClick: () => { settingsOpen = true; renderSettings(); renderUI(); },
      }, [iconSvg('gear', 20, '#e6c27a')]),
    ]);
    dom.weaponIcon = el('div', { style: { display: 'flex', alignItems: 'center', justifyContent: 'center' } });
    dom.weaponLabel = el('div', { style: { font: '700 12px/1.1 system-ui, sans-serif', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' } });
    dom.weaponSwatches = el('div', { className: 'ec-swatches' });
    const weaponBar = el('div', { className: 'ec-weapon-bar' }, [
      el('button', { className: 'ec-btn icon-btn sm', 'aria-label': 'Previous Weapon', title: 'Previous', onClick: () => { weaponId = (weaponId + 59) % 60; renderUI(); } }, [iconSvg('chevron_left', 18)]),
      el('div', { className: 'ec-weapon-slot' }, [
        dom.weaponIcon,
        el('div', { style: { flex: '1', minWidth: '0' } }, [dom.weaponLabel, dom.weaponSwatches]),
      ]),
      el('button', { className: 'ec-btn icon-btn sm', 'aria-label': 'Next Weapon', title: 'Next', onClick: () => { weaponId = (weaponId + 1) % 60; renderUI(); } }, [iconSvg('chevron_right', 18)]),
      el('button', {
        className: 'ec-btn primary icon-btn',
        'aria-label': 'Arsenal',
        title: 'Arsenal',
        onClick: () => { arsenalOpen = true; renderArsenal(); renderUI(); },
      }, [iconSvg('arsenal', 22)]),
    ]);
    dom.weaponBar = weaponBar;
    dom.ctrlReticle = el('div', { className: 'ec-ctrl-reticle', style: { display: 'none' } }, [
      el('div', { className: 'ec-ctrl-reticle-core' }),
    ]);
    dom.hudLayer = el('div', { style: { display: 'none' } }, [dom.partyStrip, stageBox, actions, weaponBar, dom.ctrlReticle]);

    // Multi-touch forged icon-only virtual stick + action buttons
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
    const makeAct = (key, ariaLabel, iconName, ring) => {
      const b = el('button', {
        type: 'button',
        className: 'ec-act-btn',
        'aria-label': ariaLabel,
        title: ariaLabel,
        style: { borderColor: ring, color: ring },
      }, [iconSvg(iconName, 26, ring)]);
      b.addEventListener('pointerdown', (e) => { btnOwners.set(e.pointerId, key); btnHeld[key]++; b.classList.add('down'); b.setPointerCapture?.(e.pointerId); e.preventDefault(); });
      const rel = (e) => { if (btnOwners.get(e.pointerId) !== key) return; btnOwners.delete(e.pointerId); btnHeld[key] = Math.max(0, btnHeld[key] - 1); if (!btnHeld[key]) b.classList.remove('down'); };
      b.addEventListener('pointerup', rel);
      b.addEventListener('pointercancel', rel);
      dom.actBtns[key] = b;
      return b;
    };
    const actCluster = el('div', { className: 'ec-act-cluster' }, [
      makeAct('ping', 'Ping', 'ping', '#68d4e8'),
      makeAct('fire', 'Fire', 'fire', '#f08234'),
      makeAct('melee', 'Melee', 'melee', '#e08b6a'),
      makeAct('jump', 'Jump', 'jump', '#f2c860'),
    ]);
    dom.touchPad = el('div', { className: 'ec-touch-pad', style: { display: 'none' } }, [stickZone, actCluster]);

    // Arsenal Drawer matching ui_ref_arsenal_v2
    dom.arsenalPills = el('div', { className: 'ec-pills' });
    dom.arsenalGrid = el('div', { className: 'ec-wgrid' });
    dom.arsenalOverlay = el('div', { className: 'ec-overlay', style: { display: 'none' } }, [
      el('div', { className: 'ec-drawer' }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '8px' } }, [
          el('div', { style: { display: 'flex', alignItems: 'center', gap: '8px', font: '900 18px/1 Georgia, serif', color: '#f3c464' } }, [
            iconSvg('arsenal', 22, '#f3c464'),
            el('span', { text: 'ARSENAL · 60' }),
          ]),
          el('button', { className: 'ec-btn icon-btn sm', 'aria-label': 'Close', title: 'Close', onClick: () => { arsenalOpen = false; renderUI(); } }, [iconSvg('close', 18)]),
        ]),
        dom.arsenalPills,
        dom.arsenalGrid,
      ]),
    ]);

    // Settings Sheet matching ui_ref_settings
    dom.settingsBody = el('div', { style: { display: 'flex', flexDirection: 'column', gap: '10px' } });
    dom.settingsOverlay = el('div', { className: 'ec-overlay', style: { display: 'none' } }, [
      el('div', { className: 'ec-card', style: { maxWidth: '420px' } }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '10px' } }, [
          el('div', { style: { display: 'flex', alignItems: 'center', gap: '8px', font: '900 19px/1 Georgia, serif', color: '#f3c464' } }, [
            iconSvg('gear', 22, '#f3c464'),
            el('span', { text: 'SETTINGS' }),
          ]),
          el('button', { className: 'ec-btn primary icon-btn', 'aria-label': 'Done', title: 'Done', onClick: () => { settingsOpen = false; renderUI(); } }, [iconSvg('check', 22)]),
        ]),
        dom.settingsBody,
      ]),
    ]);
    renderSettings();

    // Lobby modal matching ui_ref_rooms
    dom.lobbyTitle = el('div', { style: { display: 'flex', alignItems: 'center', gap: '8px', font: '900 19px/1 Georgia, serif', color: '#f3c464' }, text: 'ROOMS' });
    dom.lobbyHeaderActions = el('div', { style: { display: 'flex', gap: '6px', alignItems: 'center' } });
    dom.lobbyCloseBtn = el('button', { className: 'ec-btn icon-btn sm', 'aria-label': 'Close', title: 'Close', onClick: () => { closeLobbyModal(); } }, [iconSvg('close', 18)]);
    dom.lobbyBody = el('div', { style: { display: 'flex', flexDirection: 'column', gap: '10px' } });
    dom.lobbyCard = el('div', { className: 'ec-card', style: { maxWidth: '460px' } }, [
      el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '10px', gap: '8px' } }, [
        dom.lobbyTitle,
        dom.lobbyHeaderActions,
      ]),
      dom.lobbyBody,
    ]);
    dom.lobbyOverlay = el('div', { className: 'ec-overlay', style: { display: 'none' } }, [dom.lobbyCard]);

    // Chat box (literal text only via textContent)
    dom.chatLog = el('div', { style: { flex: '1', overflowY: 'auto', font: '500 13px/1.35 system-ui, sans-serif', maxHeight: '148px', display: 'flex', flexDirection: 'column', gap: '3px' } });
    dom.chatInput = el('input', { className: 'ec-input', maxlength: '200', placeholder: 'Message…' });
    dom.chatInput.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter') { sendChatMessage(dom.chatInput.value); dom.chatInput.value = ''; }
      if (e.key === 'Escape') { chatOpen = false; renderUI(); }
    });
    dom.chatBox = el('div', { style: { position: 'fixed', right: '12px', top: '62px', width: 'min(300px, calc(100vw - 24px))', background: 'linear-gradient(180deg, #25272d 0%, #17181d 100%)', border: '2px solid #96723b', borderRadius: '10px', padding: '8px', display: 'none', flexDirection: 'column', gap: '6px', pointerEvents: 'auto', zIndex: 35 } }, [
      dom.chatLog,
      el('div', { className: 'ec-input-row' }, [
        dom.chatInput,
        el('button', { className: 'ec-btn primary icon-btn', 'aria-label': 'Send', title: 'Send', onClick: () => { sendChatMessage(dom.chatInput.value); dom.chatInput.value = ''; } }, [iconSvg('send', 18)]),
      ]),
    ]);

    uiRoot.append(dom.titleLayer, dom.hudLayer, dom.touchPad, dom.arsenalOverlay, dom.settingsOverlay, dom.lobbyOverlay, dom.chatBox);
    document.body.append(uiRoot);
  }

  function renderArsenal() {
    if (!dom.arsenalPills || !dom.arsenalGrid) return;
    const families = ['All', 'Homing', 'Flame', 'Wave', 'Arc', 'Storm', 'Chain', 'Orbit'];
    const famIcons = { All: 'grid', Homing: 'homing', Flame: 'fire', Wave: 'wave', Arc: 'arc', Storm: 'storm', Chain: 'chain', Orbit: 'orbit' };
    dom.arsenalPills.innerHTML = '';
    for (const fam of families) {
      dom.arsenalPills.append(el('button', {
        className: `ec-btn${activeCategory === fam ? ' primary' : ''}`,
        style: { whiteSpace: 'nowrap', flexShrink: '0', minHeight: '36px', padding: '4px 10px', fontSize: '12px' },
        onClick: () => { activeCategory = fam; renderArsenal(); },
      }, [iconSvg(famIcons[fam] || 'star', 14), el('span', { text: fam })]));
    }
    dom.arsenalGrid.innerHTML = '';
    for (const w of WEAPONS) {
      if (activeCategory !== 'All' && familyBucket(w[2]) !== activeCategory) continue;
      const sel = weaponId === w[0];
      dom.arsenalGrid.append(el('button', {
        className: `ec-wcard${sel ? ' sel' : ''}`,
        onClick: () => { weaponId = w[0]; arsenalOpen = false; renderUI(); },
      }, [
        sel ? el('span', { className: 'ec-hero-star' }, [iconSvg('star', 14)]) : null,
        el('div', { className: 'ec-wcard-ico' }, [iconSvg(weaponIconName(w[2]), 22, w[3][1])]),
        el('div', { style: { flex: '1', minWidth: '0' } }, [
          el('div', { style: { font: '800 13px/1.15 system-ui, sans-serif', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }, text: shortWeaponName(w[1]) }),
          el('div', { style: { font: '600 10px/1.2 system-ui, sans-serif', color: '#a89d8a' }, text: `#${String(w[0]).padStart(2, '0')}` }),
          el('div', { className: 'ec-swatches' }, w[3].map((c) => el('span', { style: { background: c } }))),
        ]),
      ]));
    }
  }

  function renderSettings() {
    if (!dom.settingsBody) return;
    dom.settingsBody.innerHTML = '';
    const keyInput = el('input', { className: 'ec-input', type: 'password', autocomplete: 'off', maxlength: '128', placeholder: 'Playtest key (memory only)', value: playtestKey });
    keyInput.addEventListener('input', () => {
      const next = keyInput.value.trim();
      if (next !== playtestKey) { playtestKey = next; keyVerified = false; keyError = ''; }
    });
    const nameInput = el('input', { className: 'ec-input', maxlength: '24', placeholder: 'Player name', value: playerName });
    nameInput.addEventListener('input', () => { const t = nameInput.value.trim(); if (t) playerName = t.slice(0, 24); });

    const modeRow = el('div', { className: 'ec-grid2' }, [
      el('button', {
        className: `ec-btn ec-mode-tile${playMode === 'direct' ? ' primary' : ''}`,
        onClick: () => { playMode = 'direct'; if (screen === 'controller') screen = 'playing'; renderSettings(); renderUI(); },
      }, [iconSvg('phone', 26), el('span', { text: 'Direct' })]),
      el('button', {
        className: `ec-btn ec-mode-tile${playMode === 'shared_screen' ? ' primary' : ''}`,
        onClick: () => { playMode = 'shared_screen'; if (screen === 'playing' && sharedRole === 'controller') screen = 'controller'; renderSettings(); renderUI(); },
      }, [iconSvg('tv', 26), el('span', { text: 'Shared' })]),
    ]);
    dom.settingsBody.append(modeRow);
    if (playMode === 'shared_screen') {
      dom.settingsBody.append(el('div', { className: 'ec-grid2' }, [
        el('button', { className: `ec-btn${sharedRole === 'host' ? ' active' : ''}`, onClick: () => { sharedRole = 'host'; if (screen === 'controller') screen = 'playing'; renderSettings(); renderUI(); } }, [iconSvg('tv', 16), el('span', { text: 'Host Display' })]),
        el('button', { className: `ec-btn${sharedRole === 'controller' ? ' active' : ''}`, onClick: () => { sharedRole = 'controller'; if (screen === 'playing') screen = 'controller'; renderSettings(); renderUI(); } }, [iconSvg('gamepad', 16), el('span', { text: 'Controller' })]),
      ]));
    }
    const nextTouch = () => {
      touchMode = touchMode === 'auto' ? 'on' : touchMode === 'on' ? 'off' : 'auto';
      if (touchMode === 'off') releaseAllTouch();
      renderSettings(); renderUI();
    };
    const toggles = el('div', { className: 'ec-grid2' }, [
      el('button', { className: `ec-btn ec-toggle-tile${soundEnabled ? ' active' : ''}`, onClick: () => { soundEnabled = !soundEnabled; renderSettings(); } }, [iconSvg(soundEnabled ? 'sound_on' : 'sound_off', 18), el('span', { text: 'Audio' })]),
      el('button', { className: `ec-btn ec-toggle-tile${shakeEnabled ? ' active' : ''}`, onClick: () => { shakeEnabled = !shakeEnabled; renderSettings(); } }, [iconSvg('shake', 18), el('span', { text: 'Shake' })]),
      el('button', { className: `ec-btn ec-toggle-tile${lowFlash ? ' active' : ''}`, onClick: () => { lowFlash = !lowFlash; renderSettings(); } }, [iconSvg('low_flash', 18), el('span', { text: 'Low Flash' })]),
      el('button', { className: `ec-btn ec-toggle-tile${touchMode !== 'off' ? ' active' : ''}`, onClick: nextTouch }, [iconSvg('touch', 18), el('span', { text: `Touch · ${touchMode === 'auto' ? 'Auto' : touchMode === 'on' ? 'On' : 'Off'}` })]),
    ]);
    const routeRow = el('div', { className: 'ec-input-row' }, [
      iconSvg('shield', 20, '#e6b85c'),
      el('button', { className: `ec-btn${roomRoute === 'auto' ? ' primary' : ''}`, style: { flex: '1', minHeight: '38px' }, text: 'Auto', onClick: () => { roomRoute = 'auto'; renderSettings(); } }),
      el('button', { className: `ec-btn${roomRoute === 'relay' ? ' primary' : ''}`, style: { flex: '1', minHeight: '38px' }, text: 'Relay', onClick: () => { roomRoute = 'relay'; renderSettings(); } }),
    ]);
    dom.settingsBody.append(
      toggles,
      routeRow,
      el('div', { className: 'ec-input-row' }, [iconSvg('user', 20, '#e6b85c'), nameInput]),
      el('div', { className: 'ec-input-row' }, [iconSvg('key', 20, '#e6b85c'), keyInput, makePasteBtn('Paste key in Settings', keyInput, (v) => { playtestKey = v; keyVerified = false; keyError = ''; })]),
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
    if (dom.lobbyHeaderActions) dom.lobbyHeaderActions.innerHTML = '';

    // Active Room Card matching right panel of ui_ref_rooms
    if (roomId) {
      dom.lobbyTitle.innerHTML = '';
      dom.lobbyTitle.append(
        el('span', { className: 'ec-pill', style: { fontSize: '14px', padding: '5px 12px', color: '#ffd46b' }, text: roomId }),
        el('span', { style: { display: 'inline-flex', alignItems: 'center', gap: '5px', font: '600 12px system-ui, sans-serif', color: '#cfd4c8' } }, [
          el('span', { className: 'ec-dot', style: { background: peerEstablished ? '#5ed87a' : '#f2b84b' } }),
          el('span', { text: roomConnStatus }),
        ]),
      );
      dom.lobbyHeaderActions.append(
        el('button', {
          className: 'ec-btn icon-btn sm',
          'aria-label': 'Copy Room Link',
          title: 'Copy link',
          onClick: () => {
            const url = `${globalThis.location?.origin || ''}${globalThis.location?.pathname || '/'}?room=${roomId}`;
            navigator?.clipboard?.writeText?.(url)?.catch?.(() => {});
          },
        }, [iconSvg('link', 17, '#e6c27a')]),
        dom.lobbyCloseBtn,
      );
      const seatCards = [];
      for (let s = 1; s <= 4; s++) {
        const peerInfo = lastLobbyPeers.find((p) => p.slot === s);
        const isLocal = s === localSlot;
        const occupied = s === 1 || isLocal || (peerInfo && peerInfo.occupied);
        const player = lastPlayers.find((p) => p.slot === s);
        const hc = isLocal ? heroClass : (player ? player.heroClass : ((s - 1) % 4));
        if (occupied) {
          seatCards.push(el('div', { className: 'ec-seat-card', style: { borderColor: SLOT_COLORS[(s - 1) % 4] } }, [
            makePortraitEl(hc, 44),
            el('div', { style: { minWidth: '0' } }, [
              el('div', { style: { font: '800 12px/1.2 system-ui, sans-serif', color: SLOT_COLORS[(s - 1) % 4] }, text: `P${s}${isLocal ? ' · You' : ''}` }),
              el('div', { style: { font: '600 11px/1.2 system-ui, sans-serif', color: '#cfc1a6' }, text: HEROES[hc % 4].name }),
            ]),
          ]));
        } else {
          seatCards.push(el('div', { className: 'ec-seat-card empty' }, [
            iconSvg(s <= roomMaxPlayers ? 'plus' : 'close', 20),
          ]));
        }
      }
      dom.lobbyBody.append(
        el('div', { className: 'ec-seat-grid' }, seatCards),
        el('div', { style: { display: 'flex', gap: '8px', marginTop: '4px' } }, [
          el('button', { className: 'ec-btn primary', style: { flex: '1' }, 'aria-label': 'Play', onClick: () => closeLobbyModal() }, [iconSvg('play', 18), el('span', { text: 'PLAY' })]),
          el('button', { className: 'ec-btn icon-btn danger', 'aria-label': 'Leave Room', title: 'Leave', onClick: () => leaveCurrentRoom() }, [iconSvg('leave', 20)]),
        ]),
      );
      return;
    }

    // Step 1: Compact Key Gate matching left panel of ui_ref_rooms (ZERO popup on paste!)
    if (!keyVerified) {
      dom.lobbyTitle.innerHTML = '';
      dom.lobbyTitle.append(iconSvg('shield', 24, '#f3c464'), el('span', { text: 'ACCESS' }));
      const keyInput = el('input', {
        className: 'ec-input',
        type: 'password',
        autocomplete: 'off',
        maxlength: '128',
        placeholder: 'Enter playtest key',
        value: playtestKey,
      });
      keyInput.addEventListener('input', () => { playtestKey = keyInput.value.trim(); });
      keyInput.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') verifyKeyAndContinue(keyInput.value);
      });
      dom.lobbyBody.append(
        ...(pendingAutoJoinRoom ? [el('div', { style: { font: '600 12px system-ui, sans-serif', color: '#e6c27a' }, text: `Room ${pendingAutoJoinRoom}` })] : []),
        el('div', { className: 'ec-input-row' }, [
          keyInput,
          makePasteBtn('Paste playtest key', keyInput, (v) => { playtestKey = v; }),
        ]),
        ...(keyError ? [el('div', { style: { font: '600 12px system-ui, sans-serif', color: '#ff7a6b' }, text: keyError })] : []),
        el('div', { style: { display: 'flex', gap: '8px', marginTop: '4px' } }, [
          el('button', {
            className: 'ec-btn primary',
            style: { flex: '1' },
            'aria-label': 'Continue',
            onClick: () => verifyKeyAndContinue(keyInput.value),
          }, [iconSvg('key', 18), el('span', { text: keyBusy ? '…' : 'GO' })]),
          el('button', {
            className: 'ec-btn icon-btn',
            'aria-label': 'Back',
            title: 'Back',
            onClick: () => closeLobbyModal(),
          }, [iconSvg('back', 20)]),
        ]),
      );
      return;
    }

    // Step 2: Open Rooms Directory matching center panel of ui_ref_rooms
    dom.lobbyTitle.innerHTML = '';
    dom.lobbyTitle.append(el('span', { text: 'ROOMS' }));
    dom.lobbyHeaderActions.append(
      el('button', { className: 'ec-btn icon-btn sm', 'aria-label': 'Change Key', title: 'Change Key', onClick: changePlaytestKey }, [iconSvg('key_swap', 18, '#e6c27a')]),
      el('button', { className: 'ec-btn icon-btn sm', 'aria-label': 'Refresh', title: 'Refresh', onClick: refreshRooms }, [iconSvg('refresh', 18, '#e6c27a')]),
      dom.lobbyCloseBtn,
    );

    const nameInput = el('input', { className: 'ec-input', maxlength: '24', placeholder: 'Name', value: playerName });
    nameInput.addEventListener('input', () => { const t = nameInput.value.trim(); if (t) playerName = t.slice(0, 24); });
    const roomInput = el('input', { className: 'ec-input', maxlength: '8', placeholder: 'ID…', value: prefillRoom });
    const capBtns = [2, 3, 4].map((cap) => el('button', {
      className: `ec-btn${roomMaxPlayers === cap ? ' active' : ''}`,
      style: { minWidth: '42px', minHeight: '40px', padding: '4px 8px' },
      text: `${cap}P`,
      onClick: () => { roomMaxPlayers = cap; renderLobby(); },
    }));
    const modeBtns = [
      el('button', {
        className: `ec-btn icon-btn sm${playMode === 'direct' ? ' active' : ''}`,
        'aria-label': 'Direct',
        title: 'Direct',
        onClick: () => { playMode = 'direct'; renderLobby(); renderUI(); },
      }, [iconSvg('phone', 18)]),
      el('button', {
        className: `ec-btn icon-btn sm${playMode === 'shared_screen' ? ' active' : ''}`,
        'aria-label': 'Shared Screen',
        title: 'Shared Screen',
        onClick: () => { playMode = 'shared_screen'; renderLobby(); renderUI(); },
      }, [iconSvg('tv', 18)]),
      el('button', {
        className: `ec-btn icon-btn sm${playMode === 'shared_screen' && sharedRole === 'controller' ? ' active' : ''}`,
        'aria-label': 'Controller',
        title: 'Phone Controller',
        onClick: () => { playMode = 'shared_screen'; sharedRole = sharedRole === 'controller' ? 'host' : 'controller'; renderLobby(); renderUI(); },
      }, [iconSvg('gamepad', 18)]),
    ];

    const listWrap = el('div', { style: { display: 'flex', flexDirection: 'column', gap: '6px', maxHeight: '164px', overflowY: 'auto' } });
    if (openRooms.length) {
      for (const r of openRooms) {
        const cap = r.capacity || r.maxPlayers || 4;
        listWrap.append(el('div', { className: 'ec-room-row' }, [
          el('div', { style: { display: 'flex', alignItems: 'center', gap: '8px', minWidth: '0', flex: '1', font: '700 13px/1.1 system-ui, sans-serif' } }, [
            iconSvg('users', 16, '#e6c27a'),
            el('span', { text: `${r.players}/${cap}`, style: { color: '#f3c464' } }),
            iconSvg(r.mode === 'shared_screen' ? 'tv' : 'phone', 15, '#cfc1a6'),
            el('span', { text: `${r.name || r.id}`, style: { whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' } }),
          ]),
          el('button', {
            className: 'ec-btn primary icon-btn sm',
            'aria-label': `Join ${r.id}`,
            title: `Join ${r.id}`,
            onClick: () => joinRoomById(r.id),
          }, [iconSvg('enter', 18)]),
        ]));
      }
    } else {
      listWrap.append(el('div', { style: { font: '600 12px system-ui, sans-serif', color: '#8f8472', padding: '10px 4px', textAlign: 'center' }, text: roomStatus }));
    }

    dom.lobbyBody.append(
      el('div', { className: 'ec-input-row' }, [iconSvg('user', 20, '#e6b85c'), nameInput]),
      listWrap,
      el('div', { style: { display: 'flex', gap: '6px', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap' } }, [
        el('div', { style: { display: 'flex', gap: '5px' } }, capBtns),
        el('div', { style: { display: 'flex', gap: '5px' } }, [
          ...modeBtns,
          el('button', { className: 'ec-btn primary icon-btn sm', 'aria-label': 'Create Room', title: `Create ${roomMaxPlayers}P Room`, onClick: createRoom }, [iconSvg('plus', 20)]),
        ]),
      ]),
      el('div', { className: 'ec-input-row' }, [
        roomInput,
        makePasteBtn('Paste Room ID', roomInput),
        el('button', { className: 'ec-btn primary icon-btn', 'aria-label': 'Join ID', title: 'Join ID', onClick: () => joinRoomById(roomInput.value) }, [iconSvg('enter', 19)]),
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

    // Non-blocking binary CraftPix pack load (degrades gracefully to vector fallback if absent)
    loadAssetPack();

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
      packLoaded,
      packEntries: packBitmaps.size,
    });
  }

  globalThis.EmberCanvas2DFallback = Object.freeze({
    start,
    isActive: () => active,
    snapshot,
  });
})();
