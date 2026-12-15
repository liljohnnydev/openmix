import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { check } from "@tauri-apps/plugin-updater";
import { relaunch } from "@tauri-apps/plugin-process";

const appWindow = getCurrentWindow();

// Persistent Preferences & UI Mod Defaults
const DEFAULT_MODS = {
  theme: "obsidian",
  meter: "neon",
  accent: "#3fb950",
  blur: 16,
  opacity: 76,
  dim: 45,
  wallpaper: "",
};

const DEFAULT_PREFS = {
  setupDone: false,
  mode: "flyout", // "flyout" | "studio"
  pinned: false,
  autoHideFlyout: false,
  closeToTray: true,
  showInactive: false,
  duckLevel: 15,
  hotkey: "Alt+Shift+M",
};

const DEFAULT_PRESETS = [
  { name: "Balanced 100%", master: 80, apps: {} },
  { name: "Night Lo-Fi", master: 32, apps: {} },
];

let mods = { ...DEFAULT_MODS, ...readJSON("openmix_mods_v1", {}) };
let prefs = { ...DEFAULT_PREFS, ...readJSON("openmix_prefs_v1", {}) };
let presets = readJSON("openmix_presets_v1", DEFAULT_PRESETS);

// Live Runtime State
let activeDragKey = null; // null | "master" | "mic" | app.key
let searchQuery = "";
let latestApps = [];
let masterMuted = false;
let micMuted = false;
let soloState = null; // { soloKey: string, savedVolumes: Record<string, number> }

// Keyed DOM Cache & Gravity Peak-Hold Trackers
const appCardMap = new Map();
const peakHold = new Map(); // key -> { value: number, decay: number }
const pendingRpc = new Map();

function readJSON(key, fallback) {
  try {
    const raw = localStorage.getItem(key);
    return raw ? JSON.parse(raw) : fallback;
  } catch {
    return fallback;
  }
}

function saveMods() {
  localStorage.setItem("openmix_mods_v1", JSON.stringify(mods));
}

function savePrefs() {
  localStorage.setItem("openmix_prefs_v1", JSON.stringify(prefs));
}

function savePresets() {
  localStorage.setItem("openmix_presets_v1", JSON.stringify(presets));
}

// Reset active drag safely even if pointer is released outside the window
window.addEventListener("pointerup", () => {
  activeDragKey = null;
});
window.addEventListener("pointercancel", () => {
  activeDragKey = null;
});

// Throttled IPC setter so 120Hz slider drags never flood COM
function scheduleInvoke(slot, cmd, payload) {
  if (pendingRpc.has(slot)) {
    pendingRpc.get(slot).payload = payload;
    return;
  }
  const entry = { payload };
  pendingRpc.set(slot, entry);
  requestAnimationFrame(async () => {
    const latest = entry.payload;
    pendingRpc.delete(slot);
    try {
      await invoke(cmd, latest);
    } catch (err) {
      console.error(`RPC ${cmd} failed:`, err);
    }
  });
}

function hexToRgba(hex, alpha) {
  const clean = hex.replace("#", "");
  const num = parseInt(clean.length === 3 ? clean.replace(/(.)/g, "$1$1") : clean, 16);
  const r = (num >> 16) & 255;
  const g = (num >> 8) & 255;
  const b = num & 255;
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

// =========================================================
// UI MODS & SHELL APPLICATION
// =========================================================
function applyModsToDOM() {
  document.body.dataset.theme = mods.theme;
  document.body.dataset.meter = mods.meter;
  const root = document.documentElement.style;
  root.setProperty("--accent", mods.accent);
  root.setProperty("--accent-soft", hexToRgba(mods.accent, 0.22));
  root.setProperty("--glass-blur", `${mods.blur}px`);
  root.setProperty("--card-alpha", (mods.opacity / 100).toFixed(2));
  root.setProperty("--wp-brightness", (mods.dim / 100).toFixed(2));

  const wp = document.getElementById("bg-wallpaper");
  wp.style.backgroundImage = mods.wallpaper ? `url("${mods.wallpaper}")` : "none";

  // Sync UI Mods Modal controls
  document.querySelectorAll("[data-theme-pick]").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.themePick === mods.theme);
  });
  document.querySelectorAll("[data-meter-pick]").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.meterPick === mods.meter);
  });
  document.querySelectorAll("[data-wiz-theme]").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.wizTheme === mods.theme);
  });

  document.getElementById("mod-blur").value = mods.blur;
  document.getElementById("lbl-blur").textContent = `${mods.blur}px`;
  document.getElementById("mod-opacity").value = mods.opacity;
  document.getElementById("lbl-opacity").textContent = `${mods.opacity}%`;
  document.getElementById("mod-dim").value = mods.dim;
  document.getElementById("lbl-dim").textContent = `${mods.dim}%`;
  document.getElementById("mod-accent").value = mods.accent;
  document.getElementById("lbl-accent").textContent = mods.accent;
  document.getElementById("input-bg-url").value =
    mods.wallpaper && !mods.wallpaper.startsWith("data:") ? mods.wallpaper : "";
}

