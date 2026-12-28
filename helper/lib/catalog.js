'use strict';

const crypto = require('crypto');
const { Storage } = require('@jamiephan/casclib');
const M3Module = require('mdx-m3-viewer/dist/cjs/parsers/m3').default;
const { parseCatalog, mergeCards, mergeDeaths } = require('./xml');

// 目录数据结构版本：结构新增字段（如 v2 的死亡动画 + 头像占位过滤）时递增，
// 主程序发现已有 catalog.json 版本过低会自动重新扫描客户端。
const CATALOG_SCHEMA = 2;

const CATALOG_KINDS = [
  'unitdata', 'actordata', 'modeldata', 'buttondata', 'sounddata',
  'weapondata', 'effectdata', 'abildata', 'texturedata', 'upgradedata',
  'herodata', 'commanderdata',
];

const MOD = {
  core: 'mods/core.sc2mod',
  liberty: 'mods/liberty.sc2mod',
  libertyMulti: 'mods/libertymulti.sc2mod',
  swarm: 'mods/swarm.sc2mod',
  swarmMulti: 'mods/swarmmulti.sc2mod',
  void: 'mods/void.sc2mod',
  voidMulti: 'mods/voidmulti.sc2mod',
  balance: 'mods/balancemulti.sc2mod',
  voidPrologue: 'mods/voidprologue.sc2mod',
  novaAssets: 'mods/novastoryassets.sc2mod',
  novaCampaign: 'mods/missionpacks/novacampaign.sc2mod',
  starcoop: 'mods/starcoop/starcoop.sc2mod',
  mengsk: 'mods/starcoop/commanders/arcturusmengsk.sc2mod',
  stetmann: 'mods/starcoop/commanders/egonstetmann.sc2mod',
  libertyCampaign: 'campaigns/liberty.sc2campaign',
  libertyStory: 'campaigns/libertystory.sc2campaign',
  swarmCampaign: 'campaigns/swarm.sc2campaign',
  swarmStory: 'campaigns/swarmstory.sc2campaign',
  voidCampaign: 'campaigns/void.sc2campaign',
  voidStory: 'campaigns/voidstory.sc2campaign',
};

const PROFILES = [
  {
    id: 'melee', label: '对战',
    mods: [MOD.core, MOD.liberty, MOD.libertyMulti, MOD.swarm, MOD.swarmMulti,
      MOD.void, MOD.voidMulti, MOD.balance],
    own: [MOD.liberty, MOD.libertyMulti, MOD.swarm, MOD.swarmMulti,
      MOD.void, MOD.voidMulti, MOD.balance],
  },
  {
    id: 'wol', label: '自由之翼',
    mods: [MOD.core, MOD.liberty, MOD.libertyCampaign, MOD.libertyStory],
    own: [MOD.liberty, MOD.libertyCampaign, MOD.libertyStory],
  },
  {
    id: 'hots', label: '虫群之心',
    mods: [MOD.core, MOD.liberty, MOD.libertyCampaign, MOD.libertyStory,
      MOD.swarm, MOD.swarmCampaign, MOD.swarmStory],
    own: [MOD.liberty, MOD.libertyCampaign, MOD.libertyStory, MOD.swarm,
      MOD.swarmCampaign, MOD.swarmStory],
  },
  {
    id: 'lotv', label: '虚空之遗',
    mods: [MOD.core, MOD.liberty, MOD.libertyCampaign, MOD.libertyStory,
      MOD.swarm, MOD.swarmCampaign, MOD.swarmStory,
      MOD.void, MOD.voidCampaign, MOD.voidStory, MOD.voidPrologue],
    own: [MOD.liberty, MOD.libertyCampaign, MOD.libertyStory, MOD.swarm,
      MOD.swarmCampaign, MOD.swarmStory, MOD.void, MOD.voidCampaign,
      MOD.voidStory, MOD.voidPrologue],
  },
  {
    id: 'nova', label: '诺娃',
    mods: [MOD.core, MOD.liberty, MOD.libertyCampaign, MOD.libertyStory,
      MOD.swarm, MOD.swarmCampaign, MOD.swarmStory,
      MOD.void, MOD.voidCampaign, MOD.voidStory, MOD.voidPrologue,
      MOD.novaAssets, MOD.novaCampaign],
    own: [MOD.liberty, MOD.libertyCampaign, MOD.libertyStory, MOD.swarm,
      MOD.swarmCampaign, MOD.swarmStory, MOD.void, MOD.voidCampaign,
      MOD.voidStory, MOD.voidPrologue, MOD.novaAssets, MOD.novaCampaign],
  },
  {
    id: 'coop', label: '合作',
    mods: [MOD.core, MOD.liberty, MOD.libertyMulti, MOD.swarm, MOD.swarmMulti,
      MOD.void, MOD.voidMulti, MOD.balance, MOD.libertyCampaign, MOD.swarmCampaign,
      MOD.voidCampaign, MOD.voidPrologue, MOD.novaAssets, MOD.novaCampaign,
      MOD.starcoop, MOD.mengsk, MOD.stetmann],
    own: [MOD.starcoop, MOD.mengsk, MOD.stetmann],
  },
];

const EXCLUDE_UNIT_RE = /^(LoadOutSpray|Spray|CommentatorBot|UtilityBot|System_|Wiz|Test)/;

const GENERIC_ABILS = new Set([
  'stop', 'attack', 'move', 'ProgressRally', 'Rally', 'RallyCommand',
  'Warpable', 'BuildInProgress', 'que5', 'que5CancelToSelection',
  'que5CancelToSelectionPassive', 'que1', 'que1CancelToSelection',
  'que5CancelToSelection', 'RallyCommand', 'Rally', 'NoAbil',
]);

const SOUND_EVENTS = [
  ['Ready', '准备就绪'], ['What', '待命回应'], ['Yes', '确认'],
  ['Help', '求救'], ['Pissed', '烦躁'], ['Attack', '攻击'], ['Death', '死亡'],
];

const COMMANDER_RULES = [
  { label: '雷诺', tokens: ['Raynor'], includes: ['Hyperion'] },
  { label: '凯瑞甘', tokens: ['Kerrigan'], includes: [] },
  { label: '阿塔尼斯', tokens: ['Artanis'], includes: [] },
  { label: '斯旺', tokens: ['Swann'], includes: [] },
  { label: '扎加拉', tokens: ['Zagara'], includes: [] },
  { label: '沃拉尊', tokens: ['Vorazun'], includes: ['Shakuras', 'Nerazim'] },
  { label: '凯拉克斯', tokens: ['Karax'], includes: ['Purifier', 'Energizer'] },
  { label: '阿巴瑟', tokens: ['Abathur'], includes: ['Brutalisk', 'Leviathan'] },
  { label: '阿拉纳克', tokens: ['Alarak'], includes: ['Taldarim'] },
  { label: '诺娃', tokens: ['Nova'], includes: ['_BlackOps', 'BlackOps'] },
  { label: '斯托科夫', tokens: ['Stukov', 'SI'], includes: [] },
  { label: '德哈卡', tokens: ['Dehaka'], includes: ['Primal', 'Ravasaur', 'Creeper'] },
  { label: '菲尼克斯', tokens: ['Fenix'], includes: [] },
  { label: '霍纳与汉', tokens: ['Horner', 'HH'], includes: [] },
  { label: '泰凯斯', tokens: ['Tychus'], includes: [] },
  { label: '泽拉图', tokens: ['Zeratul'], includes: [] },
  { label: '蒙斯克', tokens: ['Mengsk'], includes: [] },
  { label: '斯台特曼', tokens: ['Stetmann'], includes: [] },
];

const COMMANDER_TOKENS = [...new Set(COMMANDER_RULES.flatMap((r) => r.tokens))];

