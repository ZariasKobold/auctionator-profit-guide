// Wowhead Forever extractor for Auctionator Profit Guide.
// Produces tools/wowhead/vendors.json (what vendors sell, for how much) and
// tools/wowhead/recipes.json (profession recipes: materials and results).
//
// How to run, in a normal browser:
//   1. Open https://www.wowhead.com/forever and paste this whole file into the developer console.
//   2. Recipes:  await apgRecipes()       then  copy(apgRecipesResult())   -> save as recipes.json
//   3. Vendors:  open a Wowhead Forever item list you want checked (for example Trade Goods,
//                or any filtered item search), paste this file again, then
//                await apgVendors()       then  copy(apgVendorsResult())   -> save as vendors.json
//      Run apgVendors() on as many item lists as you like; results add up.
//   4. Run  python tools/build_data.py
//
// Be polite: one page at a time with a pause between, and it stops at once if Wowhead shows
// its human-verification page. Never automate past that. Progress is saved in the browser,
// so after a verification check, reload, paste this file again, and rerun to continue.
//
// Wowhead's page data format isn't documented. The fields read here are checked loosely,
// and anything unexpected is kept raw in the output so the build script can report it.

const APG_PAUSE_MS = 4000;
const APG_STORE = 'apgMarketProgress';

// Profession skill IDs (classic): recipes are listed on each skill's page.
const APG_SKILLS = {
  171: 'Alchemy', 164: 'Blacksmithing', 333: 'Enchanting', 202: 'Engineering',
  165: 'Leatherworking', 197: 'Tailoring', 185: 'Cooking', 129: 'First Aid', 186: 'Mining',
};

function apgLoad() {
  try { return JSON.parse(localStorage.getItem(APG_STORE)) || { recipes: {}, vendors: {}, items: {} }; }
  catch (e) { return { recipes: {}, vendors: {}, items: {} }; }
}
function apgSave(p) { localStorage.setItem(APG_STORE, JSON.stringify(p)); }
function apgReset() { localStorage.removeItem(APG_STORE); console.log('Profit Guide: progress cleared.'); }
const apgSleep = ms => new Promise(r => setTimeout(r, ms));

// Every `new Listview({ id: '...', ... data: [...] })` block on a page: { id: data }.
function apgListviews(html) {
  const out = {};
  const re = /new Listview\(\{/g;
  let m;
  while ((m = re.exec(html))) {
    const idMatch = /id:\s*'([^']+)'/.exec(html.slice(m.index, m.index + 400));
    if (!idMatch) continue;
    const data = apgDataArray(html, m.index);
    if (data) out[idMatch[1]] = data;
  }
  return out;
}

function apgDataArray(html, from) {
  const re = /data:\s*\[/g;
  re.lastIndex = from;
  const m = re.exec(html);
  const next = html.indexOf('new Listview(', from + 10);
  if (!m || (next > 0 && m.index > next)) return null;
  const start = m.index + m[0].length - 1;
  let depth = 0, inStr = false, quote = '', esc = false;
  for (let j = start; j < html.length; j++) {
    const c = html[j];
    if (inStr) {
      if (esc) esc = false; else if (c === '\\') esc = true; else if (c === quote) inStr = false;
      continue;
    }
    if (c === '"' || c === "'") { inStr = true; quote = c; }
    else if (c === '[') depth++;
    else if (c === ']' && --depth === 0) {
      const text = html.slice(start, j + 1);
      try { return JSON.parse(text); } catch (e) { return Function('"use strict"; return (' + text + ');')(); }
    }
  }
  return null;
}

async function apgFetch(path) {
  const res = await fetch(path);
  const html = await res.text();
  if (res.status !== 200 || /<title>Human Verification/.test(html)) return null;
  return html;
}

// ---------------------------------------------------------------------------
// Recipes
// ---------------------------------------------------------------------------

async function apgRecipes() {
  const p = apgLoad();
  for (const [skill, name] of Object.entries(APG_SKILLS)) {
    if (p.recipes[skill]) continue;
    const html = await apgFetch('/forever/skill=' + skill);
    if (html === null) {
      console.warn('Profit Guide: Wowhead asked for human verification. Reload, complete the check, paste this file again, and rerun  await apgRecipes(). Progress is saved.');
      return;
    }
    const recipes = [];
    for (const data of Object.values(apgListviews(html))) {
      for (const x of data) {
        if (!x || !Array.isArray(x.reagents)) continue;
        recipes.push({ id: x.id, name: x.name, reagents: x.reagents, creates: x.creates, learnedat: x.learnedat });
      }
    }
    p.recipes[skill] = { profession: name, recipes };
    apgSave(p);
    console.log(`Profit Guide: ${name}: ${recipes.length} recipes`);
    await apgSleep(APG_PAUSE_MS);
  }
  console.log('Profit Guide: recipes done. Now run  copy(apgRecipesResult())  and save it as tools/wowhead/recipes.json');
}

function apgRecipesResult() {
  return JSON.stringify({
    source: 'https://www.wowhead.com/forever (skill pages: recipe listviews)',
    fetched: new Date().toISOString().slice(0, 10),
    format: 'skillID -> { profession, recipes: [{ id, name, reagents: [[itemID, count]], creates: [itemID, min, max] }] }',
    skills: apgLoad().recipes,
  }, null, 1);
}

// ---------------------------------------------------------------------------
// Vendors: for each item on the current item list page, who sells it and for how much
// ---------------------------------------------------------------------------

async function apgVendors() {
  const p = apgLoad();
  const lists = apgListviews(document.documentElement.innerHTML);
  const ids = [];
  for (const data of Object.values(lists)) {
    for (const x of data) if (x && typeof x.id === 'number' && x.name) ids.push(x.id);
  }
  if (!ids.length) {
    console.warn('Profit Guide: no item list found on this page. Open a Wowhead Forever item list first.');
    return;
  }
  const todo = ids.filter(id => !(id in p.items));
  console.log(`Profit Guide: ${ids.length} items here, ${todo.length} to check (about ${Math.ceil(todo.length * APG_PAUSE_MS / 60000)} min).`);
  for (const id of todo) {
    const html = await apgFetch('/forever/item=' + id);
    if (html === null) {
      console.warn('Profit Guide: Wowhead asked for human verification. Reload, complete the check, paste this file again, and rerun  await apgVendors(). Progress is saved.');
      return;
    }
    const lv = apgListviews(html);
    const soldBy = lv['sold-by'] || [];
    p.items[id] = soldBy.length;
    if (soldBy.length) {
      p.vendors[id] = soldBy.map(v => ({ npc: v.id, name: v.name, cost: v.cost, stack: v.stack, stock: v.stock, location: v.location }));
    }
    apgSave(p);
    await apgSleep(APG_PAUSE_MS);
  }
  console.log(`Profit Guide: done. ${Object.keys(p.vendors).length} items have vendors so far. Run  copy(apgVendorsResult())  and save it as tools/wowhead/vendors.json`);
}

function apgVendorsResult() {
  return JSON.stringify({
    source: "https://www.wowhead.com/forever (item pages: 'sold-by' listview)",
    fetched: new Date().toISOString().slice(0, 10),
    format: 'itemID -> [{ npc, name, cost, stack, stock, location }]',
    items: apgLoad().vendors,
  }, null, 1);
}