async function syncShellPreferences() {
  document.body.dataset.mode = prefs.mode;
  document.getElementById("mode-icon").textContent = prefs.mode === "flyout" ? "⤢" : "⤡";
  document.getElementById("btn-pin").classList.toggle("is-active", prefs.pinned);

  const filterBtn = document.getElementById("btn-toggle-inactive");
  filterBtn.textContent = prefs.showInactive ? "All Sessions" : "Active Only";
  filterBtn.classList.toggle("is-on", prefs.showInactive);

  document.getElementById("chk-autohide").checked = prefs.autoHideFlyout;
  document.getElementById("chk-closetotray").checked = prefs.closeToTray;
  document.getElementById("rng-duck").value = prefs.duckLevel;
  document.getElementById("lbl-duck").textContent = `${prefs.duckLevel}%`;
  document.getElementById("sel-hotkey").value = prefs.hotkey;

  try {
    await invoke("set_shell_preferences", {
      mode: prefs.mode,
      alwaysOnTop: prefs.pinned,
      autoHideFlyout: prefs.setupDone ? prefs.autoHideFlyout : false,
      hideOnClose: prefs.closeToTray,
    });
  } catch (e) {
    console.debug("Shell sync skipped:", e);
  }
}

// =========================================================
// CATEGORY ICON HELPER & WHEEL / MIDDLE-CLICK BINDING
// =========================================================
function categoryIcon(cat, key) {
  if (key === "system_sounds") return "🔔";
  switch (cat) {
    case "browser":
      return "🌐";
    case "music":
      return "🎵";
    case "comms":
      return "💬";
    case "game":
      return "🎮";
    default:
      return "🎛️";
  }
}

function attachWheelAndMiddleClick(container, sliderEl, onDelta, onMiddleMute) {
  container.addEventListener(
    "wheel",
    (e) => {
      e.preventDefault();
      const step = e.deltaY < 0 ? 2 : -2;
      const next = Math.max(0, Math.min(100, Number(sliderEl.value) + step));
      if (next !== Number(sliderEl.value)) {
        sliderEl.value = next;
        onDelta(next);
      }
    },
    { passive: false }
  );

  container.addEventListener("auxclick", (e) => {
    if (e.button === 1) {
      e.preventDefault();
      onMiddleMute();
    }
  });
}

// =========================================================
// DEVICE SELECTORS & MASTER / MIC CONTROLS
// =========================================================
const selectOutput = document.getElementById("select-output");
const selectInput = document.getElementById("select-input");
const masterSlider = document.getElementById("master-slider");
const masterPct = document.getElementById("master-pct");
const masterMuteBtn = document.getElementById("master-mute");
const micSlider = document.getElementById("mic-slider");
const micPct = document.getElementById("mic-pct");
const micMuteBtn = document.getElementById("mic-mute");

function syncDeviceSelect(selectEl, devices, labelEl) {
  const sig = devices.map((d) => `${d.id}:${d.is_default}`).join("|");
  if (selectEl.dataset.sig !== sig) {
    selectEl.dataset.sig = sig;
    selectEl.innerHTML = "";
    for (const dev of devices) {
      const opt = document.createElement("option");
      opt.value = dev.id;
      opt.textContent = dev.name;
      opt.selected = dev.is_default;
      selectEl.appendChild(opt);
    }
  }
  const active = devices.find((d) => d.is_default);
  if (labelEl) {
    labelEl.textContent = active ? active.name : "No endpoint detected";
  }
}

