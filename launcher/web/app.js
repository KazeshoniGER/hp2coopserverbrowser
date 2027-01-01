"use strict";
// SECURITY: everything that comes from other players (lobby names, player
// names) is only ever inserted with textContent, never as HTML.

let state = null;
let view = "menu"; // local navigation when not in a lobby
let setupDirty = false;
let profileDirty = false;
let profileChar = null;
let profileVoice = 0;
let optionsDirty = false;
let localError = null; // error text produced by the page itself

const $ = (id) => document.getElementById(id);

async function api(path, body) {
  let res;
  try {
    res = await fetch("/api/" + path, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body || {}),
    });
  } catch (_) { // (nobody there: poll says so)
    return false;
  }
  let data = {};
  try { data = await res.json(); } catch (_) {}
  if (!res.ok) {
    localError = data.error ? tMsg(data.error) : t("err.generic", { detail: res.status });
    renderError();
    return false;
  }
  return true;
}

function renderError() {
  const msg = localError || (state && tMsg(state.error)) || "";
  $("errorText").textContent = msg;
  $("error").hidden = !msg;
}

// First start / new game folder: the launcher builds the game-side mod
// (characters, Draconia). Game starts wait until it is done.
// Shown on every page as soon as the launcher knows of a newer signed version.
function renderUpdateBar() {
  const up = state.update || {};
  $("updateBar").hidden = !(up.enabled && up.available);
  $("updateBarText").textContent = t("update.banner", { version: up.latest || "?" });
  $("updateBarSub").textContent = up.error && !up.installing ? tMsg(up.error) : t("update.sub", { version: state.version || "?" });
  $("updateBarBtn").disabled = !!up.installing;
  $("updateBarBtn").textContent = up.installing ? t("update.installing", { version: up.latest || "?" }) : t("update.now");
  // Once, right after an update: the new launcher says so in green.
  $("updatedBar").hidden = !up.updatedFrom || updatedClosed || !!up.available;
  $("updatedBarText").textContent = t("update.done", { version: state.version || "?" });
}
let updatedClosed = false;

function renderModBuild() {
  const mb = state.modBuild || { state: "ready" };
  const box = $("modBuild");
  let text = "";
  if (mb.state === "working") {
    text = t("mod.working." + (mb.step || "start"));
    text += " – " + t("mod.workingHint");
  } else if (mb.state === "waiting") {
    text = t("mod.waiting");
  } else if (mb.state === "failed") {
    text = t("mod.failed", { detail: mb.error ? tMsg(mb.error) : "" });
  }
  box.hidden = !text;
  box.classList.toggle("failed", mb.state === "failed");
  $("modBuildText").textContent = text;
  $("modBuildRetry").hidden = mb.state !== "failed";
  const busy = mb.state === "working";
  for (const b of document.querySelectorAll('[data-action="solo"],[data-action="start"]')) b.disabled = busy;
}

function el(tag, text, cls) {
  const e = document.createElement(tag);
  if (text !== undefined && text !== null) e.textContent = String(text);
  if (cls) e.className = cls;
  return e;
}

// Character ids: "<id>" or "<id>_<look>" for characters with look variants.
function charBase(id) {
  const i = (id || "").indexOf("_");
  return i < 0 ? { base: id || "harry", look: -1 } : { base: id.slice(0, i), look: Number(id.slice(i + 1)) };
}

function charName(id) {
  const { base, look } = charBase(id);
  const key = "char." + base;
  let name = t(key);
  if (name === key) {
    const c = (state && state.characters || []).find((c) => c.id === base);
    name = c ? c.name : "Harry Potter";
  }
  return look >= 0 ? name + " · " + t("char.look", { n: look + 1 }) : name;
}

function shortId(id) {
  return id ? id.slice(0, 8) : "";
}

// ---------- rendering ----------

let appliedLang = null;

function render() {
  if (!state) return;
  const s = state.settings;
  if (appliedLang !== s.language) {
    setLang(s.language);
    applyStaticText();
    appliedLang = s.language;
  }
  const needsSetup = !s.playerName || !state.gameFound;

  let v = view;
  if (state.mode === "lobby") v = "room";
  else if (state.mode === "joining") v = "joining";
  else if (needsSetup) v = "setup";
  for (const sec of document.querySelectorAll(".view")) sec.hidden = sec.id !== "v-" + v;

  const who = $("who");
  who.textContent = "";
  if (s.playerName) {
    who.append(t("player") + ": ", el("b", s.playerName), " · ", charName(s.character));
  }

  renderError();
  renderModBuild();
  renderUpdateBar();
  renderSaves();
  $("createdBy").textContent = t("footer.createdBy", { name: "Kazeshoni" });
  $("footerVersion").textContent = t("options.version", { version: state.version || "?" });
  $("status").textContent = tMsg(state.status);

  if (v === "setup") renderSetup();
  if (v === "browse") renderBrowse();
  if (v === "room") renderRoom();
  if (v === "profile") renderProfile();
  if (v === "options") renderOptions();
  if (v === "solo") renderSolo();
  if (v === "menu") {
    // only while the host of our last game still waits for us
    $("rejoinBtn").hidden = !state.rejoin;
    $("rejoinSub").textContent = state.rejoin ? t("menu.rejoin.sub", { name: state.rejoin }) : "";
  }
}