// Shared/base units that each commander can use in co-op. A unit may belong
// to several commanders; the viewer shows it under each one.
const COMMANDER_ROSTERS = {
  '雷诺': ['SCV', 'Marine', 'Marauder', 'Firebat', 'Medic', 'Vulture', 'SiegeTank',
    'SiegeTankSieged', 'VikingFighter', 'VikingAssault', 'Banshee', 'Battlecruiser',
    'RaynorsRaidersDropship'],
  '斯旺': ['SCV', 'Hellion', 'HellionTank', 'WidowMine', 'WidowMineBurrowed', 'Goliath',
    'SiegeTank', 'SiegeTankSieged', 'Thor', 'ThorWreckageSwann', 'HERC', 'ScienceVessel',
    'Hercules', 'HerculesLander'],
  '阿塔尼斯': ['Probe', 'Zealot', 'ZealotAiur', 'Stalker', 'Sentry', 'SentryAiur',
    'HighTemplar', 'Archon', 'Immortal', 'ImmortalAiur', 'Colossus', 'Phoenix',
    'PhoenixAiur', 'Oracle', 'VoidRay', 'VoidRayAiur', 'Carrier', 'CarrierAiur',
    'Tempest', 'WarpPrism', 'Observer', 'Reaver', 'Dragoon', 'Disruptor'],
  '凯拉克斯': ['Probe', 'Zealot', 'Sentry', 'Immortal', 'Colossus', 'Phoenix', 'Tempest',
    'Observer', 'WarpPrism', 'ZealotPurifier', 'StalkerPurifier', 'SentryPurifier',
    'ImmortalPurifier', 'ColossusPurifier', 'PhoenixPurifier', 'TempestPurifier'],
  '沃拉尊': ['Probe', 'Zealot', 'Stalker', 'DarkTemplar', 'HighTemplar', 'DarkArchon',
    'CorsairMP', 'Oracle', 'VoidRay', 'WarpPrism', 'Observer', 'ZealotShakuras',
    'StalkerShakuras', 'DarkTemplarShakuras', 'HighTemplarShakuras', 'ImmortalShakuras',
    'VoidRayShakuras'],
  '阿拉纳克': ['Probe', 'Supplicant', 'Zealot', 'Stalker', 'HighTemplar', 'DarkTemplar',
    'Immortal', 'Colossus', 'VoidRay', 'Carrier', 'WarpPrism', 'Mothership',
    'HighTemplarTaldarim', 'DarkTemplarTaldarim', 'ImmortalTaldarim', 'ColossusTaldarim',
    'VoidRayTaldarim', 'CarrierTaldarim', 'WarpPrismTaldarim', 'WarpPrismPhasingTaldarim'],
  '菲尼克斯': ['Probe', 'Zealot', 'Adept', 'Sentry', 'Immortal', 'Colossus', 'Phoenix',
    'Scout', 'Carrier', 'WarpPrism', 'Observer', 'FenixKaldalisZealot', 'FenixTalisAdept',
    'FenixMojoScout', 'FenixAltarOfPsiStorms'],
  '扎加拉': ['Drone', 'Zergling', 'Baneling', 'Scourge', 'ScourgeMP', 'Roach', 'Ravager',
    'Hydralisk', 'SwarmHostMP', 'Corruptor', 'ZagaraCorruptor', 'HotSSwarmling'],
  '凯瑞甘': ['Drone', 'Zergling', 'Baneling', 'Roach', 'Hydralisk', 'Lurker', 'LurkerMP',
    'Ultralisk', 'Mutalisk', 'BroodLord', 'Queen', 'KerriganInfestBroodling'],
  '阿巴瑟': ['Drone', 'Zergling', 'Roach', 'Ravager', 'SwarmHostMP', 'Mutalisk',
    'GuardianMP', 'Devourer', 'Viper', 'Ultralisk', 'AbathurLocust'],
  '德哈卡': ['Drone', 'Zergling', 'Roach', 'Hydralisk', 'SwarmHost', 'Mutalisk', 'Guardian',
    'Ultralisk', 'Viper', 'Ravasaur', 'PrimalZergling', 'PrimalRoach', 'PrimalHydralisk',
    'PrimalUltralisk', 'PrimalMutalisk', 'PrimalFlyer'],
  '斯托科夫': ['SISCV', 'SIInfestedMarine', 'SIOverlord', 'SIQueen', 'SILiberator',
    'SIInfestedCivilian', 'SIInfestedTrooper', 'StukovInfestedSiegeTank',
    'StukovInfestedSiegeTankUprooted', 'StukovInfestedBanshee',
    'StukovInfestedBansheeBurrowed', 'StukovInfestedDiamondBack', 'StukovInfestedTerran',
    'StukovInfestBroodling'],
  '诺娃': ['Marine_BlackOps', 'Marauder_BlackOps', 'Ghost_BlackOps',
    'GhostFemale_BlackOps', 'HellbatBlackOps', 'HellionBlackOps', 'Goliath_BlackOps',
    'SiegeTank_BlackOps', 'SiegeTankSieged_BlackOps', 'Liberator_BlackOps',
    'LiberatorAG_BlackOps', 'Banshee_BlackOps', 'Raven_BlackOps', 'Medivac_BlackOps',
    'NovaEradicator', 'NovaBoombot', 'NovaStunDrone', 'NovaDefensiveMatrixDrone'],
  '蒙斯克': ['MengskMarine', 'MengskMarauder', 'MengskGoliath', 'MengskDiamondback',
    'MengskSiegeTank', 'MengskSiegeTankSieged', 'SiegeTankMengsk', 'SiegeTankMengskSieged',
    'MengskWraith', 'MengskThor', 'MengskHellion', 'MengskFirebat', 'MengskMedic',
    'MengskReaper', 'BattlecruiserMengsk', 'RavenMengsk', 'RavenMengskSieged',
    'VikingMengskFighter', 'VikingMengskAssault', 'MedivacMengsk', 'GhostMengsk'],
  '斯台特曼': ['Drone', 'Zergling', 'Baneling', 'Scourge', 'Roach', 'Ravager',
    'Hydralisk', 'Lurker', 'SwarmHost', 'Ultralisk', 'Mutalisk', 'Corruptor', 'BroodLord',
    'Viper', 'Queen', 'Overlord', 'Overseer'],
};

const COMMANDER_ROSTER_SETS = Object.fromEntries(
  Object.entries(COMMANDER_ROSTERS).map(([k, v]) => [k, new Set(v)]),
);


const RACE_LABEL = {
  terran: '人族', zerg: '虫族', protoss: '神族', neutral: '中立',
};

function normPath(p) {
  return String(p).replace(/\\/g, '/').replace(/\/+/g, '/');
}

function lower(p) {
  return normPath(p).toLowerCase();
}

function decodeText(buf) {
  let text = buf.toString('utf8');
  if (text.charCodeAt(0) === 0xFEFF) text = text.slice(1);
  return text;
}

class Store {
  constructor(path) {
    this.storage = Storage.open(path);
    this.textCache = new Map();
    this.bufferCache = new Map();
    this.info = this.storage.getProductInfo();
  }

  readText(path) {
    const key = lower(path);
    if (this.textCache.has(key)) return this.textCache.get(key);
    let val = null;
    try {
      val = decodeText(this.storage.readFile(path));
      this.textCache.set(key, val);
    } catch (e) {
      this.textCache.set(key, null);
    }
    return val;
  }

  readBuffer(path) {
    const key = lower(path);
    if (this.bufferCache.has(key)) return this.bufferCache.get(key);
    try {
      const buf = this.storage.readFile(path);
      this.bufferCache.set(key, buf);
      return buf;
    } catch (e) {
      this.bufferCache.set(key, null);
      return null;
    }
  }

  readBufferUncached(path) {
    try {
      return this.storage.readFile(path);
    } catch (e) {
      return null;
    }
  }

  close() {
    this.storage.close();
  }
}

function buildAssetIndex(store) {
  const assets = new Map();
  const localized = new Map();
  for (const f of store.storage.files()) {
    const path = normPath(f.fileName);
    const low = path.toLowerCase();
    const ai = low.indexOf('/assets/');
    if (ai >= 0) {
      const rel = low.slice(ai + 1);
      const arr = assets.get(rel);
      if (arr) arr.push({ path, size: f.fileSize });
      else assets.set(rel, [{ path, size: f.fileSize }]);
    }
    const li = low.indexOf('/localizeddata/');
    if (li >= 0 && /\.(ogg|wav)$/.test(low)) {
      const rel = low.slice(li + '/localizeddata/'.length);
      const arr = localized.get(rel);
      if (arr) arr.push({ path, size: f.fileSize });
      else localized.set(rel, [{ path, size: f.fileSize }]);
    }
  }
  return { assets, localized };
}