selectOutput.addEventListener("change", async (e) => {
  await invoke("set_default_audio_device", { deviceId: e.target.value });
  loadMixerState();
});

selectInput.addEventListener("change", async (e) => {
  await invoke("set_default_audio_device", { deviceId: e.target.value });
  loadMixerState();
});

masterSlider.addEventListener("pointerdown", () => (activeDragKey = "master"));
masterSlider.addEventListener("input", (e) => {
  const val = Number(e.target.value);
  masterPct.textContent = `${val}%`;
  scheduleInvoke("master_vol", "set_master_audio", { volume: val / 100, muted: null });
});

masterMuteBtn.addEventListener("click", async () => {
  masterMuted = !masterMuted;
  renderMasterMute();
  await invoke("set_master_audio", { volume: null, muted: masterMuted });
});

function renderMasterMute() {
  masterMuteBtn.textContent = masterMuted ? "MUTED" : "ON";
  masterMuteBtn.classList.toggle("is-muted", masterMuted);
}

attachWheelAndMiddleClick(
  document.getElementById("master-strip"),
  masterSlider,
  (val) => {
    masterPct.textContent = `${val}%`;
    scheduleInvoke("master_vol", "set_master_audio", { volume: val / 100, muted: null });
  },
  () => masterMuteBtn.click()
);

micSlider.addEventListener("pointerdown", () => (activeDragKey = "mic"));
micSlider.addEventListener("input", (e) => {
  const val = Number(e.target.value);
  micPct.textContent = `${val}%`;
  scheduleInvoke("mic_vol", "set_mic_audio", { volume: val / 100, muted: null });
});

micMuteBtn.addEventListener("click", async () => {
  micMuted = !micMuted;
  renderMicMute();
  await invoke("set_mic_audio", { volume: null, muted: micMuted });
});

function renderMicMute() {
  micMuteBtn.textContent = micMuted ? "MUTED" : "LIVE";
  micMuteBtn.classList.toggle("is-muted", micMuted);
}

attachWheelAndMiddleClick(
  document.getElementById("mic-strip"),
  micSlider,
  (val) => {
    micPct.textContent = `${val}%`;
    scheduleInvoke("mic_vol", "set_mic_audio", { volume: val / 100, muted: null });
  },
  () => micMuteBtn.click()
);

// =========================================================
// SOLO / AUTO-DUCK FOCUS ENGINE
// =========================================================
async function toggleSoloApp(targetApp) {
  if (soloState && soloState.soloKey === targetApp.key) {
    await clearSoloState();
    return;
  }

  const baseSnapshot = soloState ? soloState.savedVolumes : {};
  if (!soloState) {
    for (const app of latestApps) {
      baseSnapshot[app.key] = app.volume;
    }
  }

  soloState = { soloKey: targetApp.key, savedVolumes: baseSnapshot };
  document.getElementById("solo-banner").classList.remove("hidden");

  const duckScalar = prefs.duckLevel / 100;
  for (const app of latestApps) {
    const desired =
      app.key === targetApp.key
        ? baseSnapshot[app.key] ?? app.volume
        : Math.min(baseSnapshot[app.key] ?? app.volume, duckScalar);
    await invoke("set_app_audio", {
      key: app.key,
      pids: app.pids,
      volume: desired,
      muted: null,
    });
  }
  await loadMixerState();
}

async function clearSoloState() {
  if (!soloState) return;
  const saved = soloState.savedVolumes;
  soloState = null;
  document.getElementById("solo-banner").classList.add("hidden");

  for (const app of latestApps) {
    if (saved[app.key] !== undefined) {
      await invoke("set_app_audio", {
        key: app.key,
        pids: app.pids,
        volume: saved[app.key],
        muted: null,
      });
    }
  }
  await loadMixerState();
}

document.getElementById("btn-clear-solo").addEventListener("click", clearSoloState);

// =========================================================
// ZERO-FLICKER KEYED PER-APP DOM RECONCILER
// =========================================================
const appsListEl = document.getElementById("apps-list");