let soloStart = "new";
function renderSolo() {
  fillStartSelect($("soloStart"), "solo", state.starts || [], soloStart, state.gameRunning);
}

$("soloStart").addEventListener("change", (e) => { soloStart = e.target.value; });
for (const r of document.querySelectorAll('input[name="soloKind"]')) {
  r.addEventListener("change", () => {
    const first = (state.starts || []).find((o) => startKind(o.id) === r.value);
    soloStart = first ? first.id : "";
    render();
  });
}
// renderChars draws the character picker: names on the left (grouped),
// preview and look variants of the selected character on the right.
// onPick gets the chosen id ("<id>" or "<id>_<look>").
const previewCache = {};

const VOICE_STEPS = 6; // half tones up and down (voices.go)

function renderChars(container, selected, voice, disabled, onPick) {
  const sel = charBase(selected);
  const cur = state.characters.find((c) => c.id === sel.base) || state.characters[0];
  const selId = cur.looks ? cur.id + "_" + Math.max(0, sel.look) : cur.id;

  // render() runs on every state poll: only rebuild when something changed,
  // so clicks and scrolling are never lost.
  const sig = [selId, disabled, appliedLang].join("|");
  if (container.dataset.sig === sig) {
    if (container.dataset.voice !== String(voice)) {
      container.dataset.voice = voice;
      container.querySelector(".voice").setVoice(voice);
    }
    return;
  }
  container.dataset.voice = voice;
  container.dataset.sig = sig;

  // Keep the list's scroll position across re-renders.
  const oldList = container.querySelector(".charlist");
  const scroll = oldList ? oldList.scrollTop : 0;
  const oldPics = container.querySelector(".pics");
  if (oldPics && viewers.has(oldPics)) viewers.get(oldPics).destroy();
  container.textContent = "";
  container.className = "charpick";
  const row = voiceRow(selId, voice, disabled, onPick);

  const list = el("div", null, "charlist");
  let group = null;
  for (const c of state.characters) {
    if (c.group !== group) {
      group = c.group;
      list.append(el("div", t("group." + group), "chargroup"));
    }
    const b = el("button", charName(c.id));
    if (c.id === cur.id) b.classList.add("sel");
    b.disabled = disabled;
    b.addEventListener("click", () => onPick(c.looks ? c.id + "_0" : c.id, row.voice()));
    list.append(b);
  }

  const side = el("div", null, "charside");
  side.append(el("h4", charName(cur.id)));
  if (cur.looks) {
    const looks = el("div", null, "looks");
    for (let i = 0; i < cur.looks; i++) {
      const b = el("button", String(i + 1));
      if (selId === cur.id + "_" + i) b.classList.add("sel");
      b.disabled = disabled;
      b.title = t("char.look", { n: i + 1 });
      b.addEventListener("click", () => onPick(cur.id + "_" + i, row.voice()));
      looks.append(b);
    }
    side.append(looks);
  }
  const pics = el("div", null, "pics");
  side.append(pics);
  side.append(el("p", t("char.previewHint"), "hint"));
  side.append(row);
  container.append(list, side);
  list.scrollTop = scroll;
  fillPreview(pics, selId);
}

// voiceRow: the slider for the character's voice, with a button to hear it.
let voiceSound = null;

function voiceRow(id, voice, disabled, onPick) {
  const row = el("div", null, "voice");
  const label = el("label", t("char.voice"));
  const range = el("input");
  range.type = "range";
  range.min = -VOICE_STEPS;
  range.max = VOICE_STEPS;
  range.step = 1;
  range.value = voice;
  range.disabled = disabled;
  range.title = t("char.voiceHint");
  const value = el("span", null, "voiceval");
  const show = () => { value.textContent = (range.value > 0 ? "+" : "") + range.value; };
  show();
  range.addEventListener("input", show);
  range.addEventListener("change", () => onPick(id, Number(range.value)));
  label.append(range);
  const hear = el("button", "\u25b6");
  hear.title = t("char.voiceHear");
  hear.setAttribute("aria-label", hear.title);
  hear.addEventListener("click", () => {
    if (voiceSound) voiceSound.pause();
    voiceSound = new Audio("/api/voice?id=" + encodeURIComponent(id) + "&voice=" + range.value);
    voiceSound.play().catch((e) => {
      if (e.name !== "AbortError") hear.disabled = true; // (that one: clicked again)
    });
  });
  row.append(label, value, hear, el("p", t("char.voiceHint"), "hint"));
  row.voice = () => Number(range.value);
  row.setVoice = (v) => { range.value = v; show(); };
  return row;
}