function hasMod(path, mod) {
  return mod && path.toLowerCase().indexOf('/' + mod.toLowerCase() + '/') >= 0;
}

function pickAsset(index, rel, preferMod) {
  const arr = index.assets.get(lower(rel));
  if (!arr || !arr.length) return null;
  if (preferMod) {
    const hit = arr.find((e) => hasMod(e.path, preferMod));
    if (hit) return hit.path;
  }
  return arr.slice().sort((a, b) => a.path.length - b.path.length)[0].path;
}

function pickLocalized(index, rel) {
  const arr = index.localized.get(lower(rel));
  if (!arr || !arr.length) return null;
  const prefer = ['zhcn', 'zhtw', 'enus', 'eses', 'kokr'];
  for (const loc of prefer) {
    const hit = arr.find((e) => e.path.toLowerCase().indexOf('/' + loc + '.sc2') >= 0);
    if (hit) return hit.path;
  }
  return arr[0].path;
}

function pickSoundPath(index, filePath) {
  const p = lower(filePath);
  if (p.indexOf('localizeddata/') === 0) {
    return pickLocalized(index, p.slice('localizeddata/'.length));
  }
  if (p.indexOf('assets/') === 0) {
    return pickAsset(index, p);
  }
  // A bare path with no root: try localized first, then assets.
  return pickLocalized(index, p) || pickAsset(index, p);
}

function sha1(text) {
  return crypto.createHash('sha1').update(text).digest('hex').slice(0, 16);
}

class MergedCatalog {
  constructor() {
    this.types = new Map();
  }

  load(text, source) {
    const parsed = parseCatalog(text, source);
    for (const [tag, map] of parsed) {
      let store = this.types.get(tag);
      if (!store) { store = new Map(); this.types.set(tag, store); }
      for (const [id, entry] of map) {
        const old = store.get(id);
        if (!old) { store.set(id, entry); continue; }
        for (const [k, v] of Object.entries(entry.fields)) old.fields[k] = v;
        for (const [k, v] of Object.entries(entry.lists)) old.lists[k] = v;
        for (const [k, v] of Object.entries(entry.info)) old.info[k] = v;
        if (entry.cards && entry.cards.length) old.cards = mergeCards(old.cards, entry.cards);
        if (entry.deaths && entry.deaths.length) old.deaths = mergeDeaths(old.deaths, entry.deaths);
        for (const [k, v] of Object.entries(entry.attrs)) old.attrs[k] = v;
        for (const [k, v] of Object.entries(entry.tokens)) old.tokens[k] = v;
        if (entry.parent) old.parent = entry.parent;
        old.source = entry.source;
      }
    }
  }

  get(tag, id) {
    const m = this.types.get(tag);
    return m ? m.get(id) : undefined;
  }

  entries(tag) {
    const m = this.types.get(tag);
    return m ? m : new Map();
  }

  chain(tag, id) {
    const out = [];
    const seen = new Set();
    let cur = id;
    while (cur && !seen.has(cur) && out.length < 40) {
      seen.add(cur);
      const e = this.get(tag, cur);
      if (!e) break;
      out.push(e);
      cur = e.parent;
    }
    return out.reverse();
  }

  field(tag, id, name) {
    for (const e of this.chain(tag, id).slice().reverse()) {
      if (e.fields[name] !== undefined) return e.fields[name];
    }
    return undefined;
  }

  fieldByPrefix(tag, id, prefix) {
    const out = [];
    for (const e of this.chain(tag, id)) {
      for (const [k, v] of Object.entries(e.fields)) {
        if (k === prefix || k.startsWith(prefix + ':')) out.push([k, v]);
      }
    }
    return out;
  }

  attr(tag, id, name) {
    for (const e of this.chain(tag, id).slice().reverse()) {
      if (e.attrs[name] !== undefined) return e.attrs[name];
    }
    return undefined;
  }

  lists(tag, id, name) {
    const out = [];
    const seen = new Set();
    for (const e of this.chain(tag, id)) {
      for (const v of e.lists[name] || []) {
        if (!seen.has(v)) { seen.add(v); out.push(v); }
      }
    }
    return out;
  }

  cards(tag, id) {
    let found = [];
    for (const e of this.chain(tag, id)) {
      if (e.cards && e.cards.length) found = e.cards;
    }
    return found;
  }

  deaths(tag, id) {
    let found = [];
    for (const e of this.chain(tag, id)) {
      if (e.deaths && e.deaths.length) found = mergeDeaths(found, e.deaths);
    }
    return found;
  }

  tokens(tag, id) {
    const out = {};
    for (const e of this.chain(tag, id)) {
      for (const [k, v] of Object.entries(e.attrs)) {
        if (k !== 'id' && k !== 'parent' && k !== 'default') out[k] = v;
      }
      Object.assign(out, e.tokens);
    }
    return out;
  }
}

const TOKEN_RE = /##([A-Za-z0-9_]+)##/g;

function substitute(value, mapping) {
  if (value === null || value === undefined) return value;
  return String(value).replace(TOKEN_RE, (m, key) => (
    mapping[key] !== undefined ? mapping[key] : m
  ));
}

function resolveModel(cat, index, unitId, depth = 0) {
  let actorId = cat.field('CUnit', unitId, 'Actor') || unitId;
  let modelLink = cat.field('CActorUnit', actorId, 'Model')
    || cat.field('CActorModel', actorId, 'Model')
    || cat.field('CActorUnit', actorId, 'ModelLink')
    || unitId;

  const actorTokens = cat.tokens('CActorUnit', actorId);
  const unitName = cat.attr('CActorUnit', actorId, 'unitName');
  if (unitName) actorTokens.unitName = unitName;
  actorTokens.id = actorId;
  modelLink = substitute(modelLink, actorTokens);

  let modelPath = cat.field('CModel', modelLink, 'Model');
  let usedModelId = modelLink;
  if ((!modelPath || !pickAsset(index, modelPath)) && depth < 3) {
    const alt = contextAlias(cat, unitId);
    if (alt && alt !== unitId) {
      const altRes = resolveModel(cat, index, alt, depth + 1);
      if (altRes.m3) return altRes;
    }
  }
  if (!modelPath) {
    modelPath = cat.field('CModel', unitId, 'Model');
    usedModelId = unitId;
  }
  if (!modelPath) return { m3: null, actor: actorId, modelId: modelLink, textures: [], anims: [] };

  const tokens = cat.tokens('CModel', usedModelId);
  tokens.id = usedModelId;
  if (unitName) tokens.unitName = unitName;
  const rel = lower(substitute(modelPath, tokens));
  const m3 = pickModelAsset(index, rel);
  const anims = cat.lists('CModel', usedModelId, 'RequiredAnims')
    .map((p) => substitute(p, tokens))
    .map((p) => pickModelAsset(index, lower(p)))
    .filter(Boolean);
  return { m3, actor: actorId, modelId: usedModelId, textures: [], anims };
}

function contextAlias(cat, unitId) {
  return cat.field('CUnit', unitId, 'SelectAlias')
    || cat.field('CUnit', unitId, 'LeaderAlias')
    || cat.field('CUnit', unitId, 'HotkeyAlias')
    || null;
}

function pickModelAsset(index, rel) {
  const r = lower(rel);
  const direct = pickAsset(index, r);
  if (direct) return direct;
  if (r.endsWith('.m3')) {
    return pickAsset(index, r.slice(0, -3) + '_00.m3');
  }
  return null;
}

function parseGameStrings(text) {
  const map = new Map();
  for (const line of text.split(/\r?\n/)) {
    if (!line || line.charAt(0) === '#') continue;
    const eq = line.indexOf('=');
    if (eq <= 0) continue;
    const key = line.slice(0, eq);
    const raw = line.slice(eq + 1);
    const parts = raw.split(' /// ');
    map.set(key, { zh: parts[0], en: parts.length > 1 ? parts[1] : parts[0] });
  }
  return map;
}

