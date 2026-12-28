'use strict';

const { SaxesParser } = require('saxes');

const ENTRY_TAGS = new Set([
  'CUnit', 'CActorUnit', 'CActorModel', 'CActorBearings', 'CActorAction', 'CActorSound', 'CModel',
  'CButton', 'CSound', 'CWeapon', 'CWeaponLegacy', 'CEffectDamage',
  'CEffectSet', 'CEffectLaunchMissile', 'CEffectCreatePersistent',
  'CAbilTrain', 'CAbilBuild', 'CAbilWarpTrain', 'CAbilMorph', 'CAbil',
  'CUpgrade', 'CHero', 'CTexture',
]);

// Repeated tags we keep as lists. For `Link`-based arrays (abilities,
// weapons, behaviours) the id lives in the Link attribute.
const ASSET_MODEL_TAGS = new Set(['LaunchAssets', 'ContainerAssets', 'ImpactAssets', 'AttackAssets']);
const LIST_TAGS = new Set([
  'RequiredAnims', 'AbilArray', 'WeaponArray', 'BehaviorArray', 'AssetArray',
]);

const TOKEN_ATTR_RE = /id\s*=\s*"([^"]*)"\s+value\s*=\s*"([^"]*)"/;

function copyAttrs(attributes) {
  const out = {};
  for (const key of Object.keys(attributes)) out[key] = String(attributes[key]);
  return out;
}

function mergeCards(oldCards, newCards) {
  if (!newCards || !newCards.length) return oldCards || [];
  if (!oldCards || !oldCards.length) return newCards;
  const groups = new Map();
  for (const c of oldCards) {
    const key = c._cardKey || '';
    if (!groups.has(key)) groups.set(key, new Map());
    groups.get(key).set(`${c.Row},${c.Column}`, c);
  }
  for (const c of newCards) {
    const key = c._cardKey || '';
    if (!groups.has(key)) groups.set(key, new Map());
    groups.get(key).set(`${c.Row},${c.Column}`, c);
  }
  const out = [];
  for (const slots of groups.values()) out.push(...slots.values());
  return out;
}

function newEntry(tag, attrs) {
  const base = {};
  for (const [k, v] of Object.entries(attrs)) if (k !== 'parent') base[k] = v;
  return {
    tag,
    id: attrs.id,
    parent: attrs.parent || null,
    attrs: base,
    fields: {},
    lists: {},
    tokens: {},
    info: {},
    cards: [],
    deaths: [],
  };
}

// DeathArray is keyed by `index` (Normal / Blast / Fire …), DeathCustoms by `Name`.
function deathKey(d) {
  const a = d.attrs || {};
  return d.kind === 'DeathCustoms' ? 'C:' + (a.Name || '') : 'A:' + (a.index || '');
}

function mergeDeaths(oldList, newList) {
  const out = (oldList || []).slice();
  const pos = new Map();
  out.forEach((d, i) => pos.set(deathKey(d), i));
  for (const d of newList || []) {
    const k = deathKey(d);
    if (pos.has(k)) out[pos.get(k)] = d;
    else { pos.set(k, out.length); out.push(d); }
  }
  return out;
}

/**
 * Parse one SC2 catalog XML file.
 * Returns Map<entryTag, Map<id, entry>>
 * Processing instructions (`<?token ...?>`) are preserved as token pairs.
 * Nested `<InfoArray Time=...><Unit value=.../></InfoArray>` entries are
 * captured into `entry.info[unitId] = time`, which is how train/build times
 * are expressed in AbilData.
 */
function parseCatalog(xml, source) {
  const byType = new Map();
  const stack = [];
  let current = null;
  let info = null;
  let cardMode = false;
  let cardId = '';
  let cardKey = '';
  let cardAuto = 0;
  let curDeath = null;

  const parser = new SaxesParser({ xmlDecl: false });
  parser.on('opentag', (node) => {
    const depth = stack.length; // 1 for root Catalog, 2 for entries
    stack.push(node.name);
    const attrs = copyAttrs(node.attributes);

    const isEntry = ENTRY_TAGS.has(node.name)
      || node.name.startsWith('CEffect') || node.name.startsWith('CAbil');
    if (depth === 1 && isEntry && attrs.id) {
      current = newEntry(node.name, attrs);
      current.source = source;
      cardAuto = 0;
      return;
    }

    if (!current) return;

    if (depth === 2) {
      // 死亡表现：<DeathArray index="Fire" ModelLink="MarineDeathFire"/> 的属性形式，
      // 以及 <DeathArray index="Normal"><AnimProps value="Death"/><ModelLink value="…"/></DeathArray>
      // 的子元素形式都收进 entry.deaths。
      if (node.name === 'DeathArray' || node.name === 'DeathCustoms') {
        curDeath = { kind: node.name, attrs, fields: {} };
        current.deaths.push(curDeath);
        return;
      }
      if (node.name === 'InfoArray') {
        info = attrs;
        return;
      }
      if (node.name === 'CardLayouts') {
        cardMode = true;
        cardId = attrs.CardId || '';
        if (cardId) cardKey = 'C:' + cardId;
        else if (attrs.index !== undefined) cardKey = '#' + attrs.index;
        else cardKey = '#' + (cardAuto++);
        return;
      }
      if (ASSET_MODEL_TAGS.has(node.name) && attrs.Model !== undefined) {
        current.fields[node.name + '.Model'] = String(attrs.Model);
      }
      if (attrs.value !== undefined || LIST_TAGS.has(node.name)) {
        const key = attrs.index !== undefined
          ? `${node.name}:${attrs.index}`
          : node.name;
        if (LIST_TAGS.has(node.name)) {
          const item = attrs.File !== undefined ? attrs.File
            : attrs.Link !== undefined ? attrs.Link
              : attrs.value;
          if (item !== undefined) {
            (current.lists[node.name] ||= []).push(String(item));
          }
        } else if (attrs.value !== undefined) {
          current.fields[key] = String(attrs.value);
        }
      }
      return;
    }

    if (depth === 3 && curDeath) {
      let v;
      if (attrs.value !== undefined) v = attrs.value;
      else if (attrs.Link !== undefined) v = attrs.Link;
      else if (attrs.Model !== undefined) v = attrs.Model;
      if (v !== undefined) curDeath.fields[node.name] = String(v);
      return;
    }
    if (depth === 3 && info && node.name === 'Unit' && attrs.value !== undefined) {
      info._unit = String(attrs.value);
    }
    if (depth === 3 && cardMode && node.name === 'LayoutButtons') {
      current.cards.push({ ...attrs, _cardId: cardId, _cardKey: cardKey });
    }
  });

  parser.on('closetag', () => {
    const name = stack.pop();
    if (curDeath && stack.length === 2) curDeath = null;
    if (name === 'CardLayouts') { cardMode = false; cardId = ''; }
    if (name === 'InfoArray') {
      if (current && info) {
        const unit = info.Unit !== undefined ? info.Unit : info._unit;
        if (unit !== undefined) {
          current.info[String(unit)] = info.Time !== undefined ? Number(info.Time) : null;
        }
      }
      info = null;
    }
    if (stack.length === 1 && current) {
      const store = byType.get(current.tag) || new Map();
      byType.set(current.tag, store);
      const old = store.get(current.id);
      if (old) {
        // Later catalog definitions override fields but inherit anything the
        // new entry leaves out (this is how SC2's mod stack works).
        for (const [k, v] of Object.entries(current.fields)) old.fields[k] = v;
        for (const [k, v] of Object.entries(current.lists)) old.lists[k] = v; // replace per tag
        for (const [k, v] of Object.entries(current.info)) old.info[k] = v;
        if (current.cards.length) old.cards = mergeCards(old.cards, current.cards);
        if (current.deaths.length) old.deaths = mergeDeaths(old.deaths, current.deaths);
        for (const [k, v] of Object.entries(current.attrs)) old.attrs[k] = v;
        for (const [k, v] of Object.entries(current.tokens)) old.tokens[k] = v;
        if (current.parent) old.parent = current.parent;
        old.source = source;
      } else {
        store.set(current.id, current);
      }
      current = null;
      cardMode = false;
      curDeath = null;
    }
  });

  parser.on('processinginstruction', (node) => {
    if (!current) return;
    const m = TOKEN_ATTR_RE.exec(node.body || '');
    if (m) current.tokens[m[1]] = m[2];
  });

  parser.write(xml).close();
  return byType;
}

module.exports = { parseCatalog, mergeCards, mergeDeaths, ENTRY_TAGS, LIST_TAGS };