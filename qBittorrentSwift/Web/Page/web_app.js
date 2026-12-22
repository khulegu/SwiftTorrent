"use strict";
const $ = id => document.getElementById(id);
const selected = new Set();
let torrents = [], sort = { key: "name", down: false }, timer;

async function call(name, fields) {
  const options = fields ? { method: "POST", body: fields instanceof FormData ? fields : new URLSearchParams(fields) } : {};
  const answer = await fetch("api/v2/" + name, options);
  if (answer.status === 403) { show("login"); throw new Error("signed out"); }
  return answer;
}

function show(page) {
  $("login").hidden = page !== "login";
  $("app").hidden = page !== "app";
  clearTimeout(timer);
  if (page === "app") refresh();
}

const units = ["B", "KiB", "MiB", "GiB", "TiB"];
function size(bytes) {
  let unit = 0;
  while (bytes >= 1024 && unit < units.length - 1) { bytes /= 1024; unit++; }
  return bytes.toFixed(unit ? 1 : 0) + " " + units[unit];
}
const speed = bytes => bytes ? size(bytes) + "/s" : "";
function eta(seconds) {
  if (seconds >= 8640000) return "∞";
  const h = Math.floor(seconds / 3600), m = Math.floor(seconds % 3600 / 60);
  return h ? `${h}h ${m}m` : m ? `${m}m` : `${seconds}s`;
}
const states = { metaDL: "Getting metadata", forcedMetaDL: "Getting metadata", downloading: "Downloading", forcedDL: "[F] Downloading", stalledDL: "Stalled", uploading: "Seeding",
  forcedUP: "[F] Seeding", stalledUP: "Seeding", stoppedDL: "Stopped", stoppedUP: "Completed", queuedDL: "Queued", queuedUP: "Queued", checkingDL: "Checking", checkingUP: "Checking", moving: "Moving", error: "Errored" };
const groups = {
  downloading: t => /DL$|^downloading$/.test(t.state), seeding: t => ["uploading", "stalledUP", "forcedUP", "queuedUP"].includes(t.state), completed: t => t.progress >= 1,
  stopped: t => t.state.startsWith("stopped"), active: t => t.dlspeed > 0 || t.upspeed > 0, errored: t => t.state === "error" };

async function refresh() {
  clearTimeout(timer);
  try {
    const data = await (await call("sync/maindata")).json();
    torrents = Object.values(data.torrents);
    const known = new Set(torrents.map(t => t.hash));
    selected.forEach(hash => known.has(hash) || selected.delete(hash));
    fillCategories(Object.keys(data.categories));
    const state = data.server_state;
    $("free").textContent = size(state.free_space_on_disk) + " free";
    $("speeds").textContent = `↓ ${speed(state.dl_info_speed) || "0 B/s"}   ↑ ${speed(state.up_info_speed) || "0 B/s"}`;
    $("turtle").checked = state.use_alt_speed_limits;
    draw();
  } catch (error) {
    if (error.message === "signed out") return;
  }
  timer = setTimeout(refresh, 1500);
}

function fillCategories(names) {
  names.sort((a, b) => a.localeCompare(b));
  const box = $("category"), now = box.value;
  if ([...box.options].slice(1).map(o => o.value).join("\n") === names.join("\n")) return;
  box.replaceChildren(new Option("All categories", ""), ...names.map(name => new Option(name, name)));
  box.value = names.includes(now) ? now : "";
  $("categories").replaceChildren(...names.map(name => new Option(name)));
}

function visible() {
  const text = $("search").value.toLowerCase(), category = $("category").value, group = groups[$("filter").value];
  const order = (a, b) => typeof a === "string" ? a.localeCompare(b) : a - b;
  return torrents.filter(t => t.name.toLowerCase().includes(text) && (!category || t.category === category) && (!group || group(t)))
    .sort((a, b) => order(a[sort.key], b[sort.key]) * (sort.down ? -1 : 1));
}