function loadStrings(store, mods) {
  const zh = new Map();
  const en = new Map();
  for (const mod of mods) {
    for (const loc of ['zhcn', 'enus']) {
      const p = `${mod}/${loc}.sc2data/localizeddata/gamestrings.txt`;
      const text = store.readText(p);
      if (!text) continue;
      const parsed = parseGameStrings(text);
      for (const [k, v] of parsed) {
        if (loc === 'zhcn') zh.set(k, v.zh);
        else en.set(k, v.en);
      }
    }
  }
  return { zh, en };
}

function tr(strings, key) {
  if (!key) return '';
  const z = strings.zh.get(key);
  if (z && z.trim()) return z.trim();
  const e = strings.en.get(key);
  if (e && e.trim()) return e.trim();
  return '';
}

function normalizeRace(raw) {
  if (!raw) return 'neutral';
  const r = String(raw).toLowerCase();
  if (r.startsWith('terr')) return 'terran';
  if (r === 'inft') return 'zerg';
  if (r.startsWith('zerg') || r === 'pzrg') return 'zerg';
  if (r.startsWith('prot')) return 'protoss';
  return 'neutral';
}

function commanderListOf(unitId, source) {
  const labels = new Set();
  if (source) {
    if (source === MOD.mengsk) labels.add('蒙斯克');
    if (source === MOD.stetmann) labels.add('斯台特曼');
  }
  if (unitId === 'WarHound') labels.add('霍纳与汉');
  const lowerId = unitId.toLowerCase();
  for (const rule of COMMANDER_RULES) {
    if (rule.tokens.some((t) => {
      const acronym = t.length <= 3 && t === t.toUpperCase();
      return acronym ? unitId.startsWith(t) : lowerId.startsWith(t.toLowerCase());
    })) labels.add(rule.label);
    else if (rule.includes.some((t) => lowerId.includes(t.toLowerCase()))) labels.add(rule.label);
  }
  for (const [label, set] of Object.entries(COMMANDER_ROSTER_SETS)) {
    if (set.has(unitId)) labels.add(label);
  }
  if (labels.size === 0) labels.add('合作-通用');
  return [...labels];
}

function commanderOf(cat, unitId, source) {
  if (source) {
    if (source === MOD.mengsk) return '蒙斯克';
    if (source === MOD.stetmann) return '斯台特曼';
  }
  if (unitId === 'WarHound') return '霍纳与汉';
  const lowerId = unitId.toLowerCase();
  for (const rule of COMMANDER_RULES) {
    if (rule.tokens.some((t) => {
      const acronym = t.length <= 3 && t === t.toUpperCase();
      return acronym ? unitId.startsWith(t) : lowerId.startsWith(t.toLowerCase());
    })) return rule.label;
  }
  for (const rule of COMMANDER_RULES) {
    if (rule.includes.some((t) => lowerId.includes(t.toLowerCase()))) return rule.label;
  }
  return '合作-通用';
}

function soundAssets(cat, index, soundId) {
  const files = cat.lists('CSound', soundId, 'AssetArray');
  const out = [];
  const seen = new Set();
  for (const f of files) {
    if (!/\.(ogg|wav)$/i.test(f)) continue;
    const casc = pickSoundPath(index, f);
    if (!casc || seen.has(casc)) continue;
    seen.add(casc);
    out.push({ casc, name: normPath(casc).split('/').pop() });
  }
  return out;
}

function soundAliases(cat, unitId, actorId) {
  const out = new Set();
  out.add(unitId);
  const alias = contextAlias(cat, unitId);
  if (alias) out.add(alias);
  const unitName = cat.attr('CActorUnit', actorId, 'unitName');
  if (unitName) out.add(unitName);
  const commanders = COMMANDER_TOKENS;
  for (const u of [...out]) {
    for (const prefix of commanders) {
      if (u.endsWith(prefix) && u.length > prefix.length) out.add(u.slice(0, -prefix.length));
      if (u.startsWith(prefix) && u.length > prefix.length) out.add(u.slice(prefix.length));
    }
  }
  out.delete('');
  return [...out];
}

function unitSounds(cat, index, unitId, actorId) {
  const events = [];
  const aliases = soundAliases(cat, unitId, actorId);
  const unitName = cat.attr('CActorUnit', actorId, 'unitName');

  for (const [key, label] of SOUND_EVENTS) {
    let assets = [];
    if (key === 'Death') {
      let link = cat.field('CActorUnit', actorId, 'SoundLink');
      if (link) {
        const mapping = { ...cat.tokens('CActorUnit', actorId) };
        if (unitName) mapping.unitName = unitName;
        link = substitute(link, mapping);
        assets = soundAssets(cat, index, link);
      }
    }
    if (!assets.length) {
      for (const a of aliases) {
        assets = soundAssets(cat, index, `${a}_${key}`);
        if (assets.length) break;
      }
    }
    if (assets.length) events.push({ event: key, label, assets });
  }
  return events;
}

function iconFromPath(index, iconRel) {
  if (!iconRel) return null;
  const rel = lower(iconRel);
  if (!/\.(dds|tga|png)$/.test(rel)) return null;
  const casc = pickAsset(index, rel);
  if (!casc) return null;
  const hash = sha1(lower(casc));
  return { path: iconRel, casc, hash, file: `icons/${hash}.png` };
}

function unitIcon(cat, index, unitId, actorId) {
  const candidates = [
    cat.field('CActorUnit', actorId, 'UnitIcon'),
    cat.field('CActorUnit', actorId, 'HeroIcon'),
  ].filter(Boolean);
  for (const id of [unitId, contextAlias(cat, unitId)].filter(Boolean)) {
    const icon = cat.field('CButton', id, 'Icon');
    if (icon) candidates.push(icon);
  }
  for (const icon of candidates) {
    const resolved = iconFromPath(index, icon);
    if (resolved) return resolved;
  }
  return null;
}

function unitWeapons(cat, strings) {
  const links = cat.lists('CUnit', '__none__', 'WeaponArray');
  return links;
}

function effectDamage(cat, id) {
  const amt = cat.field('CEffectDamage', id, 'Amount');
  return amt !== undefined ? Number(amt) : null;
}

function resolveWeaponDamage(cat, tag, link) {
  const direct = [];
  const display = cat.field(tag, link, 'DisplayEffect');
  const effect = cat.field(tag, link, 'Effect');
  if (display) direct.push(display);
  if (effect) direct.push(effect);
  direct.push(link);
  for (const id of direct) {
    const d = effectDamage(cat, id);
    if (d !== null) return d;
  }
  const base = link.replace(/(Fake|Dummy|Display|Cooldown)$/i, '');
  if (base !== link) {
    const d = effectDamage(cat, base);
    if (d !== null) return d;
  }
  // Effects are often named <weapon>Blast / <weapon>Damage / <weapon>U.
  let best = null;
  for (const id of cat.entries('CEffectDamage').keys()) {
    if (id === base || id.startsWith(base)) {
      const d = effectDamage(cat, id);
      if (d !== null) {
        if (id === base) return d;
        if (best === null) best = d;
      }
    }
  }
  return best;
}

function resolveWeapons(store, cat, index, strings, effectIndex, unitId, modelCache) {
  const out = [];
  const links = cat.lists('CUnit', unitId, 'WeaponArray');
  for (const link of links) {
    const tag = cat.get('CWeapon', link) ? 'CWeapon' : 'CWeaponLegacy';
    const w = cat.get(tag, link);
    if (!w) continue;
    let damage = resolveWeaponDamage(cat, tag, link);
    const count = Number(cat.field(tag, link, 'DisplayAttackCount') || 1);
    if (damage !== null && count > 1) damage *= count;
    const period = Number(cat.field(tag, link, 'Period') || 0);
    const isMelee = String(cat.field(tag, link, 'Options:Melee') || '0') === '1';
    let range = Number(cat.field(tag, link, 'Range') || 0);
    if (range === 0) range = isMelee ? 0.1 : 5.0;
    const targetsRaw = cat.field(tag, link, 'TargetFilters') || '';
    const targets = [];
    if (/air/i.test(targetsRaw)) targets.push('空中');
    if (/ground/i.test(targetsRaw) || !targets.length) targets.push('地面');
    const baseLink = link.replace(/(Fake|Dummy|Display)$/i, '');
    let name = tr(strings, `Weapon/Name/${link}`)
      || tr(strings, `Weapon/Name/${baseLink}`)
      || tr(strings, `Weapon/Tooltip/${link}`)
      || link;
    name = name.replace(/\s*(Fake|Dummy)$/i, '');
    const iconRel = cat.field(tag, link, 'Icon') || cat.field(tag, link, 'AlertIcon');
    out.push({
      id: link, name, damage, range, period,
      dps: damage !== null && period > 0 ? damage / period : null,
      targets,
      icon: iconFromPath(index, iconRel),
      models: resolveWeaponModels(store, cat, index, strings, effectIndex, link, tag, modelCache),
    });
  }
  return out;
}