const viewers = new WeakMap(); // box -> running 3D viewer

async function fillPreview(box, id) {
  let p = previewCache[id];
  if (!p) {
    try {
      const r = await fetch("/api/preview?id=" + encodeURIComponent(id));
      p = await r.json();
    } catch (e) {
      p = { state: "failed" };
    }
    if (p.state === "ready") previewCache[id] = p;
    else setTimeout(() => { if (box.isConnected) fillPreview(box, id); }, 3000);
  }
  if (!box.isConnected) return;
  const old = viewers.get(box);
  if (old) { old.destroy(); viewers.delete(box); }
  box.textContent = "";
  if (p.state === "working") { box.append(el("p", t("char.previewWorking"), "hint")); return; }
  if (p.state !== "ready") { box.append(el("p", t("char.previewFailed"), "hint")); return; }

  const images = p.images || [];
  if (p.mesh) {
    // 3D model; material n uses texture n of the chosen look.
    const canvas = document.createElement("canvas");
    canvas.className = "model3d";
    box.append(canvas);
    canvas.addEventListener("viewer-error", () => { canvas.replaceWith(el("p", t("char.previewNone"), "hint")); });
    const urlOf = (name) => "/preview/" + encodeURIComponent(name) + ".bmp";
    const model = p.posed ? "/preview/posed/" + encodeURIComponent(p.posed) + ".psk"
      : "/preview/mesh/" + encodeURIComponent(p.mesh) + ".psk";
    const v = ModelViewer.create(canvas, model, (i, matName) => {
      const byIndex = images.find((n) => n.endsWith("Tex" + i));
      if (byIndex) return urlOf(byIndex);
      return /^[A-Za-z0-9_]+$/.test(matName) ? urlOf(matName) : "";
    });
    viewers.set(box, v);
  }
  if (!images.length && !p.mesh) { box.append(el("p", t("char.previewNone"), "hint")); return; }
  const strip = el("div", null, "texstrip");
  for (const name of images) {
    const img = document.createElement("img");
    img.src = "/preview/" + encodeURIComponent(name) + ".bmp";
    img.alt = name;
    img.title = name;
    strip.append(img);
  }
  box.append(strip);
}

// The Extended Mod's page (README: Installation).
const EXTENDED_PAGE = "https://hp-games.net/mods-cs-hp2pcextendedmod-en";

// A lobby's Extended Mod as players read it (extended.go: gameTagText).
function gameTagText(tag) {
  const names = { fc: "AdvFC", adv4: "Adv4", adv10: "Adv10" };
  const parts = tag.split(" ")[0].split("+");
  return [parts[0], ...parts.slice(1).map((p) => names[p] || p)].join(" + ");
}

function gameFolderHint() {
  if (!state.gameFound) return t("setup.missing");
  return state.extended.ok ? t("setup.extended", { version: state.extended.version }) : t("setup.noExtended");
}

function renderSetup() {
  const s = state.settings;
  if (!setupDirty) {
    $("setupName").value = s.playerName || "";
    $("setupPath").value = s.gamePath || "";
    $("setupLang").value = s.language || "en";
  }
  setPathHint("setupPathHint");
}

function renderProfile() {
  if (!profileDirty) {
    $("profileName").value = state.settings.playerName || "";
    profileChar = state.settings.character;
    profileVoice = state.settings.voice || 0;
  }
  renderChars($("profileChars"), profileChar, profileVoice, false, (id, voice) => { profileChar = id; profileVoice = voice; profileDirty = true; render(); });
}

function fillLangSelects() {
  for (const sel of document.querySelectorAll(".lang-select")) {
    if (!sel.options.length) for (const [code, name] of LANGUAGES) sel.append(new Option(name, code));
  }
}

function setPathHint(id) {
  const h = $(id);
  h.textContent = gameFolderHint();
  const ready = state.gameFound && state.extended.ok;
  h.className = "hint " + (ready ? "ok" : "bad");
  if (state.gameFound && !ready) {
    const a = el("a", t("setup.extendedLink"));
    a.href = EXTENDED_PAGE;
    a.target = "_blank";
    a.rel = "noopener noreferrer";
    h.append(" ", a);
  }
}