// Names come from strangers, so they only ever go in as text.
function cell(row, content) {
  const td = row.insertCell();
  typeof content === "string" ? td.textContent = content : td.append(...[].concat(content));
  return td;
}

function draw() {
  const list = visible(), body = document.createElement("tbody");
  body.id = "rows";
  for (const t of list) {
    const row = body.insertRow(), box = Object.assign(document.createElement("input"), { type: "checkbox", checked: selected.has(t.hash) });
    box.setAttribute("aria-label", "Select " + t.name);
    box.onchange = () => box.checked ? selected.add(t.hash) : selected.delete(t.hash);
    cell(row, box);
    cell(row, t.name).title = t.name;
    cell(row, size(t.size));
    cell(row, [Object.assign(document.createElement("progress"), { value: t.progress }), " " + (Math.floor(t.progress * 1000) / 10).toFixed(1) + "%"]);
    cell(row, states[t.state] || t.state);
    cell(row, speed(t.dlspeed));
    cell(row, speed(t.upspeed));
    cell(row, t.progress < 1 ? eta(t.eta) : "");
    cell(row, t.ratio.toFixed(2));
  }
  $("rows").replaceWith(body);
  $("empty").hidden = list.length > 0;
  $("all").checked = list.length > 0 && list.every(t => selected.has(t.hash));
}

$("login").onsubmit = async event => {
  event.preventDefault();
  const answer = await fetch("api/v2/auth/login", { method: "POST", body: new URLSearchParams(new FormData(event.target)) });
  const text = await answer.text();
  if (text === "Ok.") { $("login-error").textContent = ""; event.target.reset(); show("app"); }
  else $("login-error").textContent = answer.status === 403 ? "Too many wrong tries. Wait a while." : "Wrong name or password.";
};
$("logout").onclick = async () => { await call("auth/logout", {}); show("login"); };
$("filter").onchange = $("category").onchange = $("search").oninput = draw;
$("all").onchange = event => { visible().forEach(t => event.target.checked ? selected.add(t.hash) : selected.delete(t.hash)); draw(); };
$("turtle").onchange = event => call("transfer/setSpeedLimitsMode", { mode: event.target.checked ? 1 : 0 });
document.querySelectorAll("th[data-sort]").forEach(th => th.onclick = () => {
  sort = { key: th.dataset.sort, down: sort.key === th.dataset.sort && !sort.down };
  draw();
});
document.querySelectorAll("[data-do]").forEach(button => button.onclick = async () => {
  if (!selected.size) return;
  if (button.dataset.do === "delete") {
    $("delete-count").textContent = selected.size === 1 ? "1 torrent" : selected.size + " torrents";
    $("delete-dialog").querySelector("form").reset();
    $("delete-dialog").showModal();
    return;
  }
  await call("torrents/" + button.dataset.do, { hashes: [...selected].join("|") });
  refresh();
});
$("delete-dialog").onclose = async event => {
  const dialog = event.target;
  if (dialog.returnValue !== "delete") return;
  await call("torrents/delete", { hashes: [...selected].join("|"), deleteFiles: dialog.querySelector("[name=files]").checked });
  selected.clear();
  refresh();
};
$("add").onclick = () => { $("add-dialog").returnValue = ""; $("add-dialog").querySelector("form").reset(); $("add-dialog").showModal(); };
$("add-dialog").onclose = async event => {
  if (event.target.returnValue !== "add") return;
  const form = new FormData(event.target.querySelector("form"));
  form.set("stopped", form.has("stopped"));
  for (const name of ["category", "savepath"]) if (!form.get(name)) form.delete(name);
  const text = await (await call("torrents/add", form)).text();
  if (text !== "Ok.") alert("Nothing was added. The torrent may already be in the list.");
  refresh();
};
fetch("api/v2/app/version").then(answer => show(answer.ok ? "app" : "login"));