function resolveAbilities(store, cat, index, strings, effectIndex, abilityIndex, unitId, modelCache) {
  const out = [];
  for (const link of cat.lists('CUnit', unitId, 'AbilArray')) {
    if (GENERIC_ABILS.has(link)) continue;
    let name = tr(strings, `Abil/Name/${link}`)
      || tr(strings, `Abil/Tooltip/${link}`)
      || tr(strings, `Button/Tooltip/${link}`);
    if (name === link) {
      name = name.replace(/([a-z0-9])([A-Z])/g, '$1 $2');
    }
    if (!name) continue;
    const iconRel = cat.field('CButton', link, 'Icon') || cat.field('CButton', link, 'AlertIcon');
    out.push({
      id: link, name,
      icon: iconFromPath(index, iconRel),
      models: resolveAbilityModels(store, cat, index, strings, effectIndex, abilityIndex, link, modelCache),
    });
  }
  return out;
}


function buildEffectIndex(cat) {
  const idx = new Map();
  for (const [tag, entries] of cat.types.entries()) {
    if (!tag.startsWith('CEffect')) continue;
    for (const [id, entry] of entries.entries()) {
      if (!idx.has(id)) idx.set(id, { tag, entry });
    }
  }
  return idx;
}

function buildAbilityIndex(cat) {
  const idx = new Map();
  for (const [tag, entries] of cat.types.entries()) {
    if (!tag.startsWith('CAbil')) continue;
    for (const [id, entry] of entries.entries()) {
      if (!idx.has(id)) idx.set(id, []);
      idx.get(id).push({ tag, entry });
    }
  }
  return idx;
}

function collectEffectUnits(cat, effectIndex, startEffects, maxDepth = 4) {
  const units = new Set();
  const seen = new Set();
  let frontier = [...startEffects];
  for (let depth = 0; depth < maxDepth && frontier.length; depth++) {
    const next = [];
    for (const eid of frontier) {
      if (!eid || seen.has(eid)) continue;
      seen.add(eid);
      const rec = effectIndex.get(eid);
      if (!rec) continue;
      for (const value of Object.values(rec.entry.fields)) {
        for (const part of String(value).split(',')) {
          const v = part.trim();
          if (!v) continue;
          if (effectIndex.has(v)) {
            if (!seen.has(v)) next.push(v);
          } else if (cat.get('CUnit', v)) {
            units.add(v);
          }
        }
      }
      for (const unitId of Object.keys(rec.entry.info || {})) units.add(unitId);
    }
    frontier = next;
  }
  return units;
}

function resolveActorModelId(cat, candidate) {
  if (!candidate) return null;
  if (cat.get('CModel', candidate)) return candidate;
  if (cat.get('CActorModel', candidate)) {
    const m = cat.field('CActorModel', candidate, 'Model')
      || cat.field('CActorModel', candidate, 'ModelLink');
    if (m && cat.get('CModel', m)) return m;
  }
  return null;
}

function resolvePortrait(cat, index, unitId) {
  const actorId = cat.field('CUnit', unitId, 'Actor') || unitId;
  const portraitRef = cat.field('CActorUnit', actorId, 'PortraitModel')
    || cat.field('CActorModel', actorId, 'PortraitModel');
  if (!portraitRef) return null;
  const actorTokens = cat.tokens('CActorUnit', actorId);
  const unitName = cat.attr('CActorUnit', actorId, 'unitName');
  if (unitName) actorTokens.unitName = unitName;
  actorTokens.id = actorId;
  const portraitId = substitute(portraitRef, actorTokens);
  if (!portraitId) return null;
  // CModel 的 Model 路径常用 ##id## 模板（Assets\Portraits\<Race>\##id##\##id##.m3）。
  // 建筑自己的 Portrait 模型（BarracksPortrait、CommandCenterPortrait…）并没有对应的
  // m3，引擎会显示父级 CModel 的模型——人族建筑是 AdjutantPortrait（副官），星灵建筑
  // 是 ExecutorPortrait（执行官）等。所以按 CModel 继承链从具体到基础逐个找存在的 m3。
  const chain = cat.chain('CModel', portraitId).slice().reverse();
  for (const entry of chain) {
    const cid = entry.id || portraitId;
    const tokens = cat.tokens('CModel', cid);
    for (const [k, v] of Object.entries(actorTokens)) {
      if (tokens[k] === undefined) tokens[k] = v;
    }
    tokens.id = cid;
    const raw = cat.field('CModel', cid, 'Model');
    if (!raw) continue;
    const rel = lower(substitute(raw, tokens));
    if (rel.indexOf('##') >= 0) continue;
    // 转场特效（terranportraittransition）和剧情关背景板（*_background_portrait）不是
    // 真正的单位肖像：切换头像时的电视雪花转场、剧情模式里给角色当背景的平面。
    // 用这些模型的单位在游戏里没有可用肖像，返回 null 让界面不显示头像框。
    if (/portraittransition|background_portrait|portraitbackground/.test(rel)) continue;
    const m3 = pickModelAsset(index, rel);
    if (m3) return { m3, modelId: cid, anims: [] };
  }
  return null;
}

const DEATH_ORDER = [
  'Normal', 'Blast', 'Fire', 'Disintegrate', 'Eviscerate', 'Eat', 'Squish', 'Silentkill',
  'UnderConstruction', 'Flying', 'Detached', 'Empty', 'Timeout', 'TrainingComplete',
  'Hallucination',
];
const DEATH_LABEL = {
  Normal: '普通死亡', Blast: '爆炸', Fire: '火焰烧死', Disintegrate: '酸液溶解',
  Eviscerate: '撕裂', Eat: '被吞噬', Squish: '压碎', Silentkill: '暗杀',
  UnderConstruction: '建造中摧毁', Flying: '空中坠毁', Detached: '部件分离',
  Empty: '空建筑', Timeout: '消失', TrainingComplete: '训练完成', Hallucination: '幻象消散',
  Upgrade: '升级后死亡', UpgradedFire: '升级后火焰烧死', UpgradedAcid: '升级后酸液溶解',
  UpgradedEviscerate: '升级后撕裂', Uprooted: '拔根后死亡', Death: '备用死亡',
};
const DEATH_CUSTOM_LABEL = {
  DarkProtoss: '黑暗神族', BlackOps: '特别行动队',
};

/**
 * 单位的死亡表现模型：CActorUnit 的 <DeathArray index="Fire" ModelLink="MarineDeathFire">
 * 和 <DeathCustoms Name="…" ModelLink="…">（含 InheritsFrom 继承）。
 * 坦克等机械单位的死亡是独立模型（SiegeTankDeath → SiegeTankDeathEx1.m3），
 * 陆战队员则有普通/爆炸/烧死/酸液/撕裂/吞噬等多个变体模型。
 */
