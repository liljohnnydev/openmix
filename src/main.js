import { createCommandQueue } from "./command-queue.js";
import { invoke, isTauri } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { check } from "@tauri-apps/plugin-updater";
import { relaunch } from "@tauri-apps/plugin-process";

const DEFAULT_ICONS = {
  speaker: `<svg viewBox="0 0 16 16" fill="none"><path d="M2.5 6H5.2L8.8 3V13L5.2 10H2.5V6Z" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round"/><path d="M11 5.5C11.9 6.3 11.9 9.7 11 10.5M12.8 3.8C14.5 5.6 14.5 10.4 12.8 12.2" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>`,
  "speaker-muted": `<svg viewBox="0 0 16 16" fill="none"><path d="M2.5 6H5.2L8.8 3V13L5.2 10H2.5V6Z" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round"/><path d="M11.2 6.2L14.2 9.8M14.2 6.2L11.2 9.8" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/></svg>`,
  mic: `<svg viewBox="0 0 16 16" fill="none"><rect x="5.5" y="2" width="5" height="7.5" rx="2.5" stroke="currentColor" stroke-width="1.4"/><path d="M3.5 7.5C3.5 10 5.5 11.8 8 11.8C10.5 11.8 12.5 10 12.5 7.5M8 11.8V14M5.5 14H10.5" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>`,
  "mic-muted": `<svg viewBox="0 0 16 16" fill="none"><rect x="5.5" y="2" width="5" height="7.5" rx="2.5" stroke="currentColor" stroke-width="1.4"/><path d="M2.5 2.5L13.5 13.5M8 11.8V14M5.5 14H10.5" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>`,
  pin: `<svg viewBox="0 0 16 16" fill="none"><path d="M5.5 2.5H10.5L9.8 7L11.8 9V10.2H4.2V9L6.2 7L5.5 2.5Z" stroke="currentColor" stroke-width="1.35" stroke-linejoin="round"/><path d="M8 10.2V14" stroke="currentColor" stroke-width="1.35" stroke-linecap="round"/></svg>`,
  mods: `<svg viewBox="0 0 16 16" fill="none"><rect x="2" y="2" width="5" height="5" rx="1" stroke="currentColor" stroke-width="1.4"/><rect x="9" y="2" width="5" height="5" rx="1" stroke="currentColor" stroke-width="1.4"/><rect x="2" y="9" width="5" height="5" rx="1" stroke="currentColor" stroke-width="1.4"/><path d="M9 11.5H14M11.5 9V14" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>`,
  settings: `<svg viewBox="0 0 16 16" fill="none"><path d="M2.5 4.5H13.5M2.5 8H13.5M2.5 11.5H13.5" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/><circle cx="5.5" cy="4.5" r="1.5" fill="var(--bg)" stroke="currentColor" stroke-width="1.4"/><circle cx="10.5" cy="8" r="1.5" fill="var(--bg)" stroke="currentColor" stroke-width="1.4"/><circle cx="6.5" cy="11.5" r="1.5" fill="var(--bg)" stroke="currentColor" stroke-width="1.4"/></svg>`,
  github: `<svg viewBox="0 0 16 16" fill="none"><path d="M6.2 12.6C3.7 13.3 3.7 11.2 2.7 10.9M10 14V11.6C10 10.9 10.1 10.5 9.6 10C11.4 9.8 13.2 9.1 13.2 6C13.2 5.2 12.9 4.5 12.3 3.9C12.5 3.3 12.5 2.6 12.2 2C12.2 2 11.5 1.8 10 2.8C8.7 2.5 7.3 2.5 6 2.8C4.5 1.8 3.8 2 3.8 2C3.5 2.6 3.5 3.3 3.7 3.9C3.1 4.5 2.8 5.2 2.8 6C2.8 9.1 4.6 9.8 6.4 10C5.9 10.5 5.9 11 5.9 11.6V14" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  minimize: `<svg viewBox="0 0 16 16" fill="none"><path d="M3.5 8.5H12.5" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/></svg>`,
  close: `<svg viewBox="0 0 16 16" fill="none"><path d="M4 4L12 12M12 4L4 12" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/></svg>`,
  refresh: `<svg viewBox="0 0 16 16" fill="none"><path d="M13 8A5 5 0 1 1 11.4 4.3M13 2.8V5.6H10.2" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  folder: `<svg viewBox="0 0 16 16" fill="none"><path d="M2 4.2C2 3.5 2.5 3 3.2 3H6.2L7.6 4.6H12.8C13.5 4.6 14 5.1 14 5.8V11.8C14 12.5 13.5 13 12.8 13H3.2C2.5 13 2 12.5 2 11.8V4.2Z" stroke="currentColor" stroke-width="1.35" stroke-linejoin="round"/></svg>`,
  chevron: `<svg viewBox="0 0 16 16" fill="none"><path d="M4.5 6.5L8 10L11.5 6.5" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  check: `<svg viewBox="0 0 16 16" fill="none"><path d="M3.5 8.5L6.5 11.5L12.5 4.5" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  "app-default": `<svg viewBox="0 0 16 16" fill="none"><rect x="2.5" y="2.5" width="11" height="11" rx="2" stroke="currentColor" stroke-width="1.35"/><path d="M5.5 8H10.5M8 5.5V10.5" stroke="currentColor" stroke-width="1.35" stroke-linecap="round"/></svg>`,
  "app-browser": `<svg viewBox="0 0 16 16" fill="none"><circle cx="8" cy="8" r="5.5" stroke="currentColor" stroke-width="1.35"/><path d="M2.8 8H13.2M8 2.5C9.7 4.2 9.7 11.8 8 13.5C6.3 11.8 6.3 4.2 8 2.5Z" stroke="currentColor" stroke-width="1.25"/></svg>`,
  "app-music": `<svg viewBox="0 0 16 16" fill="none"><path d="M6 11.5V3.8L12.5 2.5V10.2" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round"/><circle cx="4.5" cy="11.8" r="1.7" stroke="currentColor" stroke-width="1.35"/><circle cx="11" cy="10.5" r="1.7" stroke="currentColor" stroke-width="1.35"/></svg>`,
  "app-comms": `<svg viewBox="0 0 16 16" fill="none"><path d="M3 3.5H13V10.5H6.5L3.5 13V10.5H3V3.5Z" stroke="currentColor" stroke-width="1.35" stroke-linejoin="round"/></svg>`,
  "app-game": `<svg viewBox="0 0 16 16" fill="none"><rect x="2" y="4.5" width="12" height="7" rx="2" stroke="currentColor" stroke-width="1.35"/><path d="M4.5 8H7.5M6 6.5V9.5" stroke="currentColor" stroke-width="1.35" stroke-linecap="round"/><circle cx="10.2" cy="7.2" r="0.8" fill="currentColor"/><circle cx="11.8" cy="8.8" r="0.8" fill="currentColor"/></svg>`,
  "app-system": `<svg viewBox="0 0 16 16" fill="none"><rect x="2.5" y="3" width="11" height="7.5" rx="1.2" stroke="currentColor" stroke-width="1.35"/><path d="M5.5 13H10.5M8 10.5V13" stroke="currentColor" stroke-width="1.35" stroke-linecap="round"/></svg>`,
};