function renderOptions() {
  const sel = $("optionsLang");
  if (!optionsDirty) {
    sel.value = state.settings.language || "en";
    $("optionsPath").value = state.settings.gamePath || "";
  }
  setPathHint("optionsPathHint");
  $("versionInfo").textContent = t("options.version", { version: state.version || "?" });
  const up = state.update || {};
  $("updateOptions").hidden = !up.enabled;
  if (!optionsDirty) $("optionsUpdateCheck").checked = !state.settings.noUpdateCheck;
  // One button: "Check now", or "Install version …" once a newer one is known.
  const btn = $("optionsUpdateBtn");
  btn.dataset.action = up.available ? "installUpdate" : "checkUpdate";
  btn.className = up.available ? "" : "secondary";
  btn.disabled = !!(up.checking || up.installing);
  btn.textContent = up.installing ? t("update.installing", { version: up.latest || "?" })
    : up.available ? t("update.title", { version: up.latest }) : t("btn.checkUpdate");
  const done = up.updatedFrom && !up.available && !up.checking && !up.error;
  $("updateStatus").className = done ? "hint ok" : up.error ? "hint bad" : "hint";
  $("updateStatus").textContent = up.checking ? t("update.checking")
    : up.error ? tMsg(up.error)
    : done ? t("update.done", { version: state.version })
    : up.available ? "" : up.checked ? t("update.current") : "";
}

function renderBrowse() {
  const rows = $("lobbyRows");
  rows.textContent = "";
  for (const l of state.lobbies) {
    const tr = document.createElement("tr");
    tr.append(el("td", l.locked ? "🔒" : "", "lock"));
    tr.append(el("td", l.name));
    const host = el("td", l.hostName);
    host.title = t("browse.hostId", { id: shortId(l.id) });
    host.append(el("span", " #" + shortId(l.id).slice(0, 4), "hint"));
    if (l.app && l.app !== state.version) host.append(el("div", t("browse.otherVersion", { version: l.app }), "hint bad"));
    else if (state.extended.tag && l.game !== state.extended.tag) host.append(el("div", t("browse.otherGame", { game: l.game ? gameTagText(l.game) : "?" }), "hint bad"));
    tr.append(host);
    tr.append(el("td", l.players + "/" + l.max));
    const td = document.createElement("td");
    // (our own seat in a running game: full for everybody else)
    const back = !!state.rejoin && l.id === state.rejoinId;
    const btn = el("button", t(back ? "menu.rejoin" : "btn.join"));
    btn.disabled = !back && l.players >= l.max;
    if (back) btn.dataset.action = "rejoin";
    else btn.addEventListener("click", () => joinLobby(l));
    td.append(btn);
    tr.append(td);
    rows.append(tr);
  }
  $("lobbyEmpty").textContent = state.refreshing
    ? t("browse.searching")
    : state.lobbies.length ? "" : t("browse.empty");
  $("refreshBtn").disabled = state.refreshing;
}

function renderRoom() {
  const r = state.room;
  $("roomName").textContent = r.name;
  $("roomLock").textContent = r.locked ? t("room.locked") : t("room.open");
  const ul = $("players");
  ul.textContent = "";
  for (const p of r.players) {
    const li = document.createElement("li");
    const left = el("span", p.name || "?");
    if (p.isHost) left.append(el("span", t("room.host"), "tag"));
    if (p.isYou) left.append(el("span", t("room.you"), "tag"));
    const right = el("span", charName(p.character), "char");
    right.append(el("span", p.ready ? t("room.ready") : t("room.notReady"), p.ready ? "badge ok" : "badge"));
    if (r.isHost && !p.isYou) {
      const kick = el("button", t("btn.kick"), "link danger");
      kick.disabled = state.gameRunning;
      kick.onclick = () => {
        if (confirm(t("room.kickConfirm", { name: p.name || "?" }))) api("kick").then(poll);
      };
      right.append(kick);
    }
    li.append(left, right);
    ul.append(li);
  }
  if (r.players.length < 2) ul.append(el("li", t("room.waiting"), "empty"));

  const ready = $("readyBtn");
  ready.textContent = r.myReady ? t("btn.unready") : t("btn.ready");
  ready.className = r.myReady ? "secondary" : "";
  ready.disabled = state.gameRunning;

  const start = $("startBtn");
  start.hidden = !r.isHost;
  start.disabled = !r.allReady || state.gameRunning;

  const other = r.peerName || "?";
  $("relaunchBtn").hidden = !r.relaunch;
  $("aloneBtn").hidden = !(r.isHost && r.lost && !r.alone);
  let hint;
  if (r.lost && r.isHost) hint = t("room.hint.lost", { name: other });
  else if (r.lost) hint = t("room.hint.reconnecting", { name: other });
  else if (r.relaunch) hint = t("room.hint.relaunch", { name: other });
  else if (r.alone) hint = t("room.hint.alone");
  else if (r.hostEnded) hint = t("room.hint.closeOld");
  else if (state.gameRunning) hint = t("room.hint.running");
  else if (!r.myReady) hint = t("room.hint.pickAndReady");
  else if (!r.allReady) hint = t("room.hint.waitReady");
  else hint = r.isHost ? t("room.hint.host") : t("room.hint.guest");
  $("roomHint").textContent = hint;

  // The lobby character is separate from the profile and locked while ready.
  // Both players may pick the same character.
  renderStart(r);
  renderChat(r.chat || []);

  renderChars($("chars"), r.myChar, r.myVoice, state.gameRunning || r.myReady,
    (id, voice) => api("lobbyCharacter", { character: id, voice: String(voice) }).then(poll));
}