function resolveDeaths(store, cat, index, strings, actorId, mainM3, cache) {
  const entries = cat.deaths('CActorUnit', actorId);
  if (!entries.length) return [];
  const actorTokens = cat.tokens('CActorUnit', actorId);
  const unitName = cat.attr('CActorUnit', actorId, 'unitName');
  if (unitName) actorTokens.unitName = unitName;
  actorTokens.id = actorId;
  const field = (e, name) => (e.fields && e.fields[name] !== undefined ? e.fields[name] : e.attrs && e.attrs[name]);
  const customByName = new Map();
  for (const e of entries) {
    if (e.kind === 'DeathCustoms' && e.attrs && e.attrs.Name) customByName.set(e.attrs.Name, e);
  }
  const resolveCustom = (e) => {
    let cur = e;
    const seen = new Set();
    while (cur && !seen.has(cur) && seen.size < 8) {
      seen.add(cur);
      if (field(cur, 'ModelLink')) return cur;
      const inh = cur.attrs && cur.attrs.InheritsFrom;
      if (!inh || !customByName.has(inh)) break;
      cur = customByName.get(inh);
    }
    return e;
  };
  const rankOf = (name) => {
    const i = DEATH_ORDER.indexOf(name);
    return i >= 0 ? i : DEATH_ORDER.length;
  };
  const ordered = entries.slice().sort((a, b) => {
    const ka = a.kind === 'DeathCustoms' ? (a.attrs.Name || '') : (a.attrs.index || '');
    const kb = b.kind === 'DeathCustoms' ? (b.attrs.Name || '') : (b.attrs.index || '');
    return rankOf(ka) - rankOf(kb);
  });
  const out = [];
  const seenM3 = new Set();
  for (const raw of ordered) {
    const e = raw.kind === 'DeathCustoms' ? resolveCustom(raw) : raw;
    let link = field(e, 'ModelLink');
    if (!link) continue;
    link = substitute(link, actorTokens);
    if (link.indexOf('##') >= 0 || /^Invisible$/i.test(link)) continue;
    const key = raw.kind === 'DeathCustoms' ? (raw.attrs.Name || '') : (raw.attrs.index || '');
    // 通用低质量死亡模型（TerranSmallUnitDeathLow 等）和布娃娃/反重力物理变体不列出
    if (/^(Ragdoll|AntiGrav)/i.test(key) || /DeathLow$/i.test(link)) continue;
    const varMatch = /^Variation(\d+)$/.exec(key);
    const label = DEATH_LABEL[key] || DEATH_CUSTOM_LABEL[key]
      || (varMatch ? '死亡变体 ' + (parseInt(varMatch[1], 10) + 1) : (key || '死亡'));
    let detail = null;
    if (cat.get('CModel', link)) {
      detail = modelDetailForId(store, cat, index, link, label, '死亡', cache);
    }
    if (!detail) {
      const resolved = resolveActorModelId(cat, link);
      if (resolved && resolved !== link) {
        detail = modelDetailForId(store, cat, index, resolved, label, '死亡', cache);
      }
    }
    if (!detail || !detail.m3) continue;
    if (detail.m3 === mainM3) continue;
    if (seenM3.has(detail.m3)) continue;
    seenM3.add(detail.m3);
    detail.previewAnim = 'Death';
    out.push(detail);
    if (out.length >= 8) break;
  }
  return out;
}

function modelDetailForId(store, cat, index, modelId, label, kind, cache) {
  if (!modelId) return null;
  if (cache && cache.has(modelId)) {
    const d = cache.get(modelId);
    return d ? { ...d, label: label || d.label, kind: kind || d.kind } : null;
  }
  const raw = cat.field('CModel', modelId, 'Model');
  if (raw === undefined) return null;
  const tokens = cat.tokens('CModel', modelId);
  tokens.id = modelId;
  const m3 = pickModelAsset(index, lower(substitute(raw, tokens)));
  if (!m3) return null;
  const anims = cat.lists('CModel', modelId, 'RequiredAnims')
    .map((p) => pickModelAsset(index, lower(substitute(p, tokens))))
    .filter(Boolean);
  const detail = {
    modelId, m3, anims,
    textures: collectM3Textures(store, index, m3),
    baseTextures: collectBaseTextures(index, m3),
    animDurations: m3SequenceDurations(store, m3),
    label: label || modelId,
    kind: kind || '',
  };
  if (cache) cache.set(modelId, detail);
  return detail;
}

function modelDetailForUnit(store, cat, index, strings, unitId, kind, cache) {
  const res = resolveModel(cat, index, unitId);
  if (!res.m3) return null;
  const key = 'unit:' + unitId;
  if (cache && cache.has(key)) {
    const d = cache.get(key);
    return d ? { ...d, kind: kind || d.kind } : null;
  }
  const label = tr(strings, `Unit/Name/${unitId}`) || unitId;
  const detail = {
    modelId: res.modelId || unitId,
    unitId,
    m3: res.m3,
    anims: res.anims,
    textures: collectM3Textures(store, index, res.m3) || [],
    baseTextures: collectBaseTextures(index, res.m3),
    animDurations: m3SequenceDurations(store, res.m3),
    label,
    kind,
  };
  if (cache) cache.set(key, detail);
  return detail;
}

function resolveWeaponModels(store, cat, index, strings, effectIndex, link, tag, cache) {
  const baseLink = link.replace(/(Fake|Dummy|Display)$/i, '');
  const effectIds = new Set([link, baseLink]);
  for (const key of ['DisplayEffect', 'Effect', 'ImpactEffect', 'LaunchEffect']) {
    const v = cat.field(tag, link, key);
    if (v) effectIds.add(v);
  }
  const actorIds = [];
  for (const aid of cat.entries('CActorAction').keys()) {
    const eff = cat.attr('CActorAction', aid, 'effectAttack')
      || cat.field('CActorAction', aid, 'effectAttack')
      || cat.attr('CActorAction', aid, 'effect')
      || cat.field('CActorAction', aid, 'effect');
    if (eff && (effectIds.has(eff) || eff === baseLink || eff === link)) {
      if (!actorIds.includes(aid)) actorIds.push(aid);
    }
  }
  const out = [];
  const seen = new Set();
  const push = (detail) => {
    if (!detail || seen.has(detail.m3)) return;
    seen.add(detail.m3);
    out.push(detail);
  };
  for (const aid of actorIds.slice(0, 4)) {
    const mapping = cat.tokens('CActorAction', aid);
    mapping.id = aid;
    const eff = cat.attr('CActorAction', aid, 'effectAttack');
    if (eff) mapping.effectAttack = eff;
    const fields = [
      ['LaunchModel', '发射特效'], ['LaunchAssets.Model', '发射特效'],
      ['Missile', '弹体'], ['Beam', '光束'],
      ['ImpactModel', '命中特效'], ['ImpactAssets.Model', '命中特效'],
      ['ActionImpactModel', '命中特效'], ['ContainerAssets.Model', '发射特效'],
    ];
    for (const [field, kind] of fields) {
      const raw = cat.field('CActorAction', aid, field);
      if (!raw) continue;
      const cand = substitute(raw, mapping);
      if (cand.includes('##')) continue;
      const modelId = resolveActorModelId(cat, cand);
      if (modelId) push(modelDetailForId(store, cat, index, modelId, modelId, kind, cache));
    }
    for (const [cand, kind] of [[`${aid}Launch`, '发射特效'],
      [`${aid}Impact`, '命中特效'], [`${aid}Missile`, '弹体']]) {
      const modelId = resolveActorModelId(cat, cand);
      if (modelId) push(modelDetailForId(store, cat, index, modelId, modelId, kind, cache));
    }
  }
  for (const uid of collectEffectUnits(cat, effectIndex, effectIds)) {
    push(modelDetailForUnit(store, cat, index, strings, uid, '武器单位', cache));
    if (out.length >= 6) break;
  }
  return out.slice(0, 6);
}

function resolveAbilityModels(store, cat, index, strings, effectIndex, abilityIndex, link, cache) {
  const recs = abilityIndex.get(link) || [];
  const units = new Set();
  const effects = new Set();
  let abilityTag = '';
  for (const rec of recs) {
    if (!abilityTag || rec.tag === 'CAbilMorph') abilityTag = rec.tag;
    for (const uid of Object.keys(rec.entry.info || {})) units.add(uid);
    for (const [key, value] of Object.entries(rec.entry.fields)) {
      for (const part of String(value).split(',')) {
        const v = part.trim();
        if (!v) continue;
        if (effectIndex.has(v)) effects.add(v);
        else if (cat.get('CUnit', v)) units.add(v);
      }
    }
  }
  for (const uid of collectEffectUnits(cat, effectIndex, effects)) units.add(uid);
  const out = [];
  const seen = new Set();
  for (const uid of units) {
    const detail = modelDetailForUnit(store, cat, index, strings, uid,
      abilityTag === 'CAbilMorph' ? '变形目标' : '技能单位', cache);
    if (detail && !seen.has(detail.m3)) {
      seen.add(detail.m3);
      out.push(detail);
    }
    if (out.length >= 6) break;
  }
  return out;
}

