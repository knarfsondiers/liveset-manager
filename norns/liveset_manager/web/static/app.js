"use strict";
// Liveset Manager web editor. No framework, no build step: served as-is by norns.
// Device-specific behaviour (pattern format, track count, parameters) comes from
// devices.json profiles — nothing here knows about a particular brand.

const NOTE_MAX = 75;
// mix groups: each Liveset has its own (mix_groups), up to 8; without them, these four.
// Tracks name their group by id; a controller cuts a group by its place in the list.
const DEFAULT_GROUPS = [{ id: "kick" }, { id: "bass" }, { id: "drums" }, { id: "instrument" }];
const MAX_GROUPS = 8;
const GROUP_COLORS = ["kick", "bass", "drums", "instrument", "green", "violet", "pink", "teal"];
const groupsOf = (P) => (P && P.mix_groups && P.mix_groups.length ? P.mix_groups : DEFAULT_GROUPS);
const groupName = (g) => g.name || t("mix." + g.id);
const groupColor = (g) => g.color || (GROUP_COLORS.includes(g.id) ? g.id : "instrument");
function mixClass(id, P = S.project) {
  const g = groupsOf(P).find((x) => x.id === id);
  return "mix-" + (g ? groupColor(g) : "none");
}
const NATURES = ["auto", "rhythmic", "tonal", "texture"];
// what a track plays: transitions only bring in the parts that were already playing
const ROLES = ["kick", "snare", "hat", "cymbal", "perc", "bass", "lead", "chords", "pad", "arp", "vocal", "fx", "other"];
// guessed from the track name, then from the mix group (same rules in lib/player.lua)
const ROLE_WORDS = [
  ["kick", /kick|\bbd\b|bass ?drum/], ["snare", /snare|clap|\bsd\b|\brim/], ["hat", /hat|\bhh\b/],
  ["cymbal", /ride|crash|cymbal|\bcym/], ["perc", /perc|\btom|conga|bongo|shaker|tamb|cowbell|clave/],
  ["bass", /bass|\bsub\b/], ["arp", /arp/], ["chords", /chord|stab|keys|piano|organ|\bep\b/],
  ["pad", /pad|string|drone/], ["lead", /lead|melod|pluck|synth/], ["vocal", /vox|vocal|voice/],
  ["fx", /\bfx|noise|riser|sweep|atmo|texture|sample/],
];
function guessRole(tr) {
  const n = (tr.name || "").toLowerCase();
  for (const [role, re] of ROLE_WORDS) if (re.test(n)) return role;
  return { kick: "kick", bass: "bass", drums: "perc" }[tr.mix] || "other";
}
function roleOf(tr) { return tr.role || guessRole(tr); }
const CAMELOT = [];
for (let n = 1; n <= 12; n++) for (const l of ["A", "B"]) CAMELOT.push(n + l);
// Camelot code -> key name (English notation)
const KEY_NAME = {
  "1A": "Abm", "2A": "Ebm", "3A": "Bbm", "4A": "Fm", "5A": "Cm", "6A": "Gm",
  "7A": "Dm", "8A": "Am", "9A": "Em", "10A": "Bm", "11A": "F#m", "12A": "Dbm",
  "1B": "B", "2B": "F#", "3B": "Db", "4B": "Ab", "5B": "Eb", "6B": "Bb",
  "7B": "F", "8B": "C", "9B": "G", "10B": "D", "11B": "A", "12B": "E",
};
const keyLabel = (k) => k ? k + " — " + KEY_NAME[k] : "";

const S = {
  lang: "en",
  devices: {},          // device library: id -> profile (devices.json)
  deviceOrder: [],      // library order
  categories: {},       // category -> { devices: [{ id, clock }] } (categories.json)
  project: null,        // loaded project
  key: null,            // {c, p}
  dirty: false,
  timer: null,
  conflict: false,
  live: false,          // the desktop app answers: Live page and its links
};

// ---------- i18n ----------
function t(key, vars) {
  const dict = window.I18N[S.lang] || window.I18N.en;
  // the desktop app has its own wording where norns would be wrong (key + ".desktop")
  const desk = S.live ? dict[key + ".desktop"] ?? window.I18N.en[key + ".desktop"] : undefined;
  let s = desk ?? dict[key] ?? window.I18N.en[key] ?? key;
  if (vars) for (const k in vars) s = s.replaceAll("{" + k + "}", vars[k]);
  return s;
}

// ---------- DOM helper ----------
function h(tag, attrs, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k === "class") e.className = v;
    else if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
    else if (k === "style") e.style.cssText = v;
    else if (v === true) e.setAttribute(k, "");
    else e.setAttribute(k, v);
  }
  for (const kid of kids.flat()) {
    if (kid == null || kid === false) continue;
    e.append(kid instanceof Node ? kid : document.createTextNode(String(kid)));
  }
  return e;
}
// replaceChildren, skipping empty children as h() does
function fill(el, ...kids) { el.replaceChildren(...kids.flat(Infinity).filter((k) => k != null && k !== false)); }
const uid = () => Math.random().toString(36).slice(2, 10);