function loadStorage(key, fallback) {
  try {
    const raw = localStorage.getItem(key);
    return raw ? { ...fallback, ...JSON.parse(raw) } : { ...fallback };
  } catch {
    return { ...fallback };
  }
}

let prefs = loadStorage("openmix_prefs_102", {
  closeMode: "tray",
  pinned: false,
  showInactive: false,
  hotkey: "Alt+Shift+M",
  activeModId: "studio-carbon",
});

// Move existing installs to tray behavior once; keep later user choices.
if (!localStorage.getItem("openmix_tray_migrated")) {
  prefs.closeMode = "tray";
  localStorage.setItem("openmix_prefs_102", JSON.stringify(prefs));
  localStorage.setItem("openmix_tray_migrated", "1");
}

let overrides = loadStorage("openmix_overrides_102", {
  accent: "",
  meterStyle: "",
  opacity: null,
  radius: null,
});

function savePrefs() {
  localStorage.setItem("openmix_prefs_102", JSON.stringify(prefs));
}
function saveOverrides() {
  localStorage.setItem("openmix_overrides_102", JSON.stringify(overrides));
}

let modsCatalog = [];
let activeMod = null;
let draggingId = null;
let searchFilter = "";
let masterMuted = false;
let micMuted = false;

const appStrips = new Map();
const peakMemory = new Map();
function showError(message) {
  const box = document.getElementById("app-status");
  box.textContent = message;
  box.classList.remove("hidden");
}
window.addEventListener("unhandledrejection", (event) => {
  showError(String(event.reason));
});
const commands = createCommandQueue(invoke, (error) => showError(String(error)));
let refreshRunning = false;
let metersRunning = false;

function renderIconMarkup(slot) {
  const custom = activeMod && activeMod.icons && activeMod.icons[slot];
  if (custom) {
    if (custom.trim().startsWith("<svg")) {
      return custom;
    }
    return `<img class="mod-icon-img" src="${custom}" alt="" />`;
  }
  return DEFAULT_ICONS[slot] || DEFAULT_ICONS["app-default"];
}

function refreshAllStaticIcons() {
  document.querySelectorAll("[data-icon-slot]").forEach((el) => {
    el.innerHTML = renderIconMarkup(el.dataset.iconSlot);
  });
  paintMasterMute();
  paintMicMute();
  for (const [, entry] of appStrips) {
    const catSlot = `app-${entry.app.category || "default"}`;
    entry.catIconEl.innerHTML = renderIconMarkup(catSlot);
    entry.muteBtn.innerHTML = renderIconMarkup(
      entry.app.muted ? "speaker-muted" : "speaker"
    );
  }
}

function createCustomFader(mountEl, { id, initial = 100, onChange, onMiddleMute }) {
  let value = Math.max(0, Math.min(100, initial));
  const root = document.createElement("div");
  root.className = "om-fader";
  root.tabIndex = 0;
  let disabled = false;
  root.setAttribute("role", "slider");
  root.setAttribute("aria-label", id === "master" ? "Output volume" : id === "mic" ? "Microphone volume" : id.replaceAll("_", " "));
  root.setAttribute("aria-valuemin", "0");
  root.setAttribute("aria-valuemax", "100");

  root.innerHTML = `
    <div class="om-fader-rail">
      <div class="om-fader-fill"></div>
      <div class="om-fader-meter"></div>
      <div class="om-fader-peak"></div>
    </div>
    <div class="om-fader-cap"></div>
  `;

  const fillEl = root.querySelector(".om-fader-fill");
  const meterEl = root.querySelector(".om-fader-meter");
  const peakEl = root.querySelector(".om-fader-peak");
  const capEl = root.querySelector(".om-fader-cap");

  function paint(val) {
    value = Math.max(0, Math.min(100, Math.round(val)));
    fillEl.style.width = `${value}%`;
    capEl.style.left = `${value}%`;
    root.setAttribute("aria-valuenow", String(value));
  }

  function setFromClientX(clientX) {
    const rect = root.getBoundingClientRect();
    if (rect.width <= 0) return;
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    const next = Math.round(ratio * 100);
    if (next !== value) {
      paint(next);
      onChange(next);
    }
  }

  root.addEventListener("pointerdown", (e) => {
    if (disabled) return;
    if (e.button === 1) {
      e.preventDefault();
      if (onMiddleMute) onMiddleMute();
      return;
    }
    if (e.button !== 0) return;
    draggingId = id;
    root.classList.add("is-dragging");
    root.setPointerCapture(e.pointerId);
    setFromClientX(e.clientX);
  });

  root.addEventListener("pointermove", (e) => {
    if (draggingId === id && root.hasPointerCapture(e.pointerId)) {
      setFromClientX(e.clientX);
    }
  });

  function endDrag(e) {
    if (draggingId === id) {
      draggingId = null;
      root.classList.remove("is-dragging");
      try {
        root.releasePointerCapture(e.pointerId);
      } catch {}
    }
  }

  root.addEventListener("pointerup", endDrag);
  root.addEventListener("pointercancel", endDrag);
  root.addEventListener("lostpointercapture", endDrag);

  root.addEventListener("dblclick", () => {
    if (disabled) return;
    paint(100);
    onChange(100);
  });

  root.addEventListener(
    "wheel",
    (e) => {
      e.preventDefault();
      if (disabled) return;
      const step = e.deltaY < 0 ? 2 : -2;
      const next = Math.max(0, Math.min(100, value + step));
      if (next !== value) {
        paint(next);
        onChange(next);
      }
    },
    { passive: false }
  );

  root.addEventListener("keydown", (e) => {
    if (disabled) return;
    const step = e.shiftKey ? 5 : 1;
    if (e.key === "ArrowRight" || e.key === "ArrowUp") {
      e.preventDefault();
      paint(value + step);
      onChange(value);
    } else if (e.key === "ArrowLeft" || e.key === "ArrowDown") {
      e.preventDefault();
      paint(value - step);
      onChange(value);
    }
  });

  paint(value);
  mountEl.innerHTML = "";
  mountEl.appendChild(root);

  return {
    setDisabled(next) {
      disabled = next;
      root.tabIndex = next ? -1 : 0;
      root.setAttribute("aria-disabled", String(next));
    },
    setValue(v) {
      if (draggingId !== id) paint(v);
    },
    getValue() {
      return value;
    },
    setMeter(rawPeak) {
      const curved = Math.min(1, Math.pow(Math.max(0, rawPeak), 0.65));
      const pct = curved * 100;
      meterEl.style.width = `${pct.toFixed(1)}%`;

      const mem = peakMemory.get(id) || { val: 0, hold: 0 };
      if (pct >= mem.val) {
        mem.val = pct;
        mem.hold = 14;
      } else if (mem.hold > 0) {
        mem.hold -= 1;
      } else {
        mem.val = Math.max(0, mem.val - 2.5);
      }
      peakMemory.set(id, mem);
      peakEl.style.left = `${Math.min(99.2, mem.val).toFixed(1)}%`;
      peakEl.style.opacity = mem.val > 2 ? "0.85" : "0";
    },
  };
}