function createAppCard(app) {
  const card = document.createElement("div");
  card.className = "glass-card app-card";
  card.dataset.key = app.key;

  card.innerHTML = `
    <div class="strip-top">
      <div class="app-ident">
        <span class="cat-badge cat-${app.category}">${categoryIcon(app.category, app.key)}</span>
        <div>
          <div class="app-title-wrap">
            <span class="app-title"></span>
            <span class="stream-pill hidden"></span>
          </div>
          <div class="app-sub"></div>
        </div>
      </div>
      <div class="strip-right">
        <button class="solo-btn" title="Solo / Auto-Duck Other Apps">S</button>
        <span class="vol-readout">100%</span>
      </div>
    </div>
    <div class="fader-row">
      <button class="mute-pill">ON</button>
      <div class="fader-track-wrap">
        <div class="vu-meter"><div class="vu-fill"></div><div class="vu-peak"></div></div>
        <input type="range" min="0" max="100" value="100" />
      </div>
    </div>
  `;

  const slider = card.querySelector('input[type="range"]');
  const readout = card.querySelector(".vol-readout");
  const muteBtn = card.querySelector(".mute-pill");
  const soloBtn = card.querySelector(".solo-btn");

  slider.addEventListener("pointerdown", () => {
    activeDragKey = card._appData.key;
  });

  slider.addEventListener("input", (e) => {
    const a = card._appData;
    const val = Number(e.target.value);
    readout.textContent = `${val}%`;
    scheduleInvoke(`app_${a.key}`, "set_app_audio", {
      key: a.key,
      pids: a.pids,
      volume: val / 100,
      muted: null,
    });
  });

  muteBtn.addEventListener("click", async () => {
    const a = card._appData;
    a.muted = !a.muted;
    muteBtn.textContent = a.muted ? "MUTED" : "ON";
    muteBtn.classList.toggle("is-muted", a.muted);
    await invoke("set_app_audio", {
      key: a.key,
      pids: a.pids,
      volume: null,
      muted: a.muted,
    });
  });

  soloBtn.addEventListener("click", () => toggleSoloApp(card._appData));

  attachWheelAndMiddleClick(
    card,
    slider,
    (val) => {
      const a = card._appData;
      readout.textContent = `${val}%`;
      scheduleInvoke(`app_${a.key}`, "set_app_audio", {
        key: a.key,
        pids: a.pids,
        volume: val / 100,
        muted: null,
      });
    },
    () => muteBtn.click()
  );

  return card;
}

function patchAppCard(card, app) {
  card._appData = app;
  card.classList.toggle("is-inactive", !app.active);

  card.querySelector(".app-title").textContent = app.name;
  card.querySelector(".app-sub").textContent = app.active
    ? app.exe_name
    : `${app.exe_name} • idle`;

  const streamPill = card.querySelector(".stream-pill");
  if (app.session_count > 1) {
    streamPill.textContent = `${app.session_count} streams`;
    streamPill.classList.remove("hidden");
  } else {
    streamPill.classList.add("hidden");
  }

  const soloBtn = card.querySelector(".solo-btn");
  soloBtn.classList.toggle("is-solo", Boolean(soloState && soloState.soloKey === app.key));

  const muteBtn = card.querySelector(".mute-pill");
  muteBtn.textContent = app.muted ? "MUTED" : "ON";
  muteBtn.classList.toggle("is-muted", app.muted);

  if (activeDragKey !== app.key) {
    const pct = Math.round(app.volume * 100);
    card.querySelector('input[type="range"]').value = pct;
    card.querySelector(".vol-readout").textContent = `${pct}%`;
  }
}