// ---------- API ----------
async function api(method, path, body) {
  let res;
  try {
    res = await fetch("/api/" + path, {
      method,
      headers: body ? { "Content-Type": "application/json" } : {},
      body: body ? JSON.stringify(body) : undefined,
    });
  } catch (e) {
    throw { code: "network" };
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw { code: data.error || String(res.status), status: res.status };
  return data;
}
function errText(e) {
  const k = "error." + (e && e.code);
  return window.I18N.en[k] ? t(k) : t("error.generic", { code: e && e.code });
}
const q = (c, p) => "c=" + encodeURIComponent(c) + "&p=" + encodeURIComponent(p);

// ---------- saving ----------
function setSave(state) {
  const el = document.getElementById("save");
  el.className = "save " + (state || "");
  el.textContent = state ? t("save." + state) : "";
}
function touch() {
  S.dirty = true;
  setSave("saving");
  clearTimeout(S.timer);
  S.timer = setTimeout(flush, 500);
}
// Saves are strictly sequential: a PUT sent while another is in flight would carry
// a stale rev and be rejected as a conflict by the server.
async function flush() {
  if (!S.project || S.conflict) return;
  clearTimeout(S.timer);
  if (S.inflight) { S.again = true; return S.inflight; }
  S.again = false;
  const project = S.project, key = S.key;
  const snapshot = JSON.parse(JSON.stringify(project));
  S.inflight = (async () => {
    try {
      const r = await api("PUT", "project?" + q(key.c, key.p), snapshot);
      project.rev = r.rev;
      if (!S.again) { S.dirty = false; setSave("saved"); }
    } catch (e) {
      if (e.code === "conflict") { S.conflict = true; render(); }
      setSave("failed");
    } finally {
      S.inflight = null;
    }
    if (S.again && S.project === project) await flush();
  })();
  return S.inflight;
}
window.addEventListener("beforeunload", (ev) => { if (S.dirty) { flush(); ev.preventDefault(); } });
// pick up edits made on another device when coming back to this tab
document.addEventListener("visibilitychange", async () => {
  if (document.visibilityState !== "visible" || !S.key || S.dirty) return;
  try {
    const p = await api("GET", "project?" + q(S.key.c, S.key.p));
    if (p.rev !== S.project.rev) { S.project = p; render(); }
  } catch (e) { /* offline: keep what we have */ }
});

// ---------- device helpers ----------
function dev(id) { return S.devices[id] || { name: id, tracks: 16, params: {} }; }
function patternFormat(d) {
  const f = (d.pattern && d.pattern.format) || { type: "number", first: 1, count: 128 };
  if (f.type === "banks") {
    const pad = String(f.per_bank).length;
    const first = f.banks[0] + "1".padStart(pad, "0");
    const last = f.banks[f.banks.length - 1] + String(f.per_bank).padStart(pad, "0");
    return { label: first + "–" + last, valid: (s) => {
      const m = /^([A-Z])(\d+)$/.exec(s); if (!m) return false;
      const n = +m[2]; return f.banks.includes(m[1]) && n >= 1 && n <= f.per_bank && m[2].length === pad;
    } };
  }
  return { label: f.first + "–" + (f.first + f.count - 1), valid: (s) => /^\d+$/.test(s) && +s >= f.first && +s < f.first + f.count };
}
// devices a category plays with, in its order; without an entry, the whole library
function categoryDevices(category) {
  const c = S.categories[category];
  if (!c) return S.deviceOrder.map((id) => ({ id, clock: dev(id).clock || "none" }));
  return c.devices.filter((u) => S.devices[u.id]);
}
// devices shown for a song: its category's, plus any a track still sits on
function songOrder(song) {
  const ids = categoryDevices(S.project.category).map((u) => u.id);
  for (const tr of song.tracks) if (!ids.includes(tr.device)) ids.push(tr.device);
  return ids;
}
function hasPatterns(d) { return !!(d.pattern && d.pattern.mode && d.pattern.mode !== "none"); }
function addr(track) { return track.device + " " + track.track; }
function camelotHue(k) { const n = parseInt(k, 10); return isNaN(n) ? 0 : ((n - 1) * 30 + 12) % 360; }
function camelotTag(k) { return k ? h("span", { class: "camelot", style: "--h:" + camelotHue(k), title: KEY_NAME[k] }, k + " " + (KEY_NAME[k] || "")) : null; }

// ---------- drag to reorder ----------
// A grip on each row: drag it (mouse or finger) to drop the row exactly where it
// goes; arrow keys move it one place. A line shows where it will land.
function arrayMove(list, from, to) { const [x] = list.splice(from, 1); list.splice(to, 0, x); }
function grip(label, getRows, index, onMove) {
  const g = h("button", { type: "button", class: "grip", "aria-label": label, title: label }, "⠿");
  g.addEventListener("keydown", (e) => {
    const d = e.key === "ArrowUp" ? -1 : e.key === "ArrowDown" ? 1 : 0;
    const to = index + d;
    if (!d || to < 0 || to >= getRows().length) return;
    e.preventDefault(); onMove(index, to);
    requestAnimationFrame(() => { const b = getRows()[to]?.querySelector(".grip"); if (b) b.focus(); });
  });
  g.addEventListener("pointerdown", (e) => {
    if (e.button !== 0) return;
    e.preventDefault();
    g.setPointerCapture(e.pointerId);
    const rows = getRows(), row = rows[index];
    const tops = rows.map((r) => { const b = r.getBoundingClientRect(); return { top: b.top + scrollY, mid: b.top + scrollY + b.height / 2, bottom: b.bottom + scrollY }; });
    const box = row.parentElement.getBoundingClientRect();
    const y0 = e.clientY + scrollY;
    const mark = h("div", { class: "drop-mark", style: `left:${box.left + scrollX}px;width:${box.width}px` });
    document.body.append(mark);
    row.classList.add("dragging");
    let to = index;
    const move = (ev) => {
      if (ev.clientY < 70) scrollBy(0, -14); else if (ev.clientY > innerHeight - 70) scrollBy(0, 14);
      const y = ev.clientY + scrollY;
      row.style.transform = `translateY(${y - y0}px)`;
      let ins = tops.findIndex((r) => y < r.mid);
      if (ins < 0) ins = tops.length;
      to = ins > index ? ins - 1 : ins;
      mark.style.top = (ins < tops.length ? tops[ins].top - 6 : tops[tops.length - 1].bottom + 4) + "px";
      mark.hidden = to === index;
    };
    const end = () => {
      g.removeEventListener("pointermove", move);
      mark.remove(); row.classList.remove("dragging"); row.style.transform = "";
      if (to !== index) onMove(index, to);
    };
    g.addEventListener("pointermove", move);
    g.addEventListener("pointerup", end, { once: true });
    g.addEventListener("pointercancel", () => { to = index; end(); }, { once: true });
  });
  return g;
}

// ---------- dialog ----------
const dlg = () => document.getElementById("dialog");
function openDialog(build) {
  const d = dlg();
  d.replaceChildren(build(() => d.close()));
  if (!d.open) d.showModal();
}
dlg().addEventListener("close", () => render());

// confirmation in the editor's own dialog (the browser's confirm() looks foreign and
// is blocked in some views); onCancel: where to go back (default: just close)
function confirmDialog({ title, text, ok, onOk, onCancel }) {
  openDialog((close) => h("form", { class: "dlg confirm", method: "dialog", onsubmit: (e) => { e.preventDefault(); onOk(); close(); } },
    h("h2", {}, title),
    h("p", {}, text),
    h("div", { class: "dlg-actions" },
      h("button", { class: "btn", type: "button", onclick: () => (onCancel ? onCancel() : close()) }, t("btn.cancel")),
      h("button", { class: "btn danger-fill", type: "submit", autofocus: true }, ok))));
}

function noteField(label, value, onInput) {
  const count = h("div", { class: "count" });
  const warn = h("p", { class: "warn", hidden: true });
  const ta = h("textarea", { rows: 3, oninput: (e) => { onInput(e.target.value); upd(); } });
  ta.value = value || "";
  function upd() {
    const n = ta.value.length;
    count.textContent = t("note.count", { n, max: NOTE_MAX });
    count.classList.toggle("over", n > NOTE_MAX);
    warn.hidden = n <= NOTE_MAX;
    warn.textContent = t("note.long", { max: NOTE_MAX });
  }
  upd();
  return h("label", { class: "field" }, h("span", {}, label), ta, count, warn);
}

// ---------- routing ----------
function route() {
  const parts = location.hash.replace(/^#\/?/, "").split("/").map(decodeURIComponent);
  if (parts[0] === "settings") return { view: "settings" };
  if (parts[0] === "machines") return { view: "machines" };
  if (parts[0] === "guide") return { view: "guide" };
  if (parts[0] === "live") return { view: "live" };
  if (parts[0] === "midi" || parts[0] === "controllers") return { view: "controllers" };
  if (parts[0] === "c" && parts.length >= 2) return { view: "category", c: parts[1].replace(/\?new$/, ""), fresh: parts[1].endsWith("?new") };
  if (parts[0] === "p" && parts.length >= 3) {
    const view = parts[3] === "m" ? "macros" : parts[3] === "s" ? (parts[5] === "m" ? "secmacros" : "song") : "project";
    return { view, c: parts[1], p: parts[2], song: parts[4], section: parts[6] };
  }
  return { view: "projects" };
}
const link = { category: (c) => "#/c/" + encodeURIComponent(c),
               project: (c, p) => "#/p/" + encodeURIComponent(c) + "/" + encodeURIComponent(p),
               song: (c, p, id) => link.project(c, p) + "/s/" + id,
               macros: (c, p) => link.project(c, p) + "/m",
               songMacros: (c, p, song) => link.song(c, p, song) + "/m",
               secMacros: (c, p, song, sec) => link.song(c, p, song) + "/m/" + sec };

// the menu entry of a view: Machines and Controllers live under Settings
const MENU = { live: "live", guide: "guide", settings: "settings", machines: "settings", controllers: "midi" };
async function load() {
  const r = route();
  const menu = MENU[r.view] || "projects";
  document.querySelectorAll(".tools [data-nav]").forEach((a) => {
    if (a.dataset.nav === menu) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
  });
  if (r.view !== "live") liveStop();
  if (r.view !== "controllers") learnStop();
  if (r.view === "live") {
    if (S.dirty) await flush();
    S.project = null; S.key = null; S.conflict = false;
    return viewLive();
  }
  if (["settings", "machines", "guide", "category", "controllers"].includes(r.view)) {
    if (S.dirty) await flush();
    S.project = null; S.key = null; S.conflict = false;
    if (r.view === "machines") return viewMachines();
    if (r.view === "guide") return viewGuide();
    if (r.view === "controllers") return viewControllers();
    if (r.view === "category") return viewCategory(r.c);
    return viewSettings();
  }
  if (r.view === "projects") {
    if (S.dirty) await flush();
    S.project = null; S.key = null; S.conflict = false;
    return viewProjects();
  }
  if (!S.project || S.key.c !== r.c || S.key.p !== r.p) {
    if (S.dirty) await flush();
    try {
      S.project = await api("GET", "project?" + q(r.c, r.p));
      S.key = { c: r.c, p: r.p };
      S.conflict = false;
    } catch (e) {
      return showError(e);
    }
  }
  render();
}
window.addEventListener("hashchange", load);

function render() {
  const r = route();
  if (r.view === "projects") return;
  if (r.view === "project") return viewProject();
  if (r.view === "song") return viewSong(r.song);
  if (r.view === "macros") return viewMacros();
  if (r.view === "secmacros") return viewMacros(r.song, r.section);
}

function crumbs(items) {
  const nav = document.getElementById("crumbs");
  nav.replaceChildren();
  items.forEach((it, i) => {
    if (i) nav.append(h("span", { class: "sep" }, "/"));
    nav.append(it.href ? h("a", { href: it.href }, it.label) : h("span", { class: "here" }, it.label));
  });
}
function mount(...nodes) {
  const v = document.getElementById("view");
  v.replaceChildren(...nodes.flat().filter((n) => n != null && n !== false));
}
function showError(e) {
  mount(h("p", { class: "banner" }, errText(e)));
}
function conflictBanner() {
  return S.conflict ? h("div", { class: "banner" }, h("span", {}, t("save.conflict")),
    h("button", { class: "btn small", onclick: () => location.reload() }, t("save.reload"))) : null;
}

// ---------- view: projects ----------
// ---------- view: livesets, grouped by setup ----------
// A setup (a "category" in the data) is the devices you bring and which one sends the
// clock; each Liveset is made on one setup and lives in its folder.
function setupNames(list) { return [...new Set([...list.map((p) => p.category), ...Object.keys(S.categories)])].sort((a, b) => a.localeCompare(b)); }
function setupChips(c) {
  const used = categoryDevices(c);
  return h("span", { class: "setup-devs" }, used.length
    ? used.map((u) => h("span", { class: "chip dev up", title: (dev(u.id).name || u.id) + (u.clock === "master" ? " · " + t("clock.master") : "") }, u.id + (u.clock === "master" ? " ⏱" : "")))
    : h("span", { class: "facts" }, t("category.nodevices")),
    S.categories[c] ? null : h("span", { class: "hint" }, t("setup.unset")));
}
// a dialog asking for one name; onOk returns an error text to show, or nothing
function nameDialog({ title, label, value, ok, onOk }) {
  openDialog((close) => {
    const input = h("input", { type: "text", value: value || "", required: true, autofocus: true });
    const msg = h("p", { class: "warn", hidden: true });
    return h("form", { class: "dlg", method: "dialog", onsubmit: async (e) => {
      e.preventDefault();
      const v = input.value.trim(); if (!v) return;
      const err = await onOk(v);
      if (err) { msg.hidden = false; msg.textContent = err; } else close();
    } },
      h("h2", {}, title), h("label", { class: "field" }, h("span", {}, label), input), msg,
      h("div", { class: "dlg-actions" },
        h("button", { class: "btn quiet", type: "button", onclick: () => close() }, t("btn.cancel")),
        h("button", { class: "btn primary", type: "submit" }, ok)));
  });
}
// a new setup in one go: its name, its devices, its clock master
function newSetupDialog(names) {
  openDialog((close) => {
    const picked = new Set();
    let master = "";
    const name = h("input", { type: "text", required: true, autofocus: true, placeholder: t("setup.name.ph") });
    const box = h("div", { style: "display:grid;gap:14px" }), msg = h("p", { class: "warn", hidden: true });
    function draw() {
      const ids = S.deviceOrder.filter((id) => picked.has(id));
      if (master && !picked.has(master)) master = "";
      fill(box,
        h("div", { class: "field" }, h("span", {}, t("setup.devices")),
          S.deviceOrder.length ? h("div", { class: "checks setup-pick" }, S.deviceOrder.map((id) => h("label", {},
            h("input", { type: "checkbox", checked: picked.has(id), onchange: (e) => {
              if (e.target.checked) { picked.add(id); if (!master && dev(id).clock === "master") master = id; } else picked.delete(id);
              draw();
            } }), h("strong", {}, id), " ", dev(id).name || "")))
            : h("p", { class: "empty" }, t("category.nodevices")),
          h("p", { class: "hint", style: "margin:0" }, t("category.library"), " ", h("a", { href: "#/machines", onclick: () => close() }, t("nav.machines")))),
        ids.length ? h("label", { class: "field" }, h("span", {}, t("setup.master")),
          h("select", { onchange: (e) => { master = e.target.value; } },
            h("option", { value: "", selected: !master }, t("setup.nomaster")),
            ids.map((id) => h("option", { value: id, selected: id === master }, id + " " + (dev(id).name || ""))))) : null);
    }
    draw();
    async function create(e) {
      e.preventDefault();
      const n = name.value.trim();
      const err = !n ? null : names.includes(n) ? t("error.category_exists") : !picked.size ? t("setup.pick") : null;
      if (!n) return;
      if (err) { msg.hidden = false; msg.textContent = err; return; }
      S.categories[n] = { devices: S.deviceOrder.filter((id) => picked.has(id)).map((id) => ({ id,
        clock: id === master ? "master" : dev(id).clock === "none" ? "none" : "follower" })) };
      await saveCategories();
      close(); viewProjects();
    }
    return h("form", { class: "dlg", method: "dialog", onsubmit: create },
      h("h2", {}, t("setup.new")),
      h("p", { class: "hint", style: "margin:0" }, t("setup.new.intro")),
      h("label", { class: "field" }, h("span", {}, t("setup.name")), name),
      box, msg,
      h("div", { class: "dlg-actions" },
        h("button", { class: "btn quiet", type: "button", onclick: () => close() }, t("btn.cancel")),
        h("button", { class: "btn primary", type: "submit" }, t("setup.create"))));
  });
}
// the devices a Liveset plays on: its tracks, its macros, its build-ups
function projectDevices(p) {
  const out = new Set();
  const macros = (ms) => (ms || []).forEach((m) => (m.targets || []).forEach((tg) => tg.device && out.add(tg.device)));
  macros(p.macros);
  for (const s of p.songs || []) {
    macros(s.macros);
    for (const tr of s.tracks || []) out.add(tr.device);
    for (const x of s.sections || []) {
      macros(x.macros);
      for (const l of (x.buildup && x.buildup.lanes) || []) if (!l.macro && l.device) out.add(l.device);
    }
  }
  return out;
}
async function moveDialog(p, names) {
  const others = names.filter((c) => c !== p.category);
  let proj;
  try { proj = await api("GET", "project?c=" + encodeURIComponent(p.category) + "&p=" + encodeURIComponent(p.name)); } catch (e) { return alert(errText(e)); }
  const needs = [...projectDevices(proj)];
  openDialog((close) => {
    let to = others[0] || "";
    const warn = h("p", { class: "warn" }), msg = h("p", { class: "warn", hidden: true });
    function check() {
      const have = categoryDevices(to).map((u) => u.id);
      const missing = needs.filter((d) => !have.includes(d));
      warn.hidden = !missing.length;
      warn.textContent = t("move.missing", { devices: missing.join(", ") });
    }
    if (to) check();
    return h("form", { class: "dlg", method: "dialog", onsubmit: async (e) => {
      e.preventDefault();
      if (!to) return close();
      try {
        await api("POST", "project/rename", { category: p.category, name: p.name, to_category: to, to_name: p.name });
        close(); viewProjects();
      } catch (err) { msg.hidden = false; msg.textContent = errText(err); }
    } },
      h("h2", {}, t("move.title", { name: p.name })),
      others.length ? [
        h("label", { class: "field" }, h("span", {}, t("move.to")),
          h("select", { onchange: (e) => { to = e.target.value; check(); } }, others.map((c) => h("option", { value: c }, c + " — " + (categoryDevices(c).map((u) => u.id).join(" · ") || t("category.nodevices")))))),
        warn] : h("p", { class: "empty" }, t("move.none")),
      msg,
      h("div", { class: "dlg-actions" },
        h("button", { class: "btn quiet", type: "button", onclick: () => close() }, t("btn.cancel")),
        others.length ? h("button", { class: "btn primary", type: "submit" }, t("move.ok")) : null));
  });
}

async function viewProjects() {
  crumbs([{ label: t("nav.projects") }]);
  setSave("");
  let list;
  try { list = await api("GET", "projects"); } catch (e) { return showError(e); }
  const names = setupNames(list);

  function newLiveset(c) {
    nameDialog({ title: t("setup.newliveset.title", { setup: c }), label: t("projects.name"), ok: t("projects.create"), onOk: async (n) => {
      try { await api("POST", "project/create", { category: c, name: n }); } catch (e) { return errText(e); }
      location.hash = link.project(c, n);
    } });
  }
  async function act(kind, p) {
    try {
      if (kind === "delete") {
        return confirmDialog({ title: t("confirm.delete"), ok: t("projects.delete"), text: t("projects.delete.confirm", { name: p.name }), onOk: async () => {
          try { await api("POST", "project/delete", { category: p.category, name: p.name }); viewProjects(); } catch (e) { alert(errText(e)); }
        } });
      }
      nameDialog({ title: t("projects." + kind), label: t("projects." + kind + ".prompt"), ok: t("projects." + kind),
        value: kind === "duplicate" ? t("project.copyof", { name: p.name }) : p.name, onOk: async (to) => {
          if (to === p.name) return kind === "duplicate" ? t("error.project_exists") : null;
          try { await api("POST", "project/" + kind, { category: p.category, name: p.name, to_category: p.category, to_name: to }); } catch (e) { return errText(e); }
          viewProjects();
        } });
    } catch (e) { alert(errText(e)); }
  }

  const groups = names.map((c) => {
    const mine = list.filter((p) => p.category === c);
    return h("section", { class: "setup-card plate" },
      h("div", { class: "setup-card-head" },
        h("span", { class: "setup-tag" }, t("setup.word")),
        h("h2", { class: "group-title" }, h("a", { href: link.category(c) }, c)),
        setupChips(c),
        h("span", { class: "live-spacer" }),
        h("a", { class: "btn quiet small", href: link.category(c) }, t("setup.edit")),
        mine.length ? h("button", { class: "btn quiet small", title: t("export.group.hint"), onclick: () => exportFile(c) }, t("export.group")) : null),
      mine.length ? h("ul", { class: "rows" }, mine.map((p) => h("li", {},
        h("a", { class: "main-link", href: link.project(p.category, p.name) }, p.name),
        h("span", { class: "facts" }, p.songs === 1 ? t("projects.song") : t("projects.songs", { n: p.songs ?? "?" })),
        h("button", { class: "btn quiet small", onclick: () => act("rename", p) }, t("projects.rename")),
        h("button", { class: "btn quiet small", onclick: () => act("duplicate", p) }, t("projects.duplicate")),
        h("button", { class: "btn quiet small", onclick: () => moveDialog(p, names) }, t("projects.move")),
        h("button", { class: "btn quiet small", onclick: () => exportFile(p.category, p.name) }, t("export.one")),
        h("button", { class: "btn quiet small danger", onclick: () => act("delete", p) }, t("projects.delete")),
      ))) : h("p", { class: "empty" }, t("setup.noliveset")),
      h("div", {}, h("button", { class: "btn small", onclick: () => newLiveset(c) }, "+ " + t("setup.newliveset"))));
  });

  mount(
    h("h1", { class: "page-title" }, t("projects.title")),
    h("p", { class: "sub" }, t("projects.intro"), " ", h("a", { href: "#/guide" }, t("projects.guide"))),
    h("div", { class: "inline-form" },
      h("button", { class: "btn primary", onclick: () => newSetupDialog(names) }, "+ " + t("setup.new")),
      h("button", { class: "btn", onclick: pickImport }, t("import.button")),
      h("span", { class: "hint" }, t("import.hint"))),
    names.length ? groups
      // a first launch has no device: describing them comes first
      : S.deviceOrder.length ? h("p", { class: "empty plate" }, t("projects.empty"))
      : h("p", { class: "empty plate" }, t("projects.nodevice"), " ", h("a", { href: "#/machines" }, t("projects.nodevice.link"))),
  );
}

// ---------- export / import ----------
// one file per set of Liveset machines: its setup, its devices' profiles, one or all of
// its Livesets; imported on norns or in the desktop app, it rebuilds the same set
async function exportFile(category, name) {
  try {
    const b = await api("GET", "export?c=" + encodeURIComponent(category) + (name ? "&p=" + encodeURIComponent(name) : ""));
    const url = URL.createObjectURL(new Blob([JSON.stringify(b, null, 1)], { type: "application/json" }));
    const a = h("a", { href: url, download: (name || category) + ".liveset.json" });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 10000);
  } catch (e) { alert(errText(e)); }
}
function pickImport() {
  const input = h("input", { type: "file", accept: ".json,application/json", onchange: async () => {
    const f = input.files[0];
    if (!f) return;
    let b;
    try { b = JSON.parse(await f.text()); } catch (e) { return alert(t("error.bad_export")); }
    importDialog(b, b && b.machines);
  } });
  input.click();
}
async function importDialog(b, target) {
  let plan, cats = [];
  try {
    plan = await api("POST", "import/check", { export: b, target });
    cats = [...new Set([...Object.keys(S.categories), ...(await api("GET", "projects")).map((p) => p.category)])];
  } catch (e) { return alert(errText(e)); }
  // by default nothing already here changes: profiles kept, Livesets added as copies
  const choice = { devices: {}, livesets: {}, setup: "keep" };
  const msg = h("p", { class: "warn", hidden: true });
  const sel = (value, options, onChange) => h("select", { onchange: (e) => onChange(e.target.value) },
    options.map(([v, label]) => h("option", { value: v, selected: v === value }, label)));
  const devRow = (d) => {
    if (d.state !== "differs") return h("li", {}, h("strong", {}, d.id), " ", d.name, " ", h("span", { class: "facts" }, t("import.dev." + d.state)));
    choice.devices[d.id] = "keep";
    const newId = h("input", { type: "text", size: 8, maxlength: 8, value: d.id + "2", hidden: true,
      oninput: (e) => { choice.devices[d.id] = "as:" + e.target.value.trim(); } });
    return h("li", {}, h("strong", {}, d.id), " ", d.name, " ", h("span", { class: "facts warn-text" }, t("import.dev.differs")),
      sel("keep", [["keep", t("import.dev.keep")], ["replace", t("import.dev.replace")], ["as", t("import.dev.as")]], (v) => {
        newId.hidden = v !== "as";
        choice.devices[d.id] = v === "as" ? "as:" + newId.value.trim() : v;
      }), newId,
      d.missing.length ? h("p", { class: "hint" }, t("import.dev.missing", { params: d.missing.join(", ") })) : null,
      d.used_by.length ? h("p", { class: "hint" }, t("import.dev.used", { where: d.used_by.join(", ") })) : null);
  };
  const lsRow = (l) => {
    if (!l.exists) return h("li", {}, l.name, " ", h("span", { class: "facts" }, t("import.ls.new", { n: l.songs })));
    choice.livesets[l.name] = "copy";
    return h("li", {}, l.name, " ", h("span", { class: "facts warn-text" }, t("import.ls.exists")),
      sel("copy", [["copy", t("import.ls.copy", { name: l.free })], ["replace", t("import.ls.replace")], ["skip", t("import.ls.skip")]],
        (v) => { choice.livesets[l.name] = v; }));
  };
  async function go(ev, close) {
    ev.preventDefault();
    try {
      const r = await api("POST", "import", { export: b, target: plan.target, ...choice });
      const d = await api("GET", "devices");
      S.devices = d.devices || {}; S.deviceOrder = d.order || Object.keys(S.devices);
      S.categories = (await api("GET", "categories")).categories || {};
      close();
      viewProjects();
      if (!r.livesets.length) alert(t("import.nothing"));
    } catch (e) { msg.hidden = false; msg.textContent = errText(e); }
  }
  openDialog((close) => h("form", { class: "dlg import", method: "dialog", onsubmit: (e) => go(e, close) },
    h("h2", {}, t("import.title")),
    h("label", { class: "field" }, h("span", {}, t("import.target")),
      h("input", { type: "text", value: plan.target, list: "import-cats",
        onchange: (e) => { const v = e.target.value.trim(); if (v && v !== plan.target) importDialog(b, v); } }),
      h("datalist", { id: "import-cats" }, cats.map((c) => h("option", { value: c })))),
    plan.setup === "differs" ? h("div", { class: "field" },
      h("span", {}, t("import.setup.differs", { here: plan.local_setup.join(" · "), there: b.setup.devices.map((u) => u.id).join(" · ") })),
      sel("keep", [["keep", t("import.setup.keep")], ["replace", t("import.setup.replace")]], (v) => { choice.setup = v; })) : null,
    h("div", { class: "field" }, h("span", {}, t("import.devices")), h("ul", { class: "rows plate" }, plan.devices.map(devRow))),
    h("div", { class: "field" }, h("span", {}, t("import.livesets")), h("ul", { class: "rows plate" }, plan.livesets.map(lsRow))),
    msg,
    h("div", { class: "dlg-actions" },
      h("button", { class: "btn", type: "button", onclick: close }, t("btn.cancel")),
      h("button", { class: "btn primary", type: "submit", autofocus: true }, t("import.go")))));
}

// ---------- view: project ----------
// ---------- one song, from one Liveset to another ----------
// The file carries the song, the profiles of the devices it uses and its setup's devices.
// The Liveset's macros it relies on come inside it as song macros, with the Liveset's
// slots it inherits: the song plays the same in a Liveset that does not have them.
const SONG_FORMAT = "liveset-manager-song";
function songForExport(P, song) {
  const out = JSON.parse(JSON.stringify(song));
  out.macros = out.macros || []; out.slots = out.slots || {};
  for (const [k, id] of Object.entries(P.slots || {})) if (out.slots[k] === undefined) out.slots[k] = id;
  const own = new Set(out.macros.map((m) => m.id));
  const refs = new Set(Object.values(out.slots));
  for (const x of out.sections) {
    Object.values(x.slots || {}).forEach((id) => refs.add(id));
    ((x.buildup && x.buildup.lanes) || []).forEach((l) => l.macro && refs.add(l.macro));
  }
  for (const m of P.macros || []) if (refs.has(m.id) && !own.has(m.id)) out.macros.push(JSON.parse(JSON.stringify(m)));
  return out;
}
function exportSong(song) {
  const P = S.project;
  const s = songForExport(P, song);
  const used = [...projectDevices({ songs: [s], macros: [] })];
  const b = { format: SONG_FORMAT, version: 1, exported: new Date().toISOString().slice(0, 19),
    from: { setup: P.category, liveset: P.name }, setup: categoryDevices(P.category),
    devices: Object.fromEntries(used.filter((id) => S.devices[id]).map((id) => [id, S.devices[id]])), song: s };
  const url = URL.createObjectURL(new Blob([JSON.stringify(b, null, 1)], { type: "application/json" }));
  const a = h("a", { href: url, download: (song.title || "song").replace(/[\\/:*?"<>|]/g, "_") + ".song.json" });
  document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
}
function pickSongImport() {
  const input = h("input", { type: "file", accept: ".json,application/json", onchange: async () => {
    const f = input.files[0];
    if (!f) return;
    let b;
    try { b = JSON.parse(await f.text()); } catch (e) { return alert(t("error.bad_export")); }
    if (!b || b.format !== SONG_FORMAT || !b.song || !Array.isArray(b.song.sections)) return alert(t("song.import.bad"));
    songImportDialog(b);
  } });
  input.click();
}
const sameProfile = (a, b) => JSON.stringify(a) === JSON.stringify(b);
function songImportDialog(b) {
  const P = S.project;
  const song = JSON.parse(JSON.stringify(b.song));
  const titles = new Set(P.songs.map((x) => x.title));
  let title = song.title || "?";
  for (let n = 2; titles.has(title); n++) title = (song.title || "?") + " (" + n + ")";
  const setup = categoryDevices(P.category).map((u) => u.id);
  const used = [...projectDevices({ songs: [song], macros: [] })];
  const rows = used.map((id) => {
    const there = (b.devices || {})[id], here = S.devices[id];
    const lib = !here ? (there ? "added" : "unknown") : !there ? "here" : sameProfile(here, there) ? "same" : "differs";
    return { id, lib, inSetup: setup.includes(id), name: (here || there || {}).name || "" };
  });
  openDialog((close) => {
    const name = h("input", { type: "text", value: title, required: true });
    const msg = h("p", { class: "warn", hidden: true });
    async function go(e) {
      e.preventDefault();
      const tt = name.value.trim(); if (!tt) return;
      // profiles this library lacks come from the file
      const add = rows.filter((r) => r.lib === "added");
      if (add.length) {
        for (const r of add) { S.devices[r.id] = b.devices[r.id]; if (!S.deviceOrder.includes(r.id)) S.deviceOrder.push(r.id); }
        if (!(await saveLibrary())) return;
      }
      song.id = uid(); song.title = tt;
      P.songs.push(song); touch(); close();
      location.hash = link.song(P.category, P.name, song.id);
    }
    return h("form", { class: "dlg import", method: "dialog", onsubmit: go },
      h("h2", {}, t("song.import.title")),
      h("p", { class: "hint", style: "margin:0" }, t("song.import.from", { liveset: (b.from && b.from.liveset) || "?", setup: (b.from && b.from.setup) || "?",
        sections: song.sections.length, macros: (song.macros || []).length })),
      h("label", { class: "field" }, h("span", {}, t("song.import.name")), name),
      h("div", { class: "field" }, h("span", {}, t("song.import.devices")),
        rows.length ? h("ul", { class: "rows plate" }, rows.map((r) => h("li", {},
          h("span", { class: "main-link" }, h("strong", {}, r.id), " ", r.name),
          h("span", { class: "facts" + (r.lib === "differs" || r.lib === "unknown" ? " warn-text" : "") }, t("song.import.lib." + r.lib)),
          r.inSetup ? null : h("span", { class: "facts warn-text" }, t("song.import.notinsetup")))))
          : h("p", { class: "empty" }, t("category.nodevices"))),
      rows.some((r) => !r.inSetup) ? h("p", { class: "hint" }, t("song.import.setuphint"), " ", h("a", { href: link.category(P.category), onclick: () => close() }, t("setup.edit"))) : null,
      msg,
      h("div", { class: "dlg-actions" },
        h("button", { class: "btn quiet", type: "button", onclick: () => close() }, t("btn.cancel")),
        h("button", { class: "btn primary", type: "submit" }, t("song.import.go"))));
  });
}

function viewProject() {
  const P = S.project;
  crumbs([{ label: t("nav.projects"), href: "#/" }, { label: t("setup.named", { name: P.category }), href: link.category(P.category) }, { label: P.name }]);
  if (!S.dirty && !S.conflict) setSave("saved");

  const title = h("input", { type: "text", placeholder: t("project.newsong"), required: true });
  function addSong(ev) {
    ev.preventDefault();
    const s = { id: uid(), title: title.value.trim(), bpm: 120, camelot: "", tracks: [], sections: [] };
    P.songs.push(s);
    touch();
    location.hash = link.song(P.category, P.name, s.id);
  }
  const songRows = () => [...document.querySelectorAll(".song-list > li")];
  const moveSong = (from, to) => { arrayMove(P.songs, from, to); touch(); render(); };
  function dup(i) {
    const c = JSON.parse(JSON.stringify(P.songs[i]));
    c.id = uid(); c.title = t("project.copyof", { name: c.title });
    P.songs.splice(i + 1, 0, c); touch(); render();
  }
  function del(i) { confirmDialog({ title: t("confirm.delete"), ok: t("projects.delete"), text: t("project.delete.confirm", { name: P.songs[i].title }), onOk: () => { P.songs.splice(i, 1); touch(); } }); }

  // in BPM (the old percentage, bpm_tolerance, is left aside)
  const tol = h("input", { type: "number", min: 0, max: 40, step: 1, value: P.tempo_range ?? 6, style: "width:70px",
    onchange: (e) => { P.tempo_range = Math.max(0, Math.min(40, +e.target.value || 0)); e.target.value = P.tempo_range; delete P.bpm_tolerance; touch(); } });

  // the Liveset's mix groups (the four first ones until changed). Their order is the one
  // MIDI Map uses: "Mute Group 1" mutes the first.
  const groupsBox = h("div", { class: "plate settings mix-groups" });
  function editGroups(f) {
    if (!P.mix_groups || !P.mix_groups.length) P.mix_groups = DEFAULT_GROUPS.map((g) => ({ ...g }));
    f(P.mix_groups); touch(); drawGroups();
  }
  const usedBy = (id) => P.songs.reduce((n, s) => n + s.tracks.filter((tr) => tr.mix === id).length, 0);
  function removeGroup(i) {
    const g = groupsOf(P)[i], n = usedBy(g.id);
    const go = () => editGroups((l) => {
      l.splice(i, 1);
      for (const s of P.songs) for (const tr of s.tracks) if (tr.mix === g.id) tr.mix = "";
    });
    if (!n) return go();
    confirmDialog({ title: t("confirm.delete"), ok: t("groups.delete"), text: t("groups.delete.confirm", { name: groupName(g), n }), onOk: go });
  }
  function addGroup() {
    editGroups((l) => {
      const taken = new Set(l.map(groupColor));
      l.push({ id: "g" + uid(), name: t("groups.new", { n: l.length + 1 }), color: GROUP_COLORS.find((c) => !taken.has(c)) || "instrument" });
    });
  }
  function drawGroups() {
    const gs = groupsOf(P);
    fill(groupsBox,
      h("h2", { class: "block-title" }, t("groups.title")),
      h("p", { class: "hint", style: "margin:0" }, t("groups.hint")),
      h("ol", { class: "group-list" }, gs.map((g, i) => h("li", {},
        h("span", { class: "group-num" }, i + 1),
        h("select", { class: "group-color mix-" + groupColor(g), "aria-label": t("groups.color"),
          onchange: (e) => editGroups((l) => { l[i].color = e.target.value; }) },
          GROUP_COLORS.map((c) => h("option", { value: c, selected: c === groupColor(g) }, t("color." + c)))),
        h("input", { type: "text", maxlength: 16, value: groupName(g), "aria-label": t("groups.name"),
          onchange: (e) => editGroups((l) => { const v = e.target.value.trim(); if (v) l[i].name = v; else delete l[i].name; }) }),
        h("button", { class: "btn quiet small", type: "button", disabled: i === 0, "aria-label": t("project.up"), onclick: () => editGroups((l) => arrayMove(l, i, i - 1)) }, "▲"),
        h("button", { class: "btn quiet small", type: "button", disabled: i === gs.length - 1, "aria-label": t("project.down"), onclick: () => editGroups((l) => arrayMove(l, i, i + 1)) }, "▼"),
        h("button", { class: "btn quiet small danger", type: "button", disabled: gs.length <= 1, onclick: () => removeGroup(i) }, t("groups.delete"))))),
      gs.length < MAX_GROUPS ? h("button", { class: "btn small", type: "button", onclick: addGroup }, "+ " + t("groups.add")) : null);
  }
  drawGroups();

  mount(
    conflictBanner(),
    h("h1", { class: "page-title" }, P.name),
    h("p", { class: "sub" }, t("project.intro")),
    P.songs.length ? h("ul", { class: "rows plate song-list" }, P.songs.map((s, i) => h("li", {},
      grip(t("song.move"), songRows, i, moveSong),
      h("a", { class: "main-link", href: link.song(P.category, P.name, s.id) }, s.title),
      camelotTag(s.camelot),
      h("span", { class: "facts" }, s.bpm + " BPM"),
      h("span", { class: "facts" }, t("project.sections", { n: s.sections.length })),
      h("button", { class: "btn small", onclick: () => dup(i) }, t("project.duplicate")),
      h("button", { class: "btn quiet small", onclick: () => exportSong(s) }, t("export.one")),
      h("button", { class: "btn quiet small danger", onclick: () => del(i) }, t("project.delete")),
    ))) : h("p", { class: "empty plate" }, t("project.empty")),
    h("form", { class: "inline-form", onsubmit: addSong }, title, h("button", { class: "btn primary", type: "submit" }, t("project.addsong")),
      h("button", { class: "btn", type: "button", onclick: pickSongImport }, t("song.import.button"))),
    h("div", { class: "inline-form" }, h("a", { class: "btn", href: link.macros(P.category, P.name) },
      t("project.macros", { n: (P.macros || []).length })), h("span", { class: "hint" }, t("project.macros.hint"))),
    h("div", { class: "inline-form" }, h("label", { class: "readout" }, h("span", {}, t("project.tolerance")),
      h("span", { style: "display:flex;gap:6px;align-items:center;font-size:16px;color:inherit" }, "±", tol, "BPM")), h("span", { class: "hint" }, t("project.tolerance.hint"))),
    groupsBox,
  );
}

// ---------- view: song ----------
function sortTracks(song) {
  const order = songOrder(song);
  song.tracks.sort((a, b) => (order.indexOf(a.device) - order.indexOf(b.device)) || (a.track - b.track));
}

function viewSong(id) {
  const P = S.project;
  const song = P.songs.find((s) => s.id === id);
  crumbs([{ label: t("nav.projects"), href: "#/" }, { label: P.name, href: link.project(P.category, P.name) }, { label: song ? song.title : "?" }]);
  if (!song) return mount(h("p", { class: "banner" }, t("song.notfound")));
  if (!S.dirty && !S.conflict) setSave("saved");

  const head = h("div", { class: "song-head" },
    h("div", { class: "song-title" }, h("input", { type: "text", value: song.title, "aria-label": t("project.newsong"),
      oninput: (e) => { song.title = e.target.value; touch(); } })),
    h("label", { class: "readout" }, h("span", {}, t("song.bpm")),
      h("input", { type: "number", min: 20, max: 300, step: "0.1", value: song.bpm, onchange: (e) => { song.bpm = +e.target.value; touch(); } })),
    h("label", { class: "readout" }, h("span", {}, t("song.quantize")),
      h("select", { style: "font-size:16px;height:40px", onchange: (e) => { if (e.target.value === "") delete song.mute_quantize; else song.mute_quantize = +e.target.value; touch(); } },
        h("option", { value: "" }, t("song.quantize.global")),
        QUANTIZE.map((b) => h("option", { value: b, selected: song.mute_quantize === b }, t("settings.quantize." + b))))),
    h("label", { class: "readout" }, h("span", {}, t("song.key")),
      h("select", { onchange: (e) => { song.camelot = e.target.value; touch(); render(); } },
        h("option", { value: "" }, t("song.nokey")),
        CAMELOT.map((k) => h("option", { value: k, selected: k === song.camelot }, keyLabel(k))))),
  );

  const nSongMacros = (song.macros || []).length, nSongSlots = Object.keys(song.slots || {}).length;
  head.append(h("a", { class: "btn quiet" + (nSongMacros || nSongSlots ? " has scope-song" : ""), href: link.songMacros(P.category, P.name, song.id) },
    t("song.macros", { n: nSongMacros })),
    h("button", { class: "btn quiet", onclick: () => exportSong(song) }, t("song.export")));
  if (S.live) head.append(h("button", { class: "btn quiet", onclick: () => goLive(P.category, P.name, song.id) }, t("song.live")));
  mount(conflictBanner(), h("div", { class: "song" }, head, songBody(song)));
}
// desktop app: this song on the Live page (saved first)
async function goLive(c, p, id) {
  if (S.dirty) await flush();
  try { await api("POST", "live", { action: "open", args: [c, p, id] }); } catch (e) { /* the Live page shows what plays */ }
  location.hash = "#/live";
}

// a new track starts muted in every existing section: light it where it plays
function newTrack(song, device, n) {
  const gs = groupsOf(S.project), g = gs.find((x) => x.id === "instrument") || gs[gs.length - 1];
  const tr = { id: uid(), device, track: n, name: "", mix: g ? g.id : "", nature: "auto", note: "" };
  for (const sec of song.sections) { sec.muted = sec.muted || {}; sec.muted[tr.id] = true; }
  return tr;
}

function usedDevices(song) {
  const used = new Set(song.tracks.map((tr) => tr.device));
  return songOrder(song).filter((d) => used.has(d));
}

function songBody(song) {
  // every device of the category, even before a track is placed on it
  const devices = songOrder(song);

  // reference faceplate: which track holds what; click to edit, click a free slot to add
  const setup = h("section", { class: "plate setup" },
    h("div", { class: "setup-head" },
      h("h2", { class: "block-title" }, t("song.tracks")),
      h("span", { class: "hint" }, t("song.tracks.hint"))),
    songOrder(song).length ? null : h("p", { class: "empty" }, t("song.nodevices"), " ",
      h("a", { href: link.category(S.project.category) }, t("category.edit"))),
    h("div", { class: "plates" }, songOrder(song).map((d) => faceplate(song, d, { onPick: (device, n, used) => {
      if (used) return editTrack(song, used);
      const tr = newTrack(song, device, n);
      song.tracks.push(tr); sortTracks(song); touch(); editTrack(song, tr);
    } }))));

  const rows = song.sections.map((sec, i) => sectionRow(song, sec, i, devices));

  return h("div", {},
    setup,
    h("div", { class: "sections-head" },
      h("h2", { class: "block-title" }, t("song.sections")),
      h("span", { class: "legend" },
        groupsOf(S.project).map((g) => h("span", {}, h("span", { class: "pad on " + mixClass(g.id) }), groupName(g))),
        h("span", {}, h("span", { class: "pad" }), t("song.legend.off")))),
    song.tracks.length ? null : h("p", { class: "empty plate" }, t("song.empty")),
    rows,
    h("button", { class: "btn add-section", onclick: () => addSection(song) }, "+ " + t("song.addsection")),
  );
}

function moveSection(song, from, to) { arrayMove(song.sections, from, to); touch(); render(); }
const sectionRows = () => [...document.querySelectorAll(".section-row")];
// a copy right after it: patterns, mutes, settings, macros, build-up
// delete a section, after a confirmation; build-ups dropping into it lose their target
function deleteSection(song, i, onCancel) {
  const sec = song.sections[i];
  confirmDialog({
    title: t("section.delete.title"),
    text: t("section.delete.confirm", { name: sec.name }),
    ok: t("section.delete"),
    onCancel,
    onOk: () => {
      song.sections.splice(i, 1);
      for (const x of song.sections) if (x.buildup && x.buildup.target === sec.id) x.buildup.target = "";
      touch();
    },
  });
}
function duplicateSection(song, i) {
  const c = JSON.parse(JSON.stringify(song.sections[i]));
  c.id = uid(); c.name = t("project.copyof", { name: c.name }); c.entry = false;
  song.sections.splice(i + 1, 0, c); touch(); render();
}
function buildupLabel(song, b) {
  const to = song.sections.find((x) => x.id === b.target);
  return t("buildup.flag", { bars: b.bars, to: to ? to.name : "—" }) + (b.stop ? " · " + t("buildup.flag.stop", { bars: b.stop }) : "");
}

function sectionRow(song, sec, i, devices) {
  sec.muted = sec.muted || {};
  const flags = [sec.entry && t("song.entry"), sec.exit && t("song.exit")].filter(Boolean);
  const nMacros = (sec.macros || []).length, nSlots = Object.keys(sec.slots || {}).length;
  // a device outside the category's setup plays no part in the live: no pattern, no pads
  const inSetup = new Set(categoryDevices(S.project.category).map((u) => u.id));
  const patterns = devices.filter((d) => inSetup.has(d) && hasPatterns(dev(d))).map((d) => {
    const fmt = patternFormat(dev(d));
    const v = (sec.patterns || {})[d] || "";
    // empty = the machine keeps the pattern it plays; the placeholder gives the format to type,
    // and a refused entry says so in the row (it is not saved)
    const name = dev(d).name || d;
    const err = h("span", { class: "pat-err", role: "alert" });
    return h("label", { class: "pat" }, h("span", {}, d),
      h("input", { class: "pattern" + (v ? "" : " empty"), type: "text", value: v, maxlength: 5,
        placeholder: fmt.label, "aria-label": t("song.pattern") + " " + d + " — " + sec.name,
        title: t("song.pattern.hint", { device: name, format: fmt.label }),
        oninput: (e) => {
          const s = e.target.value.trim().toUpperCase();
          const ok = !s || fmt.valid(s);
          e.target.classList.toggle("bad", !ok);
          e.target.classList.toggle("empty", !s);
          err.textContent = ok ? "" : t("song.pattern.invalid", { device: name, format: fmt.label });
          if (ok) { sec.patterns = sec.patterns || {}; if (s) sec.patterns[d] = s; else delete sec.patterns[d]; touch(); }
        } }), err);
  });

  const plates = devices.map((d) => {
    if (!inSetup.has(d)) return h("p", { class: "mini-out hint" }, h("strong", {}, d), " ", t("song.device.outside"));
    const pd = dev(d);
    const cols = (pd.layout && pd.layout.columns) || Math.min(pd.tracks, 8);
    const byNum = new Map(song.tracks.filter((x) => x.device === d).map((x) => [x.track, x]));
    const idle = byNum.size === 0;
    return h("div", { class: "mini" + (idle ? " idle" : ""), title: idle ? t("song.device.notracks", { device: d }) : null },
      h("span", { class: "mini-name" }, d),
      h("div", { class: "mini-keys", style: "--cols:" + cols }, Array.from({ length: pd.tracks }, (_, k) => {
        const tr = byNum.get(k + 1);
        if (!tr) return h("span", { class: "pad unused", "aria-hidden": "true" });
        const on = !sec.muted[tr.id];
        const label = (tr.name || addr(tr));
        return h("button", { type: "button", class: "pad " + mixClass(tr.mix) + (on ? " on" : ""), "aria-pressed": on ? "true" : "false",
          title: addr(tr) + " " + (tr.name || ""), "aria-label": label + " — " + t(on ? "song.legend.on" : "song.legend.off"),
          onclick: (e) => {
            const now = !!sec.muted[tr.id];               // muted now -> will play
            if (now) delete sec.muted[tr.id]; else sec.muted[tr.id] = true;
            touch();
            const b = e.currentTarget;
            b.classList.toggle("on", now);
            b.setAttribute("aria-pressed", now ? "true" : "false");
            b.setAttribute("aria-label", label + " — " + t(now ? "song.legend.on" : "song.legend.off"));
          } }, h("span", {}, tr.name || k + 1));
      })));
  });

  return h("section", { class: "plate section-row" },
    h("button", { class: "btn quiet small section-del", type: "button", "aria-label": t("section.delete") + " " + sec.name, title: t("section.delete"),
      onclick: () => deleteSection(song, i) }, "✕"),
    grip(t("section.move"), sectionRows, i, (from, to) => moveSection(song, from, to)),
    h("div", { class: "section-meta" },
      h("button", { class: "section-name", onclick: () => editSection(song, i) },
        h("span", { class: "idx" }, i + 1), h("span", { class: "name" }, sec.name)),
      flags.length ? h("span", { class: "flag" }, flags.join(" / ")) : null,
      sec.buildup ? h("span", { class: "flag buildup" }, buildupLabel(song, sec.buildup)) : null,
      sec.note ? h("p", { class: "section-note" }, sec.note) : null,
      h("div", { class: "pats" }, patterns),
      h("div", { class: "section-tools" },
        h("button", { class: "btn small", onclick: () => duplicateSection(song, i) }, "⧉ " + t("section.duplicate")),
        h("a", { class: "btn small" + (nMacros || nSlots ? " has scope-section" : ""), href: link.secMacros(S.project.category, S.project.name, song.id, sec.id) },
          nMacros || nSlots ? t("section.macros.n", { n: nMacros, s: nSlots }) : t("section.macros")))),
    h("div", { class: "plates" }, plates),
    h("button", { class: "btn section-launch", type: "button", title: t("section.launch.title"), "aria-label": t("section.launch") + " " + sec.name,
      onclick: (e) => launchFromEditor(song, i, e.currentTarget) }, "▶ " + t("section.launch")));
}

// launch a section while designing the set: saved first, then the player (norns script
// or desktop engine) loads this Liveset and song if needed and launches it
async function launchFromEditor(song, i, btn) {
  if (S.dirty) await flush();
  try {
    await api("POST", "launch", { c: S.project.category, p: S.project.name, song: song.id, section: i + 1 });
    btn.classList.add("sent");
    setTimeout(() => btn.classList.remove("sent"), 600);
  } catch (e) { alert(errText(e)); }
}

function addSection(song) {
  const prev = song.sections[song.sections.length - 1];
  song.sections.push({ id: uid(), name: t("song.newsection", { n: song.sections.length + 1 }), patterns: {},
    muted: prev ? { ...prev.muted } : {}, params: [], note: "", entry: false, exit: false });
  touch();
  editSection(song, song.sections.length - 1);
}

// ---------- device faceplate ----------
// Tracks laid out as on the device itself (profile "layout.columns", e.g. 2 rows of 8).
function faceplate(song, device, { current, onPick }) {
  const d = dev(device);
  const cols = (d.layout && d.layout.columns) || Math.min(d.tracks, 8);
  const byNum = new Map(song.tracks.filter((x) => x.device === device).map((x) => [x.track, x]));
  const outside = !categoryDevices(S.project.category).some((u) => u.id === device);
  return h("div", { class: "faceplate" + (outside ? " outside" : "") },
    h("div", { class: "faceplate-name" }, h("strong", {}, device), " ", d.name || "",
      outside ? h("span", { class: "flag" }, " " + t(S.devices[device] ? "device.outside" : "device.unknown")) : null),
    h("div", { class: "faceplate-keys", style: "--cols:" + cols },
      Array.from({ length: d.tracks }, (_, k) => {
        const n = k + 1, used = byNum.get(n), isCurrent = current && current.device === device && current.track === n;
        return h("button", {
          type: "button",
          class: "fkey" + (used ? " used " + mixClass(used.mix) : "") + (isCurrent ? " current" : ""),
          "aria-pressed": isCurrent ? "true" : "false",
          title: used ? addr(used) + " — " + (used.name || "") : device + " " + n,
          onclick: () => onPick(device, n, used),
        }, h("span", { class: "fnum" }, n), h("span", { class: "fname" }, used ? used.name || "·" : ""));
      })));
}

function addTrack(song) {
  openDialog((close) => h("form", { class: "dlg wide", method: "dialog" },
    h("h2", {}, t("song.addtrack")),
    h("p", { class: "sub", style: "margin:0" }, t("track.pick")),
    songOrder(song).map((d) => faceplate(song, d, { onPick: (device, n, used) => {
      if (used) { editTrack(song, used); return; }
      const tr = newTrack(song, device, n);
      song.tracks.push(tr);
      sortTracks(song);
      touch();
      editTrack(song, tr);
    } })),
    h("div", { class: "dlg-actions" }, h("span"), h("button", { class: "btn primary", type: "submit" }, t("btn.done")))));
}

function editTrack(song, tr) {
  openDialog((close) => {
    const title = h("h2", {}, t("track.title") + " " + addr(tr));
    const plates = h("div", {});
    function drawPlates() {
      plates.replaceChildren(...songOrder(song).map((d) => faceplate(song, d, { current: tr, onPick: (device, n, used) => {
        if (used && used !== tr) return;            // taken by another track of this song
        tr.device = device; tr.track = n;
        sortTracks(song); touch();
        title.textContent = t("track.title") + " " + addr(tr);
        drawPlates();
      } })));
    }
    drawPlates();
    const roleSel = h("select", { onchange: (e) => { tr.role = e.target.value; touch(); } },
      ROLES.map((r) => h("option", { value: r, selected: r === roleOf(tr) }, t("role." + r))));
    return h("form", { class: "dlg wide", method: "dialog" },
      title,
      h("div", { class: "field" }, h("span", {}, t("track.where")), plates),
      h("label", { class: "field" }, h("span", {}, t("track.name")),
        h("input", { type: "text", value: tr.name, autofocus: true, oninput: (e) => {
          const guessed = !tr.role || tr.role === guessRole(tr);   // not chosen by hand: follow the name
          tr.name = e.target.value;
          if (guessed) { tr.role = guessRole(tr); roleSel.value = tr.role; }
          touch();
        } })),
      h("label", { class: "field" }, h("span", {}, t("track.role")), roleSel),
      h("div", { class: "field-row" },
        h("label", { class: "field" }, h("span", {}, t("track.mix")),
          h("select", { onchange: (e) => { tr.mix = e.target.value; touch(); drawPlates(); } },
            groupsOf(S.project).map((g) => h("option", { value: g.id, selected: g.id === tr.mix }, groupName(g))),
            h("option", { value: "", selected: !groupsOf(S.project).some((g) => g.id === tr.mix) }, t("mix.none")))),
        h("label", { class: "field" }, h("span", {}, t("track.nature")),
          h("select", { onchange: (e) => { tr.nature = e.target.value; touch(); } },
            NATURES.map((n) => h("option", { value: n, selected: n === (tr.nature || "auto") }, t("nature." + n)))))),
      noteField(t("track.note"), tr.note, (v) => { tr.note = v; touch(); }),
      h("div", { class: "dlg-actions" },
        h("button", { class: "btn danger", type: "button", onclick: () => confirmDialog({ title: t("confirm.delete"), ok: t("projects.delete"), text: t("track.delete.confirm", { name: tr.name || addr(tr) }),
          onCancel: () => editTrack(song, tr), onOk: () => {
            song.tracks.splice(song.tracks.indexOf(tr), 1);
            song.sections.forEach((s) => { if (s.muted) delete s.muted[tr.id]; s.params = (s.params || []).filter((p) => p.track !== tr.id); });
            touch();
          } }) }, t("track.delete")),
        h("button", { class: "btn primary", type: "submit" }, t("btn.done"))),
    );
  });
}

function editSection(song, i) {
  const sec = song.sections[i];
  sec.params = sec.params || [];
  openDialog((close) => {
    const list = h("div", { style: "display:grid;gap:6px" });
    function paramsOf(trackId) {
      const tr = song.tracks.find((x) => x.id === trackId);
      return tr ? Object.keys(dev(tr.device).params || {}) : [];
    }
    function drawParams() {
      list.replaceChildren();
      if (!sec.params.length) list.append(h("p", { class: "empty", style: "padding:4px 0" }, t("section.param.none")));
      sec.params.forEach((p, k) => {
        const names = paramsOf(p.track);
        list.append(h("div", { class: "param" },
          h("select", { "aria-label": t("section.param.track"), onchange: (e) => { p.track = e.target.value; const n = paramsOf(p.track); if (!n.includes(p.param)) p.param = n[0] || ""; touch(); drawParams(); } },
            song.tracks.map((tr) => h("option", { value: tr.id, selected: tr.id === p.track }, addr(tr) + " " + (tr.name || "")))),
          h("select", { "aria-label": t("section.param.param"), onchange: (e) => { p.param = e.target.value; touch(); } },
            names.map((n) => h("option", { value: n, selected: n === p.param }, n))),
          h("input", { type: "number", min: 0, max: 127, value: p.value, "aria-label": t("section.param.value"),
            onchange: (e) => { p.value = Math.max(0, Math.min(127, +e.target.value)); touch(); } }),
          h("button", { class: "btn quiet small", type: "button", "aria-label": t("section.param.remove"),
            onclick: () => { sec.params.splice(k, 1); touch(); drawParams(); } }, "✕")));
      });
    }
    drawParams();
    function move(d) {
      const j = i + d; if (j < 0 || j >= song.sections.length) return;
      [song.sections[i], song.sections[j]] = [song.sections[j], song.sections[i]]; touch(); close();
    }
    const buildBox = h("div", {});
    function drawBuild() { fill(buildBox, buildupEditor(song, sec, drawBuild)); }
    drawBuild();
    return h("form", { class: "dlg", method: "dialog" },
      h("h2", {}, t("section.title")),
      h("label", { class: "field" }, h("span", {}, t("section.name")),
        h("input", { type: "text", value: sec.name, autofocus: true, oninput: (e) => { sec.name = e.target.value; touch(); } })),
      h("div", { class: "checks" },
        h("label", {}, h("input", { type: "checkbox", checked: !!sec.entry, onchange: (e) => { sec.entry = e.target.checked; touch(); } }), t("section.entry")),
        h("label", {}, h("input", { type: "checkbox", checked: !!sec.exit, onchange: (e) => { sec.exit = e.target.checked; touch(); } }), t("section.exit"))),
      noteField(t("section.note"), sec.note, (v) => { sec.note = v; touch(); }),
      h("div", { class: "field" }, h("span", {}, t("section.params")), list,
        song.tracks.length ? h("button", { class: "btn small", type: "button", style: "justify-self:start", onclick: () => {
          const tr = song.tracks[0];
          sec.params.push({ track: tr.id, param: paramsOf(tr.id)[0] || "", value: 64 }); touch(); drawParams();
        } }, "+ " + t("section.param.add")) : null),
      h("fieldset", {}, h("legend", {}, t("buildup.title")), buildBox),
      h("div", { class: "dlg-actions" },
        h("div", { class: "right" },
          h("button", { class: "btn quiet small", type: "button", disabled: i === 0, onclick: () => move(-1) }, "↑ " + t("section.left")),
          h("button", { class: "btn quiet small", type: "button", disabled: i === song.sections.length - 1, onclick: () => move(1) }, "↓ " + t("section.right"))),
        h("div", { class: "right" },
          h("button", { class: "btn danger", type: "button", onclick: () => deleteSection(song, i, () => editSection(song, i)) }, t("section.delete")),
          h("button", { class: "btn primary", type: "submit" }, t("btn.done")))),
    );
  });
}

// ---------- parameters, macros, build-ups ----------
// A parameter is { device, track, param }: param is a name of the device's CC table,
// or "cc<n>" for a CC the table does not list. norns sends it on the track's channel.
// songs: whose track names label the tracks (one song in a section, all of them for
// the project: a track can hold different parts from song to song)
function trackLabel(songs, device, n) {
  const names = [...new Set(songs.flatMap((s) => s.tracks.filter((x) => x.device === device && x.track === n && x.name).map((x) => x.name)))];
  if (!names.length) return t("macro.trackn", { n });
  const txt = names.join(" / ");
  return n + " · " + (txt.length > 28 ? txt.slice(0, 27) + "…" : txt);
}
function paramPicker(o, redraw, songs) {
  const devices = categoryDevices(S.project.category).map((u) => u.id);
  if (!o.device) o.device = devices[0] || "";
  const d = dev(o.device);
  const names = Object.keys(d.params || {}).sort();
  if (!o.param) o.param = names[0] || "cc1";
  const custom = /^cc\d+$/.test(o.param);
  const devSel = h("select", { "aria-label": t("macro.device"), onchange: (e) => {
    o.device = e.target.value;
    const nd = dev(o.device);
    if (!/^cc\d+$/.test(o.param) && !(o.param in (nd.params || {}))) o.param = Object.keys(nd.params || {}).sort()[0] || "cc1";
    if ((o.track || 1) > nd.tracks) o.track = 1;
    touch(); redraw();
  } }, [...new Set([...devices, o.device])].filter(Boolean).map((id) => h("option", { value: id, selected: id === o.device }, id)));
  const perTrack = d.addressing === "channel_per_track";
  const trSel = perTrack ? h("select", { "aria-label": t("macro.track"), onchange: (e) => { o.track = +e.target.value; touch(); } },
    Array.from({ length: d.tracks || 1 }, (_, k) => h("option", { value: k + 1, selected: k + 1 === (o.track || 1) }, trackLabel(songs || [], o.device, k + 1))))
    : h("span", { class: "hint" }, t("macro.channel", { n: d.channel || 1 }));
  const parSel = h("select", { "aria-label": t("macro.param"), onchange: (e) => {
    o.param = e.target.value === "__cc" ? "cc" + ((d.params || {})[o.param] ?? 1) : e.target.value; touch(); redraw();
  } }, names.map((n) => h("option", { value: n, selected: n === o.param }, n + " · " + d.params[n])),
    h("option", { value: "__cc", selected: custom }, t("macro.othercc")));
  const ccIn = custom ? h("input", { type: "number", min: 0, max: 127, value: +o.param.slice(2), "aria-label": "CC", class: "num",
    onchange: (e) => { o.param = "cc" + Math.max(0, Math.min(127, +e.target.value || 0)); e.target.value = o.param.slice(2); touch(); } }) : null;
  return [devSel, trSel, parSel, ccIn];
}
function num127(obj, key, label, dflt) {
  return h("label", { class: "mini-field" }, h("span", {}, label), h("input", { type: "number", min: 0, max: 127, value: obj[key] ?? dflt, class: "num",
    onchange: (e) => { obj[key] = Math.max(0, Math.min(127, parseInt(e.target.value, 10) || 0)); e.target.value = obj[key]; touch(); } }));
}

// macros a section can use: its own, then its song's, then the project's. Without a
// section, a song's (song given) then the project's.
const songOf = (sec) => sec && S.project.songs.find((s) => s.sections.includes(sec));
function macrosFor(sec, song) {
  song = song || songOf(sec);
  return [...(sec ? (sec.macros || []).map((m) => ({ m, scope: "section" })) : []),
          ...(song ? (song.macros || []).map((m) => ({ m, scope: "song" })) : []),
          ...(S.project.macros || []).map((m) => ({ m, scope: "project" }))];
}
function findMacro(sec, id, song) { const f = macrosFor(sec, song).find((x) => x.m.id === id); return f && f.m; }
function macroScope(sec, id, song) { const f = macrosFor(sec, song).find((x) => x.m.id === id); return f && f.scope; }
// macros to pick from, grouped: this section's, the song's, then the project's
function macroGroups(sec, song) {
  const list = macrosFor(sec, song);
  return ["section", "song", "project"].map((sc) => {
    const ms = list.filter((x) => x.scope === sc);
    return ms.length ? h("optgroup", { label: t("macro.group." + sc) }, ms.map(({ m }) => h("option", { value: m.id }, m.name || "?"))) : null;
  });
}
function scopeTag(sc, inherited) {
  return h("span", { class: "scope-tag scope-" + sc }, t("scope." + sc) + (inherited ? " · " + t("scope.inherited") : ""));
}

// the build-up block of the section dialog
const BUILD_BARS = [4, 8, 16, 32], STOP_BARS = [0, 1, 2, 4, 8], CURVES = ["linear", "in", "out"];
function buildupEditor(song, sec, redraw) {
  const b = sec.buildup;
  const on = h("label", {}, h("input", { type: "checkbox", checked: !!b, onchange: (e) => {
    if (e.target.checked) {
      const next = song.sections[song.sections.indexOf(sec) + 1];
      sec.buildup = { bars: 8, target: next ? next.id : "", stop: 0, reset: true, lanes: [] };
    } else delete sec.buildup;
    touch(); redraw();
  } }), t("buildup.on"));
  if (!b) return [h("div", { class: "checks" }, on), h("p", { class: "hint", style: "margin:0" }, t("buildup.help"))];
  b.lanes = b.lanes || [];
  const sel = (label, value, options, set) => h("label", { class: "field" }, h("span", {}, label),
    h("select", { onchange: (e) => { set(e.target.value); touch(); redraw(); } },
      options.map(([v, l]) => h("option", { value: v, selected: String(v) === String(value) }, l))));
  // what rises, by machine, then macros before parameters. A macro belongs to the machine
  // all its targets are on; one spread over several machines (or with none) goes last.
  const MULTI = "";
  const macroDevice = (m) => { const ds = new Set((m.targets || []).map((tg) => tg.device)); return ds.size === 1 ? [...ds][0] : MULTI; };
  const macros = macrosFor(sec);
  const macrosOf = (d) => macros.filter(({ m }) => macroDevice(m) === d);
  const laneDevice = (lane) => { if (!lane.macro) return lane.device || MULTI; const m = findMacro(sec, lane.macro); return m ? macroDevice(m) : MULTI; };
  const ends = (lane, k) => [num127(lane, "from", t("buildup.from"), 0), num127(lane, "to", t("buildup.to"), 127),
    h("select", { "aria-label": t("buildup.curve"), onchange: (e) => { lane.curve = e.target.value; touch(); } },
      CURVES.map((c) => h("option", { value: c, selected: c === (lane.curve || "linear") }, t("curve." + c)))),
    h("button", { class: "btn quiet small", type: "button", "aria-label": t("section.param.remove"), onclick: () => { b.lanes.splice(k, 1); touch(); redraw(); } }, "✕")];
  const macroLane = (lane, k, d) => {
    const choices = macrosOf(d);
    if (!choices.some(({ m }) => m.id === lane.macro)) choices.push({ m: findMacro(sec, lane.macro) || { id: lane.macro, name: "?" }, scope: macroScope(sec, lane.macro) || "project" });
    const src = h("select", { "aria-label": t("buildup.lane.macro"), onchange: (e) => { lane.macro = e.target.value; touch(); redraw(); } },
      ["section", "song", "project"].map((sc) => { const ms = choices.filter((x) => x.scope === sc);
        return ms.length ? h("optgroup", { label: t("macro.group." + sc) }, ms.map(({ m }) => h("option", { value: m.id, selected: m.id === lane.macro }, m.name || "?"))) : null; }));
    return h("div", { class: "lane" }, src, ...ends(lane, k));
  };
  // the machine is the group's: no machine choice on a parameter lane
  const paramLane = (lane, k) => h("div", { class: "lane" }, ...paramPicker(lane, redraw, [song]).slice(1), ...ends(lane, k));
  const setup = categoryDevices(S.project.category).map((u) => u.id);
  for (const lane of b.lanes) if (!lane.macro && !lane.device) lane.device = setup[0] || "";
  const devices = [...new Set([...setup, ...b.lanes.map(laneDevice).filter(Boolean)])];
  const add = (lane) => { b.lanes.push({ ...lane, from: 0, to: 127, curve: "linear" }); touch(); redraw(); };
  const part = (title, lanes, button) => h("div", { class: "bu-part" },
    h("div", { class: "bu-part-head" }, h("span", {}, title), button), lanes);
  const group = (d) => {
    const mine = b.lanes.map((lane, k) => [lane, k]).filter(([lane]) => laneDevice(lane) === d);
    const ms = mine.filter(([lane]) => lane.macro), ps = mine.filter(([lane]) => !lane.macro);
    const free = macrosOf(d);
    const parts = [
      free.length || ms.length ? part(t("buildup.macros"), ms.map(([lane, k]) => macroLane(lane, k, d)),
        free.length ? h("button", { class: "btn quiet small", type: "button", onclick: () => add({ macro: free[0].m.id }) }, "+ " + t("buildup.addmacro")) : null) : null,
      d !== MULTI ? part(t("buildup.params"), ps.map(([lane, k]) => paramLane(lane, k)),
        h("button", { class: "btn quiet small", type: "button", onclick: () => add({ device: d }) }, "+ " + t("buildup.addparam"))) : null,
    ].filter(Boolean);
    if (!parts.length) return null;
    const name = d === MULTI ? t("buildup.multi") : (dev(d).name && dev(d).name !== d ? d + " · " + dev(d).name : d);
    return h("section", { class: "bu-device" + (mine.length ? "" : " empty") }, h("h4", {}, name), parts);
  };
  const groups = [...devices.map(group), group(MULTI)].filter(Boolean);
  return [
    h("div", { class: "checks" }, on),
    h("div", { class: "field-row" },
      sel(t("buildup.bars"), b.bars, BUILD_BARS.map((n) => [n, t("buildup.nbars", { n })]), (v) => { b.bars = +v; }),
      sel(t("buildup.target"), b.target || "", [["", t("buildup.notarget")], ...song.sections.filter((x) => x !== sec).map((x) => [x.id, x.name])], (v) => { b.target = v; }),
      sel(t("buildup.stop"), b.stop || 0, STOP_BARS.map((n) => [n, n ? t("buildup.nbars", { n }) : t("buildup.nostop")]), (v) => { b.stop = +v; })),
    h("label", { class: "checks" }, h("input", { type: "checkbox", checked: b.reset !== false, onchange: (e) => { b.reset = e.target.checked; touch(); } }), t("buildup.reset")),
    h("div", { class: "field" }, h("span", {}, t("buildup.lanes")),
      b.lanes.length ? null : h("p", { class: "hint", style: "margin:0" }, t("buildup.nolanes")),
      groups),
    h("p", { class: "hint", style: "margin:0" }, t(b.stop ? "buildup.stop.help" : "buildup.drop.help")),
  ];
}

// macro presets, shared by every project (macros.json)
async function loadPresets() {
  try { return (await api("GET", "macros")).presets || {}; } catch (e) { return {}; }
}
async function savePresets(presets) {
  try { await api("PUT", "macros", { version: 1, presets }); return true; } catch (e) { alert(errText(e)); return false; }
}
// copies with fresh ids; returns old id -> new id
function addCopies(list, macros) {
  const ids = {};
  for (const m of macros) {
    const c = JSON.parse(JSON.stringify(m));
    ids[m.id] = c.id = uid();
    list.push(c);
  }
  return ids;
}

// the macros page: the project's, a song's, or a section's. Slots cascade: a song
// overrides the project's slots it sets, a section the song's.
async function viewMacros(songId, secId) {
  const P = S.project;
  P.macros = P.macros || []; P.slots = P.slots || {};
  const song = songId && P.songs.find((s) => s.id === songId);
  const sec = song && secId && song.sections.find((x) => x.id === secId);
  if ((songId && !song) || (secId && !sec)) return mount(h("p", { class: "banner" }, t("song.notfound")));
  const level = sec ? "section" : song ? "song" : "project";
  const scope = sec || song || P;
  scope.macros = scope.macros || []; scope.slots = scope.slots || {};
  const projectCrumb = [{ label: t("nav.projects"), href: "#/" }, { label: P.name, href: link.project(P.category, P.name) }];
  crumbs(level === "section" ? [...projectCrumb, { label: song.title, href: link.song(P.category, P.name, song.id) }, { label: sec.name + " · " + t("section.macros") }]
       : level === "song" ? [...projectCrumb, { label: song.title, href: link.song(P.category, P.name, song.id) }, { label: t("song.macros.crumb") }]
       : [...projectCrumb, { label: t("macros.title") }]);
  if (!S.dirty && !S.conflict) setSave("saved");
  let presets = await loadPresets();

  const slotBox = h("div", { class: "slots" }), listBox = h("div", {}), presetBox = h("div", {}), takeBox = h("div", {});
  const projectSlot = (k) => P.slots[k] ? findMacro(null, P.slots[k]) : null;
  const songSlot = (k) => { const o = song.slots ? song.slots[k] : undefined; return o === undefined ? projectSlot(k) : (o ? findMacro(null, o, song) : null); };
  // what the level above gives this slot
  const inherited = (k) => level === "section" ? songSlot(k) : level === "song" ? projectSlot(k) : null;
  const effective = (k) => { if (level === "project") return projectSlot(k); const o = scope.slots[k]; return o === undefined ? inherited(k) : (o ? findMacro(sec, o, song) : null); };
  const scopeOf = (m) => { const f = macrosFor(sec, song).find((x) => x.m === m); return f ? f.scope : "project"; };
  const freeSlot = () => { for (let k = 1; k <= SLOTS; k++) if (!effective(String(k))) return String(k); };
  function drawAll() { drawSlots(); drawList(); drawPresets(); drawTake(); }

  function drawSlots() {
    fill(slotBox, Array.from({ length: SLOTS }, (_, i) => {
      const k = String(i + 1);
      const own = scope.slots[k];
      const inh = inherited(k);
      const value = level !== "project" ? (own === undefined ? "__inherit" : own) : (own || "");
      const opts = [];
      if (level !== "project") opts.push(h("option", { value: "__inherit" }, inh ? t("slot.inherit." + level, { name: inh.name }) : t("slot.inherit." + level + ".none")));
      opts.push(h("option", { value: "" }, t("slot.empty")));
      opts.push(...macroGroups(sec, song).filter(Boolean));
      const select = h("select", { "aria-label": t("slot.n", { n: k }), onchange: (e) => {
        const v = e.target.value;
        if (level !== "project") { if (v === "__inherit") delete scope.slots[k]; else scope.slots[k] = v; }
        else if (v) P.slots[k] = v; else delete P.slots[k];
        touch(); drawSlots();
      } }, opts);
      select.value = value;
      const m = effective(k);
      const sc = m && scopeOf(m);
      const mine = level === "project" || own !== undefined;
      return h("div", { class: "slot" + (m ? " set scope-" + sc : "") + (level !== "project" && own !== undefined ? " own" : "") },
        h("span", { class: "slot-n" }, k), h("strong", { class: "slot-name" }, m ? m.name || "?" : "—"), select,
        m ? scopeTag(sc, !mine) : null);
    }));
  }

  function forget(id) {
    const clean = (x) => {
      for (const k in x.slots || {}) if (x.slots[k] === id) delete x.slots[k];
      if (x.buildup) x.buildup.lanes = (x.buildup.lanes || []).filter((l) => l.macro !== id);
    };
    clean(scope);
    // also where the levels below point at it (unless they have their own of that id)
    const shadows = (x) => (x.macros || []).some((m) => m.id === id);
    const below = (sg) => sg.sections.forEach((x) => { if (!shadows(x)) clean(x); });
    if (level === "song") below(song);
    if (level === "project") P.songs.forEach((sg) => { if (!shadows(sg)) { clean(sg); below(sg); } });
  }
  function drawList() {
    fill(listBox, scope.macros.length ? scope.macros.map((m, i) => {
      m.targets = m.targets || [];
      return h("section", { class: "plate macro scope-" + level },
        h("div", { class: "macro-head" }, scopeTag(level),
          h("input", { type: "text", class: "macro-name", value: m.name || "", placeholder: t("macro.name"), "aria-label": t("macro.name"),
            oninput: (e) => { m.name = e.target.value; touch(); }, onchange: drawSlots }),
          h("span", { class: "facts" }, (() => { const ks = Object.keys(scope.slots).filter((k) => scope.slots[k] === m.id); return ks.length ? t("macro.inslots", { slots: ks.join(", ") }) : ""; })()),
          h("button", { class: "btn quiet small", onclick: () => { addCopies(scope.macros, [m]); scope.macros.at(-1).name = t("project.copyof", { name: m.name }); touch(); drawAll(); } }, t("project.duplicate")),
          h("button", { class: "btn quiet small danger", onclick: () => confirmDialog({ title: t("confirm.delete"), ok: t("projects.delete"), text: t("macro.delete.confirm", { name: m.name || "?" }),
            onOk: () => { scope.macros.splice(scope.macros.indexOf(m), 1); forget(m.id); touch(); } }) }, t("project.delete"))),
        m.targets.length ? m.targets.map((tg, k) => h("div", { class: "lane" }, paramPicker(tg, drawList, song ? [song] : P.songs),
          num127(tg, "min", t("macro.min"), 0), num127(tg, "max", t("macro.max"), 127),
          h("button", { class: "btn quiet small", type: "button", "aria-label": t("section.param.remove"), onclick: () => { m.targets.splice(k, 1); touch(); drawList(); } }, "✕")))
          : h("p", { class: "empty", style: "padding:4px 0" }, t("macro.notargets")),
        h("button", { class: "btn small", type: "button", onclick: () => {
          const last = m.targets.at(-1);
          m.targets.push(last ? { ...last, min: 0, max: 127 } : { min: 0, max: 127 }); touch(); drawList();
        } }, "+ " + t("macro.addtarget")));
    }) : h("p", { class: "empty plate" }, t("macros.empty")));
  }
  function addMacro() {
    const m = { id: uid(), name: t("macro.default", { n: scope.macros.length + 1 }), targets: [] };
    scope.macros.push(m);
    const k = freeSlot(); if (k) scope.slots[k] = m.id;
    touch(); drawAll();
  }
  // several presets can be added one after the other: their macros add up
  function addFrom(macros) {
    const ids = addCopies(scope.macros, macros);
    for (const m of macros) { const k = freeSlot(); if (!k) break; scope.slots[k] = ids[m.id]; }
    touch(); drawAll();
  }
  function drawPresets() {
    const names = Object.keys(presets).sort();
    const pick = h("select", { "aria-label": t("preset.pick") }, names.map((n) => h("option", { value: n }, n + " (" + presets[n].length + ")")));
    fill(presetBox,
      names.length ? h("div", { class: "inline-form", style: "margin:0" }, pick,
        h("button", { class: "btn", onclick: () => pick.value && addFrom(presets[pick.value]) }, t("preset.add")),
        h("button", { class: "btn quiet small danger", onclick: () => {
          const name = pick.value;
          if (name) confirmDialog({ title: t("confirm.delete"), ok: t("projects.delete"), text: t("preset.delete.confirm", { name }), onOk: async () => { delete presets[name]; await savePresets(presets); } });
        } }, t("project.delete"))) : h("p", { class: "hint", style: "margin:0" }, t("preset.none")),
      h("div", { class: "inline-form", style: "margin:8px 0 0" },
        h("button", { class: "btn small", disabled: !scope.macros.length, onclick: async () => {
          const name = (prompt(t("preset.save.prompt"), sec ? sec.name : song ? song.title : P.name) || "").trim();
          if (!name) return;
          const save = async () => {
            presets = await loadPresets();
            presets[name] = JSON.parse(JSON.stringify(scope.macros));
            if (await savePresets(presets)) drawPresets();
          };
          if (presets[name]) confirmDialog({ title: t("confirm.replace"), ok: t("btn.replace"), text: t("preset.overwrite", { name }), onOk: save });
          else save();
        } }, t("preset.save"))),
      h("p", { class: "hint", style: "margin:6px 0 0" }, t("preset.help")));
  }
  // take the macros of another section (and its own slots where this one has none)
  function drawTake() {
    if (!sec) return fill(takeBox);
    const others = [];
    P.songs.forEach((s) => s.sections.forEach((x) => {
      if (x !== sec && ((x.macros || []).length || Object.keys(x.slots || {}).length)) others.push({ s, x });
    }));
    const pick = h("select", { "aria-label": t("take.pick") }, others.map(({ s, x }, k) => h("option", { value: k }, s.title + " · " + x.name)));
    fill(takeBox, others.length ? h("div", { class: "inline-form", style: "margin:0" }, pick, h("button", { class: "btn", onclick: () => {
      const { x } = others[+pick.value];
      const ids = addCopies(sec.macros, x.macros || []);
      for (const [k, v] of Object.entries(x.slots || {})) if (sec.slots[k] === undefined) sec.slots[k] = v in ids ? ids[v] : v;
      touch(); drawAll();
    } }, t("take.go"))) : h("p", { class: "hint", style: "margin:0" }, t("take.none")));
  }
  drawAll();
  // the macros of the levels above, usable here
  const above = macrosFor(null, level === "section" ? song : null).filter((x) => level !== "project" && x.scope !== level);
  mount(
    conflictBanner(),
    h("h1", { class: "page-title" }, level === "section" ? t("macros.section.title", { name: sec.name })
      : level === "song" ? t("macros.song.title", { name: song.title }) : t("macros.title")),
    h("p", { class: "sub" }, t(level === "project" ? "macros.intro" : "macros." + level + ".intro")),
    h("h2", { class: "group-title" }, t("slots.title")),
    h("p", { class: "hint" }, t(level === "project" ? "slots.help" : "slots." + level + ".help")),
    slotBox,
    h("h2", { class: "group-title" }, level === "project" ? t("macros.list") : t("macros." + level + ".own")),
    level !== "project" ? h("p", { class: "hint" }, t("macros." + level + ".ownhelp"), " ",
      level === "section" ? [h("a", { href: link.songMacros(P.category, P.name, song.id) }, t("macros.song.link")), " · "] : null,
      h("a", { href: link.macros(P.category, P.name) }, t("macros.project.link"))) : null,
    listBox,
    above.length ? h("div", { class: "available" }, h("span", { class: "hint" }, t("macros." + level + ".available")),
      above.map(({ m, scope: sc }) => h("span", { class: "chip scope-" + sc }, m.name || "?"))) : null,
    h("div", { class: "inline-form" }, h("button", { class: "btn primary", onclick: addMacro }, "+ " + t("macro.add"))),
    sec ? [h("h2", { class: "group-title" }, t("take.title")), h("div", { class: "plate settings" }, takeBox)] : null,
    h("h2", { class: "group-title" }, t("preset.title")),
    h("div", { class: "plate settings" }, presetBox),
  );
}

// ---------- wiring: the MIDI cables of a setup ----------
// A setup says which devices are on USB (norns or the computer reaches them) and the DIN
// cables between devices, extras included (devices without a profile, e.g. an effect
// that only follows the clock). A cable carries what its source sends: from an OUT the
// device's own messages, plus what it receives if it echoes its input (soft thru); from
// a THRU, what the device receives.
function wireNodes(setup) {
  return [...setup.devices.map((u) => ({ id: u.id, label: u.id, profile: dev(u.id), usb: u.usb !== false, clock: u.clock || "none" })),
    ...(setup.extras || []).map((e) => ({ id: e.id, label: e.name || e.id, extra: true, soft: !!e.soft_thru }))];
}
// channels a device sends and listens on: its tracks' channels and its pattern channel
function deviceChannels(p) {
  const out = new Set();
  if (p.addressing === "channel_per_track") for (let i = 1; i <= Math.min(p.tracks, 16); i++) out.add(i);
  else if (p.channel) out.add(p.channel);
  if (p.pattern && p.pattern.mode === "program_change" && p.pattern.channel) out.add(p.pattern.channel);
  return out;
}
const chanList = (set) => {
  const a = [...set].sort((x, y) => x - y), parts = [];
  for (let i = 0; i < a.length;) {
    let j = i; while (j + 1 < a.length && a[j + 1] === a[j] + 1) j++;
    parts.push(j - i >= 2 ? a[i] + "–" + a[j] : a.slice(i, j + 1).join(", "));
    i = j + 1;
  }
  return parts.join(", ");
};
// what reaches each device's MIDI IN, and what goes wrong: { recv, loop, clockDin, issues, sheet }
function wiringReport(setup, ports) {
  const nodes = wireNodes(setup), cables = setup.cables || [];
  const byId = Object.fromEntries(nodes.map((n) => [n.id, n]));
  const soft = (id) => byId[id] && (byId[id].extra ? byId[id].soft : !!byId[id].profile.soft_thru);
  const recv = Object.fromEntries(nodes.map((n) => [n.id, new Set()]));
  for (let changed = true; changed;) {
    changed = false;
    for (const k of cables) {
      if (!recv[k.from] || !recv[k.to]) continue;
      const carried = k.port === "out" ? [k.from] : [];
      if (k.port === "thru" || soft(k.from)) carried.push(...recv[k.from]);
      for (const x of carried) if (!recv[k.to].has(x)) { recv[k.to].add(x); changed = true; }
    }
  }
  const master = nodes.find((n) => !n.extra && n.clock === "master");
  // a device whose messages come back to it, and the devices on the way back
  const reach = (from) => {   // devices reached by cables from this one
    const seen = new Set([from]);
    for (let grew = true; grew;) { grew = false; for (const k of cables) if (seen.has(k.from) && !seen.has(k.to)) { seen.add(k.to); grew = true; } }
    return seen;
  };
  const looped = nodes.filter((n) => recv[n.id].has(n.id)).map((n) => n.id);
  const loopOf = (l) => nodes.filter((m) => m.id === l || (recv[m.id].has(l) && reach(m.id).has(l))).map((m) => m.id);
  const loop = new Set(looped.flatMap(loopOf));
  const clockDin = (n) => !!master && n.id !== master.id && recv[n.id].has(master.id);
  const dinIn = (id) => cables.some((k) => k.to === id);
  const dinOut = (id) => cables.some((k) => k.from === id && k.port === "out");
  const issues = [];   // { level: "error" | "warn" | "info", text }
  const taken = (key, list) => list.filter((x) => x === key).length > 1;
  const ins = cables.map((k) => k.to), outs = cables.map((k) => k.from + "|" + k.port);
  for (const id of new Set(ins)) if (taken(id, ins)) issues.push({ level: "error", socket: true, text: t("wire.socket.in", { id: byId[id] ? byId[id].label : id }) });
  for (const o of new Set(outs)) if (taken(o, outs)) { const [id, port] = o.split("|"); issues.push({ level: "error", socket: true, text: t("wire.socket.out", { id: byId[id] ? byId[id].label : id, port: port.toUpperCase() }) }); }
  for (const k of cables) if (k.from === k.to) issues.push({ level: "error", socket: true, text: t("wire.self", { id: byId[k.from] ? byId[k.from].label : k.from }) });
  for (const id of looped) issues.push({ level: "error", text: t("wire.loop", { id: byId[id].label, via: loopOf(id).map((m) => byId[m].label).join(", ") }) });
  for (const n of nodes) {
    const thru = cables.find((k) => k.from === n.id && k.port === "thru");
    if (thru && !recv[n.id].size) issues.push({ level: "warn", text: t("wire.thru.empty", { id: n.label, to: byId[thru.to] ? byId[thru.to].label : thru.to }) });
    if (n.extra) {
      if (master && clockDin(n)) issues.push({ level: "info", text: t("wire.extra.clock", { id: n.label, master: master.label }) });
      else if (dinIn(n.id)) issues.push({ level: "warn", text: t("wire.extra.noclock", { id: n.label }) });
      continue;
    }
    if (!n.usb) {
      issues.push({ level: "warn", text: t("wire.nousb", { id: n.label }) });
      if (n.clock === "follower" && !clockDin(n)) issues.push({ level: "error", text: t("wire.noclock", { id: n.label }) });
    }
    if (clockDin(n) && n.clock === "follower" && n.usb) issues.push({ level: "info", text: t("wire.clock.din", { id: n.label, master: master.label }) });
    if (clockDin(n) && n.clock === "none") issues.push({ level: "warn", text: t("wire.clock.unwanted", { id: n.label, master: master.label }) });
    // a device's channels reaching another device that listens on them
    for (const s of recv[n.id]) {
      if (s === n.id || byId[s].extra) continue;
      const both = [...deviceChannels(byId[s].profile)].filter((ch) => deviceChannels(n.profile).has(ch));
      if (both.length) issues.push({ level: "warn", text: t("wire.channels", { from: s, to: n.label, ch: chanList(new Set(both)) }) });
    }
  }
  // one device per USB port
  const onUsb = nodes.filter((n) => !n.extra && n.usb && n.profile.port_match);
  for (let i = 0; i < onUsb.length; i++) for (let j = i + 1; j < onUsb.length; j++) {
    const a = onUsb[i].profile.port_match, b = onUsb[j].profile.port_match;
    if (a.includes(b) || b.includes(a) || (ports || []).some((p) => p.includes(a) && p.includes(b)))
      issues.push({ level: "error", text: t("wire.sameport", { a: onUsb[i].id, b: onUsb[j].id }) });
  }
  // what to set on each device
  const sheet = nodes.map((n) => {
    if (n.extra) return { id: n.label, lines: [clockDin(n) ? t("wire.sheet.extra.follow", { master: master.label }) : t("wire.sheet.extra.none")] };
    const pair = (usb, din) => usb && din ? "MIDI+USB" : din ? "MIDI" : usb ? "USB" : t("wire.sheet.disabled");
    const lines = [
      t("wire.sheet.in", { v: pair(n.usb, dinIn(n.id)) }),
      t("wire.sheet.out", { v: pair(n.usb, dinOut(n.id)) }),
    ];
    if (n.clock === "master") lines.push(t("wire.sheet.master"));
    else if (n.clock === "follower") lines.push(t("wire.sheet.follow", { via: clockDin(n) ? t("wire.via.din", { master: master.label }) : t("wire.via.usb") }));
    else lines.push(t("wire.sheet.noclock"));
    return { id: n.id, lines };
  });
  return { nodes, recv, loop, clockDin, issues, sheet };
}
// the rig drawn: host on top, devices below, USB down, DIN cables as arcs underneath
function wiringSvg(setup, rep) {
  const nodes = rep.nodes, cables = setup.cables || [], n = Math.max(nodes.length, 1);
  const W = Math.max(520, n * 140 + 40), step = (W - 40) / n, bw = Math.min(120, step - 16), by = 96, bh = 40;
  const cx = Object.fromEntries(nodes.map((d, i) => [d.id, 20 + step * i + step / 2]));
  const depth = (i) => 34 + i * 20, H = by + bh + 0.75 * depth(Math.max(cables.length - 1, 0)) + 30;
  const host = S.live ? t("wire.host.desktop") : t("wire.host");
  let s = `<svg class="diagram wiring" viewBox="0 0 ${W} ${H}" width="${W}" role="img" aria-label="${esc(t("wire.title"))}">
    <defs><marker id="w-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="currentColor"/></marker></defs>
    <rect class="w-host" x="${W / 2 - 90}" y="8" width="180" height="34" rx="6"/><text class="w-label" x="${W / 2}" y="30" text-anchor="middle">${esc(host)}</text>`;
  for (const d of nodes) if (!d.extra && d.usb)
    s += `<line class="w-usb" x1="${W / 2}" y1="42" x2="${cx[d.id]}" y2="${by}"/>`;
  cables.forEach((k, i) => {
    if (!(k.from in cx) || !(k.to in cx)) return;
    const x1 = cx[k.from] + (k.port === "thru" ? 14 : -14), x2 = cx[k.to], y = by + bh, d = depth(i);
    const bad = rep.loop.has(k.from) && rep.loop.has(k.to);
    s += `<path class="w-din${bad ? " bad" : ""}" d="M${x1} ${y} C${x1} ${y + d} ${x2} ${y + d} ${x2} ${y + 2}" marker-end="url(#w-arrow)"/>
      <text class="w-port" x="${(x1 + x2) / 2}" y="${y + d * 0.75 + 15}" text-anchor="middle">${k.port === "thru" ? "THRU" : "OUT"}</text>`;
  });
  for (const d of nodes) {
    const cls = "w-dev" + (d.extra ? " extra" : "") + (rep.loop.has(d.id) ? " bad" : "") + (!d.extra && d.clock === "master" ? " master" : "");
    s += `<rect class="${cls}" x="${cx[d.id] - bw / 2}" y="${by}" width="${bw}" height="${bh}" rx="6"/>
      <text class="w-label" x="${cx[d.id]}" y="${by + 25}" text-anchor="middle">${esc(d.label)}${!d.extra && d.clock === "master" ? " ⏱" : ""}</text>`;
  }
  if (!nodes.length) s += `<text class="w-port" x="${W / 2}" y="${by + 25}" text-anchor="middle">${esc(t("category.nodevices"))}</text>`;
  return s + "</svg>";
}
// the wiring editor of a setup page; change() saves
function wiringEditor(setup, ports, change) {
  const nodes = wireNodes(setup), rep = wiringReport(setup, ports);
  const fig = h("div", { class: "plate wiring-fig" }); fig.innerHTML = wiringSvg(setup, rep);
  const sel = (value, options, onchange) => h("select", { onchange: (e) => onchange(e.target.value) },
    options.map(([v, l]) => h("option", { value: v, selected: v === value }, l)));
  const nodeOpts = nodes.map((x) => [x.id, x.label]);
  const freeCable = () => {
    for (const a of nodes) for (const port of ["out", "thru"]) {
      if (setup.cables.some((k) => k.from === a.id && k.port === port)) continue;
      const b = nodes.find((x) => x.id !== a.id && !setup.cables.some((k) => k.to === x.id));
      if (b) return { from: a.id, port, to: b.id };
    }
    return null;
  };
  const order = { error: 0, warn: 1, info: 2 };
  const issues = [...rep.issues].sort((a, b) => order[a.level] - order[b.level]);
  return [
    h("h2", { class: "group-title" }, t("wire.title")),
    h("p", { class: "hint" }, t("wire.intro")),
    fig,
    issues.length ? h("ul", { class: "wire-issues" }, issues.map((x) => h("li", { class: "wire-" + x.level }, x.text)))
      : h("p", { class: "hint" }, t("wire.ok")),
    h("fieldset", {}, h("legend", {}, t("wire.links")),
      nodes.filter((x) => !x.extra).map((x) => h("label", { class: "check" },
        h("input", { type: "checkbox", checked: x.usb, onchange: (e) => {
          const u = setup.devices.find((d) => d.id === x.id);
          if (e.target.checked) delete u.usb; else u.usb = false;
          change();
        } }), " ", t("wire.usb", { id: x.id }))),
      setup.extras.map((e, i) => h("div", { class: "inline-form" },
        h("input", { type: "text", value: e.name || "", placeholder: t("wire.extra.name"), "aria-label": t("wire.extra.name"),
          onchange: (ev) => { e.name = ev.target.value.trim(); change(); } }),
        h("label", { class: "check" }, h("input", { type: "checkbox", checked: !!e.soft_thru, onchange: (ev) => { e.soft_thru = ev.target.checked || undefined; change(); } }), " ", t("wire.softthru")),
        h("button", { class: "btn quiet small danger", type: "button", onclick: () => {
          setup.extras.splice(i, 1); setup.cables = setup.cables.filter((k) => k.from !== e.id && k.to !== e.id); change();
        } }, t("category.remove")))),
      h("button", { class: "btn small", type: "button", style: "justify-self:start", onclick: () => {
        let i = 1; while (nodes.some((x) => x.id === "X" + i)) i++;
        setup.extras.push({ id: "X" + i, name: "" }); change();
      } }, "+ " + t("wire.extra.add"))),
    h("fieldset", {}, h("legend", {}, t("wire.cables")),
      setup.cables.length ? null : h("p", { class: "hint" }, t("wire.nocable")),
      setup.cables.map((k, i) => h("div", { class: "inline-form wire-cable" },
        sel(k.from, nodeOpts, (v) => { k.from = v; change(); }),
        sel(k.port, [["out", "OUT"], ["thru", "THRU"]], (v) => { k.port = v; change(); }),
        h("span", {}, "→"),
        sel(k.to, nodeOpts, (v) => { k.to = v; change(); }),
        h("span", { class: "hint" }, "MIDI IN"),
        h("button", { class: "btn quiet small danger", type: "button", "aria-label": t("category.remove"), onclick: () => { setup.cables.splice(i, 1); change(); } }, "✕"))),
      nodes.length > 1 ? h("button", { class: "btn small", type: "button", style: "justify-self:start", onclick: () => {
        const k = freeCable(); if (k) { setup.cables.push(k); change(); }
      } }, "+ " + t("wire.cable.add")) : null),
    h("details", { class: "wire-sheet" }, h("summary", {}, t("wire.sheet")),
      h("p", { class: "hint" }, t("wire.sheet.intro")),
      rep.sheet.map((x) => h("div", { class: "g-card" }, h("strong", {}, x.id), x.lines.map((l) => h("span", {}, l))))),
  ];
}
// cables only between the setup's devices and extras (a removed device takes its cables)
function cleanWiring(setup) {
  setup.extras = setup.extras || [];
  const ids = new Set([...setup.devices.map((u) => u.id), ...setup.extras.map((e) => e.id)]);
  setup.cables = (setup.cables || []).filter((k) => ids.has(k.from) && ids.has(k.to));
  return setup;
}

// ---------- view: category (the devices a category plays with) ----------
const CLOCKS = ["master", "follower", "none"];
async function saveCategories() {
  setSave("saving");
  try { await api("PUT", "categories", { version: 1, categories: S.categories }); setSave("saved"); }
  catch (e) { setSave("failed"); alert(errText(e)); }
}
async function viewCategory(c) {
  crumbs([{ label: t("nav.projects"), href: "#/" }, { label: t("setup.named", { name: c }) }]);
  setSave("");
  let list = [];
  try { list = (await api("GET", "projects")).filter((p) => p.category === c); } catch (e) { return showError(e); }
  let ports = [];
  try { ports = await api("GET", "midi/ports"); } catch (e) { /* not on norns */ }
  // editing starts from what the setup uses now (the whole library if never set)
  const used = categoryDevices(c).map((u) => ({ ...u }));
  const entry = S.categories[c] || {};
  const wiring = { devices: used, extras: JSON.parse(JSON.stringify(entry.extras || [])), cables: JSON.parse(JSON.stringify(entry.cables || [])) };
  const others = () => S.deviceOrder.filter((id) => !used.some((u) => u.id === id));
  const box = h("div", {});
  function commit() {
    // one master at most: the last one chosen wins
    cleanWiring(wiring);
    // a cable on a socket already taken is shown, not saved, until it is fixed
    if (!wiringReport(wiring, ports).issues.some((x) => x.socket)) {
      S.categories[c] = { devices: used.map((u) => ({ id: u.id, clock: u.clock, ...(u.usb === false ? { usb: false } : {}) })),
        extras: wiring.extras.map((e) => ({ id: e.id, name: e.name || "", ...(e.soft_thru ? { soft_thru: true } : {}) })),
        cables: wiring.cables.map((k) => ({ from: k.from, port: k.port, to: k.to })) };
      saveCategories();
    }
    draw();
  }
  function draw() {
    fill(box,
      used.length ? h("ul", { class: "rows plate" }, used.map((u, i) => h("li", {},
        h("span", { class: "main-link" }, h("strong", {}, u.id), " ", dev(u.id).name || ""),
        h("label", { class: "readout inline" }, h("span", {}, t("category.clock")),
          h("select", { onchange: (e) => {
            if (e.target.value === "master") used.forEach((o) => { if (o.clock === "master") o.clock = "follower"; });
            u.clock = e.target.value; commit();
          } }, CLOCKS.map((k) => h("option", { value: k, selected: k === (u.clock || "none") }, t("clock." + k))))),
        h("button", { class: "btn quiet small", disabled: i === 0, "aria-label": t("project.up"), onclick: () => { [used[i - 1], used[i]] = [used[i], used[i - 1]]; commit(); } }, "↑"),
        h("button", { class: "btn quiet small", disabled: i === used.length - 1, "aria-label": t("project.down"), onclick: () => { [used[i + 1], used[i]] = [used[i], used[i + 1]]; commit(); } }, "↓"),
        h("button", { class: "btn quiet small danger", onclick: () => { used.splice(i, 1); commit(); } }, t("category.remove")),
      ))) : h("p", { class: "empty plate" }, t("category.nodevices")),
      used.some((u) => u.clock === "master") ? null : h("p", { class: "warn" }, t("category.nomaster")),
      S.categories[c] ? null : h("p", { class: "hint" }, t("setup.unset.long")),
      others().length ? h("div", { class: "inline-form" }, h("span", { class: "hint" }, t("category.add")),
        others().map((id) => h("button", { class: "btn small", onclick: () => { used.push({ id, clock: dev(id).clock === "master" && !used.some((u) => u.clock === "master") ? "master" : (dev(id).clock === "none" ? "none" : "follower") }); commit(); } },
          "+ " + id + " " + (dev(id).name || "")))) : null,
      h("p", { class: "hint" }, t("category.library"), " ", h("a", { href: "#/machines" }, t("nav.machines"))),
      wiringEditor(wiring, ports, commit),
    );
  }
  draw();
  const rename = () => nameDialog({ title: t("setup.rename"), label: t("setup.name"), value: c, ok: t("projects.rename"), onOk: async (to) => {
    if (to === c) return null;
    try { await api("POST", "category/rename", { category: c, to }); } catch (e) { return errText(e); }
    S.categories = (await api("GET", "categories")).categories || {};
    location.hash = link.category(to);
  } });
  const remove = () => confirmDialog({ title: t("confirm.delete"), ok: t("setup.delete"), text: t("setup.delete.confirm", { name: c }), onOk: async () => {
    try { await api("POST", "category/delete", { category: c }); } catch (e) { return alert(errText(e)); }
    delete S.categories[c];
    location.hash = "#/";
  } });
  mount(
    h("div", { class: "setup-card-head" },
      h("span", { class: "setup-tag" }, t("setup.word")),
      h("h1", { class: "page-title" }, c),
      h("span", { class: "live-spacer" }),
      h("button", { class: "btn quiet small", onclick: rename }, t("projects.rename")),
      list.length ? null : h("button", { class: "btn quiet small danger", onclick: remove }, t("setup.delete"))),
    h("p", { class: "sub" }, t("category.intro")),
    box,
    h("h2", { class: "group-title" }, t("setup.used")),
    list.length ? h("ul", { class: "rows plate" }, list.map((p) => h("li", {},
      h("a", { class: "main-link", href: link.project(p.category, p.name) }, p.name),
      h("span", { class: "facts" }, p.songs === 1 ? t("projects.song") : t("projects.songs", { n: p.songs ?? "?" })))))
      : h("p", { class: "empty plate" }, t("setup.noliveset")),
    list.length ? h("p", { class: "hint" }, t("setup.delete.blocked")) : null,
  );
}

// ---------- view: machines (the device library) ----------
const PARAM_KEY = /^[a-z0-9_]{1,40}$/;
const slug = (s) => s.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "").slice(0, 40);
function blankProfile() {
  return { name: "", port_match: "", clock: "follower", tracks: 8, addressing: "channel_per_track", channel: 1,
    pattern: { mode: "program_change", channel: 16, base: 0, format: { type: "number", first: 1, count: 128 }, switch: "immediate", reloads_on_switch: false },
    mute: { mode: "none", cc: 94, muted: 1, unmuted: 0 }, params: {}, layout: { columns: 8 } };
}
async function saveLibrary() {
  setSave("saving");
  try { await api("PUT", "devices", { version: 1, order: S.deviceOrder, devices: S.devices }); setSave("saved"); return true; }
  catch (e) { setSave("failed"); alert(errText(e)); return false; }
}
async function viewMachines() {
  settingsCrumbs(t("nav.machines"));
  setSave("");
  let usage = {}, cats = Object.keys(S.categories);
  try { usage = await api("GET", "devices/usage"); } catch (e) { /* shown without usage */ }
  try { cats = [...new Set([...cats, ...(await api("GET", "projects")).map((p) => p.category)])]; } catch (e) { /* known ones only */ }
  const inCats = (id) => cats.filter((c) => categoryDevices(c).some((u) => u.id === id));
  async function del(id) {
    const where = [...(usage[id] || []), ...inCats(id).map((c) => t("machines.incategory", { name: c }))];
    if (where.length) return alert(t("machines.inuse", { id, where: where.join("\n") }));
    confirmDialog({ title: t("confirm.delete"), ok: t("projects.delete"), text: t("machines.delete.confirm", { id }), onOk: async () => {
      delete S.devices[id]; S.deviceOrder = S.deviceOrder.filter((x) => x !== id);
      if (await saveLibrary()) viewMachines();
    } });
  }
  function add(from) {
    const p = from ? JSON.parse(JSON.stringify(S.devices[from])) : blankProfile();
    if (from) p.name = t("project.copyof", { name: p.name });
    editMachine(null, p);
  }
  const src = h("select", {}, h("option", { value: "" }, t("machines.blank")), S.deviceOrder.map((id) => h("option", { value: id }, t("machines.copyof", { id }))));
  mount(
    settingsTabs("machines"),
    h("h1", { class: "page-title" }, t("machines.title")),
    h("p", { class: "sub" }, t("machines.intro")),
    S.deviceOrder.length ? h("ul", { class: "rows plate" }, S.deviceOrder.map((id) => {
      const d = dev(id);
      return h("li", {},
        h("a", { class: "main-link", href: "#/machines", onclick: (e) => { e.preventDefault(); editMachine(id, JSON.parse(JSON.stringify(d))); } }, h("strong", {}, id), " ", d.name || ""),
        h("span", { class: "facts" }, t("machines.tracks", { n: d.tracks })),
        h("span", { class: "facts" }, t("machines.params", { n: Object.keys(d.params || {}).length })),
        h("span", { class: "facts" }, inCats(id).join(", ") || t("machines.nocategory")),
        h("button", { class: "btn quiet small", onclick: () => editMachine(id, JSON.parse(JSON.stringify(d))) }, t("machines.edit")),
        h("button", { class: "btn quiet small danger", onclick: () => del(id) }, t("projects.delete")));
    })) : h("p", { class: "empty plate" }, t("machines.empty")),
    h("div", { class: "inline-form" }, src, h("button", { class: "btn primary", onclick: () => add(src.value) }, t("machines.add"))),
  );
}

// minimal CSV reader (quoted fields, doubled quotes)
function parseCSV(text) {
  const rows = []; let row = [], f = "", q = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (q) { if (ch === '"') { if (text[i + 1] === '"') { f += '"'; i++; } else q = false; } else f += ch; }
    else if (ch === '"') q = true;
    else if (ch === ",") { row.push(f); f = ""; }
    else if (ch === "\n" || ch === "\r") { if (ch === "\r" && text[i + 1] === "\n") i++; row.push(f); rows.push(row); row = []; f = ""; }
    else f += ch;
  }
  if (f || row.length) { row.push(f); rows.push(row); }
  const head = rows.shift() || [];
  return rows.filter((r) => r.length > 1).map((r) => Object.fromEntries(head.map((k, i) => [k, r[i] || ""])));
}

// midi.guide (github.com/pencilresearch/midi, CC BY-SA 4.0): one CSV per device.
// Fetched by the browser, so it needs internet on the computer, not on norns.
const MG_API = "https://api.github.com/repos/pencilresearch/midi/contents/";
const MG_RAW = "https://raw.githubusercontent.com/pencilresearch/midi/main/";
async function mgList(path) {
  const r = await fetch(MG_API + path.split("/").map(encodeURIComponent).join("/"));
  if (!r.ok) throw { code: "midiguide" };
  return r.json();
}
function importMidiGuide(p, done) {
  const out = h("div", { class: "mg" });
  const status = h("p", { class: "hint" }, t("mg.loading"));
  const makers = h("select", {}), models = h("select", { disabled: true });
  const go = h("button", { class: "btn small", type: "button", disabled: true }, t("mg.import"));
  out.append(h("div", { class: "inline-form", style: "margin:0" }, makers, models, go), status);
  mgList("").then((list) => {
    fill(makers, h("option", { value: "" }, t("mg.maker")),
      list.filter((x) => x.type === "dir" && !x.name.startsWith(".")).map((x) => h("option", { value: x.name }, x.name)));
    status.textContent = t("mg.source");
  }).catch(() => { status.textContent = t("mg.offline"); });
  makers.onchange = async () => {
    models.disabled = go.disabled = true;
    if (!makers.value) return;
    try {
      const list = await mgList(makers.value);
      models.replaceChildren(...list.filter((x) => x.name.endsWith(".csv") && !x.name.endsWith(".triggers.csv"))
        .map((x) => h("option", { value: x.name }, x.name.slice(0, -4))));
      models.disabled = go.disabled = false;
    } catch (e) { status.textContent = t("mg.offline"); }
  };
  go.onclick = async () => {
    try {
      const r = await fetch(MG_RAW + encodeURIComponent(makers.value) + "/" + encodeURIComponent(models.value));
      if (!r.ok) throw 0;
      const rows = parseCSV(await r.text());
      p.params = p.params || {};
      const taken = new Set(Object.values(p.params).map(Number));
      let added = 0;
      // the track mute (a device can also list a pattern mute); a mute already set stays
      const mutes = rows.filter((r) => /\bmute\b/i.test(r.parameter_name) && !isNaN(parseInt(r.cc_msb, 10)));
      const mute = mutes.find((r) => /track/i.test(r.section + " " + r.parameter_name)) || mutes[0];
      if (mute && p.mute?.mode !== "cc") p.mute = { mode: "cc", cc: parseInt(mute.cc_msb, 10), muted: 1, unmuted: 0 };
      for (const row of rows) {
        const cc = parseInt(row.cc_msb, 10);
        if (isNaN(cc)) continue;
        const name = row.parameter_name || "";
        if (/\bmute\b/i.test(name)) continue;
        if (/\blevel\b/i.test(name) && /track/i.test(row.section + name)) { p.level = { mode: "cc", cc }; continue; }
        const key = slug(name);
        // merge: existing names and CCs stay as they are (sections may already use them)
        if (!key || key in p.params || taken.has(cc)) continue;
        p.params[key] = cc; taken.add(cc); added++;
      }
      if (!p.name) p.name = models.value.slice(0, -4);
      if (!p.port_match) p.port_match = models.value.slice(0, -4);
      p.source = "midi.guide: " + makers.value + "/" + models.value;
      status.textContent = t("mg.done", { n: added });
      done();
    } catch (e) { status.textContent = t("mg.offline"); }
  };
  return out;
}

async function editMachine(id, p) {
  const isNew = id == null;
  let ports = [];
  try { ports = await api("GET", "midi/ports"); } catch (e) { /* not on norns */ }
  p.pattern = p.pattern || { mode: "none" };
  p.pattern.format = p.pattern.format || { type: "number", first: 1, count: 128 };
  p.mute = p.mute || { mode: "none" };
  p.layout = p.layout || { columns: Math.min(p.tracks, 8) };
  p.params = p.params || {};
  openDialog((close) => {
    const num = (obj, key, min, max, attrs) => h("input", { type: "number", min, max, value: obj[key] ?? "", ...(attrs || {}),
      oninput: (e) => { const v = parseInt(e.target.value, 10); if (v >= min && v <= max) obj[key] = v; },
      onchange: (e) => { obj[key] = Math.max(min, Math.min(max, parseInt(e.target.value, 10) || min)); e.target.value = obj[key]; } });
    const field = (label, input, help) => h("label", { class: "field" }, h("span", {}, label), input, help ? h("span", { class: "hint" }, help) : null);
    const idInput = h("input", { type: "text", value: id || "", maxlength: 8, required: true, disabled: !isNew, pattern: "[A-Za-z0-9_\\-]{1,8}" });
    const msg = h("p", { class: "warn", hidden: true });

    const patBox = h("div", {}), fmtBox = h("div", {}), muteBox = h("div", {}), addrBox = h("div", {}), paramBox = h("div", { class: "param-list" });
    function drawAddr() {
      fill(addrBox, p.addressing === "channel_per_track" ? h("p", { class: "hint" }, t("machine.addr.pertrack.help"))
        : field(t("machine.channel"), num(p, "channel", 1, 16)));
    }
    function drawFmt() {
      const f = p.pattern.format;
      fill(fmtBox, h("div", { class: "field-row" },
        field(t("machine.pattern.format"), h("select", { onchange: (e) => {
          p.pattern.format = e.target.value === "banks" ? { type: "banks", banks: "ABCDEFGH", per_bank: 16 } : { type: "number", first: 1, count: 128 };
          drawFmt(); } },
          ["banks", "number"].map((k) => h("option", { value: k, selected: k === f.type }, t("machine.format." + k))))),
        f.type === "banks" ? [
          field(t("machine.banks"), h("input", { type: "text", value: f.banks, oninput: (e) => { f.banks = e.target.value.toUpperCase().replace(/[^A-Z]/g, ""); } })),
          field(t("machine.perbank"), num(f, "per_bank", 1, 128)),
        ] : [field(t("machine.first"), num(f, "first", 0, 1)), field(t("machine.count"), num(f, "count", 1, 128))]));
    }
    function drawPat() {
      const on = p.pattern.mode === "program_change";
      fill(patBox, 
        field(t("machine.pattern"), h("select", { onchange: (e) => { p.pattern.mode = e.target.value; drawPat(); } },
          ["program_change", "none"].map((k) => h("option", { value: k, selected: k === (p.pattern.mode || "none") }, t("machine.pattern." + k))))),
        on ? h("div", { class: "field-row" },
          field(t("machine.pattern.channel"), num(p.pattern, "channel", 1, 16)),
          field(t("machine.pattern.switch"), h("select", { onchange: (e) => { p.pattern.switch = e.target.value; } },
            ["echo", "immediate"].map((k) => h("option", { value: k, selected: k === (p.pattern.switch || "immediate") }, t("machine.switch." + k)))),
            t("machine.pattern.switch.help"))) : null,
        on ? fmtBox : null);
      if (on) drawFmt();
    }
    function drawMute() {
      const on = p.mute.mode === "cc";
      fill(muteBox, h("div", { class: "field-row" },
        field(t("machine.mute"), h("select", { onchange: (e) => { p.mute.mode = e.target.value; if (p.mute.mode === "cc") { p.mute.cc ??= 94; p.mute.muted ??= 1; p.mute.unmuted ??= 0; } drawMute(); } },
          ["cc", "none"].map((k) => h("option", { value: k, selected: k === (p.mute.mode || "none") }, t("machine.mute." + k))))),
        on ? [field("CC", num(p.mute, "cc", 0, 127)), field(t("machine.mute.muted"), num(p.mute, "muted", 0, 127)), field(t("machine.mute.unmuted"), num(p.mute, "unmuted", 0, 127))] : null));
    }
    function drawParams() {
      const keys = Object.keys(p.params).sort((a, b) => p.params[a] - p.params[b]);
      fill(paramBox, 
        keys.length ? null : h("p", { class: "empty", style: "padding:4px 0" }, t("machine.params.none")),
        keys.map((k) => h("div", { class: "param" },
          h("input", { type: "text", value: k, "aria-label": t("machine.param.name"), onchange: (e) => {
            const nk = slug(e.target.value);
            if (!nk || (nk !== k && nk in p.params)) { e.target.value = k; return; }
            const v = p.params[k]; delete p.params[k]; p.params[nk] = v; drawParams();
          } }),
          num(p.params, k, 0, 127, { "aria-label": "CC" }),
          h("button", { class: "btn quiet small", type: "button", "aria-label": t("section.param.remove"), onclick: () => { delete p.params[k]; drawParams(); } }, "✕"))),
        h("button", { class: "btn small", type: "button", style: "justify-self:start", onclick: () => {
          let n = 1; while (("param_" + n) in p.params) n++;
          p.params["param_" + n] = 0; drawParams();
        } }, "+ " + t("machine.param.add")));
    }
    // the faceplate as it will look in songs, redrawn as tracks / per row change
    const faceBox = h("div", { class: "faceplate preview" });
    function drawFace() {
      const cols = Math.max(1, Math.min(p.layout.columns || p.tracks, p.tracks));
      fill(faceBox,
        h("div", { class: "faceplate-name" }, t("machine.preview", { rows: Math.ceil(p.tracks / cols), cols })),
        h("div", { class: "faceplate-keys", style: "--cols:" + cols },
          Array.from({ length: p.tracks }, (_, k) => h("span", { class: "fkey" }, h("span", { class: "fnum" }, k + 1)))));
    }
    // midi.guide has no faceplate: after an import, the tracks block asks to be checked
    const faceWarn = h("p", { class: "warn", hidden: true }, t("machine.face.check"));
    const tracksSet = h("fieldset", { oninput: drawFace, onchange: (e) => {
      drawFace();
      if (e.target.type === "number") { tracksSet.classList.remove("attention"); faceWarn.hidden = true; }
    } });
    drawAddr(); drawPat(); drawMute(); drawParams(); drawFace();
    const nameIn = h("input", { type: "text", value: p.name || "", oninput: (e) => { p.name = e.target.value; } });
    const portIn = h("input", { type: "text", list: "ports", value: p.port_match || "", oninput: (e) => { p.port_match = e.target.value; } });
    const redraw = () => {
      nameIn.value = p.name || ""; portIn.value = p.port_match || ""; drawMute(); drawParams();
      tracksSet.classList.add("attention"); faceWarn.hidden = false;
    };

    async function submit(ev) {
      ev.preventDefault();
      const nid = isNew ? idInput.value.trim() : id;
      if (!/^[A-Za-z0-9_-]{1,8}$/.test(nid)) { msg.hidden = false; msg.textContent = t("error.invalid_device_id"); return; }
      if (isNew && S.devices[nid]) { msg.hidden = false; msg.textContent = t("machines.exists", { id: nid }); return; }
      p.layout.columns = Math.min(p.layout.columns || p.tracks, p.tracks);
      if (isNew) {
        // a category never set up uses the whole library: pin it to its current devices
        // first, so the new one does not appear in it
        let cats = [];
        try { cats = (await api("GET", "projects")).map((x) => x.category); } catch (e) { /* none */ }
        const loose = [...new Set(cats)].filter((c) => !S.categories[c]);
        if (loose.length) {
          loose.forEach((c) => { S.categories[c] = { devices: categoryDevices(c).map((u) => ({ id: u.id, clock: u.clock })) }; });
          await saveCategories();
        }
      }
      S.devices[nid] = p;
      if (isNew) S.deviceOrder.push(nid);
      if (await saveLibrary()) { close(); viewMachines(); }
    }
    return h("form", { class: "dlg wide", onsubmit: submit },
      h("h2", {}, isNew ? t("machines.add") : t("machines.edit") + " " + id),
      h("datalist", { id: "ports" }, ports.map((n) => h("option", { value: n }))),
      h("div", { class: "field-row" },
        field(t("machine.id"), idInput, t("machine.id.help")),
        field(t("machine.name"), nameIn)),
      field(t("machine.port"), portIn, ports.length ? t("machine.port.help.seen", { ports: ports.join(", ") }) : t("machine.port.help")),
      h("label", { class: "check" }, h("input", { type: "checkbox", checked: !!p.soft_thru, onchange: (e) => { if (e.target.checked) p.soft_thru = true; else delete p.soft_thru; } }),
        " ", t("machine.softthru"), h("span", { class: "hint" }, " — ", t("machine.softthru.help"))),
      h("fieldset", {}, h("legend", {}, t("machine.mg")), importMidiGuide(p, redraw)),
      (tracksSet.append(h("legend", {}, t("machine.tracks")), faceWarn,
        h("div", { class: "field-row" },
          field(t("machine.tracks.count"), num(p, "tracks", 1, 64)),
          field(t("machine.columns"), num(p.layout, "columns", 1, 16), t("machine.columns.help")),
          field(t("machine.addr"), h("select", { onchange: (e) => { p.addressing = e.target.value; p.channel ??= 1; drawAddr(); } },
            ["channel_per_track", "single_channel"].map((k) => h("option", { value: k, selected: k === (p.addressing || "single_channel") }, t("machine.addr." + k)))))),
        addrBox,
        field(t("machine.clock"), h("select", { onchange: (e) => { p.clock = e.target.value; } },
          CLOCKS.map((k) => h("option", { value: k, selected: k === (p.clock || "none") }, t("clock." + k)))), t("machine.clock.help")),
        faceBox), tracksSet),
      h("fieldset", {}, h("legend", {}, t("machine.pattern")), patBox),
      h("fieldset", {}, h("legend", {}, t("machine.mute")), muteBox),
      h("fieldset", {}, h("legend", {}, t("machine.params")), h("p", { class: "hint" }, t("machine.params.help")), paramBox),
      msg,
      h("div", { class: "dlg-actions" },
        h("button", { class: "btn quiet", type: "button", onclick: () => close() }, t("btn.cancel")),
        h("button", { class: "btn primary", type: "submit" }, t("btn.save"))),
    );
  });
}

// ---------- view: controllers ----------
// Mappings live in settings.controls, keyed "port name|channel|cc" (or "|n<note>"),
// the same keys the norns script writes when it learns a button (CONTROLS page).
const SLOTS = 16;
const ACTIONS = [
  { action: "section", dir: -1 }, { action: "section", dir: 1 },
  ...Array.from({ length: MAX_GROUPS }, (_, k) => ({ action: "cut", group: k + 1 })),
  { action: "temp" },
  ...Array.from({ length: SLOTS }, (_, k) => ({ action: "macro", slot: k + 1 })),
  { action: "snap_store" },
  ...Array.from({ length: 16 }, (_, k) => ({ action: "snap", pad: k + 1 })),
];
const actionKey = (a) => a.action === "section" ? "section" + (a.dir > 0 ? "+" : "-") : a.action;
const actionLabel = (a) => a.action === "macro" ? t("action.macro", { n: a.slot }) : a.action === "snap" ? t("action.snap", { n: a.pad })
  : a.action === "cut" ? t("action.cut", { n: a.group }) : t("action." + actionKey(a));
const sameAction = (a, b) => a.action === b.action && a.group === b.group && a.dir === b.dir && a.slot === b.slot && a.pad === b.pad;
function parseControl(k) {
  const m = /^(.*)\|(\d+)\|(n?)(\d+)$/.exec(k);
  return m ? { port: m[1], ch: +m[2], note: !!m[3], num: +m[4] } : null;
}
const controlKey = (c) => c.port + "|" + c.ch + "|" + (c.note ? "n" : "") + c.num;

// Learning (desktop app): the player waits for a control to move (Player.learning) and
// writes the mapping itself; the page polls until it is done, then re-reads the settings.
const LEARN = { timer: null, row: null, all: false, last: null, token: 0 };
// the MIDI Map in families, each with its own Learn All
const MAP_FAMILIES = [
  ["transport", (a) => a.action === "section"], ["mutes", (a) => a.action === "cut"], ["temp", (a) => a.action === "temp"],
  ["macros", (a) => a.action === "macro"], ["snapshots", (a) => a.action === "snap_store" || a.action === "snap"],
];
function learnStop() {
  clearInterval(LEARN.timer); LEARN.timer = null;
  if (LEARN.row !== null) api("POST", "live", { action: "learn_stop", args: [] }).catch(() => {});
  LEARN.row = null; LEARN.all = false;
}

async function viewControllers() {
  crumbs([{ label: t("nav.midi") }]);
  setSave("");
  let cur, ports = [], liveGroups = null;
  try { cur = await api("GET", "settings"); } catch (e) { return showError(e); }
  try { ports = await api("GET", "midi/ports"); } catch (e) { /* not on norns */ }
  // the desktop app knows which ports are controllers (not one of the devices)
  if (S.live) try {
    const st = await api("GET", "live");
    ports = st.controllers || [];
    liveGroups = st.project ? st.groups : null;   // names the mute groups of the Liveset loaded
  } catch (e) { /* keep all ports */ }
  // one row per action, from the mapping (or empty)
  const rows = ACTIONS.map((a) => ({ a, c: null }));
  // controls learned before groups could be made name the four groups: they are 1 to 4
  const LEGACY_GROUP = { kick: 1, bass: 2, drums: 3, instrument: 4 };
  function readRows(controls) {
    controls = Object.fromEntries(Object.entries(controls || {}).map(([k, a]) =>
      [k, a.action === "cut" && LEGACY_GROUP[a.group] ? { ...a, group: LEGACY_GROUP[a.group] } : a]));
    for (const r of rows) {
      const k = Object.keys(controls || {}).find((k) => sameAction(controls[k], r.a));
      r.c = (k && parseControl(k)) || null;
    }
  }
  readRows(cur.controls);
  function learn(i) {
    const a = rows[i].a;
    LEARN.row = i;
    const token = ++LEARN.token;
    api("POST", "live", { action: "learn", args: [token, a.action, a.group ?? null, a.dir ?? null, a.slot ?? null, a.pad ?? null] }).catch(() => {});
    clearInterval(LEARN.timer);
    LEARN.timer = setInterval(async () => {
      let st;
      try { st = await api("GET", "live"); } catch (e) { return; }
      // a state from before this learn reached the player does not count
      if (st.learn_token !== token || st.learning || LEARN.row === null) return;
      clearInterval(LEARN.timer); LEARN.timer = null;
      try { readRows((await api("GET", "settings")).controls); } catch (e) { /* next visit */ }
      const next = LEARN.all && LEARN.row + 1 <= LEARN.last ? LEARN.row + 1 : null;
      LEARN.row = null;
      if (next !== null) learn(next); else LEARN.all = false;
      draw();
    }, 200);
    draw();
  }
  function skip() {
    const next = LEARN.row + 1 <= LEARN.last ? LEARN.row + 1 : null;
    if (next === null) return cancelLearn();
    learn(next);
  }
  function cancelLearn() { learnStop(); draw(); }
  // the controllers to pick from: those plugged in, and those already in the mapping
  const knownPorts = () => [...new Set([...ports, ...rows.filter((r) => r.c).map((r) => r.c.port)])];
  async function save() {
    const out = {};
    for (const r of rows) if (r.c && r.c.port) out[controlKey(r.c)] = r.a;
    setSave("saving");
    try {
      const now = await api("GET", "settings");
      await api("PUT", "settings", { ...now, controls: out });
      setSave("saved");
    } catch (e) { setSave("failed"); }
  }
  const label = (a) => {
    const g = a.action === "cut" && liveGroups && liveGroups[a.group - 1];
    return actionLabel(a) + (g ? " — " + groupName(g) : "");
  };
  function rowEl(r, i) {
    const c = r.c || { port: "", ch: 1, note: false, num: 0 };
    const set = (patch) => { r.c = { ...c, ...patch }; save(); };
    if (LEARN.row === i) return h("div", { class: "control learning" },
      h("strong", {}, label(r.a)),
      h("span", { class: "learn-wait" }, t("controllers.learn.wait")),
      h("span", { class: "learn-actions" },
        LEARN.all ? h("button", { class: "btn quiet small", type: "button", onclick: skip }, t("controllers.learn.skip")) : null,
        h("button", { class: "btn quiet small", type: "button", onclick: cancelLearn }, t("controllers.learn.stop"))));
    return h("div", { class: "control" + (S.live ? " with-learn" : "") },
      h("strong", {}, label(r.a)),
      h("select", { "aria-label": t("controllers.port"), onchange: (e) => { if (e.target.value) set({ port: e.target.value }); else { r.c = null; save(); draw(); } } },
        h("option", { value: "", selected: !r.c }, t("controllers.unassigned")),
        knownPorts().map((n) => h("option", { value: n, selected: !!r.c && n === c.port },
          S.live && !ports.includes(n) ? t("controllers.unplugged", { port: n }) : n))),
      h("input", { type: "number", min: 1, max: 16, value: r.c ? c.ch : "", disabled: !r.c, "aria-label": t("controllers.channel"), onchange: (e) => set({ ch: Math.max(1, Math.min(16, +e.target.value || 1)) }) }),
      h("select", { disabled: !r.c, "aria-label": t("controllers.type"), onchange: (e) => set({ note: e.target.value === "note" }) },
        h("option", { value: "cc", selected: !c.note }, "CC"), h("option", { value: "note", selected: c.note }, t("controllers.note"))),
      h("input", { type: "number", min: 0, max: 127, value: r.c ? c.num : "", disabled: !r.c, "aria-label": t("controllers.number"), onchange: (e) => set({ num: Math.max(0, Math.min(127, +e.target.value || 0)) }) }),
      S.live ? h("button", { class: "btn small", type: "button", disabled: LEARN.row !== null, title: t("controllers.learn.hint"), onclick: () => learn(i) }, t("controllers.learn")) : null,
      h("button", { class: "btn quiet small", type: "button", disabled: !r.c, "aria-label": t("controllers.clear"), onclick: () => { r.c = null; save(); draw(); } }, "✕"));
  }
  const table = h("div", { class: "map-families" });
  function draw() {
    fill(table, MAP_FAMILIES.map(([key, is]) => {
      const idx = rows.map((r, i) => i).filter((i) => is(rows[i].a));
      const first = idx[0], last = idx[idx.length - 1];
      return h("section", { class: "map-family" },
        h("div", { class: "group-head" }, h("h2", { class: "block-title" }, t("map." + key)),
          S.live ? h("button", { class: "btn small", type: "button", disabled: LEARN.row !== null,
            onclick: () => { LEARN.all = true; LEARN.last = last; learn(first); } }, t("controllers.learn.all")) : null),
        h("div", { class: "plate controls" },
          h("div", { class: "control head" + (S.live ? " with-learn" : "") }, h("span", {}, t("controllers.action")), h("span", {}, t("controllers.port")),
            h("span", {}, t("controllers.channel")), h("span", {}, t("controllers.type")), h("span", {}, t("controllers.number")), S.live ? h("span") : null, h("span")),
          idx.map((i) => rowEl(rows[i], i))));
    }));
  }
  draw();
  mount(
    h("h1", { class: "page-title" }, t("nav.midi")),
    h("p", { class: "sub" }, t("controllers.intro")),
    ports.length ? h("p", { class: "hint" }, t("controllers.seen", { ports: ports.join(", ") })) : null,
    table,
    h("p", { class: "hint" }, t("controllers.behaviour")),
  );
}

// ---------- view: guide ----------
// Two drawings, built here so they follow the language and the light/dark theme.
const esc = (x) => String(x).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
function svgText(x, y, key, cls, lh) {
  return t(key).split("\n").map((line, i) =>
    `<text x="${x}" y="${y + i * (lh || 18)}" class="${cls || "g-t"}">${esc(line)}</text>`).join("");
}
function svgBox(x, y, w, hh, cls) { return `<rect x="${x}" y="${y}" width="${w}" height="${hh}" rx="8" class="${cls || "g-box"}"/>`; }
function svgArrow(x1, y1, x2, y2, key, lx, ly) {
  return `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" class="g-line" marker-end="url(#g-arrow)"/>` +
    (key ? svgText(lx, ly, key, "g-small") : "");
}
function svgPads(x, y, groups) {
  return groups.map((g, i) => `<rect x="${x + i * 22}" y="${y}" width="18" height="18" rx="3" class="g-pad ${g ? "mix-" + g : ""}"/>`).join("");
}
const SVG_DEFS = `<defs><marker id="g-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" class="g-head"/></marker></defs>`;

function entitiesSvg() {
  return `<svg viewBox="0 0 1000 560" class="diagram" role="img" aria-label="${esc(t("guide.entities"))}">${SVG_DEFS}
    ${svgBox(20, 30, 290, 210)}${svgText(36, 58, "guide.e.machines", "g-title")}${svgText(36, 84, "guide.e.machines.d", "g-t")}
    ${svgBox(36, 158, 80, 30, "g-chip")}<text x="46" y="178" class="g-t"><tspan class="g-b">DRM</tspan> ${esc(t("guide.e.dev1"))}</text>
    ${svgBox(124, 158, 80, 30, "g-chip")}<text x="134" y="178" class="g-t"><tspan class="g-b">SYN</tspan> ${esc(t("guide.e.dev2"))}</text>
    ${svgBox(212, 158, 84, 30, "g-chip g-dash")}<text x="222" y="178" class="g-small">+ midi.guide</text>
    ${svgText(36, 222, "guide.e.machines.page", "g-small")}

    ${svgBox(20, 320, 290, 210)}${svgText(36, 348, "guide.e.category", "g-title")}${svgText(36, 374, "guide.e.category.d", "g-t")}
    ${svgBox(36, 430, 258, 30, "g-chip")}<text x="50" y="450" class="g-t"><tspan class="g-b">DRM</tspan>  ${esc(t("clock.master"))}</text>
    ${svgBox(36, 466, 258, 30, "g-chip")}<text x="50" y="486" class="g-t"><tspan class="g-b">SYN</tspan>  ${esc(t("clock.follower"))}</text>
    ${svgArrow(165, 240, 165, 316, "guide.e.picks", 175, 284)}

    ${svgBox(350, 12, 630, 536, "g-box g-outer")}${svgText(368, 40, "guide.e.project", "g-title")}${svgText(368, 62, "guide.e.project.d", "g-small")}
    ${svgArrow(310, 425, 346, 425, "", 0, 0)}${svgText(316, 412, "guide.e.contains", "g-small")}

    ${svgBox(368, 80, 594, 450, "g-box g-inner")}${svgText(386, 106, "guide.e.song", "g-title")}${svgText(386, 128, "guide.e.song.d", "g-small")}

    ${svgBox(386, 146, 270, 214)}${svgText(402, 172, "guide.e.tracks", "g-title")}${svgText(402, 196, "guide.e.tracks.d", "g-t")}
    ${svgPads(402, 320, ["kick", "drums", "drums", "drums", "bass", "instrument", "instrument", ""])}

    ${svgBox(674, 146, 270, 214)}${svgText(690, 172, "guide.e.sections", "g-title")}${svgText(690, 196, "guide.e.sections.d", "g-t")}
    ${svgPads(690, 320, ["kick", "", "drums", "drums", "bass", "", "instrument", ""])}

    ${svgArrow(386, 250, 312, 200, "guide.e.liveson", 316, 264)}

    ${svgBox(386, 378, 558, 136, "g-box g-norns")}${svgText(402, 404, "guide.e.norns", "g-title")}${svgText(402, 428, "guide.e.norns.d", "g-t")}
  </svg>`;
}

function rigSvg() {
  return `<svg viewBox="0 0 1000 330" class="diagram" role="img" aria-label="${esc(t("guide.rig"))}">${SVG_DEFS}
    ${svgBox(20, 20, 220, 110)}${svgText(36, 48, "guide.r.browser", "g-title")}${svgText(36, 72, "guide.r.browser.d", "g-small")}
    ${svgBox(20, 196, 220, 110)}${svgText(36, 224, "guide.r.controller", "g-title")}${svgText(36, 248, "guide.r.controller.d", "g-small")}
    ${svgBox(390, 100, 220, 130, "g-box g-norns")}${svgText(406, 128, "guide.r.norns", "g-title")}${svgText(406, 152, "guide.r.norns.d", "g-small")}
    ${svgBox(760, 20, 220, 110)}${svgText(776, 48, "guide.r.master", "g-title")}${svgText(776, 72, "guide.r.master.d", "g-small")}
    ${svgBox(760, 196, 220, 110)}${svgText(776, 224, "guide.r.follower", "g-title")}${svgText(776, 248, "guide.r.follower.d", "g-small")}
    ${svgArrow(242, 75, 386, 135, "guide.r.wifi", 262, 128)}
    ${svgArrow(242, 250, 386, 200, "guide.r.buttons", 256, 272)}
    ${svgArrow(758, 60, 614, 125, "guide.r.clock", 640, 66)}
    ${svgArrow(614, 150, 758, 95, "guide.r.send", 652, 160)}
    ${svgArrow(614, 205, 758, 250, "guide.r.relay", 606, 272)}
  </svg>`;
}

// the build-up: the ramp over its bars, the stop, the drop. Drawn narrow (420 wide)
// so it stays legible on a phone.
function buildupSvg() {
  return `<svg viewBox="0 0 420 210" class="diagram narrow" role="img" aria-label="${esc(t("guide.b.title"))}">${SVG_DEFS}
    <line x1="20" y1="150" x2="400" y2="150" class="g-line"/>
    <path d="M24,142 C120,140 190,110 236,40" class="g-ramp"/>
    <rect x="240" y="36" width="92" height="114" rx="6" class="g-stop"/>
    ${svgText(286, 98, "guide.b.silence", "g-small g-c")}
    <rect x="336" y="36" width="64" height="114" rx="6" class="g-drop"/>
    ${svgText(368, 98, "guide.b.drop", "g-title g-c")}
    ${svgText(24, 30, "guide.b.params", "g-small")}
    ${svgText(128, 174, "guide.b.ramp", "g-t g-c")}${svgText(128, 194, "guide.b.ramp.d", "g-small g-c")}
    ${svgText(286, 174, "guide.b.stop", "g-t g-c")}${svgText(286, 194, "guide.b.stop.d", "g-small g-c")}
    ${svgText(368, 174, "guide.b.start", "g-t g-c")}
  </svg>`;
}

// on a phone, the two wide drawings become stacked cards made of the same words
function entitiesCards() {
  const card = (k, extra) => h("div", { class: "g-card" + (extra ? " " + extra : "") },
    h("strong", {}, t("guide.e." + k)), h("span", {}, t("guide.e." + k + ".d").replaceAll("\n", " ")));
  const arrow = (k) => h("div", { class: "g-arrow" }, "↓ " + t("guide.e." + k));
  return h("div", { class: "g-stack narrow-only" },
    card("machines"), arrow("picks"), card("category"), arrow("contains"), card("project"),
    h("div", { class: "g-card g-nest" }, h("strong", {}, t("guide.e.song")), h("span", {}, t("guide.e.song.d")),
      card("tracks"), card("sections")),
    card("norns", "g-norns"));
}
function rigCards() {
  const LINKS = [["browser", "wifi", "norns"], ["controller", "buttons", "norns"], ["master", "clock", "norns"],
                 ["norns", "send", "master"], ["norns", "relay", "follower"]];
  return h("div", { class: "g-stack narrow-only" },
    ["browser", "controller", "norns", "master", "follower"].map((k) => h("div", { class: "g-card" + (k === "norns" ? " g-norns" : "") },
      h("strong", {}, t("guide.r." + k)), h("span", {}, t("guide.r." + k + ".d").replaceAll("\n", " ")))),
    h("ul", { class: "g-links" }, LINKS.map(([a, l, b]) => h("li", {},
      h("strong", {}, t("guide.r." + a)), " → ", h("strong", {}, t("guide.r." + b)), " : ", t("guide.r." + l)))));
}

// what each function does on stage, and where it is set
const FEATURES = [
  { k: "sections", href: null }, { k: "transitions" }, { k: "mix" },
  { k: "macros" }, { k: "buildup", svg: true }, { k: "temp" },
  { k: "controllers", href: "#/midi" }, { k: "editor", href: "#/settings" },
];
function viewGuide() {
  crumbs([{ label: t("nav.projects"), href: "#/" }, { label: t("nav.guide") }]);
  setSave("");
  const fig = (svg, cap, cards) => {
    const f = h("figure", { class: "plate figure" });
    f.innerHTML = svg;
    f.firstElementChild.classList.add("wide-only");
    if (cards) f.append(cards);
    f.append(h("figcaption", { class: "hint" }, cap));
    return f;
  };
  const STEPS = ["machines", "category", "project", "song", "macros", "controllers", "norns"];
  const HREF = { machines: "#/machines", controllers: "#/midi", project: "#/" };
  if (S.live) HREF.norns = "#/live"; // the desktop app: the last step is the Live page
  const feature = (f) => {
    const box = h("section", { class: "plate feature" },
      h("h3", {}, t("guide.f." + f.k)),
      h("p", {}, t("guide.f." + f.k + ".d")),
      h("p", { class: "where" }, f.href ? h("a", { href: f.href }, t("guide.f." + f.k + ".w")) : t("guide.f." + f.k + ".w")));
    if (f.svg) { const d = h("div", { class: "feature-fig" }); d.innerHTML = buildupSvg(); box.insertBefore(d, box.children[2]); }
    return box;
  };
  mount(
    h("h1", { class: "page-title" }, t("guide.title")),
    h("p", { class: "sub" }, t("guide.intro")),
    h("nav", { class: "guide-toc" }, ["entities", "rig", "stage", "start"].map((k) => h("a", { href: "#/guide", onclick: (e) => {
      e.preventDefault(); document.getElementById("g-" + k).scrollIntoView({ behavior: "smooth" }); } }, t("guide." + k)))),
    h("h2", { class: "group-title", id: "g-entities" }, t("guide.entities")),
    fig(entitiesSvg(), t("guide.entities.cap"), entitiesCards()),
    h("h2", { class: "group-title", id: "g-rig" }, t("guide.rig")),
    fig(rigSvg(), t("guide.rig.cap"), rigCards()),
    h("h2", { class: "group-title", id: "g-stage" }, t("guide.stage")),
    h("p", { class: "sub" }, t("guide.stage.intro")),
    h("div", { class: "features" }, FEATURES.map(feature)),
    h("h2", { class: "group-title", id: "g-start" }, t("guide.start")),
    h("ol", { class: "plate steps" }, STEPS.map((k) => h("li", {},
      h("strong", {}, HREF[k] ? h("a", { href: HREF[k] }, t("guide.s." + k)) : t("guide.s." + k)),
      h("span", {}, t("guide.s." + k + ".d"))))),
  );
}

// ---------- view: live (desktop app only) ----------
// What the norns screen and keys do, for the desktop app: the engine plays the set
// (the same player as norns), this page shows its state and sends actions.
// Space: next step of a transition, or force a waiting step. Escape: cancel.
const LIVE = { timer: null, key: "", st: null, dragging: false, clearing: false };
async function liveAct(action, ...args) {
  try { await api("POST", "live", { action, args }); } catch (e) { /* the next poll shows it */ }
  livePoll();
}
function liveStop() { clearInterval(LIVE.timer); LIVE.timer = null; LIVE.key = ""; }
async function livePoll() {
  if (route().view !== "live") return liveStop();
  let st;
  try { st = await api("GET", "live"); } catch (e) { return; }
  LIVE.st = st;
  const { beat, tempo, clock, ...rest } = st;
  const key = JSON.stringify(rest);
  if (key !== LIVE.key && !LIVE.dragging) { LIVE.key = key; renderLive(st); }
  liveClock(st);
}
function liveClock(st) {
  const el = document.getElementById("live-beat");
  if (el) {
    const b = st.beat || 0;
    el.textContent = st.running ? (Math.floor(b / 4) + 1) + "." + (b % 4 + 1) : t("live.stopped");
    el.classList.toggle("on", !!st.running);
  }
  const c = document.getElementById("live-clock"), k = st.clock || {};
  if (c) c.textContent = t("live.clock", { src: k.source || t("live.clock.internal"), bpm: k.bpm ?? "–",
    jitter: k.tick_jitter_ms ?? "–", relay: k.relay_ms ?? "–", late: k.late_ms_avg ?? "–" });
}
function stepLabel(s, tr) {
  if (s.kind === "layer") return t("live.step.layer", { device: s.device, layer: t("live.layer." + s.layer), song: tr.to });
  if (s.kind === "extras") return t("live.step.extras", { song: tr.to });
  if (s.kind === "cut") return t("live.step.cut", { song: tr.from || "" });
  return t("live.step.end", { song: tr.from || "" });
}
function viewLive() {
  crumbs([{ label: t("nav.projects"), href: "#/" }, { label: t("nav.live") }]);
  setSave("");
  mount(h("p", { class: "hint" }, t("live.loading")));
  LIVE.key = "";
  if (!LIVE.timer) LIVE.timer = setInterval(livePoll, 150);
  livePoll();
}
document.addEventListener("keydown", (e) => {
  if (route().view !== "live" || !LIVE.st || /INPUT|SELECT|TEXTAREA/.test(e.target.tagName) || document.getElementById("dialog").open) return;
  if (e.key === " ") {
    e.preventDefault();
    if (LIVE.st.transition) liveAct("next"); else if (LIVE.st.pending.length) liveAct("force");
  } else if (e.key === "Escape") liveAct("cancel");
});
function renderLive(st) {
  const tr = st.transition;
  const waiting = st.pending.length > 0;
  // transport: Liveset, bar.beat, waiting / build-up, TEMP, cancel
  const projects = h("select", { "aria-label": t("nav.projects"), onchange: (e) => { const p = st.projects[+e.target.value]; if (p) liveAct("load", p.category, p.name); } },
    st.project ? null : h("option", { value: "" }, "—"),
    st.projects.map((p, i) => h("option", { value: i, selected: st.project && p.category === st.project.category && p.name === st.project.name }, p.name)));
  const bu = st.buildup;
  const transport = h("section", { class: "plate live-bar" },
    projects,
    h("span", { id: "live-beat", class: "live-beat" }),
    waiting ? h("span", { class: "live-wait" }, t("live.waiting", { devices: st.pending.join(" ") }),
      h("button", { class: "btn small", onclick: () => liveAct("force") }, t("live.force"))) : st.cue ? h("span", { class: "live-wait" }, t("live.armed")) : null,
    bu ? h("span", { class: "live-build" }, t(bu.phase === "stop" ? "live.build.stop" : "live.build.ramp", { n: bu.n, of: bu.of }),
      h("button", { class: "btn small", onclick: () => liveAct("stop_buildup") }, t("live.build.end"))) : null,
    h("span", { class: "live-spacer" }),
    h("button", { class: "btn temp" + (st.temp != null ? " on" : ""), "aria-pressed": st.temp != null ? "true" : "false", onclick: () => liveAct("temp") },
      st.temp != null ? t("live.temp.on", { n: st.temp }) : "TEMP"),
    h("button", { class: "btn", onclick: () => liveAct("cancel"), title: "Esc" }, t("live.cancel")));

  const songs = h("section", { class: "plate live-col" }, h("h2", { class: "block-title" }, t("live.songs")),
    st.songs ? h("div", { class: "live-songs" }, st.songs.map((s, i) => h("button", { class: "live-song" + (st.song === i + 1 ? " on" : ""), onclick: () => liveAct("song", i + 1) },
      h("span", { class: "name" }, s.title), camelotTag(s.camelot), h("span", { class: "facts" }, s.bpm + " BPM"))))
      : h("p", { class: "empty" }, t("live.nosongs")));

  const cur = st.songs && st.song && st.songs[st.song - 1];
  const sections = h("section", { class: "plate live-col" }, h("div", { class: "live-col-head" }, h("h2", { class: "block-title" }, t("song.sections")),
      cur && st.project ? h("a", { class: "btn quiet small", href: link.song(st.project.category, st.project.name, cur.id) }, t("live.edit")) : null),
    st.sections ? h("div", { class: "live-sections" }, st.sections.map((s, i) => h("button", {
      class: "live-sec" + (st.current === i + 1 ? " on" : "") + (st.armed === i + 1 ? " armed" : ""), onclick: () => liveAct("launch", i + 1) },
      h("span", { class: "idx" }, i + 1), h("span", { class: "name" }, s.name),
      h("span", { class: "flags" }, [s.entry && t("song.entry"), s.buildup && t("live.buildup")].filter(Boolean).join(" · ")),
      s.note ? h("span", { class: "note" }, s.note) : null)))
      : h("p", { class: "empty" }, t("live.nosections")));

  let transition;
  if (tr) {
    transition = h("section", { class: "plate live-panel" },
      h("h2", { class: "block-title" }, "→ " + tr.to), camelotTag(tr.to_camelot),
      h("p", { class: "hint" }, t("live.kind." + tr.kind) + " → " + (tr.entry || "?")),
      tr.step === 0 && tr.options.length > 1 ? h("div", { class: "seg" }, tr.options.map((k, i) =>
        h("button", { class: "btn small" + (tr.option === i + 1 ? " primary" : ""), onclick: () => liveAct("option", i + 1 - tr.option) }, t("live.kind." + k)))) : null,
      h("ol", { class: "live-steps" }, tr.steps.map((s, i) => h("li", { class: i < tr.step ? "done" : i === tr.step ? "next" : "" }, stepLabel(s, tr)))),
      h("div", { class: "inline-form", style: "margin:0" },
        h("button", { class: "btn primary big", onclick: () => liveAct("next"), title: t("live.space") },
          waiting ? t("live.force") : tr.step >= tr.steps.length ? t("live.step.done") : t("live.step.next")),
        h("button", { class: "btn", onclick: () => liveAct("abort") }, t("live.abort"))));
  } else {
    transition = h("section", { class: "plate live-panel" }, h("h2", { class: "block-title" }, t("live.transition")),
      st.targets && st.targets.length ? h("div", { class: "live-targets" }, st.targets.map((g) => h("button", {
        class: "live-target" + (g.harmonic ? " harmonic" : ""), onclick: () => liveAct("transition", g.index) },
        h("span", { class: "mark" }, g.harmonic ? "=" : ""), h("span", { class: "name" }, g.title), camelotTag(g.camelot),
        h("span", { class: "facts" }, g.bpm + " BPM" + (g.tempo ? "" : " !")))))
        : h("p", { class: "empty" }, t("live.notargets")));
  }

  const mix = h("section", { class: "plate live-panel" }, h("h2", { class: "block-title" }, t("live.mix")),
    h("div", { class: "live-mix" }, (st.groups && st.groups.length ? st.groups : DEFAULT_GROUPS).map((g) => {
      const cut = !!(st.cut && st.cut[g.id]);
      return h("button", { class: "live-group mix-" + groupColor(g) + (cut ? "" : " on"),
        "aria-pressed": cut ? "false" : "true", onclick: () => liveAct("cut", g.id) }, groupName(g));
    })));

  const macros = h("section", { class: "plate live-panel" }, h("h2", { class: "block-title" }, "Macros"),
    h("div", { class: "live-macros" }, st.slots.map((m, i) => h("label", { class: "live-slot" + (m ? " scope-" + m.scope : " empty") },
      h("span", { class: "slot-n" }, i + 1), h("span", { class: "name" }, m ? m.name : "—"),
      m ? h("input", { type: "range", min: 0, max: 127, value: m.value ?? 0, "aria-label": t("slot.n", { n: i + 1 }),
        onpointerdown: () => { LIVE.dragging = true; },
        onpointerup: () => { LIVE.dragging = false; },
        oninput: (e) => { api("POST", "live", { action: "macro", args: [i + 1, +e.target.value] }).catch(() => {}); } }) : null))));

  // snapshots: 4 x 4 pads of the song; Store then a pad stores, Clear then a pad empties it
  const sn = st.snaps;
  const snaps = sn ? h("section", { class: "plate live-panel" },
    h("div", { class: "live-col-head" }, h("h2", { class: "block-title" }, t("live.snaps")),
      h("span", { class: "live-spacer" }),
      h("button", { class: "btn small" + (sn.storing ? " primary" : ""), "aria-pressed": sn.storing ? "true" : "false",
        onclick: () => { LIVE.clearing = false; liveAct("snap_store"); } }, t("live.snap.store")),
      h("button", { class: "btn small" + (LIVE.clearing ? " danger-fill" : ""), "aria-pressed": LIVE.clearing ? "true" : "false",
        onclick: () => { LIVE.clearing = !LIVE.clearing; LIVE.key = ""; if (sn.storing) liveAct("snap_store"); else livePoll(); } }, t("live.snap.clear"))),
    h("div", { class: "live-pads" + (sn.storing ? " storing" : "") + (LIVE.clearing ? " clearing" : "") }, sn.pads.map((p, i) => h("button", {
      class: "live-pad" + (p ? " stored" : "") + (sn.last === i + 1 ? " on" : "") + (sn.morph && sn.morph.pad === i + 1 ? " morphing" : ""),
      title: p ? t("live.snap.values", { n: p.count }) + (p.mutes ? " · " + t("live.snap.mutes") : "") : t("live.snap.empty"),
      onclick: () => {
        if (LIVE.clearing) { if (p) liveAct("snap_clear", i + 1); LIVE.clearing = false; LIVE.key = ""; return; }
        liveAct("snap", i + 1);
      } }, h("span", { class: "idx" }, i + 1), h("span", { class: "facts" }, p ? p.count + (p.mutes ? " · M" : "") : "+")))),
    h("p", { class: "hint", style: "margin:0" }, sn.storing ? t("live.snap.storing") : LIVE.clearing ? t("live.snap.clearing")
      : sn.morph ? t("live.snap.morph", { pad: sn.morph.pad, n: sn.morph.n, of: sn.morph.of }) : t("live.snap.hint")),
    sn.storing || LIVE.clearing ? null : h("p", { class: "hint", style: "margin:0;font-size:12px" }, t("live.snap.what")),
    h("div", { class: "inline-form", style: "margin:0" },
      h("div", { class: "seg" }, ["instant", "grid", "morph"].map((m) => h("button", { class: "btn small" + (sn.mode === m ? " primary" : ""),
        onclick: () => liveAct("snap_set", "mode", m) }, t("live.snap.mode." + m)))),
      sn.mode === "morph" ? [
        h("select", { "aria-label": t("live.snap.bars"), onchange: (e) => liveAct("snap_set", "bars", +e.target.value) },
          [1, 2, 3, 4, 6, 8, 12, 16].map((n) => h("option", { value: n, selected: n === sn.bars }, t("buildup.nbars", { n })))),
        h("select", { "aria-label": t("buildup.curve"), onchange: (e) => liveAct("snap_set", "curve", e.target.value) },
          CURVES.map((c) => h("option", { value: c, selected: c === sn.curve }, t("curve." + c))))] : null,
      h("label", { class: "checks" }, h("input", { type: "checkbox", checked: !!sn.mutes, onchange: (e) => liveAct("snap_set", "mutes", e.target.checked) }),
        t("live.snap.withmutes")))) : null;

  const foot = h("footer", { class: "live-foot hint" },
    h("span", {}, st.devices.map((d) => h("span", { class: "chip dev" + (d.connected ? " up" : "") }, d.id + (d.clock === "master" ? " ⏱" : "") + (d.connected && !d.echo ? " " + t("live.noecho") : "") + (d.port_of ? " " + t("live.portof", { id: d.port_of }) : "")))),
    st.controllers.length ? h("span", {}, t("live.controllers", { names: st.controllers.join(", ") })) : null,
    h("span", { id: "live-clock" }));

  // what TEMP holds: comes back on the section grid when TEMP is pressed again
  const held = st.temp != null ? Object.values(st.temp_items || {}) : [];
  const temp = st.temp != null ? h("section", { class: "plate live-temp" },
    h("h2", { class: "block-title" }, t("live.temp.title")),
    held.length ? h("ul", { class: "rows" }, held.map((c) => h("li", {},
      h("strong", {}, c.device + (c.track ? " " + c.track : " ch" + c.ch)), " ",
      c.mute ? t("live.temp.mute") : (c.param || "CC " + c.cc),
      h("span", { class: "facts" }, c.mute ? t(c.muted ? "live.temp.muted" : "live.temp.playing")
        : t("live.temp.back", { back: c.back ?? "?", now: c.now ?? "?" })),
      h("span", { class: "facts" + (c.exact ? "" : " warn-text") },
        c.exact ? t("live.temp.exact") : c.one_step ? t("live.temp.onestep") : t("live.temp.guessed")))))
      : h("p", { class: "hint" }, t("live.temp.empty"))) : null;
  mount(transport, temp, h("div", { class: "live" }, songs, sections, h("div", { class: "live-side" }, transition, mix, macros, snaps)), foot);
  liveClock(st);
}

// ---------- view: settings ----------
const QUANTIZE = [0, 1, 4, 8, 16];   // beats
// Settings: General, Devices (the MIDI Map has its own menu entry)
function settingsTabs(active) {
  return h("nav", { class: "subtabs", "aria-label": t("settings.title") },
    [["settings", "#/settings", "settings.general"], ["machines", "#/machines", "nav.machines"]]
      .map(([id, href, key]) => h("a", { href, class: "subtab", "aria-current": id === active ? "page" : null }, t(key))));
}
const settingsCrumbs = (label) => crumbs(label
  ? [{ label: t("settings.title"), href: "#/settings" }, { label }]
  : [{ label: t("settings.title") }]);

async function viewSettings() {
  settingsCrumbs();
  setSave("");
  let cur = {};
  try { cur = await api("GET", "settings"); } catch (e) { return showError(e); }
  const q0 = cur.mute_quantize ?? 4;
  async function save(patch) {
    setSave("saving");
    try {
      const now = await api("GET", "settings");
      await api("PUT", "settings", { ...now, ...patch });
      setSave("saved");
    } catch (e) { setSave("failed"); }
  }
  mount(
    settingsTabs("settings"),
    h("h1", { class: "page-title" }, t("settings.title")),
    h("p", { class: "sub" }, t("settings.intro")),
    h("div", { class: "plate settings" },
      h("h2", { class: "block-title" }, t("settings.mute.title")),
      h("label", { class: "field" }, h("span", {}, t("settings.quantize")),
        h("select", { onchange: (e) => save({ mute_quantize: +e.target.value }) },
          QUANTIZE.map((b) => h("option", { value: b, selected: b === q0 }, t("settings.quantize." + b))))),
      h("p", { class: "hint", style: "margin:0" }, t("settings.quantize.help")),
    ),
    // norns only: the desktop app serves this editor as long as it runs
    S.live ? null : h("div", { class: "plate settings" },
      h("h2", { class: "block-title" }, t("settings.editor.title")),
      h("label", { class: "field" }, h("span", {}, t("settings.web")),
        h("select", { onchange: (e) => save({ web_editor: e.target.value }) },
          ["script", "always"].map((m) => h("option", { value: m, selected: m === (cur.web_editor || "script") }, t("settings.web." + m))))),
      h("p", { class: "hint", style: "margin:0" }, t("settings.web.help")),
    ),
  );
}

// ---------- start ----------
async function start() {
  try {
    const settings = await api("GET", "settings");
    S.lang = settings.language;
    if (!S.lang) {                       // first opening: the browser's language, kept from then on
      const mine = (navigator.languages || [navigator.language]).map((l) => String(l).slice(0, 2).toLowerCase());
      S.lang = mine.find((l) => window.I18N[l]) || "en";
      await api("PUT", "settings", { ...settings, language: S.lang });
    }
  } catch (e) { /* default */ }
  document.documentElement.lang = S.lang;
  // which version runs (the build says which commit, and when)
  api("GET", "version").then((v) => {
    const el = document.getElementById("version");
    el.textContent = "v" + v.version;
    el.title = v.build ? "v" + v.version + " · " + v.build : "v" + v.version;
  }).catch(() => {});
  const label = () => document.querySelectorAll("[data-t]").forEach((e) => { e.textContent = t(e.dataset.t); });
  label();
  const langSel = document.getElementById("lang");
  langSel.value = S.lang;
  langSel.addEventListener("change", async (e) => {
    S.lang = e.target.value;
    document.documentElement.lang = S.lang;
    label();
    try {
      const cur = await api("GET", "settings");
      await api("PUT", "settings", { ...cur, language: S.lang });
    } catch (err) { /* keep local choice */ }
    load();
  });
  try {
    const d = await api("GET", "devices");
    S.devices = d.devices || {};
    S.deviceOrder = d.order || Object.keys(S.devices);
  } catch (e) { /* no devices file yet: editor still opens */ }
  try { S.categories = (await api("GET", "categories")).categories || {}; } catch (e) { /* none yet */ }
  // the desktop app plays the set itself: its Live page replaces the norns screen
  try { await api("GET", "live"); S.live = true; document.getElementById("live-link").hidden = false; } catch (e) { /* on norns */ }
  load();
}
start();
