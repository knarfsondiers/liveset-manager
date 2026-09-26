"use strict";
// Liveset Manager web editor. No framework, no build step: served as-is by norns.
// Device-specific behaviour (pattern format, track count, parameters) comes from
// devices.json profiles — nothing here knows about a particular brand.

const NOTE_MAX = 75;
const MIX = ["kick", "bass", "drums", "instrument"];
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
  devices: {},          // id -> profile
  deviceOrder: [],
  project: null,        // loaded project
  key: null,            // {c, p}
  dirty: false,
  timer: null,
  conflict: false,
};

// ---------- i18n ----------
function t(key, vars) {
  const dict = window.I18N[S.lang] || window.I18N.en;
  let s = dict[key] ?? window.I18N.en[key] ?? key;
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
function hasPatterns(d) { return !!(d.pattern && d.pattern.mode && d.pattern.mode !== "none"); }
function addr(track) { return track.device + " " + track.track; }
function camelotHue(k) { const n = parseInt(k, 10); return isNaN(n) ? 0 : ((n - 1) * 30 + 12) % 360; }
function camelotTag(k) { return k ? h("span", { class: "camelot", style: "--h:" + camelotHue(k), title: KEY_NAME[k] }, k + " " + (KEY_NAME[k] || "")) : null; }

// ---------- dialog ----------
const dlg = () => document.getElementById("dialog");
function openDialog(build) {
  const d = dlg();
  d.replaceChildren(build(() => d.close()));
  if (!d.open) d.showModal();
}
dlg().addEventListener("close", () => render());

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
  if (parts[0] === "p" && parts.length >= 3) return { view: parts[3] === "s" ? "song" : "project", c: parts[1], p: parts[2], song: parts[4] };
  return { view: "projects" };
}
const link = { project: (c, p) => "#/p/" + encodeURIComponent(c) + "/" + encodeURIComponent(p),
               song: (c, p, id) => link.project(c, p) + "/s/" + id };