async function loadMixerState() {
  try {
    const state = await invoke("get_mixer_state", {
      includeInactive: prefs.showInactive,
    });

    latestApps = state.apps;

    syncDeviceSelect(
      selectOutput,
      state.output_devices,
      document.getElementById("master-device-label")
    );
    syncDeviceSelect(
      selectInput,
      state.input_devices,
      document.getElementById("mic-device-label")
    );

    if (activeDragKey !== "master") {
      const mPct = Math.round(state.master_volume * 100);
      masterSlider.value = mPct;
      masterPct.textContent = `${mPct}%`;
    }
    masterMuted = state.master_muted;
    renderMasterMute();

    const micStrip = document.getElementById("mic-strip");
    micStrip.style.opacity = state.mic_available ? "1" : "0.45";
    if (activeDragKey !== "mic") {
      const cPct = Math.round(state.mic_volume * 100);
      micSlider.value = cPct;
      micPct.textContent = `${cPct}%`;
    }
    micMuted = state.mic_muted;
    renderMicMute();

    const q = searchQuery.trim().toLowerCase();
    const filtered = state.apps.filter(
      (a) =>
        !q ||
        a.name.toLowerCase().includes(q) ||
        a.exe_name.toLowerCase().includes(q)
    );

    document.getElementById("apps-count-label").textContent = `${filtered.length} ${
      filtered.length === 1 ? "Channel" : "Channels"
    }`;

    const placeholder = appsListEl.querySelector(".empty-state");
    if (filtered.length === 0) {
      for (const [, el] of appCardMap) el.remove();
      appCardMap.clear();
      if (!placeholder) {
        const empty = document.createElement("div");
        empty.className = "glass-card empty-state";
        empty.textContent = q
          ? `No audio channels matching "${searchQuery}"`
          : "No active apps playing audio right now. Start a song or click 'Active Only' to reveal idle sessions!";
        appsListEl.appendChild(empty);
      }
      return;
    } else if (placeholder) {
      placeholder.remove();
    }

    const seenKeys = new Set();
    filtered.forEach((app, idx) => {
      seenKeys.add(app.key);
      let card = appCardMap.get(app.key);
      if (!card) {
        card = createAppCard(app);
        appCardMap.set(app.key, card);
      }
      patchAppCard(card, app);
      const currentAtIdx = appsListEl.children[idx];
      if (currentAtIdx !== card) {
        appsListEl.insertBefore(card, currentAtIdx || null);
      }
    });

    for (const [key, card] of appCardMap.entries()) {
      if (!seenKeys.has(key)) {
        card.remove();
        appCardMap.delete(key);
      }
    }
  } catch (err) {
    console.error("Mixer refresh error:", err);
  }
}

// =========================================================
// 30 FPS LIVE VU METERS + GRAVITY PEAK DOTS + MIXIE ANIMATION
// =========================================================
function updateMeterBar(idKey, rawPeak, fillEl, dotEl) {
  if (!fillEl) return;
  // Perceptual curve so quiet background music still dances visibly
  const boosted = Math.min(1, Math.pow(Math.max(0, rawPeak), 0.65));
  const pct = boosted * 100;
  fillEl.style.width = `${pct.toFixed(1)}%`;

  if (dotEl) {
    const prev = peakHold.get(idKey) || { value: 0, holdFrames: 0 };
    if (pct >= prev.value) {
      prev.value = pct;
      prev.holdFrames = 14;
    } else if (prev.holdFrames > 0) {
      prev.holdFrames -= 1;
    } else {
      prev.value = Math.max(0, prev.value - 2.4);
    }
    peakHold.set(idKey, prev);
    dotEl.style.left = `${Math.min(99, prev.value).toFixed(1)}%`;
    dotEl.style.opacity = prev.value > 2 ? "0.9" : "0";
  }
}

async function pollMeters() {
  if (document.hidden) return;
  try {
    const snap = await invoke("get_audio_meters");

    updateMeterBar(
      "master",
      snap.master_peak,
      document.getElementById("master-vu"),
      document.getElementById("master-peak-dot")
    );
    updateMeterBar(
      "mic",
      snap.mic_peak,
      document.getElementById("mic-vu"),
      document.getElementById("mic-peak-dot")
    );

    // Animate Topbar Orb & Cute Setup Mascot "Mixie"
    const orbBars = document.querySelectorAll(".brand-orb span");
    const energy = Math.max(snap.master_peak, snap.mic_peak);
    if (orbBars.length === 3) {
      orbBars[0].style.height = `${35 + Math.min(65, energy * 95)}%`;
      orbBars[1].style.height = `${45 + Math.min(55, energy * 120)}%`;
      orbBars[2].style.height = `${30 + Math.min(70, energy * 85)}%`;
    }

    const wizModal = document.getElementById("modal-wizard");
    if (!wizModal.classList.contains("hidden")) {
      updateMeterBar("wiz_m", snap.master_peak, document.getElementById("wiz-master-vu"), null);
      updateMeterBar("wiz_c", snap.mic_peak, document.getElementById("wiz-mic-vu"), null);
      const mixieBot = document.getElementById("mixie-bot");
      mixieBot.style.transform = `translateY(${(-energy * 5).toFixed(1)}px)`;
      document.querySelectorAll("#mixie-eq i").forEach((bar, i) => {
        const wave = Math.min(9, 2 + energy * (10 + (i % 3) * 4));
        bar.style.height = `${wave.toFixed(1)}px`;
      });
    }

    for (const [key, card] of appCardMap.entries()) {
      const p = snap.app_peaks[key] || 0;
      updateMeterBar(
        `app_${key}`,
        p,
        card.querySelector(".vu-fill"),
        card.querySelector(".vu-peak")
      );
    }
  } catch {
    // Ignore transient WASAPI device-switch frames
  }
}