const openDropdowns = new Set();
window.addEventListener("pointerdown", (e) => {
  for (const closeFn of openDropdowns) closeFn(e.target);
});

function createCustomDropdown(mountEl, { onSelect }) {
  let items = [];
  let selectedId = "";
  let isOpen = false;

  const wrap = document.createElement("div");
  wrap.className = "om-dropdown";
  wrap.innerHTML = `
    <button type="button" class="om-dropdown-trigger">
      <span class="om-dropdown-label">No Endpoint</span>
      <span class="om-dropdown-chev">${DEFAULT_ICONS.chevron}</span>
    </button>
    <div class="om-dropdown-menu hidden"></div>
  `;

  const trigger = wrap.querySelector(".om-dropdown-trigger");
  const labelEl = wrap.querySelector(".om-dropdown-label");
  const menu = wrap.querySelector(".om-dropdown-menu");
  trigger.setAttribute("aria-expanded", "false");
  trigger.setAttribute("aria-label", mountEl.id === "dd-output" ? "Output device" : "Input device");
  wrap.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
      closeIfOutside(null);
      trigger.focus();
    }
  });

  function closeIfOutside(target) {
    if (isOpen && (!target || !wrap.contains(target))) {
      isOpen = false;
      wrap.classList.remove("is-open");
      menu.classList.add("hidden");
      trigger.setAttribute("aria-expanded", "false");
    }
  }
  openDropdowns.add(closeIfOutside);

  function renderMenu() {
    menu.innerHTML = "";
    for (const item of items) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = `om-dropdown-item ${item.id === selectedId ? "is-selected" : ""}`;
      const txt = document.createElement("span");
      txt.textContent = item.name;
      btn.appendChild(txt);
      if (item.id === selectedId) {
        const chk = document.createElement("i");
        chk.innerHTML = renderIconMarkup("check");
        chk.style.display = "inline-flex";
        chk.style.width = "12px";
        chk.style.height = "12px";
        btn.appendChild(chk);
      }
      btn.addEventListener("click", () => {
        selectedId = item.id;
        labelEl.textContent = item.name;
        closeIfOutside(null);
        renderMenu();
        onSelect(item.id);
      });
      menu.appendChild(btn);
    }
  }

  trigger.addEventListener("click", () => {
    if (items.length === 0) return;
    isOpen = !isOpen;
    wrap.classList.toggle("is-open", isOpen);
    menu.classList.toggle("hidden", !isOpen);
    trigger.setAttribute("aria-expanded", String(isOpen));
    if (isOpen) renderMenu();
  });

  mountEl.innerHTML = "";
  mountEl.appendChild(wrap);

  return {
    setItems(nextItems) {
      const def = nextItems.find((d) => d.is_default) || nextItems[0];
      trigger.disabled = nextItems.length === 0;
      if (selectedId === (def?.id || "") && JSON.stringify(items) === JSON.stringify(nextItems)) return def ? def.name : "Unavailable";
      items = nextItems;
      trigger.disabled = items.length === 0;
      selectedId = def ? def.id : "";
      labelEl.textContent = def ? def.name : "No Endpoint";
      if (isOpen) renderMenu();
      return def ? def.name : "Unavailable";
    },
  };
}

function createSegmented(mountEl, options, initialValue, onChange) {
  let current = initialValue;
  const root = document.createElement("div");
  root.className = "om-segmented";

  function render() {
    root.innerHTML = "";
    for (const opt of options) {
      const b = document.createElement("button");
      b.type = "button";
      b.className = `om-seg-btn ${opt.value === current ? "is-active" : ""}`;
      b.textContent = opt.label;
      b.addEventListener("click", () => {
        if (current !== opt.value) {
          current = opt.value;
          render();
          onChange(current);
        }
      });
      root.appendChild(b);
    }
  }

  render();
  mountEl.innerHTML = "";
  mountEl.appendChild(root);

  return {
    setValue(v) {
      current = v;
      render();
    },
  };
}