// A map as players know it (places.go), else its own name.
function placeName(map) {
  return (state.places || {})[(map || "").toLowerCase()] || map || "";
}

function startLabel(id) {
  if (!id || id === "new") return t("start.new");
  if (id.startsWith("ch:")) return t("start.chapter", { n: id.slice(3) });
  if (id.startsWith("map:")) return t("start.custom", { name: id.slice(4) });
  if (id.startsWith("save:")) {
    // several saves: told apart by their time (and partner, see the list)
    const [, map, at] = id.split(":");
    const when = Number(at) > 0 ? " · " + new Date(at * 1000).toLocaleString(document.documentElement.lang, { dateStyle: "short", timeStyle: "short" }) : "";
    return t("start.save", { map: placeName(map) }) + when;
  }
  return id;
}

// Start points come in three kinds, chosen with the radio buttons above the
// list: the campaign (new game, chapters), shared saves ("save:...", lobby
// only) and custom maps ("map:...").
function startKind(id) {
  if (id && id.startsWith("save:")) return "load";
  return id && id.startsWith("map:") ? "custom" : "campaign";
}

function kindChoice(name) {
  const r = document.querySelector('input[name="' + name + 'Kind"]:checked');
  return r ? r.value : "campaign";
}

function setKindChoice(name, kind) {
  for (const r of document.querySelectorAll('input[name="' + name + 'Kind"]')) r.checked = r.value === kind;
}

// Fills sel with the options of the chosen kind; keeps value if possible.
function fillStartSelect(sel, kindName, options, value, disabled) {
  const has = (k) => options.some((o) => startKind(o.id) === k);
  // (its last save was deleted)
  if (kindChoice(kindName) === "load" && !has("load")) setKindChoice(kindName, startKind(value));
  const kind = kindChoice(kindName);
  for (const r of document.querySelectorAll('input[name="' + kindName + 'Kind"]')) {
    r.disabled = disabled || (r.value !== "campaign" && !has(r.value));
    if (r.value === "load") r.parentElement.title = has("load") ? "" : t("saves.none");
  }
  const list = options.filter((o) => startKind(o.id) === kind);
  const key = kind + "|" + list.map((o) => o.id).join("|") + "|" + currentLang;
  if (sel.dataset.key !== key) {
    sel.dataset.key = key;
    sel.textContent = "";
    for (const o of list) {
      const opt = document.createElement("option");
      opt.value = o.id;
      opt.textContent = startLabel(o.id) + (o.partner ? " · " + o.partner : "");
      sel.append(opt);
    }
    if (!list.length) {
      const opt = document.createElement("option");
      opt.value = "";
      opt.textContent = t("start.noCustom");
      sel.append(opt);
    }
  }
  if (document.activeElement !== sel && list.some((o) => o.id === value)) sel.value = value;
  sel.disabled = disabled || !list.length;
}

function renderStart(r) {
  renderRevive(r);
  const sel = $("startSel");
  sel.hidden = !r.isHost;
  $("roomKind").hidden = !r.isHost;
  $("roomSavesBtn").hidden = startKind(r.start) !== "load";
  $("startText").hidden = r.isHost;
  $("startText").textContent = startLabel(r.start);
  if (r.isHost) {
    if (document.activeElement && document.activeElement.name !== "roomKind") setKindChoice("room", startKind(r.start));
    fillStartSelect(sel, "room", r.starts || [], r.start, state.gameRunning);
  }
  const warn = $("startWarn");
  warn.hidden = r.startOk;
  warn.textContent = r.startOk || !r.startProblem ? "" : tMsg(r.startProblem);
}

// Host only: may an unconscious partner be revived with a spell?
function renderRevive(r) {
  for (const el of document.querySelectorAll('input[name="revive"]')) {
    if (document.activeElement !== el) el.checked = (el.value === "true") === !!r.revive;
    el.disabled = !r.isHost || state.gameRunning;
  }
}