// =========================================================
// MIX SNAPSHOT PRESETS
// =========================================================
function renderPresets() {
  const bar = document.getElementById("presets-bar");
  bar.innerHTML = "";
  presets.forEach((preset, idx) => {
    const pill = document.createElement("button");
    pill.className = "preset-pill";
    const title = document.createElement("span");
    title.textContent = preset.name;
    pill.appendChild(title);

    if (idx >= 2) {
      const del = document.createElement("span");
      del.className = "preset-del";
      del.textContent = "✕";
      del.addEventListener("click", (e) => {
        e.stopPropagation();
        presets.splice(idx, 1);
        savePresets();
        renderPresets();
      });
      pill.appendChild(del);
    }

    pill.addEventListener("click", async () => {
      if (typeof preset.master === "number") {
        await invoke("set_master_audio", { volume: preset.master / 100, muted: false });
      }
      for (const app of latestApps) {
        const targetPct =
          preset.apps && preset.apps[app.key] !== undefined
            ? preset.apps[app.key]
            : 100;
        await invoke("set_app_audio", {
          key: app.key,
          pids: app.pids,
          volume: targetPct / 100,
          muted: null,
        });
      }
      loadMixerState();
    });

    bar.appendChild(pill);
  });
}

document.getElementById("btn-save-preset").addEventListener("click", () => {
  const name = prompt("Name this Mix Snapshot (e.g. Gaming, Stream, Focus):");
  if (!name || !name.trim()) return;
  const appMap = {};
  for (const app of latestApps) {
    appMap[app.key] = Math.round(app.volume * 100);
  }
  presets.push({
    name: name.trim(),
    master: Number(masterSlider.value),
    apps: appMap,
  });
  savePresets();
  renderPresets();
});

// =========================================================
// TOPBAR, MODALS, UI MODS & CUTE SETUP WIZARD CONTROLS
// =========================================================
document.getElementById("btn-refresh").addEventListener("click", loadMixerState);

document.getElementById("search-apps").addEventListener("input", (e) => {
  searchQuery = e.target.value;
  loadMixerState();
});

document.getElementById("btn-toggle-inactive").addEventListener("click", () => {
  prefs.showInactive = !prefs.showInactive;
  savePrefs();
  syncShellPreferences();
  loadMixerState();
});

document.getElementById("btn-mode-toggle").addEventListener("click", () => {
  prefs.mode = prefs.mode === "flyout" ? "studio" : "flyout";
  savePrefs();
  syncShellPreferences();
});

document.getElementById("btn-pin").addEventListener("click", () => {
  prefs.pinned = !prefs.pinned;
  savePrefs();
  syncShellPreferences();
});

document.getElementById("btn-min").addEventListener("click", () => appWindow.minimize());
document.getElementById("btn-close").addEventListener("click", () => {
  if (prefs.closeToTray) {
    invoke("hide_window_to_tray");
  } else {
    invoke("quit_application");
  }
});

// Modal Open/Close Wiring
function openModal(id) {
  document.getElementById(id).classList.remove("hidden");
}
function closeModal(id) {
  document.getElementById(id).classList.add("hidden");
}

document.getElementById("btn-mods").addEventListener("click", () => openModal("modal-mods"));
document.getElementById("btn-settings").addEventListener("click", async () => {
  try {
    document.getElementById("chk-autostart").checked = await invoke("get_autostart_enabled");
  } catch {}
  openModal("modal-settings");
});
document.getElementById("btn-wizard").addEventListener("click", () => startWizard(1));