function resolveCards(store, cat, index, strings, unitId, abilityIndex, effectIndex, cache) {
  const pages = new Map(); // cardId -> Map(slot -> card)
  for (const raw of cat.cards('CUnit', unitId)) {
    const row = parseInt(raw.Row, 10);
    const col = parseInt(raw.Column, 10);
    if (!(row >= 0 && row < 3 && col >= 0 && col < 5)) continue;
    const pageKey = raw._cardKey || '';
    const pageId = raw._cardId || (pageKey === '#0' || pageKey === '' ? '' : pageKey);
    const face = raw.Face || '';
    let iconRel = face ? (cat.field('CButton', face, 'Icon')
      || cat.field('CButton', face, 'AlertIcon')) : null;
    if (!iconRel && raw.AbilCmd) {
      const abil = String(raw.AbilCmd).split(',')[0];
      iconRel = cat.field('CButton', abil, 'Icon');
    }
    if (!iconRel && face) {
      const hotkeyAlias = cat.field('CButton', face, 'HotkeyAlias');
      if (hotkeyAlias) iconRel = cat.field('CButton', hotkeyAlias, 'Icon');
    }
    const name = tr(strings, `Button/Name/${face}`)
      || tr(strings, `Button/Tooltip/${face}`)
      || face;
    const tooltip = tr(strings, `Button/Tooltip/${face}`) || name;
    const cleanName = name.split('\n')[0];
    const cleanTip = tooltip.replace(/<[^>]*>/g, '');
    const card = {
      row, col, face,
      name: cleanName || face,
      tooltip: cleanTip,
      type: raw.Type || '',
      cmd: raw.AbilCmd || raw.Action || '',
      submenu: raw.SubmenuCardId || raw.Submenu || '',
      requirements: raw.Requirements || '',
      icon: iconFromPath(index, iconRel),
    };
    // Morph cards (SiegeMode / AssaultMode / ...) carry the dedicated morph
    // model so the viewer can play the transformation animation.
    const cmdId = String(card.cmd).split(',')[0];
    const abilRecs = abilityIndex.get(cmdId) || [];
    const morphRec = abilRecs.find((r) => r.tag === 'CAbilMorph');
    if (morphRec) {
      const targetUnit = Object.keys(morphRec.entry.info || {})[0] || '';
      const fam = `${unitId} ${targetUnit}`.toLowerCase();
      // 变形模型一般按目标单位命名（<TargetUnit>Morph，例如 HellionTankMorph、
      // HHHellionTankMorph、SiegeTankSiegedMorph）；维京的 CModel 去掉了模式后缀
      // （VikingFighter → VikingMorph、HHVikingAssault → HHVikingMorph）。
      // 先按数据里的名字推导，最后才回退到原版模型。
      const stripMode = (s) => s.replace(/(Fighter|Assault|Sieged|Mode)$/i, '');
      const morphCandidates = [
        targetUnit + 'Morph',
        stripMode(targetUnit) + 'Morph',
        stripMode(unitId) + 'Morph',
        unitId + 'Morph',
      ];
      if (fam.includes('viking')) morphCandidates.push('VikingMorph');
      else if (fam.includes('siegetank')) morphCandidates.push('SiegeTankSiegedMorph');
      else if (fam.includes('hellion') || fam.includes('hellbat')) morphCandidates.push('HellionTankMorph');
      let morphModelId = null;
      for (const id of morphCandidates) {
        if (id && id !== 'Morph' && cat.get('CModel', id)) {
          morphModelId = id;
          break;
        }
      }
      if (morphModelId) {
        const model = modelDetailForId(store, cat, index, morphModelId,
          '变形动画模型', '变形动画', cache);
        if (model) {
          const leaving = /^(Unsiege|TankMode|FighterMode|Unburrow|Land|Uproot)/i.test(cmdId)
            || /^(Unsiege|TankMode|FighterMode|Unburrow|Land|Uproot)/i.test(cleanName);
          card.morph = {
            model,
            anim: leaving ? 'Morph End_full' : 'Morph Start_full',
            targetUnit,
            targetName: tr(strings, `Unit/Name/${targetUnit}`) || targetUnit,
          };
        }
      }
    }
    if (!pages.has(pageId)) pages.set(pageId, new Map());
    pages.get(pageId).set(`${row},${col}`, card);
  }
  // Submenu labels come from the button that opens them.
  const labels = new Map();
  for (const slots of pages.values()) {
    for (const card of slots.values()) {
      if (card.type === 'Submenu' && card.submenu && !labels.has(card.submenu)) {
        labels.set(card.submenu, card.name);
      }
    }
  }
  const out = [];
  for (const [id, slots] of pages.entries()) {
    out.push({
      id,
      label: id === '' ? '主面板' : (labels.get(id) || id),
      buttons: [...slots.values()].sort((a, b) => a.row - b.row || a.col - b.col),
    });
  }
  out.sort((a, b) => (a.id === '' ? -1 : 0) - (b.id === '' ? -1 : 0));
  return out;
}

function buildTrainTimes(cat) {
  const times = new Map();
  for (const tag of ['CAbilTrain', 'CAbilBuild']) {
    for (const [, entry] of cat.entries(tag)) {
      for (const [unit, time] of Object.entries(entry.info || {})) {
        if (time === null || Number.isNaN(time)) continue;
        const old = times.get(unit);
        if (old === undefined || time < old) times.set(unit, time);
      }
    }
  }
  return times;
}

function m3SequenceDurations(store, m3Path) {
  const buf = store.readBufferUncached(m3Path);
  if (!buf) return {};
  try {
    const model = new M3Module.Model();
    model.load(buf);
    const joined = (ref) => {
      const target = ref && ref.index ? ref.index[ref.id] : null;
      if (!target || !target.entries) return '';
      return Array.from(target.entries).map((e) => String(e)).join('');
    };
    const out = {};
    for (const e of model.index) {
      if (e.tag !== 'SEQS') continue;
      for (const seq of e.entries) {
        const name = joined(seq.name);
        if (!name) continue;
        const iv = Array.from(seq.interval || [0, 0]);
        const ms = iv[1] - iv[0];
        if (ms > 0) out[name] = ms / 1000;
      }
    }
    return out;
  } catch (e) {
    return {};
  }
}