async function load() {
  const r = route();
  if (r.view === "settings") {
    if (S.dirty) await flush();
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
async function viewProjects() {
  crumbs([{ label: t("nav.projects") }]);
  setSave("");
  let list;
  try { list = await api("GET", "projects"); } catch (e) { return showError(e); }
  const cats = [...new Set(list.map((p) => p.category))];

  const catInput = h("input", { type: "text", list: "cats", placeholder: t("projects.category"), required: true });
  const nameInput = h("input", { type: "text", placeholder: t("projects.name"), required: true });
  const msg = h("p", { class: "warn", hidden: true });
  async function create(ev) {
    ev.preventDefault();
    try {
      await api("POST", "project/create", { category: catInput.value.trim(), name: nameInput.value.trim() });
      location.hash = link.project(catInput.value.trim(), nameInput.value.trim());
    } catch (e) { msg.hidden = false; msg.textContent = errText(e); }
  }
  async function act(kind, p) {
    try {
      if (kind === "delete") {
        if (!confirm(t("projects.delete.confirm", { name: p.name }))) return;
        await api("POST", "project/delete", { category: p.category, name: p.name });
      } else {
        const to = prompt(t("projects." + kind + ".prompt"), kind === "duplicate" ? t("project.copyof", { name: p.name }) : p.name);
        if (!to || to.trim() === p.name) return;
        await api("POST", "project/" + kind, { category: p.category, name: p.name, to_category: p.category, to_name: to.trim() });
      }
      viewProjects();
    } catch (e) { alert(errText(e)); }
  }

  const groups = cats.map((c) => h("section", {},
    h("h2", { class: "group-title" }, c),
    h("ul", { class: "rows plate" }, list.filter((p) => p.category === c).map((p) => h("li", {},
      h("a", { class: "main-link", href: link.project(p.category, p.name) }, p.name),
      h("span", { class: "facts" }, p.songs === 1 ? t("projects.song") : t("projects.songs", { n: p.songs ?? "?" })),
      h("button", { class: "btn quiet small", onclick: () => act("rename", p) }, t("projects.rename")),
      h("button", { class: "btn quiet small", onclick: () => act("duplicate", p) }, t("projects.duplicate")),
      h("button", { class: "btn quiet small danger", onclick: () => act("delete", p) }, t("projects.delete")),
    )))));

  mount(
    h("h1", { class: "page-title" }, t("projects.title")),
    h("p", { class: "sub" }, t("projects.intro")),
    list.length ? groups : h("p", { class: "empty plate" }, t("projects.empty")),
    h("form", { class: "inline-form", onsubmit: create },
      h("datalist", { id: "cats" }, cats.map((c) => h("option", { value: c }))),
      catInput, nameInput, h("button", { class: "btn primary", type: "submit" }, t("projects.create"))),
    msg,
  );
}

// ---------- view: project ----------
function viewProject() {
  const P = S.project;
  crumbs([{ label: t("nav.projects"), href: "#/" }, { label: P.category }, { label: P.name }]);
  if (!S.dirty && !S.conflict) setSave("saved");

  const title = h("input", { type: "text", placeholder: t("project.newsong"), required: true });
  function addSong(ev) {
    ev.preventDefault();
    const s = { id: uid(), title: title.value.trim(), bpm: 120, camelot: "", tracks: [], sections: [] };
    P.songs.push(s);
    touch();
    location.hash = link.song(P.category, P.name, s.id);
  }
  function move(i, d) { const j = i + d; if (j < 0 || j >= P.songs.length) return; [P.songs[i], P.songs[j]] = [P.songs[j], P.songs[i]]; touch(); render(); }
  function dup(i) {
    const c = JSON.parse(JSON.stringify(P.songs[i]));
    c.id = uid(); c.title = t("project.copyof", { name: c.title });
    P.songs.splice(i + 1, 0, c); touch(); render();
  }
  function del(i) { if (!confirm(t("project.delete.confirm", { name: P.songs[i].title }))) return; P.songs.splice(i, 1); touch(); render(); }

  const tol = h("input", { type: "number", min: 0, max: 50, value: P.bpm_tolerance ?? 6, style: "width:70px",
    onchange: (e) => { P.bpm_tolerance = +e.target.value; touch(); } });

  mount(
    conflictBanner(),
    h("h1", { class: "page-title" }, P.name),
    h("p", { class: "sub" }, t("project.intro")),
    P.songs.length ? h("ul", { class: "rows plate" }, P.songs.map((s, i) => h("li", {},
      h("a", { class: "main-link", href: link.song(P.category, P.name, s.id) }, s.title),
      camelotTag(s.camelot),
      h("span", { class: "facts" }, s.bpm + " BPM"),
      h("span", { class: "facts" }, t("project.sections", { n: s.sections.length })),
      h("button", { class: "btn quiet small", onclick: () => move(i, -1), disabled: i === 0, "aria-label": t("project.up") }, "↑"),
      h("button", { class: "btn quiet small", onclick: () => move(i, 1), disabled: i === P.songs.length - 1, "aria-label": t("project.down") }, "↓"),
      h("button", { class: "btn quiet small", onclick: () => dup(i) }, t("project.duplicate")),
      h("button", { class: "btn quiet small danger", onclick: () => del(i) }, t("project.delete")),
    ))) : h("p", { class: "empty plate" }, t("project.empty")),
    h("form", { class: "inline-form", onsubmit: addSong }, title, h("button", { class: "btn primary", type: "submit" }, t("project.addsong"))),
    h("div", { class: "inline-form" }, h("label", { class: "readout" }, h("span", {}, t("project.tolerance")),
      h("span", { style: "display:flex;gap:6px;align-items:center;font-size:16px;color:inherit" }, tol, "%"))),
  );
}

// ---------- view: song ----------
function sortTracks(song) {
  song.tracks.sort((a, b) => (S.deviceOrder.indexOf(a.device) - S.deviceOrder.indexOf(b.device)) || (a.track - b.track));
}
function songDevices(song) {
  const used = new Set(song.tracks.map((tr) => tr.device));
  return S.deviceOrder.filter((d) => used.has(d) && hasPatterns(dev(d)));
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

  mount(conflictBanner(), h("div", { class: "song" }, head, songBody(song)));
}

function usedDevices(song) {
  const used = new Set(song.tracks.map((tr) => tr.device));
  return S.deviceOrder.filter((d) => used.has(d));
}

function songBody(song) {
  const devices = usedDevices(song);

  // reference faceplate: which track holds what; click to edit, click a free slot to add
  const setup = h("section", { class: "plate setup" },
    h("div", { class: "setup-head" },
      h("h2", { class: "block-title" }, t("song.tracks")),
      h("span", { class: "hint" }, t("song.tracks.hint"))),
    h("div", { class: "plates" }, S.deviceOrder.map((d) => faceplate(song, d, { onPick: (device, n, used) => {
      if (used) return editTrack(song, used);
      const tr = { id: uid(), device, track: n, name: "", mix: "instrument", nature: "auto", note: "" };
      song.tracks.push(tr); sortTracks(song); touch(); editTrack(song, tr);
    } }))));

  const rows = song.sections.map((sec, i) => sectionRow(song, sec, i, devices));

  return h("div", {},
    setup,
    h("div", { class: "sections-head" },
      h("h2", { class: "block-title" }, t("song.sections")),
      h("span", { class: "legend" },
        MIX.map((m) => h("span", {}, h("span", { class: "pad on mix-" + m }), t("mix." + m))),
        h("span", {}, h("span", { class: "pad" }), t("song.legend.off")))),
    song.tracks.length ? null : h("p", { class: "empty plate" }, t("song.empty")),
    rows,
    h("button", { class: "btn add-section", onclick: () => addSection(song) }, "+ " + t("song.addsection")),
  );
}

function sectionRow(song, sec, i, devices) {
  sec.muted = sec.muted || {};
  const flags = [sec.entry && t("song.entry"), sec.exit && t("song.exit")].filter(Boolean);
  const patterns = devices.filter((d) => hasPatterns(dev(d))).map((d) => {
    const fmt = patternFormat(dev(d));
    const v = (sec.patterns || {})[d] || "";
    return h("label", { class: "pat" }, h("span", {}, d),
      h("input", { class: "pattern" + (v ? "" : " empty"), type: "text", value: v, maxlength: 5,
        placeholder: t("song.pattern.unchanged"), "aria-label": t("song.pattern") + " " + d + " — " + sec.name,
        title: t("song.pattern.invalid", { device: dev(d).name || d, format: fmt.label }),
        oninput: (e) => {
          const s = e.target.value.trim().toUpperCase();
          const ok = !s || fmt.valid(s);
          e.target.classList.toggle("bad", !ok);
          e.target.classList.toggle("empty", !s);
          if (ok) { sec.patterns = sec.patterns || {}; if (s) sec.patterns[d] = s; else delete sec.patterns[d]; touch(); }
        } }));
  });

  const plates = devices.map((d) => {
    const pd = dev(d);
    const cols = (pd.layout && pd.layout.columns) || Math.min(pd.tracks, 8);
    const byNum = new Map(song.tracks.filter((x) => x.device === d).map((x) => [x.track, x]));
    return h("div", { class: "mini" },
      h("span", { class: "mini-name" }, d),
      h("div", { class: "mini-keys", style: "--cols:" + cols }, Array.from({ length: pd.tracks }, (_, k) => {
        const tr = byNum.get(k + 1);
        if (!tr) return h("span", { class: "pad unused", "aria-hidden": "true" });
        const on = !sec.muted[tr.id];
        const label = (tr.name || addr(tr));
        return h("button", { type: "button", class: "pad mix-" + tr.mix + (on ? " on" : ""), "aria-pressed": on ? "true" : "false",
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
    h("div", { class: "section-meta" },
      h("button", { class: "section-name", onclick: () => editSection(song, i) },
        h("span", { class: "idx" }, i + 1), h("span", { class: "name" }, sec.name)),
      flags.length ? h("span", { class: "flag" }, flags.join(" / ")) : null,
      sec.note ? h("p", { class: "section-note" }, sec.note) : null,
      h("div", { class: "pats" }, patterns)),
    h("div", { class: "plates" }, plates));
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
  return h("div", { class: "faceplate" },
    h("div", { class: "faceplate-name" }, h("strong", {}, device), " ", d.name || ""),
    h("div", { class: "faceplate-keys", style: "--cols:" + cols },
      Array.from({ length: d.tracks }, (_, k) => {
        const n = k + 1, used = byNum.get(n), isCurrent = current && current.device === device && current.track === n;
        return h("button", {
          type: "button",
          class: "fkey" + (used ? " used mix-" + used.mix : "") + (isCurrent ? " current" : ""),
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
    S.deviceOrder.map((d) => faceplate(song, d, { onPick: (device, n, used) => {
      if (used) { editTrack(song, used); return; }
      const tr = { id: uid(), device, track: n, name: "", mix: "instrument", nature: "auto", note: "" };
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
      plates.replaceChildren(...S.deviceOrder.map((d) => faceplate(song, d, { current: tr, onPick: (device, n, used) => {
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
            MIX.map((m) => h("option", { value: m, selected: m === tr.mix }, t("mix." + m))))),
        h("label", { class: "field" }, h("span", {}, t("track.nature")),
          h("select", { onchange: (e) => { tr.nature = e.target.value; touch(); } },
            NATURES.map((n) => h("option", { value: n, selected: n === (tr.nature || "auto") }, t("nature." + n)))))),
      noteField(t("track.note"), tr.note, (v) => { tr.note = v; touch(); }),
      h("div", { class: "dlg-actions" },
        h("button", { class: "btn danger", type: "button", onclick: () => {
          if (!confirm(t("track.delete.confirm", { name: tr.name || addr(tr) }))) return;
          song.tracks.splice(song.tracks.indexOf(tr), 1);
          song.sections.forEach((s) => { if (s.muted) delete s.muted[tr.id]; s.params = (s.params || []).filter((p) => p.track !== tr.id); });
          touch(); close();
        } }, t("track.delete")),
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
      h("div", { class: "dlg-actions" },
        h("div", { class: "right" },
          h("button", { class: "btn quiet small", type: "button", disabled: i === 0, onclick: () => move(-1) }, "← " + t("section.left")),
          h("button", { class: "btn quiet small", type: "button", disabled: i === song.sections.length - 1, onclick: () => move(1) }, t("section.right") + " →")),
        h("div", { class: "right" },
          h("button", { class: "btn danger", type: "button", onclick: () => {
            if (!confirm(t("section.delete.confirm", { name: sec.name }))) return;
            song.sections.splice(i, 1); touch(); close();
          } }, t("section.delete")),
          h("button", { class: "btn primary", type: "submit" }, t("btn.done")))),
    );
  });
}

// ---------- view: settings ----------
const QUANTIZE = [0, 1, 4, 8, 16];   // beats
async function viewSettings() {
  crumbs([{ label: t("nav.projects"), href: "#/" }, { label: t("settings.title") }]);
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
    h("h1", { class: "page-title" }, t("settings.title")),
    h("p", { class: "sub" }, t("settings.intro")),
    h("div", { class: "plate settings" },
      h("label", { class: "field" }, h("span", {}, t("settings.quantize")),
        h("select", { onchange: (e) => save({ mute_quantize: +e.target.value }) },
          QUANTIZE.map((b) => h("option", { value: b, selected: b === q0 }, t("settings.quantize." + b))))),
      h("p", { class: "hint", style: "margin:0" }, t("settings.quantize.help")),
    ),
  );
}

// ---------- start ----------
async function start() {
  try {
    const settings = await api("GET", "settings");
    S.lang = settings.language || "en";
  } catch (e) { /* default */ }
  document.documentElement.lang = S.lang;
  document.getElementById("settings-link").textContent = t("settings.title");
  const langSel = document.getElementById("lang");
  langSel.value = S.lang;
  langSel.addEventListener("change", async (e) => {
    S.lang = e.target.value;
    document.documentElement.lang = S.lang;
    document.getElementById("settings-link").textContent = t("settings.title");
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
  load();
}
start();