document.querySelectorAll(".modal-close").forEach((btn) => {
  btn.addEventListener("click", () => closeModal(btn.dataset.close));
});

// UI Mods Interactions
document.querySelectorAll("[data-theme-pick]").forEach((btn) => {
  btn.addEventListener("click", () => {
    mods.theme = btn.dataset.themePick;
    saveMods();
    applyModsToDOM();
  });
});

document.querySelectorAll("[data-meter-pick]").forEach((btn) => {
  btn.addEventListener("click", () => {
    mods.meter = btn.dataset.meterPick;
    saveMods();
    applyModsToDOM();
  });
});

document.getElementById("mod-blur").addEventListener("input", (e) => {
  mods.blur = Number(e.target.value);
  saveMods();
  applyModsToDOM();
});
document.getElementById("mod-opacity").addEventListener("input", (e) => {
  mods.opacity = Number(e.target.value);
  saveMods();
  applyModsToDOM();
});
document.getElementById("mod-dim").addEventListener("input", (e) => {
  mods.dim = Number(e.target.value);
  saveMods();
  applyModsToDOM();
});
document.getElementById("mod-accent").addEventListener("input", (e) => {
  mods.accent = e.target.value;
  saveMods();
  applyModsToDOM();
});

document.getElementById("input-bg-url").addEventListener("change", (e) => {
  mods.wallpaper = e.target.value.trim();
  if (mods.wallpaper) mods.theme = "custom";
  saveMods();
  applyModsToDOM();
});