function createToggle(mountEl, initial, onChange) {
  let state = Boolean(initial);
  const btn = document.createElement("button");
  btn.type = "button";
  btn.className = `om-toggle ${state ? "is-on" : ""}`;
  btn.setAttribute("role", "switch");
  btn.setAttribute("aria-label", mountEl.id === "tog-autostart" ? "Launch at Windows startup" : "Always on top");
  btn.innerHTML = `<span class="om-toggle-knob"></span>`;

  function paint() {
    btn.classList.toggle("is-on", state);
    btn.setAttribute("aria-checked", String(state));
  }

  btn.addEventListener("click", () => {
    state = !state;
    paint();
    onChange(state);
  });

  paint();
  mountEl.innerHTML = "";
  mountEl.appendChild(btn);

  return {
    setValue(v) {
      state = Boolean(v);
      paint();
    },
  };
}

function hsvToHex(h, s, v) {
  const c = v * s;
  const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m = v - c;
  let r = 0, g = 0, b = 0;
  if (h < 60) [r, g, b] = [c, x, 0];
  else if (h < 120) [r, g, b] = [x, c, 0];
  else if (h < 180) [r, g, b] = [0, c, x];
  else if (h < 240) [r, g, b] = [0, x, c];
  else if (h < 300) [r, g, b] = [x, 0, c];
  else [r, g, b] = [c, 0, x];
  const toHex = (n) => Math.round((n + m) * 255).toString(16).padStart(2, "0");
  return `#${toHex(r)}${toHex(g)}${toHex(b)}`;
}

function hexToHsv(hex) {
  const clean = (hex || "#38c172").replace("#", "");
  if (!/^[0-9a-fA-F]{6}$/.test(clean)) return { h: 145, s: 0.71, v: 0.76 };
  const r = parseInt(clean.slice(0, 2), 16) / 255;
  const g = parseInt(clean.slice(2, 4), 16) / 255;
  const b = parseInt(clean.slice(4, 6), 16) / 255;
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const d = max - min;
  let h = 0;
  if (d !== 0) {
    if (max === r) h = 60 * (((g - b) / d + 6) % 6);
    else if (max === g) h = 60 * ((b - r) / d + 2);
    else h = 60 * ((r - g) / d + 4);
  }
  const s = max === 0 ? 0 : d / max;
  return { h, s, v: max };
}

function createColorStudio(mountEl, initialHex, onChange) {
  let hsv = hexToHsv(initialHex);
  const swatches = ["#38c172", "#e59a2e", "#38bdf8", "#a855f7", "#f43f5e", "#ffffff"];

  const wrap = document.createElement("div");
  wrap.className = "om-color-studio";
  wrap.innerHTML = `
    <div class="om-sv-pad">
      <div class="om-sv-white"></div>
      <div class="om-sv-black"></div>
      <div class="om-sv-cursor"></div>
    </div>
    <div class="om-hue-bar"><div class="om-hue-thumb"></div></div>
    <div class="om-color-bar">
      <div class="om-color-preview"></div>
      <input type="text" class="om-hex-input" maxlength="7" spellcheck="false" />
      <div class="om-preset-chips"></div>
    </div>
  `;

  const svPad = wrap.querySelector(".om-sv-pad");
  const svCursor = wrap.querySelector(".om-sv-cursor");
  const hueBar = wrap.querySelector(".om-hue-bar");
  const hueThumb = wrap.querySelector(".om-hue-thumb");
  const preview = wrap.querySelector(".om-color-preview");
  const hexInput = wrap.querySelector(".om-hex-input");
  const chipsWrap = wrap.querySelector(".om-preset-chips");

  for (const sw of swatches) {
    const c = document.createElement("button");
    c.type = "button";
    c.className = "om-chip";
    c.style.background = sw;
    c.addEventListener("click", () => {
      hsv = hexToHsv(sw);
      paint(true);
    });
    chipsWrap.appendChild(c);
  }

  function paint(emit) {
    const hex = hsvToHex(hsv.h, hsv.s, hsv.v);
    svPad.style.background = hsvToHex(hsv.h, 1, 1);
    svCursor.style.left = `${(hsv.s * 100).toFixed(1)}%`;
    svCursor.style.top = `${((1 - hsv.v) * 100).toFixed(1)}%`;
    hueThumb.style.left = `${((hsv.h / 360) * 100).toFixed(1)}%`;
    preview.style.background = hex;
    if (document.activeElement !== hexInput) {
      hexInput.value = hex;
    }
    if (emit) onChange(hex);
  }

  function updateSv(e) {
    const r = svPad.getBoundingClientRect();
    hsv.s = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
    hsv.v = Math.max(0, Math.min(1, 1 - (e.clientY - r.top) / r.height));
    paint(true);
  }

  svPad.addEventListener("pointerdown", (e) => {
    svPad.setPointerCapture(e.pointerId);
    updateSv(e);
  });
  svPad.addEventListener("pointermove", (e) => {
    if (svPad.hasPointerCapture(e.pointerId)) updateSv(e);
  });

  function updateHue(e) {
    const r = hueBar.getBoundingClientRect();
    hsv.h = Math.max(0, Math.min(359.9, ((e.clientX - r.left) / r.width) * 360));
    paint(true);
  }

  hueBar.addEventListener("pointerdown", (e) => {
    hueBar.setPointerCapture(e.pointerId);
    updateHue(e);
  });
  hueBar.addEventListener("pointermove", (e) => {
    if (hueBar.hasPointerCapture(e.pointerId)) updateHue(e);
  });

  hexInput.addEventListener("change", () => {
    const val = hexInput.value.trim().startsWith("#")
      ? hexInput.value.trim()
      : `#${hexInput.value.trim()}`;
    if (/^#[0-9a-fA-F]{6}$/.test(val)) {
      hsv = hexToHsv(val);
      paint(true);
    } else {
      paint(false);
    }
  });

  paint(false);
  mountEl.innerHTML = "";
  mountEl.appendChild(wrap);

  return {
    setHex(hex) {
      hsv = hexToHsv(hex);
      paint(false);
    },
    getHex() {
      return hsvToHex(hsv.h, hsv.s, hsv.v);
    },
  };
}