for (const el of document.querySelectorAll('input[name="revive"]')) {
  el.addEventListener("change", () => api("revive", { allow: el.value }).then(poll));
}

for (const r of document.querySelectorAll('input[name="roomKind"]')) {
  r.addEventListener("change", () => {
    const first = ((state.room && state.room.starts) || []).find((o) => startKind(o.id) === r.value);
    if (first) api("startPoint", { start: first.id }).then(poll);
  });
}

$("startSel").addEventListener("change", (e) => {
  api("startPoint", { start: e.target.value }).then(poll);
});

// Chat lines are plain text (textContent only). Re-rendered only when they
// change, so scrolling and text selection are not disturbed.
let chatKey = "";
function renderChat(lines) {
  const key = lines.length + "|" + (lines.length ? lines[lines.length - 1].at + lines[lines.length - 1].text : "") + "|" + currentLang;
  if (key === chatKey) return;
  chatKey = key;
  const ul = $("chatLog");
  const atBottom = ul.scrollTop + ul.clientHeight >= ul.scrollHeight - 8;
  ul.textContent = "";
  if (!lines.length) ul.append(el("li", t("chat.empty"), "empty"));
  for (const c of lines) {
    const li = document.createElement("li");
    if (c.system) {
      li.className = "system";
      li.textContent = t(c.system, { name: c.from || "?" });
    } else {
      li.className = c.mine ? "mine" : "";
      li.append(el("b", (c.from || "?") + ": "), document.createTextNode(c.text));
    }
    ul.append(li);
  }
  if (atBottom) ul.scrollTop = ul.scrollHeight;
}

$("chatForm").addEventListener("submit", (e) => {
  e.preventDefault();
  const inp = $("chatInput");
  const text = inp.value.trim();
  if (!text) return;
  inp.value = "";
  api("chat", { text }).then(poll);
});

// ---------- actions ----------

function joinLobby(l) {
  if (!l.locked) {
    api("join", { id: l.id }).then(poll);
    return;
  }
  const dlg = $("pwDialog");
  $("pwTitle").textContent = t("pw.title", { name: l.name });
  $("pwInput").value = "";
  dlg.returnValue = "";
  dlg.onclose = () => {
    if (dlg.returnValue === "ok") api("join", { id: l.id, password: $("pwInput").value }).then(poll);
  };
  dlg.showModal();
}

// A question before something that cannot be taken back; Enter says no.
function ask(title, text, no, yes, then) {
  const dlg = $("askDialog");
  $("askTitle").textContent = title;
  $("askText").textContent = text;
  $("askNo").textContent = no;
  $("askYes").textContent = yes;
  dlg.returnValue = "";
  dlg.onclose = () => { if (dlg.returnValue === "ok") then().then(poll); };
  dlg.showModal();
}

// Our shared saves with one player, each with a button to delete it.
let savesKey = "";
function renderSaves() {
  const saves = state.saves || [];
  $("optionsSaves").hidden = !saves.length;
  if (!$("savesDialog").open) { savesKey = ""; return; }
  const sel = $("savesPartner");
  const key = JSON.stringify([saves, state.gameRunning, currentLang]);
  if (key === savesKey) return;
  savesKey = key;
  // (newest first, so each player's newest name counts)
  const players = new Map();
  for (const o of saves) {
    const p = players.get(o.partnerId) || { id: o.partnerId, name: o.partner || "?", n: 0 };
    p.n++;
    players.set(o.partnerId, p);
  }
  const list = [...players.values()].sort((a, b) => a.name.localeCompare(b.name, currentLang));
  const peer = state.room && state.room.peerName;
  const pick = list.find((p) => p.id === sel.value) || list.find((p) => p.name === peer) || players.get((saves[0] || {}).partnerId);
  sel.replaceChildren(...list.map((p) => {
    const twice = list.some((q) => q !== p && q.name === p.name);
    const opt = el("option", p.name + (twice ? " #" + shortId(p.id).slice(0, 4) : "") + " (" + p.n + ")");
    opt.value = p.id;
    return opt;
  }));
  if (pick) sel.value = pick.id;
  $("savesPlayer").hidden = !list.length;
  listSaves(saves.filter((o) => o.partnerId === sel.value));
}

function listSaves(saves) {
  $("savesList").replaceChildren(...saves.map((o) => {
    const li = el("li"), del = el("button", t("saves.delete"), "danger small");
    del.disabled = state.gameRunning;
    del.addEventListener("click", () => ask(t("saves.ask"), startLabel(o.id) + " · " + (o.partner || "?") + ". " + t("saves.askText"),
      t("btn.cancel"), t("saves.delete"), () => { localError = null; return api("deleteSave", { save: o.id }); }));
    li.append(el("span", startLabel(o.id)), del);
    return li;
  }));
  if (!saves.length) $("savesList").append(el("li", t("saves.none"), "hint"));
}