function collectM3Textures(store, index, m3Path) {
  const buf = store.readBufferUncached(m3Path);
  if (!buf) return [];
  const text = buf.toString('latin1');
  const refs = new Set();
  const re = /Assets[\\/]Textures[\\/][^\0\r\n"']+?\.dds/gi;
  let m;
  while ((m = re.exec(text))) {
    const rel = lower(m[0].replace(/\\/g, '/'));
    if (!refs.has(rel)) refs.add(rel);
  }
  // Fallback: the convention <model>_diffuse / _normal / _specular.
  const base = normPath(m3Path).split('/').pop().replace(/\.m3$/i, '').toLowerCase();
  for (const suffix of ['_diffuse', '_diff', '_normal', '_norm', '_specular', '_spec', '_emissive', '_emis']) {
    const rel = `assets/textures/${base}${suffix}.dds`;
    if (index.assets.has(rel)) refs.add(rel);
  }
  const out = [];
  for (const rel of refs) {
    const p = pickAsset(index, rel, null);
    if (!p) continue;
    out.push(p);
  }
  return out;
}

function collectBaseTextures(index, m3Path) {
  const base = normPath(m3Path).split('/').pop().replace(/\.m3$/i, '').toLowerCase();
  const out = {};
  const want = {
    albedo: ['_diffuse.dds', '_diff.dds'],
    normal: ['_normal.dds', '_norm.dds'],
    specular: ['_specular.dds', '_spec.dds'],
    emissive: ['_emissive.dds', '_emis.dds'],
  };
  for (const [kind, suffixes] of Object.entries(want)) {
    for (const s of suffixes) {
      const rel = `assets/textures/${base}${s}`;
      const p = pickAsset(index, rel);
      if (p) { out[kind] = p; break; }
    }
  }
  return out;
}

function buildUnit(store, cat, index, strings, trainTimes, unitId, profile, ctx) {
  const entry = cat.get('CUnit', unitId);
  if (!entry) return null;
  if (EXCLUDE_UNIT_RE.test(unitId)) return null;
  const ec = cat.field('CUnit', unitId, 'EditorCategories') || '';
  const isUnitType = ec.indexOf('ObjectType:Unit') >= 0;
  const isStructType = ec.indexOf('ObjectType:Structure') >= 0;
  if (!isUnitType && !isStructType) return null;
  if (ec.indexOf('ObjectFamily:Destructible') >= 0) return null;
  // Structures without a cost category are map bridges / scenery, not buildable buildings.
  if (!isUnitType && cat.field('CUnit', unitId, 'CostCategory') === undefined) return null;
  const life = Number(cat.field('CUnit', unitId, 'LifeMax') || cat.field('CUnit', unitId, 'LifeStart') || 0);
  if (!(life > 0)) return null;

  if (profile.own && profile.own.length) {
    const src = entry.source || '';
    if (!profile.own.some((m) => src === m || src.startsWith(m + '/'))) return null;
  }

  const model = resolveModel(cat, index, unitId);
  if (!model.m3) return null;
  model.textures = collectM3Textures(store, index, model.m3);
  model.baseTextures = collectBaseTextures(index, model.m3);
  const portrait = resolvePortrait(cat, index, unitId);
  if (portrait) {
    portrait.textures = collectM3Textures(store, index, portrait.m3);
    portrait.baseTextures = collectBaseTextures(index, portrait.m3);
    portrait.animDurations = m3SequenceDurations(store, portrait.m3);
  }

  const actorId = model.actor || unitId;
  const nameKey = cat.field('CUnit', unitId, 'Name') || `Unit/Name/${unitId}`;
  const name = tr(strings, nameKey) || unitId;
  const nameEn = strings.en.get(nameKey) || unitId;

  const attributes = [];
  for (const [k, v] of cat.fieldByPrefix('CUnit', unitId, 'Attributes')) {
    if (String(v) === '1') attributes.push(k.split(':')[1]);
  }
  const planes = [];
  for (const [k, v] of cat.fieldByPrefix('CUnit', unitId, 'PlaneArray')) {
    if (String(v) === '1') planes.push(k.split(':')[1]);
  }

  const race = normalizeRace(cat.field('CUnit', unitId, 'Race') || cat.field('CUnit', unitId, 'RaceDisplay'));
  const food = Number(cat.field('CUnit', unitId, 'Food') || 0);
  const minerals = Number(cat.field('CUnit', unitId, 'CostResource:Minerals') || 0);
  const vespene = Number(cat.field('CUnit', unitId, 'CostResource:Vespene') || 0);
  const supplyCost = food < 0 ? -food : 0;
  const supplyProvided = food > 0 ? food : 0;
  const armorNameKey = cat.field('CUnit', unitId, 'LifeArmorName');
  const icon = unitIcon(cat, index, unitId, actorId);

  const unit = {
    id: unitId,
    name,
    nameEn,
    race,
    raceLabel: RACE_LABEL[race],
    category: attributes.indexOf('Structure') >= 0 ? 'building' : 'unit',
    source: entry.source || null,
    commander: profile.id === 'coop' ? commanderListOf(unitId, entry.source)[0] : '',
    commanders: profile.id === 'coop' ? commanderListOf(unitId, entry.source) : [],
    icon: icon ? { casc: icon.casc, file: `icons/${icon.hash}.png` } : null,
    model: {
      m3: model.m3,
      anims: model.anims,
      actor: actorId,
      modelId: model.modelId,
      textures: model.textures,
      baseTextures: model.baseTextures,
      animDurations: m3SequenceDurations(store, model.m3),
      portrait: portrait || null,
    },
    stats: {
      life,
      shields: Number(cat.field('CUnit', unitId, 'ShieldsMax') || 0),
      energy: Number(cat.field('CUnit', unitId, 'EnergyMax') || 0),
      lifeArmor: Number(cat.field('CUnit', unitId, 'LifeArmor') || 0),
      shieldArmor: Number(cat.field('CUnit', unitId, 'ShieldsArmor') || 0),
      energyArmor: Number(cat.field('CUnit', unitId, 'EnergyArmor') || 0),
      armorName: tr(strings, armorNameKey),
      speed: Number(cat.field('CUnit', unitId, 'Speed') || 0),
      sight: Number(cat.field('CUnit', unitId, 'Sight') || 0),
      radius: Number(cat.field('CUnit', unitId, 'Radius') || cat.field('CUnit', unitId, 'SeparationRadius') || cat.field('CUnit', unitId, 'InnerRadius') || 0),
      supplyCost,
      supplyProvided,
      minerals,
      vespene,
      buildTime: cat.field('CUnit', unitId, 'BuildTime') !== undefined
        ? Number(cat.field('CUnit', unitId, 'BuildTime'))
        : (trainTimes.get(unitId) ?? null),
      attributes,
      planes,
    },
    weapons: resolveWeapons(store, cat, index, strings, ctx.effectIndex, unitId, ctx.modelCache),
    abilities: resolveAbilities(store, cat, index, strings, ctx.effectIndex, ctx.abilityIndex, unitId, ctx.modelCache),
    cards: resolveCards(store, cat, index, strings, unitId, ctx.abilityIndex, ctx.effectIndex, ctx.modelCache),
    deaths: resolveDeaths(store, cat, index, strings, actorId, model.m3, ctx.modelCache),
    sounds: unitSounds(cat, index, unitId, actorId),
  };
  return unit;
}

async function buildCatalog(storePath, options = {}) {
  const store = new Store(storePath);
  const index = buildAssetIndex(store);
  const result = {
    schema: CATALOG_SCHEMA,
    build: store.info.buildNumber,
    product: store.info.codeName,
    generatedAt: new Date().toISOString(),
    storage: storePath,
    profiles: {},
    icons: [],
  };
  const iconMap = new Map();

  for (const profile of PROFILES) {
    if (options.progress) options.progress(`读取 ${profile.label}…`);
    const cat = new MergedCatalog();
    for (const mod of profile.mods) {
      for (const kind of CATALOG_KINDS) {
        const p = `${mod}/base.sc2data/gamedata/${kind}.xml`;
        const text = store.readText(p);
        if (text) cat.load(text, mod);
      }
    }
    const strings = loadStrings(store, profile.mods);
    const trainTimes = buildTrainTimes(cat);
    const ctx = {
      effectIndex: buildEffectIndex(cat),
      abilityIndex: buildAbilityIndex(cat),
      modelCache: new Map(),
    };
    const units = [];
    for (const unitId of cat.entries('CUnit').keys()) {
      const u = buildUnit(store, cat, index, strings, trainTimes, unitId, profile, ctx);
      if (!u) continue;
      u.icon && iconMap.set(u.icon.casc, u.icon.file);
      for (const w of u.weapons) if (w.icon && w.icon.casc) iconMap.set(w.icon.casc, w.icon.file);
      for (const a of u.abilities) if (a.icon && a.icon.casc) iconMap.set(a.icon.casc, a.icon.file);
      for (const pg of u.cards) for (const c of pg.buttons) if (c.icon && c.icon.casc) iconMap.set(c.icon.casc, c.icon.file);
      units.push(u);
    }
    const raceRank = { terran: 0, zerg: 1, protoss: 2, neutral: 3 };
    const catRank = { unit: 0, building: 1 };
    units.sort((a, b) => (raceRank[a.race] ?? 9) - (raceRank[b.race] ?? 9)
      || (catRank[a.category] ?? 9) - (catRank[b.category] ?? 9)
      || a.name.localeCompare(b.name, 'zh'));
    result.profiles[profile.id] = {
      id: profile.id,
      label: profile.label,
      units,
    };
    if (options.progress) options.progress(`${profile.label}: ${units.length} 个单位`);
  }

  result.icons = [...iconMap.entries()].map(([casc, file]) => ({
    casc, file: file.replace(/^icons\//, ''),
  }));
  store.close();
  return result;
}

module.exports = {
  MOD, PROFILES, SOUND_EVENTS, Store, buildCatalog, buildAssetIndex,
  pickAsset, pickLocalized, pickSoundPath, lower, normPath, sha1,
  PROFILES_BY_ID: Object.fromEntries(PROFILES.map((p) => [p.id, p])),
};