function scheduleRpc(slot, command, payload) {
  commands.schedule(slot, command, payload);
}
function selectDevice(deviceId) {
  scheduleRpc("device", "set_default_audio_device", { deviceId });
}

const outputDropdown = createCustomDropdown(document.getElementById("dd-output"), {
  onSelect: selectDevice,
});

const inputDropdown = createCustomDropdown(document.getElementById("dd-input"), {
  onSelect: selectDevice,
});

const masterValEl = document.getElementById("master-val");
const masterMuteBtn = document.getElementById("master-mute");
const masterFader = createCustomFader(document.getElementById("master-fader-mount"), {
  id: "master",
  initial: 100,
  onChange: (val) => {
    masterValEl.textContent = `${val}%`;
    scheduleRpc("master", "set_master_audio", { volume: val / 100, muted: null });
  },
  onMiddleMute: () => masterMuteBtn.click(),
});

function paintMasterMute() {
  masterMuteBtn.classList.toggle("is-muted", masterMuted);
  masterMuteBtn.innerHTML = renderIconMarkup(masterMuted ? "speaker-muted" : "speaker");
}

masterMuteBtn.addEventListener("click", async () => {
  masterMuted = !masterMuted;
  paintMasterMute();
  scheduleRpc("master", "set_master_audio", { volume: null, muted: masterMuted });
});

const micValEl = document.getElementById("mic-val");
const micMuteBtn = document.getElementById("mic-mute");
const micFader = createCustomFader(document.getElementById("mic-fader-mount"), {
  id: "mic",
  initial: 100,
  onChange: (val) => {
    micValEl.textContent = `${val}%`;
    scheduleRpc("mic", "set_mic_audio", { volume: val / 100, muted: null });
  },
  onMiddleMute: () => micMuteBtn.click(),
});

function paintMicMute() {
  micMuteBtn.classList.toggle("is-muted", micMuted);
  micMuteBtn.innerHTML = renderIconMarkup(micMuted ? "mic-muted" : "mic");
}

micMuteBtn.addEventListener("click", async () => {
  micMuted = !micMuted;
  paintMicMute();
  scheduleRpc("mic", "set_mic_audio", { volume: null, muted: micMuted });
});

createSegmented(
  document.getElementById("seg-session-filter"),
  [
    { label: "Active", value: "active" },
    { label: "All", value: "all" },
  ],
  prefs.showInactive ? "all" : "active",
  (mode) => {
    prefs.showInactive = mode === "all";
    savePrefs();
    refreshMixer();
  }
);

const appsContainer = document.getElementById("apps-container");

function buildAppStrip(app) {
  const el = document.createElement("div");
  el.className = "panel channel-row app-strip";
  el.innerHTML = `
    <div class="channel-meta">
      <div class="channel-name-group">
        <span class="app-cat-icon"></span>
        <div class="channel-titles">
          <span class="channel-title"></span>
          <span class="channel-sub"></span>
        </div>
      </div>
      <span class="mono-val">100%</span>
    </div>
    <div class="channel-controls">
      <button type="button" class="mute-btn" title="Toggle App Mute"></button>
      <div class="fader-mount"></div>
    </div>
  `;

  const catIconEl = el.querySelector(".app-cat-icon");
  const titleEl = el.querySelector(".channel-title");
  const subEl = el.querySelector(".channel-sub");
  const valEl = el.querySelector(".mono-val");
  const muteBtn = el.querySelector(".mute-btn");
  const faderMount = el.querySelector(".fader-mount");

  const entry = { el, catIconEl, titleEl, subEl, valEl, muteBtn, app, fader: null };

  entry.fader = createCustomFader(faderMount, {
    id: `app_${app.key}`,
    initial: Math.round(app.volume * 100),
    onChange: (val) => {
      valEl.textContent = `${val}%`;
      scheduleRpc(`app_${entry.app.key}`, "set_app_audio", {
        key: entry.app.key,
        pids: entry.app.pids,
        volume: val / 100,
        muted: null,
      });
    },
    onMiddleMute: () => muteBtn.click(),
  });

  muteBtn.addEventListener("click", async () => {
    entry.app.muted = !entry.app.muted;
    muteBtn.classList.toggle("is-muted", entry.app.muted);
    muteBtn.innerHTML = renderIconMarkup(
      entry.app.muted ? "speaker-muted" : "speaker"
    );
    scheduleRpc(`app_${entry.app.key}`, "set_app_audio", {
      key: entry.app.key,
      pids: entry.app.pids,
      volume: null,
      muted: entry.app.muted,
    });
  });

  return entry;
}

function updateAppStrip(entry, app) {
  entry.app = app;
  entry.el.classList.toggle("is-idle", !app.active);
  entry.catIconEl.innerHTML = renderIconMarkup(`app-${app.category || "default"}`);
  entry.titleEl.textContent = app.name;
  entry.subEl.textContent =
    app.session_count > 1 ? `${app.exe_name} (${app.session_count})` : app.exe_name;

  entry.muteBtn.classList.toggle("is-muted", app.muted);
  entry.muteBtn.innerHTML = renderIconMarkup(app.muted ? "speaker-muted" : "speaker");

  if (draggingId !== `app_${app.key}`) {
    const pct = Math.round(app.volume * 100);
    entry.fader.setValue(pct);
    entry.valEl.textContent = `${pct}%`;
  }
}