document.getElementById("input-bg-file").addEventListener("change", (e) => {
  const file = e.target.files?.[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onload = () => {
    mods.wallpaper = String(reader.result);
    mods.theme = "custom";
    saveMods();
    applyModsToDOM();
  };
  reader.readAsDataURL(file);
});

document.getElementById("btn-clear-bg").addEventListener("click", () => {
  mods.wallpaper = "";
  if (mods.theme === "custom") mods.theme = "obsidian";
  saveMods();
  applyModsToDOM();
});

document.getElementById("btn-export-mod").addEventListener("click", () => {
  const blob = new Blob([JSON.stringify(mods, null, 2)], { type: "application/json" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = `openmix-theme-${mods.theme}.json`;
  a.click();
});

document.getElementById("input-import-mod").addEventListener("change", (e) => {
  const file = e.target.files?.[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onload = () => {
    try {
      const imported = JSON.parse(String(reader.result));
      mods = { ...DEFAULT_MODS, ...imported };
      saveMods();
      applyModsToDOM();
    } catch {
      alert("Invalid OpenMix Theme JSON file.");
    }
  };
  reader.readAsText(file);
});

document.getElementById("btn-reset-mod").addEventListener("click", () => {
  mods = { ...DEFAULT_MODS };
  saveMods();
  applyModsToDOM();
});

// Settings Modal Events
document.getElementById("chk-autostart").addEventListener("change", async (e) => {
  try {
    e.target.checked = await invoke("set_autostart_enabled", { enabled: e.target.checked });
  } catch (err) {
    console.error("Autostart error:", err);
  }
});

document.getElementById("chk-autohide").addEventListener("change", (e) => {
  prefs.autoHideFlyout = e.target.checked;
  savePrefs();
  syncShellPreferences();
});

document.getElementById("chk-closetotray").addEventListener("change", (e) => {
  prefs.closeToTray = e.target.checked;
  savePrefs();
  syncShellPreferences();
});

document.getElementById("rng-duck").addEventListener("input", (e) => {
  prefs.duckLevel = Number(e.target.value);
  document.getElementById("lbl-duck").textContent = `${prefs.duckLevel}%`;
  savePrefs();
});

document.getElementById("sel-hotkey").addEventListener("change", async (e) => {
  const statusEl = document.getElementById("hotkey-status");
  try {
    const res = await invoke("set_global_hotkey", { shortcut: e.target.value });
    prefs.hotkey = e.target.value;
    savePrefs();
    statusEl.textContent = res === "Disabled" ? "Off" : "Active";
  } catch {
    statusEl.textContent = "In Use";
  }
});

document.getElementById("btn-quit-app").addEventListener("click", () => {
  invoke("quit_application");
});

// =========================================================
// CUTE 3-STEP INTERACTIVE SETUP WIZARD
// =========================================================
let wizStep = 1;
const MIXIE_LINES = {
  1: "Hi! I'm <strong>Mixie</strong>! Tap any theme below to watch OpenMix transform live behind us! 🎨",
  2: "Want me tucked cleanly in your <strong>Windows 11 System Tray</strong> or stretched out as a <strong>Studio Deck</strong>?",
  3: "Play a track or say hello! My equalizer mouth dances to your real-time 30 FPS WASAPI meters! 🚀",
};

function startWizard(step = 1) {
  wizStep = step;
  document.getElementById("wiz-autohide").checked = prefs.autoHideFlyout;
  invoke("get_autostart_enabled")
    .then((on) => (document.getElementById("wiz-autostart").checked = on))
    .catch(() => {});
  renderWizardStep();
  openModal("modal-wizard");
}

function renderWizardStep() {
  document.getElementById("mixie-speech").innerHTML = MIXIE_LINES[wizStep];
  document.querySelectorAll(".wizard-step").forEach((el) => {
    el.classList.toggle("hidden", Number(el.dataset.step) !== wizStep);
  });
  document.querySelectorAll("#wiz-dots .dot").forEach((dot, idx) => {
    dot.classList.toggle("active", idx + 1 === wizStep);
  });
  document.getElementById("wiz-back").classList.toggle("hidden", wizStep === 1);
  document.getElementById("wiz-next").textContent =
    wizStep === 3 ? "Launch OpenMix v1.0 🚀" : "Next Step →";
}

document.querySelectorAll("[data-wiz-theme]").forEach((btn) => {
  btn.addEventListener("click", () => {
    mods.theme = btn.dataset.wizTheme;
    saveMods();
    applyModsToDOM();
  });
});

document.querySelectorAll("[data-wiz-mode]").forEach((btn) => {
  btn.addEventListener("click", () => {
    document
      .querySelectorAll("[data-wiz-mode]")
      .forEach((b) => b.classList.remove("active"));
    btn.classList.add("active");
    prefs.mode = btn.dataset.wizMode;
    savePrefs();
    syncShellPreferences();
  });
});

document.getElementById("wiz-back").addEventListener("click", () => {
  if (wizStep > 1) {
    wizStep -= 1;
    renderWizardStep();
  }
});

document.getElementById("wiz-next").addEventListener("click", async () => {
  if (wizStep < 3) {
    wizStep += 1;
    renderWizardStep();
    return;
  }

  // Finalize First-Run Setup
  prefs.setupDone = true;
  prefs.autoHideFlyout = document.getElementById("wiz-autohide").checked;
  savePrefs();
  try {
    await invoke("set_autostart_enabled", {
      enabled: document.getElementById("wiz-autostart").checked,
    });
  } catch {}
  closeModal("modal-wizard");
  await syncShellPreferences();
});

// Listen for System Tray Menu Actions
listen("shell-mode-changed", (event) => {
  prefs.mode = String(event.payload);
  savePrefs();
  document.body.dataset.mode = prefs.mode;
  document.getElementById("mode-icon").textContent = prefs.mode === "flyout" ? "⤢" : "⤡";
});

listen("external-audio-updated", () => loadMixerState());

// Auto-Updater Check
async function checkUpdates() {
  try {
    const update = await check();
    if (!update) return;
    const banner = document.getElementById("update-banner");
    const text = document.getElementById("update-text");
    const btn = document.getElementById("update-btn");
    text.textContent = `OpenMix v${update.version} is available!`;
    banner.classList.remove("hidden");
    btn.addEventListener("click", async () => {
      btn.disabled = true;
      btn.textContent = "Updating...";
      await update.downloadAndInstall();
      await relaunch();
    });
  } catch {}
}

// Boot OpenMix v1.0
applyModsToDOM();
renderPresets();
syncShellPreferences();
loadMixerState();
setInterval(loadMixerState, 1800);
setInterval(pollMeters, 33); // 30 FPS lightweight VU meter loop
checkUpdates();

if (!prefs.setupDone) {
  startWizard(1);
}