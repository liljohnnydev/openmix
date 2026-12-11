import { invoke } from "@tauri-apps/api/core";
import { check } from "@tauri-apps/plugin-updater";
import { relaunch } from "@tauri-apps/plugin-process";

const masterSlider = document.getElementById("master-slider");
const masterPct = document.getElementById("master-pct");
const masterMute = document.getElementById("master-mute");
const appsList = document.getElementById("apps-list");
const refreshBtn = document.getElementById("refresh-btn");

let isDragging = false;
let masterMutedState = false;

async function loadMixer() {
  if (isDragging) return;
  try {
    const state = await invoke("get_mixer_state");

    const mVol = Math.round(state.master_volume * 100);
    masterSlider.value = mVol;
    masterPct.textContent = `${mVol}%`;
    masterMutedState = state.master_muted;
    masterMute.textContent = masterMutedState ? "Muted" : "Mute";
    masterMute.classList.toggle("is-muted", masterMutedState);

    appsList.innerHTML = "";
    if (state.apps.length === 0) {
      appsList.innerHTML = `<div class="card" style="color:#8b949e">No apps currently playing audio.</div>`;
      return;
    }

    for (const app of state.apps) {
      const pct = Math.round(app.volume * 100);
      const card = document.createElement("div");
      card.className = "card";
      card.innerHTML = `
        <div class="row-header">
          <span>${app.name}</span>
          <span class="pct-label">${pct}%</span>
        </div>
        <div class="controls">
          <button class="mute-btn ${app.muted ? "is-muted" : ""}">
            ${app.muted ? "Muted" : "Mute"}
          </button>
          <input type="range" min="0" max="100" value="${pct}" />
        </div>
      `;

      const slider = card.querySelector('input[type="range"]');
      const label = card.querySelector(".pct-label");
      const muteBtn = card.querySelector(".mute-btn");
      let localMuted = app.muted;

      slider.addEventListener("pointerdown", () => (isDragging = true));
      slider.addEventListener("pointerup", () => (isDragging = false));
      slider.addEventListener("input", async (e) => {
        const val = Number(e.target.value);
        label.textContent = `${val}%`;
        await invoke("set_app_audio", { pid: app.pid, volume: val / 100, muted: null });
      });

      muteBtn.addEventListener("click", async () => {
        localMuted = !localMuted;
        muteBtn.textContent = localMuted ? "Muted" : "Mute";
        muteBtn.classList.toggle("is-muted", localMuted);
        await invoke("set_app_audio", { pid: app.pid, volume: null, muted: localMuted });
      });

      appsList.appendChild(card);
    }
  } catch (err) {
    console.error("Audio error:", err);
  }
}

masterSlider.addEventListener("pointerdown", () => (isDragging = true));
masterSlider.addEventListener("pointerup", () => (isDragging = false));
masterSlider.addEventListener("input", async (e) => {
  const val = Number(e.target.value);
  masterPct.textContent = `${val}%`;
  await invoke("set_master_audio", { volume: val / 100, muted: null });
});

masterMute.addEventListener("click", async () => {
  masterMutedState = !masterMutedState;
  masterMute.textContent = masterMutedState ? "Muted" : "Mute";
  masterMute.classList.toggle("is-muted", masterMutedState);
  await invoke("set_master_audio", { volume: null, muted: masterMutedState });
});

refreshBtn.addEventListener("click", loadMixer);

async function checkForAppUpdates() {
  try {
    const update = await check();
    if (!update) return;

    const banner = document.getElementById("update-banner");
    const text = document.getElementById("update-text");
    const btn = document.getElementById("update-btn");

    text.textContent = `OpenMix v${update.version} is ready`;
    banner.classList.remove("hidden");

    btn.addEventListener("click", async () => {
      btn.disabled = true;
      btn.textContent = "Installing...";
      await update.downloadAndInstall();
      await relaunch();
    });
  } catch (e) {
    console.debug("Update check skipped:", e);
  }
}

loadMixer();
setInterval(loadMixer, 2500);
checkForAppUpdates();