async function refreshMixer() {
  if (!isTauri()) return;
  if (refreshRunning || commands.busy || draggingId) return;
  refreshRunning = true;
  const revision = commands.revision;
  try {
    const state = await invoke("get_mixer_state", {
      includeInactive: prefs.showInactive,
    });

    if (commands.busy || commands.revision !== revision || draggingId) return;
    document.getElementById("audio-status").classList.add("hidden");
    const outLabel = outputDropdown.setItems(state.output_devices);
    const inLabel = inputDropdown.setItems(state.input_devices);
    document.getElementById("master-sub").textContent = outLabel;
    document.getElementById("mic-sub").textContent = inLabel;

    if (draggingId !== "master") {
      const mPct = Math.round(state.master_volume * 100);
      masterFader.setValue(mPct);
      masterValEl.textContent = `${mPct}%`;
    }
    masterMuted = state.master_muted;
    paintMasterMute();

    const outputAvailable = state.output_devices.some(device => device.is_default);
    masterFader.setDisabled(!outputAvailable);
    masterMuteBtn.disabled = !outputAvailable;
    micFader.setDisabled(!state.mic_available);
    micMuteBtn.disabled = !state.mic_available;
    document.getElementById("mic-row").style.opacity = state.mic_available ? "1" : "0.45";
    if (draggingId !== "mic") {
      const cPct = Math.round(state.mic_volume * 100);
      micFader.setValue(cPct);
      micValEl.textContent = `${cPct}%`;
    }
    micMuted = state.mic_muted;
    paintMicMute();

    const q = searchFilter.trim().toLowerCase();
    const visibleApps = state.apps.filter(
      (a) =>
        !q ||
        a.name.toLowerCase().includes(q) ||
        a.exe_name.toLowerCase().includes(q)
    );

    document.getElementById("apps-count").textContent = String(visibleApps.length);

    const emptyEl = appsContainer.querySelector(".empty-box");
    if (visibleApps.length === 0) {
      for (const [, entry] of appStrips) entry.el.remove();
      appStrips.clear();
      peakMemory.clear();
      {
        const box = emptyEl || document.createElement("div");
        box.className = "empty-box";
        box.textContent = q
          ? `No channels matching "${searchFilter}"`
          : "No active audio streams. Play audio or switch filter to All.";
        appsContainer.appendChild(box);
      }
      return;
    } else if (emptyEl) {
      emptyEl.remove();
    }

    const activeKeys = new Set();
    visibleApps.forEach((app, idx) => {
      activeKeys.add(app.key);
      let entry = appStrips.get(app.key);
      if (!entry) {
        entry = buildAppStrip(app);
        appStrips.set(app.key, entry);
      }
      updateAppStrip(entry, app);
      const nodeAtIdx = appsContainer.children[idx];
      if (nodeAtIdx !== entry.el) {
        appsContainer.insertBefore(entry.el, nodeAtIdx || null);
      }
    });

    for (const [key, entry] of appStrips.entries()) {
      if (!activeKeys.has(key)) {
        entry.el.remove();
        appStrips.delete(key);
        peakMemory.delete(`app_${key}`);
      }
    }
  } catch (err) {
    const box = document.getElementById("audio-status");
    box.textContent = `Audio unavailable. Check your Windows sound devices, then refresh. ${err}`;
    box.classList.remove("hidden");
  } finally {
    refreshRunning = false;
  }
}

async function tickMeters() {
  if (!isTauri()) return;
  if (document.hidden || metersRunning) return;
  metersRunning = true;
  try {
    const snap = await invoke("get_audio_meters");
    masterFader.setMeter(snap.master_peak);
    micFader.setMeter(snap.mic_peak);

    const e = Math.max(snap.master_peak, snap.mic_peak);
    document.getElementById("orb-b1").style.height = `${35 + Math.min(65, e * 90)}%`;
    document.getElementById("orb-b2").style.height = `${45 + Math.min(55, e * 120)}%`;
    document.getElementById("orb-b3").style.height = `${30 + Math.min(70, e * 80)}%`;

    for (const [key, entry] of appStrips.entries()) {
      entry.fader.setMeter(snap.app_peaks[key] || 0);
    }
  } catch {} finally {
    metersRunning = false;
  }
}

const VAR_MAP = {
  bg: "--bg",
  surface: "--surface",
  surface_alt: "--surface-alt",
  border: "--border",
  text: "--text",
  muted: "--muted",
  accent: "--accent",
  danger: "--danger",
  meter_low: "--meter-low",
  meter_high: "--meter-high",
  radius: "--radius",
  card_opacity: "--card-opacity",
  fader_height: "--fader-height",
  cap_width: "--cap-width",
  cap_height: "--cap-height",
};

let colorStudio = null;
let meterSegmented = null;
let opacityScrubber = null;
let radiusScrubber = null;

function applyActiveMod() {
  const rootStyle = document.documentElement.style;
  for (const cssVar of Object.values(VAR_MAP)) {
    rootStyle.removeProperty(cssVar);
  }

  if (activeMod && activeMod.variables) {
    for (const [k, v] of Object.entries(activeMod.variables)) {
      if (VAR_MAP[k]) rootStyle.setProperty(VAR_MAP[k], v);
    }
  }

  if (overrides.accent) {
    rootStyle.setProperty("--accent", overrides.accent);
    rootStyle.setProperty("--meter-low", overrides.accent);
  }
  if (overrides.opacity !== null) {
    rootStyle.setProperty("--card-opacity", (overrides.opacity / 100).toFixed(2));
  }
  if (overrides.radius !== null) {
    rootStyle.setProperty("--radius", `${overrides.radius}px`);
  }

  const meterMode =
    overrides.meterStyle || (activeMod && activeMod.meter_style) || "continuous";
  document.body.dataset.meter = meterMode;

  const bgLayer = document.getElementById("bg-layer");
  bgLayer.style.backgroundImage =
    activeMod && activeMod.background_data
      ? `url("${activeMod.background_data}")`
      : "none";

  document.getElementById("custom-mod-css").textContent =
    (activeMod && activeMod.custom_css) || "";

  const computedAccent =
    overrides.accent ||
    (activeMod && activeMod.variables && activeMod.variables.accent) ||
    "#38c172";
  if (colorStudio) colorStudio.setHex(computedAccent);
  if (meterSegmented) meterSegmented.setValue(meterMode);

  const opPct =
    overrides.opacity !== null
      ? overrides.opacity
      : Math.round(
          parseFloat(
            (activeMod && activeMod.variables && activeMod.variables.card_opacity) || "0.96"
          ) * 100
        );
  if (opacityScrubber) opacityScrubber.setValue(opPct);
  document.getElementById("val-opacity").textContent = `${opPct}%`;

  const radPx =
    overrides.radius !== null
      ? overrides.radius
      : parseInt(
          (activeMod && activeMod.variables && activeMod.variables.radius) || "6",
          10
        );
  if (radiusScrubber) radiusScrubber.setValue(Math.round((radPx / 14) * 100));
  document.getElementById("val-radius").textContent = `${radPx}px`;

  refreshAllStaticIcons();
  renderModsList();
}