$("savesPartner").addEventListener("change", () => { savesKey = ""; renderSaves(); });

// The newest versions of CHANGELOG.md, which is built into the launcher.
const NEWS_VERSIONS = 10;

function parseNews(md) {
  const out = [];
  for (const line of md.split(/\r?\n/)) {
    const head = /^## (\d+\.\d+\.\d+)\s*$/.exec(line);
    if (head) {
      if (out.length === NEWS_VERSIONS) break;
      out.push({ version: head[1], items: [] });
    } else if (out.length && line.startsWith("- ")) {
      out[out.length - 1].items.push(line.slice(2));
    }
  }
  return out;
}

// **bold**, *italic* and `code` of one line, as elements (never as HTML).
function newsLine(text, tag = "li") {
  const line = el(tag);
  for (const part of text.split(/(\*\*.+?\*\*|\*.+?\*|`.+?`)/)) {
    if (/^\*\*.+\*\*$/.test(part)) line.append(newsLine(part.slice(2, -2), "b"));
    else if (/^\*.+\*$/.test(part)) line.append(el("i", part.slice(1, -1)));
    else if (/^`.+`$/.test(part)) line.append(el("code", part.slice(1, -1)));
    else line.append(part);
  }
  return line;
}

// The newest version is open; right after an update, all that came with it.
async function showNews() {
  let news = [];
  try { news = parseNews(await (await fetch("changelog.md")).text()); } catch (_) { return; }
  const from = news.findIndex((n) => n.version === ((state && state.update) || {}).updatedFrom);
  $("newsList").replaceChildren(...news.map((n, i) => {
    const box = el("details");
    box.open = i < Math.max(1, from);
    const items = el("ul");
    items.append(...n.items.map((i) => newsLine(i)));
    box.append(el("summary", n.version), items);
    return box;
  }));
  if (!$("newsDialog").open) $("newsDialog").showModal();
  $("newsList").scrollTop = 0;
}

// Which folder was found; what is typed in the other fields stays.
async function detectGame() {
  if (!await api("detectGame")) return;
  const res = await fetch("/api/state", { cache: "no-store" });
  const path = (await res.json()).settings.gamePath || "";
  $("setupPath").value = path;
  $("optionsPath").value = path;
}

const actions = {
  closePassword: () => $("pwDialog").close("cancel"),
  showNews,
  closeNews: () => $("newsDialog").close(),
  showSaves: () => { if (!$("savesDialog").open) $("savesDialog").showModal(); renderSaves(); },
  closeSaves: () => $("savesDialog").close(),
  openLogs: () => api("openLogs"),
  clearError: () => { localError = null; return api("clearError"); },
  retryModBuild: () => api("retryModBuild"),
  detectGame,
  saveSetup: async () => {
    const ok = await api("settings", {
      playerName: $("setupName").value, gamePath: $("setupPath").value, language: $("setupLang").value,
    });
    if (ok) { setupDirty = false; view = "menu"; }
    // (an empty name keeps this page: show where)
    if (!$("setupName").value.trim()) $("setupName").focus();
  },
  showMenu: () => { view = "menu"; },
  pickGame: async (btn) => {
    const res = await fetch("/api/pickGame", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ title: t("dialog.pickGame") }),
    });
    let data = {};
    try { data = await res.json(); } catch (_) {}
    if (!res.ok) { localError = data.error ? tMsg(data.error) : t("err.generic", { detail: res.status }); return; }
    if (!data.path) return; // cancelled
    if (data.valid) {
      // a valid folder is stored right away; other fields stay as typed
      await api("settings", { gamePath: data.path });
      $(btn.dataset.target).value = data.path;
      if (btn.dataset.target === "optionsPath") optionsDirty = false;
    } else {
      $(btn.dataset.target).value = data.path;
      if (btn.dataset.target === "setupPath") setupDirty = true; else optionsDirty = true;
      localError = t("err.notGameFolder");
    }
  },
  showSolo: () => { view = "solo"; },
  solo: () => soloStart ? api("solo", { start: soloStart }) : null,
  showProfile: () => { profileDirty = false; view = "profile"; },
  saveProfile: async () => {
    const ok = await api("settings", { playerName: $("profileName").value });
    if (ok && profileChar) await api("character", { character: profileChar, voice: String(profileVoice) });
    if (ok) { profileDirty = false; view = "menu"; }
  },
  showOptions: () => { optionsDirty = false; view = "options"; },
  saveOptions: async () => {
    const ok = await api("settings", {
      gamePath: $("optionsPath").value, language: $("optionsLang").value,
      updateCheck: String($("optionsUpdateCheck").checked),
    });
    if (ok) { optionsDirty = false; view = "menu"; }
  },
  showHost: () => {
    view = "host";
    $("hostName").value = t("host.defaultName", { name: state.settings.playerName });
    $("hostPassword").value = "";
  },
  showBrowse: () => { view = "browse"; return api("refresh"); },
  refresh: () => api("refresh"),
  createLobby: () => {
    const name = $("hostName").value, password = $("hostPassword").value;
    if (password.trim()) return api("host", { name, password });
    // Without a password anyone can join and see the host's IP address.
    const dlg = $("openDialog");
    dlg.returnValue = "";
    dlg.onclose = () => {
      if (dlg.returnValue === "ok") api("host", { name, password }).then(poll);
    };
    dlg.showModal();
  },
  leave: () => {
    const r = state.room;
    const leave = () => { view = "menu"; return api("leave"); };
    if (!r || !(state.gameRunning || r.lost || r.relaunch) || r.alone || r.hostEnded) return leave();
    ask(t("room.leaveAsk"), t(r.isHost ? "room.leaveHost" : "room.leaveGuest", { name: r.peerName || "?" }),
      t("room.stay"), t("btn.leaveLobby"), leave);
  },
  start: () => api("start"),
  rejoin: () => api("rejoin"),
  relaunch: () => api("relaunch"),
  playAlone: () => ask(t("btn.playAlone"), t("room.hint.alone"), t("btn.cancel"), t("btn.playAlone"), () => api("playAlone")),
  toggleReady: () => api("ready", { ready: String(!(state.room && state.room.myReady)) }),
  checkUpdate: () => api("checkUpdate"),
  installUpdate: async () => {
    if (await api("installUpdate")) updating = true;
  },
  closeUpdated: () => { updatedClosed = true; render(); },
  quit: async () => {
    const msg = t("quit.done");
    await api("quit");
    document.body.textContent = msg;
  },
};