function renderModsList() {
  const list = document.getElementById("mods-list");
  list.innerHTML = "";
  for (const mod of modsCatalog) {
    const item = document.createElement("div");
    item.className = `mod-item ${activeMod && activeMod.id === mod.id ? "is-selected" : ""}`;

    const bgCol = (mod.variables && mod.variables.surface) || "#15181d";
    const acCol = (mod.variables && mod.variables.accent) || "#38c172";
    const txCol = (mod.variables && mod.variables.text) || "#eceff4";
    const iconCount = mod.icons ? Object.keys(mod.icons).length : 0;

    item.innerHTML = `
      <div>
        <div class="mod-item-title">
          <span></span>
          <span class="mod-id-tag"></span>
        </div>
        <div class="mod-item-desc"></div>
      </div>
      <div class="mod-swatches">
        <span class="mod-dot" style="background:${bgCol}"></span>
        <span class="mod-dot" style="background:${acCol}"></span>
        <span class="mod-dot" style="background:${txCol}"></span>
      </div>
    `;

    item.querySelector(".mod-item-title span:first-child").textContent = mod.name;
    item.querySelector(".mod-id-tag").textContent =
      iconCount > 0 ? `${mod.id} | ${iconCount} icons` : mod.id;
    item.querySelector(".mod-item-desc").textContent = mod.description;

    item.addEventListener("click", () => {
      activeMod = mod;
      prefs.activeModId = mod.id;
      overrides = { accent: "", meterStyle: "", opacity: null, radius: null };
      savePrefs();
      saveOverrides();
      applyActiveMod();
    });

    list.appendChild(item);
  }
}

async function reloadModsCatalog() {
  try {
    const cat = await invoke("get_mods_catalog");
    modsCatalog = cat.mods || [];
    document.getElementById("mods-dir-label").textContent = cat.primary_dir;
    activeMod =
      modsCatalog.find((m) => m.id === prefs.activeModId) || modsCatalog[0] || null;
    applyActiveMod();
  } catch (err) {
    console.error("Mods scan failed:", err);
  }
}

colorStudio = createColorStudio(
  document.getElementById("custom-color-mount"),
  "#38c172",
  (hex) => {
    overrides.accent = hex;
    saveOverrides();
    applyActiveMod();
  }
);

meterSegmented = createSegmented(
  document.getElementById("seg-meter-style"),
  [
    { label: "Continuous", value: "continuous" },
    { label: "Segmented", value: "segmented" },
    { label: "Line", value: "line" },
  ],
  "continuous",
  (val) => {
    overrides.meterStyle = val;
    saveOverrides();
    applyActiveMod();
  }
);

opacityScrubber = createCustomFader(document.getElementById("scrub-opacity"), {
  id: "mod_opacity",
  initial: 96,
  onChange: (val) => {
    const clamped = Math.max(40, val);
    overrides.opacity = clamped;
    saveOverrides();
    applyActiveMod();
  },
});

radiusScrubber = createCustomFader(document.getElementById("scrub-radius"), {
  id: "mod_radius",
  initial: 42,
  onChange: (pct) => {
    const px = Math.round((pct / 100) * 14);
    overrides.radius = px;
    saveOverrides();
    applyActiveMod();
  },
});

document.getElementById("btn-open-mods-dir").addEventListener("click", () => {
  invoke("open_mods_folder");
});
document.getElementById("btn-rescan-mods").addEventListener("click", reloadModsCatalog);

function showImportStatus(msg, isError = false) {
  const box = document.getElementById("mod-import-status");
  box.textContent = msg;
  box.style.borderColor = isError ? "var(--danger)" : "var(--accent)";
  box.classList.remove("hidden");
}

document.getElementById("btn-import-mod").addEventListener("click", async () => {
  const inp = document.getElementById("inp-import-mod");
  try {
    const loaded = await invoke("import_mod_folder", { source: inp.value });
    prefs.activeModId = loaded.id;
    overrides = { accent: "", meterStyle: "", opacity: null, radius: null };
    savePrefs();
    saveOverrides();
    inp.value = "";
    await reloadModsCatalog();
    showImportStatus(`Loaded mod "${loaded.name}" (${loaded.id})`);
  } catch (err) {
    showImportStatus(String(err), true);
  }
});

document.getElementById("btn-save-mod").addEventListener("click", async () => {
  const nameInp = document.getElementById("inp-save-mod-name");
  const rawName = nameInp.value.trim();
  if (!rawName) {
    showImportStatus("Enter a name for your new mod folder first.", true);
    return;
  }
  const baseVars = (activeMod && activeMod.variables) ? { ...activeMod.variables } : {};
  baseVars.accent = colorStudio.getHex();
  baseVars.meter_low = colorStudio.getHex();
  if (overrides.opacity !== null) {
    baseVars.card_opacity = (overrides.opacity / 100).toFixed(2);
  }
  if (overrides.radius !== null) {
    baseVars.radius = `${overrides.radius}px`;
  }
  const meterStyle =
    overrides.meterStyle || (activeMod && activeMod.meter_style) || "continuous";

  try {
    const created = await invoke("save_custom_mod", {
      folderName: rawName,
      displayName: rawName,
      meterStyle,
      variables: baseVars,
    });
    nameInp.value = "";
    prefs.activeModId = created.id;
    overrides = { accent: "", meterStyle: "", opacity: null, radius: null };
    savePrefs();
    saveOverrides();
    await reloadModsCatalog();
    showImportStatus(`Created custommodifs/${created.id}`);
  } catch (err) {
    showImportStatus(String(err), true);
  }
});

let pinToggleWidget = null;

async function syncWindowPreferences() {
  document.getElementById("btn-pin").classList.toggle("is-active", prefs.pinned);
  if (pinToggleWidget) pinToggleWidget.setValue(prefs.pinned);
  try {
    await invoke("set_window_preferences", {
      alwaysOnTop: prefs.pinned,
      closeMode: prefs.closeMode,
    });
  } catch {}
}

createSegmented(
  document.getElementById("seg-close-mode"),
  [
    { label: "Hide to tray", value: "tray" },
    { label: "Minimize", value: "taskbar" },
    { label: "Quit", value: "quit" },
  ],
  prefs.closeMode,
  (mode) => {
    prefs.closeMode = mode;
    savePrefs();
    syncWindowPreferences();
  }
);

const autostartToggle = createToggle(
  document.getElementById("tog-autostart"),
  false,
  async (enabled) => {
    try {
      const actual = await invoke("set_autostart_enabled", { enabled });
      autostartToggle.setValue(actual);
    } catch (error) {
      autostartToggle.setValue(!enabled);
      showError(`Could not change startup setting: ${error}`);
    }
  }
);

pinToggleWidget = createToggle(
  document.getElementById("tog-pin"),
  prefs.pinned,
  (on) => {
    prefs.pinned = on;
    savePrefs();
    syncWindowPreferences();
  }
);

const hotkeyBtn = document.getElementById("btn-record-hotkey");
hotkeyBtn.textContent = prefs.hotkey;
let recordingHotkey = false;

hotkeyBtn.addEventListener("click", () => {
  recordingHotkey = !recordingHotkey;
  hotkeyBtn.classList.toggle("is-recording", recordingHotkey);
  hotkeyBtn.textContent = recordingHotkey ? "Press keys... (Esc)" : prefs.hotkey;
});

window.addEventListener("keydown", async (e) => {
  if (!recordingHotkey) return;
  e.preventDefault();
  e.stopPropagation();

  if (e.key === "Escape") {
    recordingHotkey = false;
    hotkeyBtn.classList.remove("is-recording");
    hotkeyBtn.textContent = prefs.hotkey;
    return;
  }

  if (["Control", "Shift", "Alt", "Meta"].includes(e.key)) return;

  const parts = [];
  if (e.ctrlKey) parts.push("Ctrl");
  if (e.altKey) parts.push("Alt");
  if (e.shiftKey) parts.push("Shift");
  if (parts.length === 0) return;

  const keyName = e.key.length === 1 ? e.key.toUpperCase() : e.key;
  parts.push(keyName);
  const combo = parts.join("+");

  recordingHotkey = false;
  hotkeyBtn.classList.remove("is-recording");
  try {
    await invoke("set_global_hotkey", { shortcut: combo });
    prefs.hotkey = combo;
    savePrefs();
    hotkeyBtn.textContent = combo;
  } catch (error) {
    hotkeyBtn.textContent = prefs.hotkey;
    showError(`Shortcut unavailable: ${error}`);
  }
});

document.getElementById("btn-pin").addEventListener("click", () => {
  prefs.pinned = !prefs.pinned;
  savePrefs();
  syncWindowPreferences();
});

function toggleDrawer(targetId) {
  ["drawer-mods", "drawer-settings"].forEach((id) => {
    const el = document.getElementById(id);
    if (id === targetId) {
      el.classList.toggle("hidden");
    } else {
      el.classList.add("hidden");
    }
  });
}

document.getElementById("btn-mods").addEventListener("click", () => {
  toggleDrawer("drawer-mods");
});

document.getElementById("btn-settings").addEventListener("click", async () => {
  try {
    autostartToggle.setValue(await invoke("get_autostart_enabled"));
  } catch {}
  toggleDrawer("drawer-settings");
});

document.querySelectorAll("[data-close-drawer]").forEach((btn) => {
  btn.addEventListener("click", () => {
    document.getElementById(btn.dataset.closeDrawer).classList.add("hidden");
  });
});

document.getElementById("btn-github").addEventListener("click", () => {
  invoke("open_github_repo");
});
document.getElementById("btn-min").addEventListener("click", () => {
  invoke("window_minimize");
});
document.getElementById("btn-close").addEventListener("click", () => {
  invoke("window_close_action");
});
document.getElementById("btn-refresh").addEventListener("click", refreshMixer);
document.getElementById("search-input").addEventListener("input", (e) => {
  searchFilter = e.target.value;
  refreshMixer();
});
document.getElementById("btn-quit").addEventListener("click", () => {
  invoke("quit_application");
});

if (isTauri()) listen("external-audio-updated", () => refreshMixer());
document.getElementById("app-status").addEventListener("click", (event) => event.currentTarget.classList.add("hidden"));
document.addEventListener("visibilitychange", () => { if (!document.hidden) refreshMixer(); });
document.querySelectorAll("button[title]").forEach((button) => button.setAttribute("aria-label", button.title));

async function checkAppUpdate() {
  try {
    const update = await check();
    if (!update) return;
    const strip = document.getElementById("update-strip");
    const btn = document.getElementById("btn-install-update");
    document.getElementById("update-msg").textContent = `OpenMix ${update.version} available`;
    strip.classList.remove("hidden");
    btn.addEventListener("click", async () => {
      btn.disabled = true;
      btn.textContent = "Installing...";
      try {
        await update.downloadAndInstall();
        await relaunch();
      } catch (error) {
        btn.disabled = false;
        btn.textContent = "Retry";
        showError(`Update failed: ${error}`);
      }
    });
  } catch {}
}

refreshAllStaticIcons();
if (isTauri()) {
  syncWindowPreferences();
  if (prefs.hotkey && prefs.hotkey !== "Alt+Shift+M") {
    invoke("set_global_hotkey", { shortcut: prefs.hotkey }).catch((error) => showError(`Could not restore shortcut: ${error}`));
  }
  reloadModsCatalog();
  refreshMixer();
  setInterval(refreshMixer, 1800);
  setInterval(tickMeters, 33);
  checkAppUpdate();
} else {
  document.getElementById("audio-status").textContent = "Open the installed OpenMix app to control Windows audio. This browser view only shows the interface.";
  document.getElementById("audio-status").classList.remove("hidden");
  masterFader.setDisabled(true);
  micFader.setDisabled(true);
  masterMuteBtn.disabled = true;
  micMuteBtn.disabled = true;
}