document.addEventListener("click", async (e) => {
  const target = e.target.closest("[data-action]");
  if (!target) return;
  e.preventDefault();
  const fn = actions[target.dataset.action];
  if (fn) {
    if (target.dataset.action !== "clearError") localError = null;
    await fn(target);
    poll();
  }
});
for (const id of ["setupName", "setupPath"]) $(id).addEventListener("input", () => { setupDirty = true; });
$("profileName").addEventListener("input", () => { profileDirty = true; });
$("optionsPath").addEventListener("input", () => { optionsDirty = true; });
$("optionsUpdateCheck").addEventListener("change", () => { optionsDirty = true; });
let previewLang = null;
for (const id of ["optionsLang", "setupLang"]) {
  $(id).addEventListener("change", () => {
    // preview the language right away; it is stored on "Save"
    if (id === "optionsLang") optionsDirty = true; else setupDirty = true;
    previewLang = $(id).value;
    setLang(previewLang);
    applyStaticText();
    appliedLang = previewLang;
    render();
  });
}

let updating = false;

// The launcher behind this window is gone or stuck. The window cannot end
// with it, and its buttons do nothing any more: say so, over everything else.
const missedMax = 3;
let missed = 0;
function showDown() {
  const dlg = $("downDialog");
  $("downTitle").textContent = t("down.title");
  $("downText").textContent = t("down.text", { rejoin: t("menu.rejoin"), load: t("start.kind.load") });
  if (!dlg.open) dlg.showModal();
}

async function poll() {
  try {
    const res = await fetch("/api/state", { cache: "no-store", signal: AbortSignal.timeout(20000) });
    state = await res.json();
    missed = 0;
    if ($("downDialog").open) $("downDialog").close();
    if (previewLang && (setupDirty || optionsDirty)) {
      state.settings.language = previewLang; // keep the preview until saved
    } else {
      previewLang = null;
    }
    render();
  } catch (_) {
    if (updating) { // the old launcher is gone, the new one opens its own window
      document.body.textContent = t("update.restarting");
      setTimeout(() => window.close(), 1500);
      return;
    }
    if (++missed >= missedMax) showDown();
  }
}

fillLangSelects();
applyStaticText();
poll();
setInterval(poll, 1000);
// Tell the launcher the window is closing, so it can end itself.
window.addEventListener("pagehide", () => {
  navigator.sendBeacon("/api/bye", new Blob(["{}"], { type: "application/json" }));
});
// keep the lobby list fresh while browsing
setInterval(() => { if (state && view === "browse" && state.mode === "idle") api("refresh"); }, 15000);
