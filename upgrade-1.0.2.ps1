$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  OpenMix v1.0.2 - Full Overhaul, Verify & Git Push" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""

function Write-Utf8File([string]$RelPath, [string]$Content) {
    $fullPath = Join-Path $PSScriptRoot $RelPath
    $parent = Split-Path $fullPath -Parent
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($fullPath, $Content, $enc)
    Write-Host "  [OK] Wrote $RelPath" -ForegroundColor Green
}

# 1. Clean stray files and protect private signing keys from git commits
foreach ($junk in @("src/audio.rs", "src/assets/javascript.svg", "src/assets/tauri.svg", "setup-v1.ps1")) {
    $p = Join-Path $PSScriptRoot $junk
    if (Test-Path $p) {
        Remove-Item $p -Force
        Write-Host "  [CLEAN] Removed $junk" -ForegroundColor Yellow
    }
}

Write-Utf8File ".gitignore" @'
node_modules
dist
dist-ssr
*.local
.DS_Store
.key
*.key
*.pem
*.pfx
src-tauri/target
src-tauri/gen
'@

# 2. Bump package.json to 1.0.2
Write-Utf8File "package.json" @'
{
  "name": "openmix",
  "private": true,
  "version": "1.0.2",
  "type": "module",
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview",
    "tauri": "tauri"
  },
  "dependencies": {
    "@tauri-apps/api": "^2.0.0",
    "@tauri-apps/plugin-process": "^2.0.0",
    "@tauri-apps/plugin-updater": "^2.0.0"
  },
  "devDependencies": {
    "@tauri-apps/cli": "^2.0.0",
    "vite": "^6.4.6"
  }
}
'@

# 3. Cargo.toml (v1.0.2 + AV-friendly standard MSVC release profile)
Write-Utf8File "src-tauri/Cargo.toml" @'
[package]
name = "openmix"
version = "1.0.2"
description = "Native Windows per-app audio mixer, endpoint router, and customizable tray utility"
authors = ["liljohnnydev"]
license = "MIT"
repository = "https://github.com/liljohnnydev/openmix"
homepage = "https://liljohnnydev.github.io/openmix"
edition = "2021"

[lib]
name = "openmix_lib"
crate-type = ["staticlib", "cdylib", "rlib"]

[build-dependencies]
tauri-build = { version = "2", features = [] }

[dependencies]
tauri = { version = "2", features = ["tray-icon"] }
tauri-plugin-process = "2"
serde = { version = "1", features = ["derive"] }
serde_json = "1"

[target.'cfg(not(any(target_os = "android", target_os = "ios")))'.dependencies]
tauri-plugin-updater = "2"
tauri-plugin-autostart = "2"
tauri-plugin-global-shortcut = "2"
tauri-plugin-positioner = { version = "2", features = ["tray-icon"] }

[target.'cfg(windows)'.dependencies]
windows = { version = "0.62", features = [
  "Win32_Foundation",
  "Win32_Media_Audio",
  "Win32_Media_Audio_Endpoints",
  "Win32_System_Com",
  "Win32_System_Com_StructuredStorage",
  "Win32_System_Variant",
  "Win32_System_Threading",
  "Win32_UI_Shell_PropertiesSystem",
  "Win32_Devices_FunctionDiscovery",
] }

# Standard unstripped release profile avoids ML heuristic false-positives caused
# by stripped/size-packed unsigned Rust executables while keeping fast performance.
[profile.release]
opt-level = 2
lto = false
codegen-units = 16
strip = false
'@

# 4. tauri.conf.json (v1.0.2 + skipTaskbar:false + PE metadata + custommodifs bundling)
Write-Utf8File "src-tauri/tauri.conf.json" @'
{
  "$schema": "https://schema.tauri.app/config/2",
  "productName": "OpenMix",
  "version": "1.0.2",
  "identifier": "com.liljohnnydev.openmix",
  "build": {
    "beforeDevCommand": "npm run dev",
    "devUrl": "http://localhost:1420",
    "beforeBuildCommand": "npm run build",
    "frontendDist": "../dist"
  },
  "app": {
    "windows": [
      {
        "label": "main",
        "title": "OpenMix",
        "width": 410,
        "height": 600,
        "minWidth": 360,
        "minHeight": 460,
        "decorations": false,
        "transparent": false,
        "shadow": true,
        "resizable": true,
        "skipTaskbar": false,
        "visible": true
      }
    ],
    "security": {
      "csp": null
    }
  },
  "bundle": {
    "active": true,
    "targets": "all",
    "publisher": "liljohnnydev",
    "copyright": "Copyright (c) 2026 liljohnnydev. MIT License.",
    "category": "Utility",
    "shortDescription": "Native Windows per-app audio mixer and endpoint controller",
    "longDescription": "Open-source per-application volume mixer, audio endpoint switcher, and customizable desktop utility for Windows 10 and Windows 11.",
    "resources": {
      "../custommodifs/": "custommodifs/"
    },
    "icon": [
      "icons/32x32.png",
      "icons/128x128.png",
      "icons/128x128@2x.png",
      "icons/icon.icns",
      "icons/icon.ico"
    ]
  }
}
'@

# 5. capabilities/default.json
Write-Utf8File "src-tauri/capabilities/default.json" @'
{
  "$schema": "../gen/schemas/desktop-schema.json",
  "identifier": "default",
  "description": "Desktop window and process permissions for OpenMix",
  "windows": ["main"],
  "permissions": [
    "core:default",
    "core:window:allow-start-dragging",
    "core:window:allow-set-always-on-top",
    "core:window:allow-set-skip-taskbar",
    "core:window:allow-minimize",
    "core:window:allow-unminimize",
    "core:window:allow-show",
    "core:window:allow-hide",
    "core:window:allow-set-focus",
    "core:window:allow-close",
    "process:default",
    "updater:default"
  ]
}
'@

# 6. src-tauri/src/audio.rs (Typed C-ABI Vtable, zero std::mem::transmute)
Write-Utf8File "src-tauri/src/audio.rs" @'
use serde::Serialize;
use std::collections::HashMap;

#[derive(Serialize, Clone)]
pub struct AudioDevice {
    pub id: String,
    pub name: String,
    pub is_default: bool,
    pub kind: String,
}

#[derive(Serialize, Clone)]
pub struct AudioApp {
    pub key: String,
    pub pids: Vec<u32>,
    pub name: String,
    pub exe_name: String,
    pub category: String,
    pub volume: f32,
    pub muted: bool,
    pub peak: f32,
    pub active: bool,
    pub session_count: usize,
}

#[derive(Serialize, Clone)]
pub struct MixerState {
    pub master_volume: f32,
    pub master_muted: bool,
    pub master_peak: f32,
    pub mic_available: bool,
    pub mic_volume: f32,
    pub mic_muted: bool,
    pub mic_peak: f32,
    pub output_devices: Vec<AudioDevice>,
    pub input_devices: Vec<AudioDevice>,
    pub apps: Vec<AudioApp>,
}

#[derive(Serialize, Clone)]
pub struct MeterSnapshot {
    pub master_peak: f32,
    pub mic_peak: f32,
    pub app_peaks: HashMap<String, f32>,
}

#[cfg(windows)]
mod win_audio {
    use super::{AudioApp, AudioDevice, MeterSnapshot, MixerState};
    use std::collections::HashMap;
    use std::ffi::c_void;
    use std::path::Path;
    use windows::core::{Interface, GUID, HRESULT, IUnknown, PCWSTR, PWSTR};
    use windows::Win32::Devices::FunctionDiscovery::PKEY_Device_FriendlyName;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::Media::Audio::Endpoints::{
        IAudioEndpointVolume, IAudioMeterInformation,
    };
    use windows::Win32::Media::Audio::{
        eCapture, eCommunications, eConsole, eMultimedia, eRender, AudioSessionStateActive,
        AudioSessionStateExpired, EDataFlow, ERole, IAudioSessionControl2,
        IAudioSessionManager2, IMMDevice, IMMDeviceEnumerator, ISimpleAudioVolume,
        DEVICE_STATE_ACTIVE,
    };
    use windows::Win32::System::Com::StructuredStorage::PropVariantToStringAlloc;
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, CLSCTX_ALL,
        COINIT_MULTITHREADED, STGM_READ,
    };
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::Shell::PropertiesSystem::IPropertyStore;

    const CLSID_MMDEVICE_ENUMERATOR: GUID =
        GUID::from_u128(0xbcde0395_e52f_467c_8e3d_c4579291692e);
    const CLSID_POLICY_CONFIG_CLIENT: GUID =
        GUID::from_u128(0x870af99c_171d_4f9e_af0d_e63df40c2bc9);
    const IID_IPOLICY_CONFIG_WIN10: GUID =
        GUID::from_u128(0xf8679f50_850a_41cf_9c72_430f290290c8);
    const IID_IPOLICY_CONFIG_VISTA: GUID =
        GUID::from_u128(0x568b9108_44bf_40b4_9006_86afe5b5a620);

    #[repr(C)]
    struct IPolicyConfigVtbl {
        query_interface:
            unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> HRESULT,
        add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
        release: unsafe extern "system" fn(*mut c_void) -> u32,
        reserved_slots: [*const c_void; 10],
        set_default_endpoint: unsafe extern "system" fn(*mut c_void, PCWSTR, ERole) -> HRESULT,
    }

    #[repr(C)]
    struct IPolicyConfigComObject {
        vtbl: *const IPolicyConfigVtbl,
    }

    struct ComScope(bool);

    impl ComScope {
        unsafe fn enter() -> Self {
            Self(CoInitializeEx(None, COINIT_MULTITHREADED).is_ok())
        }
    }

    impl Drop for ComScope {
        fn drop(&mut self) {
            if self.0 {
                unsafe { CoUninitialize() };
            }
        }
    }

    unsafe fn take_pwstr(ptr: PWSTR) -> String {
        if ptr.0.is_null() {
            return String::new();
        }
        let mut len = 0usize;
        while *ptr.0.add(len) != 0 {
            len += 1;
        }
        let text = String::from_utf16_lossy(std::slice::from_raw_parts(ptr.0, len));
        CoTaskMemFree(Some(ptr.0 as *const c_void));
        text
    }

    unsafe fn create_enumerator() -> Result<IMMDeviceEnumerator, String> {
        CoCreateInstance(&CLSID_MMDEVICE_ENUMERATOR, None, CLSCTX_ALL)
            .map_err(|e| e.to_string())
    }

    unsafe fn get_default_endpoint(
        enum_ref: &IMMDeviceEnumerator,
        flow: EDataFlow,
    ) -> Result<IMMDevice, String> {
        enum_ref
            .GetDefaultAudioEndpoint(flow, eMultimedia)
            .or_else(|_| enum_ref.GetDefaultAudioEndpoint(flow, eConsole))
            .map_err(|e| e.to_string())
    }

    unsafe fn endpoint_id(device: &IMMDevice) -> String {
        device.GetId().map(|p| take_pwstr(p)).unwrap_or_default()
    }

    unsafe fn endpoint_name(device: &IMMDevice) -> String {
        if let Ok(store) = device.OpenPropertyStore(STGM_READ) {
            let store: IPropertyStore = store;
            if let Ok(prop) = store.GetValue(&PKEY_Device_FriendlyName) {
                if let Ok(pw) = PropVariantToStringAlloc(&prop) {
                    let label = take_pwstr(pw);
                    if !label.trim().is_empty() {
                        return label;
                    }
                }
            }
        }
        "Audio Endpoint".to_string()
    }

    unsafe fn collect_devices(
        enum_ref: &IMMDeviceEnumerator,
        flow: EDataFlow,
        kind: &str,
    ) -> Vec<AudioDevice> {
        let default_id = get_default_endpoint(enum_ref, flow)
            .map(|d| endpoint_id(&d))
            .unwrap_or_default();

        let mut list = Vec::new();
        let Ok(col) = enum_ref.EnumAudioEndpoints(flow, DEVICE_STATE_ACTIVE) else {
            return list;
        };
        let total = col.GetCount().unwrap_or(0);
        for idx in 0..total {
            let Ok(dev) = col.Item(idx) else { continue };
            let id = endpoint_id(&dev);
            if id.is_empty() {
                continue;
            }
            list.push(AudioDevice {
                is_default: id == default_id,
                id,
                name: endpoint_name(&dev),
                kind: kind.to_string(),
            });
        }
        list
    }

    fn classify_process(stem: &str, display_hint: &str) -> (String, String) {
        let low = stem.to_lowercase();
        let (known, cat) = match low.as_str() {
            "system_sounds" => ("System Sounds", "system"),
            "chrome" => ("Google Chrome", "browser"),
            "msedge" | "msedgewebview2" => ("Microsoft Edge", "browser"),
            "firefox" => ("Mozilla Firefox", "browser"),
            "brave" => ("Brave", "browser"),
            "opera" => ("Opera", "browser"),
            "vivaldi" => ("Vivaldi", "browser"),
            "zen" => ("Zen Browser", "browser"),
            "spotify" => ("Spotify", "music"),
            "applemusic" | "itunes" => ("Apple Music", "music"),
            "tidal" => ("TIDAL", "music"),
            "foobar2000" => ("foobar2000", "music"),
            "vlc" => ("VLC Player", "music"),
            "mpv" => ("mpv", "music"),
            "audacity" => ("Audacity", "music"),
            "fl64" | "fl" => ("FL Studio", "music"),
            "discord" => ("Discord", "comms"),
            "teams" | "ms-teams" => ("Microsoft Teams", "comms"),
            "slack" => ("Slack", "comms"),
            "zoom" => ("Zoom", "comms"),
            "telegram" => ("Telegram", "comms"),
            "obs64" | "obs" => ("OBS Studio", "comms"),
            "steam" | "steamwebhelper" => ("Steam", "game"),
            "epicgameslauncher" => ("Epic Games", "game"),
            "cs2" => ("Counter-Strike 2", "game"),
            "valorant" | "valorant-win64-shipping" => ("VALORANT", "game"),
            "javaw" | "minecraft" => ("Minecraft", "game"),
            "robloxplayerbeta" => ("Roblox", "game"),
            "explorer" => ("Windows Shell", "system"),
            _ => ("", "default"),
        };

        if !known.is_empty() {
            return (known.to_string(), cat.to_string());
        }

        let hint = display_hint.trim();
        if !hint.is_empty() && !hint.starts_with('@') {
            return (hint.to_string(), cat.to_string());
        }

        let mut chars = stem.chars();
        let clean = match chars.next() {
            Some(c) => c.to_uppercase().collect::<String>() + chars.as_str(),
            None => "Application".to_string(),
        };
        (clean, cat.to_string())
    }

    unsafe fn resolve_pid(pid: u32) -> (String, String) {
        if pid == 0 {
            return ("system_sounds".to_string(), "System".to_string());
        }
        let Ok(handle) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
            return (format!("pid_{pid}"), format!("pid:{pid}"));
        };

        let mut buf = [0u16; 512];
        let mut len = buf.len() as u32;
        let res = QueryFullProcessImageNameW(
            handle,
            PROCESS_NAME_WIN32,
            PWSTR(buf.as_mut_ptr()),
            &mut len,
        );
        let _ = CloseHandle(handle);

        if res.is_ok() && len > 0 {
            let full = String::from_utf16_lossy(&buf[..len as usize]);
            let path = Path::new(&full);
            let stem = path
                .file_stem()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_else(|| format!("pid_{pid}"));
            let exe = path
                .file_name()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_else(|| format!("{stem}.exe"));
            let group_key = match stem.to_lowercase().as_str() {
                "steamwebhelper" => "steam".to_string(),
                other => other.to_string(),
            };
            return (group_key, exe);
        }
        (format!("pid_{pid}"), format!("pid:{pid}"))
    }

    unsafe fn read_endpoint_triplet(device: &IMMDevice) -> (f32, bool, f32) {
        let mut vol = 1.0f32;
        let mut muted = false;
        let mut peak = 0.0f32;

        if let Ok(ep) = device.Activate::<IAudioEndpointVolume>(CLSCTX_ALL, None) {
            vol = ep.GetMasterVolumeLevelScalar().unwrap_or(1.0);
            muted = ep.GetMute().map(|b| b.as_bool()).unwrap_or(false);
        }
        if let Ok(meter) = device.Activate::<IAudioMeterInformation>(CLSCTX_ALL, None) {
            peak = meter.GetPeakValue().unwrap_or(0.0);
        }
        (vol, muted, peak)
    }

    pub fn get_state(include_inactive: bool) -> Result<MixerState, String> {
        unsafe {
            let _com = ComScope::enter();
            let enum_ref = create_enumerator()?;

            let output_devices = collect_devices(&enum_ref, eRender, "output");
            let input_devices = collect_devices(&enum_ref, eCapture, "input");

            let out_dev = get_default_endpoint(&enum_ref, eRender)?;
            let (master_volume, master_muted, master_peak) = read_endpoint_triplet(&out_dev);

            let (mic_available, mic_volume, mic_muted, mic_peak) =
                match get_default_endpoint(&enum_ref, eCapture) {
                    Ok(mic) => {
                        let (v, m, p) = read_endpoint_triplet(&mic);
                        (true, v, m, p)
                    }
                    Err(_) => (false, 1.0, false, 0.0),
                };

            let manager: IAudioSessionManager2 = out_dev
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let enumerator = manager.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = enumerator.GetCount().map_err(|e| e.to_string())?;

            let mut map: HashMap<String, AudioApp> = HashMap::new();

            for i in 0..count {
                let Ok(ctrl) = enumerator.GetSession(i) else { continue };
                let Ok(state) = ctrl.GetState() else { continue };
                if state == AudioSessionStateExpired {
                    continue;
                }
                let is_active = state == AudioSessionStateActive;
                if !include_inactive && !is_active {
                    continue;
                }

                let Ok(ctrl2) = ctrl.cast::<IAudioSessionControl2>() else { continue };
                let Ok(svol) = ctrl.cast::<ISimpleAudioVolume>() else { continue };

                let pid = ctrl2.GetProcessId().unwrap_or(0);
                let volume = svol.GetMasterVolume().unwrap_or(1.0);
                let muted = svol.GetMute().map(|b| b.as_bool()).unwrap_or(false);
                let peak = ctrl
                    .cast::<IAudioMeterInformation>()
                    .and_then(|m| m.GetPeakValue())
                    .unwrap_or(0.0);

                let hint = ctrl.GetDisplayName().map(|p| take_pwstr(p)).unwrap_or_default();
                let (key, exe_name) = resolve_pid(pid);
                let stem = Path::new(&exe_name)
                    .file_stem()
                    .map(|s| s.to_string_lossy().into_owned())
                    .unwrap_or_else(|| key.clone());
                let (name, category) = classify_process(&stem, &hint);

                if let Some(existing) = map.get_mut(&key) {
                    if !existing.pids.contains(&pid) {
                        existing.pids.push(pid);
                    }
                    existing.session_count += 1;
                    if peak > existing.peak {
                        existing.peak = peak;
                    }
                    if is_active && !existing.active {
                        existing.active = true;
                        existing.volume = volume;
                        existing.muted = muted;
                    }
                } else {
                    map.insert(
                        key.clone(),
                        AudioApp {
                            key,
                            pids: vec![pid],
                            name,
                            exe_name,
                            category,
                            volume,
                            muted,
                            peak,
                            active: is_active,
                            session_count: 1,
                        },
                    );
                }
            }

            let mut apps: Vec<AudioApp> = map.into_values().collect();
            apps.sort_by(|a, b| {
                b.active
                    .cmp(&a.active)
                    .then_with(|| (a.key == "system_sounds").cmp(&(b.key == "system_sounds")))
                    .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            });

            Ok(MixerState {
                master_volume,
                master_muted,
                master_peak,
                mic_available,
                mic_volume,
                mic_muted,
                mic_peak,
                output_devices,
                input_devices,
                apps,
            })
        }
    }

    pub fn get_meters() -> Result<MeterSnapshot, String> {
        unsafe {
            let _com = ComScope::enter();
            let enum_ref = create_enumerator()?;

            let mut master_peak = 0.0f32;
            let mut app_peaks: HashMap<String, f32> = HashMap::new();

            if let Ok(out_dev) = get_default_endpoint(&enum_ref, eRender) {
                if let Ok(meter) = out_dev.Activate::<IAudioMeterInformation>(CLSCTX_ALL, None) {
                    master_peak = meter.GetPeakValue().unwrap_or(0.0);
                }
                if let Ok(mgr) = out_dev.Activate::<IAudioSessionManager2>(CLSCTX_ALL, None) {
                    if let Ok(sessions) = mgr.GetSessionEnumerator() {
                        let count = sessions.GetCount().unwrap_or(0);
                        for i in 0..count {
                            let Ok(ctrl) = sessions.GetSession(i) else { continue };
                            if ctrl.GetState().ok() == Some(AudioSessionStateExpired) {
                                continue;
                            }
                            let Ok(ctrl2) = ctrl.cast::<IAudioSessionControl2>() else { continue };
                            let pid = ctrl2.GetProcessId().unwrap_or(0);
                            let peak = ctrl
                                .cast::<IAudioMeterInformation>()
                                .and_then(|m| m.GetPeakValue())
                                .unwrap_or(0.0);
                            if peak > 0.0005 {
                                let (key, _) = resolve_pid(pid);
                                let slot = app_peaks.entry(key).or_insert(0.0);
                                if peak > *slot {
                                    *slot = peak;
                                }
                            }
                        }
                    }
                }
            }

            let mic_peak = get_default_endpoint(&enum_ref, eCapture)
                .ok()
                .and_then(|d| d.Activate::<IAudioMeterInformation>(CLSCTX_ALL, None).ok())
                .and_then(|m| m.GetPeakValue().ok())
                .unwrap_or(0.0);

            Ok(MeterSnapshot {
                master_peak,
                mic_peak,
                app_peaks,
            })
        }
    }

    unsafe fn update_endpoint(
        flow: EDataFlow,
        volume: Option<f32>,
        muted: Option<bool>,
    ) -> Result<(), String> {
        let _com = ComScope::enter();
        let enum_ref = create_enumerator()?;
        let dev = get_default_endpoint(&enum_ref, flow)?;
        let ep: IAudioEndpointVolume = dev
            .Activate(CLSCTX_ALL, None)
            .map_err(|e| e.to_string())?;
        if let Some(v) = volume {
            ep.SetMasterVolumeLevelScalar(v.clamp(0.0, 1.0), std::ptr::null())
                .map_err(|e| e.to_string())?;
        }
        if let Some(m) = muted {
            ep.SetMute(m, std::ptr::null())
                .map_err(|e| e.to_string())?;
        }
        Ok(())
    }

    pub fn set_master(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
        unsafe { update_endpoint(eRender, volume, muted) }
    }

    pub fn set_mic(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
        unsafe { update_endpoint(eCapture, volume, muted) }
    }

    pub fn set_app(
        target_key: &str,
        target_pids: &[u32],
        volume: Option<f32>,
        muted: Option<bool>,
    ) -> Result<(), String> {
        unsafe {
            let _com = ComScope::enter();
            let enum_ref = create_enumerator()?;
            let dev = get_default_endpoint(&enum_ref, eRender)?;
            let mgr: IAudioSessionManager2 = dev
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let sessions = mgr.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = sessions.GetCount().map_err(|e| e.to_string())?;

            for i in 0..count {
                let Ok(ctrl) = sessions.GetSession(i) else { continue };
                let Ok(ctrl2) = ctrl.cast::<IAudioSessionControl2>() else { continue };
                let pid = ctrl2.GetProcessId().unwrap_or(u32::MAX);
                if pid == u32::MAX {
                    continue;
                }
                let matched = target_pids.contains(&pid) || {
                    let (k, _) = resolve_pid(pid);
                    !target_key.is_empty() && k == target_key
                };
                if matched {
                    if let Ok(svol) = ctrl.cast::<ISimpleAudioVolume>() {
                        if let Some(v) = volume {
                            let _ = svol.SetMasterVolume(v.clamp(0.0, 1.0), std::ptr::null());
                        }
                        if let Some(m) = muted {
                            let _ = svol.SetMute(m, std::ptr::null());
                        }
                    }
                }
            }
            Ok(())
        }
    }

    pub fn set_default_device(device_id: &str) -> Result<(), String> {
        unsafe {
            let _com = ComScope::enter();
            let unk: IUnknown =
                CoCreateInstance(&CLSID_POLICY_CONFIG_CLIENT, None, CLSCTX_ALL)
                    .map_err(|e| e.to_string())?;

            let unk_raw = unk.as_raw();
            let unk_obj = unk_raw as *mut IPolicyConfigComObject;
            let qi = (*(*unk_obj).vtbl).query_interface;

            let mut policy_ptr: *mut c_void = std::ptr::null_mut();
            let mut hr = qi(unk_raw, &IID_IPOLICY_CONFIG_WIN10, &mut policy_ptr);
            if hr.is_err() || policy_ptr.is_null() {
                hr = qi(unk_raw, &IID_IPOLICY_CONFIG_VISTA, &mut policy_ptr);
            }
            if hr.is_err() || policy_ptr.is_null() {
                return Err(format!("Audio policy interface unavailable: {hr:?}"));
            }

            let policy_obj = policy_ptr as *mut IPolicyConfigComObject;
            let set_endpoint = (*(*policy_obj).vtbl).set_default_endpoint;
            let release = (*(*policy_obj).vtbl).release;

            let wide_id: Vec<u16> = device_id.encode_utf16().chain(std::iter::once(0)).collect();
            let pcw = PCWSTR(wide_id.as_ptr());

            let r1 = set_endpoint(policy_ptr, pcw, eConsole);
            let _ = set_endpoint(policy_ptr, pcw, eMultimedia);
            let _ = set_endpoint(policy_ptr, pcw, eCommunications);

            release(policy_ptr);
            r1.ok().map_err(|e| e.to_string())
        }
    }
}

#[cfg(windows)]
pub use win_audio::{
    get_meters, get_state, set_app, set_default_device, set_master, set_mic,
};

#[cfg(not(windows))]
pub fn get_state(_include_inactive: bool) -> Result<MixerState, String> {
    Err("OpenMix WASAPI backend requires Windows.".into())
}
#[cfg(not(windows))]
pub fn get_meters() -> Result<MeterSnapshot, String> {
    Ok(MeterSnapshot {
        master_peak: 0.0,
        mic_peak: 0.0,
        app_peaks: HashMap::new(),
    })
}
#[cfg(not(windows))]
pub fn set_master(_volume: Option<f32>, _muted: Option<bool>) -> Result<(), String> {
    Ok(())
}
#[cfg(not(windows))]
pub fn set_mic(_volume: Option<f32>, _muted: Option<bool>) -> Result<(), String> {
    Ok(())
}
#[cfg(not(windows))]
pub fn set_app(
    _key: &str,
    _pids: &[u32],
    _volume: Option<f32>,
    _muted: Option<bool>,
) -> Result<(), String> {
    Ok(())
}
#[cfg(not(windows))]
pub fn set_default_device(_device_id: &str) -> Result<(), String> {
    Ok(())
}
'@

# 7. src-tauri/src/mods.rs (custommodifs folder discovery, icon loader & importer)
Write-Utf8File "src-tauri/src/mods.rs" @'
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use tauri::{AppHandle, Manager};

#[derive(Serialize, Deserialize, Clone, Default)]
pub struct ModManifest {
    pub name: Option<String>,
    pub author: Option<String>,
    pub version: Option<String>,
    pub description: Option<String>,
    pub meter_style: Option<String>,
    pub background: Option<String>,
    pub variables: Option<HashMap<String, String>>,
}

#[derive(Serialize, Clone)]
pub struct LoadedMod {
    pub id: String,
    pub name: String,
    pub author: String,
    pub version: String,
    pub description: String,
    pub meter_style: String,
    pub variables: HashMap<String, String>,
    pub custom_css: String,
    pub background_data: Option<String>,
    pub icons: HashMap<String, String>,
    pub folder_path: String,
}

#[derive(Serialize, Clone)]
pub struct ModsCatalog {
    pub primary_dir: String,
    pub mods: Vec<LoadedMod>,
}

const B64_TABLE: &[u8; 64] =
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn encode_base64(input: &[u8]) -> String {
    let mut out = String::with_capacity(((input.len() + 2) / 3) * 4);
    for chunk in input.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let triple = (b0 << 16) | (b1 << 8) | b2;

        out.push(B64_TABLE[((triple >> 18) & 0x3F) as usize] as char);
        out.push(B64_TABLE[((triple >> 12) & 0x3F) as usize] as char);
        if chunk.len() > 1 {
            out.push(B64_TABLE[((triple >> 6) & 0x3F) as usize] as char);
        } else {
            out.push('=');
        }
        if chunk.len() > 2 {
            out.push(B64_TABLE[(triple & 0x3F) as usize] as char);
        } else {
            out.push('=');
        }
    }
    out
}

fn is_dir_writable(dir: &Path) -> bool {
    if fs::create_dir_all(dir).is_err() {
        return false;
    }
    let probe = dir.join(".openmix_write_probe");
    match fs::write(&probe, b"ok") {
        Ok(_) => {
            let _ = fs::remove_file(&probe);
            true
        }
        Err(_) => false,
    }
}

pub fn candidate_mods_dirs(app: &AppHandle) -> (PathBuf, Vec<PathBuf>) {
    let mut candidates: Vec<PathBuf> = Vec::new();

    if let Ok(cwd) = std::env::current_dir() {
        let cwd_mods = cwd.join("custommodifs");
        if cwd_mods.exists() {
            candidates.push(cwd_mods);
        }
        if let Some(parent) = cwd.parent() {
            let parent_mods = parent.join("custommodifs");
            if parent_mods.exists() && !candidates.contains(&parent_mods) {
                candidates.push(parent_mods);
            }
        }
    }

    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_dir) = exe.parent() {
            let exe_mods = exe_dir.join("custommodifs");
            if !candidates.contains(&exe_mods) {
                candidates.push(exe_mods);
            }
        }
    }

    if let Ok(res_dir) = app.path().resource_dir() {
        let res_mods = res_dir.join("custommodifs");
        if res_mods.exists() && !candidates.contains(&res_mods) {
            candidates.push(res_mods);
        }
    }

    if let Ok(cfg_dir) = app.path().app_config_dir() {
        let user_mods = cfg_dir.join("custommodifs");
        if !candidates.contains(&user_mods) {
            candidates.push(user_mods);
        }
    }

    let mut writable_primary: Option<PathBuf> = None;
    for dir in &candidates {
        if is_dir_writable(dir) {
            writable_primary = Some(dir.clone());
            break;
        }
    }

    let primary = writable_primary.unwrap_or_else(|| {
        candidates
            .first()
            .cloned()
            .unwrap_or_else(|| PathBuf::from("custommodifs"))
    });

    for dir in &candidates {
        if dir != &primary && dir.exists() {
            let _ = copy_dir_non_destructive(dir, &primary);
        }
    }

    (primary, candidates)
}

fn copy_dir_non_destructive(src: &Path, dst: &Path) -> Result<(), String> {
    fs::create_dir_all(dst).map_err(|e| e.to_string())?;
    let entries = fs::read_dir(src).map_err(|e| e.to_string())?;
    for entry in entries.flatten() {
        let path = entry.path();
        let target = dst.join(entry.file_name());
        if path.is_dir() {
            copy_dir_non_destructive(&path, &target)?;
        } else if !target.exists() {
            let _ = fs::copy(&path, &target);
        }
    }
    Ok(())
}

fn copy_dir_overwrite(src: &Path, dst: &Path) -> Result<(), String> {
    fs::create_dir_all(dst).map_err(|e| e.to_string())?;
    let entries = fs::read_dir(src).map_err(|e| e.to_string())?;
    for entry in entries.flatten() {
        let path = entry.path();
        let name = entry.file_name();
        if name.to_string_lossy().starts_with(".git") {
            continue;
        }
        let target = dst.join(name);
        if path.is_dir() {
            copy_dir_overwrite(&path, &target)?;
        } else {
            if let Ok(meta) = path.metadata() {
                if meta.len() > 15 * 1024 * 1024 {
                    continue;
                }
            }
            fs::copy(&path, &target).map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

fn mime_for_ext(ext: &str) -> Option<&'static str> {
    match ext {
        "svg" => Some("image/svg+xml"),
        "png" => Some("image/png"),
        "jpg" | "jpeg" => Some("image/jpeg"),
        "webp" => Some("image/webp"),
        "gif" => Some("image/gif"),
        _ => None,
    }
}

fn file_to_data_uri(path: &Path) -> Option<String> {
    let ext = path.extension()?.to_string_lossy().to_lowercase();
    let mime = mime_for_ext(&ext)?;
    let bytes = fs::read(path).ok()?;
    if bytes.len() > 12 * 1024 * 1024 {
        return None;
    }
    Some(format!("data:{mime};base64,{}", encode_base64(&bytes)))
}

fn read_icon_asset(path: &Path) -> Option<String> {
    let ext = path.extension()?.to_string_lossy().to_lowercase();
    if ext == "svg" {
        let raw = fs::read_to_string(path).ok()?;
        let lower = raw.to_lowercase();
        if lower.contains("<svg")
            && !lower.contains("<script")
            && !lower.contains("onload=")
            && !lower.contains("onerror=")
        {
            if let Some(start) = lower.find("<svg") {
                return Some(raw[start..].trim().to_string());
            }
        }
    }
    file_to_data_uri(path)
}

pub fn sanitize_mod_id(raw: &str) -> String {
    let cleaned: String = raw
        .trim()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c.to_ascii_lowercase()
            } else if c.is_whitespace() {
                '-'
            } else {
                '_'
            }
        })
        .collect();
    cleaned.trim_matches(|c| c == '-' || c == '_').to_string()
}

pub fn load_single_mod(dir: &Path) -> Option<LoadedMod> {
    if !dir.is_dir() {
        return None;
    }
    let id = dir.file_name()?.to_string_lossy().to_string();
    if id.starts_with('.') {
        return None;
    }

    let manifest_path = dir.join("mod.json");
    let manifest: ModManifest = if manifest_path.is_file() {
        fs::read_to_string(&manifest_path)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default()
    } else {
        ModManifest::default()
    };

    let css_path = dir.join("theme.css");
    let custom_css = if css_path.is_file() {
        fs::read_to_string(&css_path).unwrap_or_default()
    } else {
        String::new()
    };

    let mut background_data: Option<String> = None;
    if let Some(bg_rel) = &manifest.background {
        let clean_rel = bg_rel.trim_start_matches(['/', '\\']);
        if !clean_rel.contains("..") {
            let bg_path = dir.join(clean_rel);
            if bg_path.is_file() {
                background_data = file_to_data_uri(&bg_path);
            }
        }
    }
    if background_data.is_none() {
        for candidate in [
            "background.svg",
            "background.png",
            "background.webp",
            "background.jpg",
            "background.jpeg",
            "background.gif",
        ] {
            let p = dir.join(candidate);
            if p.is_file() {
                background_data = file_to_data_uri(&p);
                if background_data.is_some() {
                    break;
                }
            }
        }
    }

    let mut icons: HashMap<String, String> = HashMap::new();
    let icons_dir = dir.join("icons");
    if icons_dir.is_dir() {
        if let Ok(entries) = fs::read_dir(&icons_dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if !p.is_file() {
                    continue;
                }
                if let Some(stem) = p.file_stem() {
                    let slot = stem.to_string_lossy().to_lowercase();
                    if let Some(asset) = read_icon_asset(&p) {
                        icons.insert(slot, asset);
                    }
                }
            }
        }
    }

    if !manifest_path.is_file()
        && custom_css.is_empty()
        && icons.is_empty()
        && background_data.is_none()
    {
        return None;
    }

    let name = manifest.name.unwrap_or_else(|| id.replace('-', " "));
    let author = manifest.author.unwrap_or_else(|| "Local Mod".to_string());
    let version = manifest.version.unwrap_or_else(|| "1.0.0".to_string());
    let description = manifest
        .description
        .unwrap_or_else(|| format!("Custom mod loaded from custommodifs/{id}"));
    let meter_style = manifest
        .meter_style
        .unwrap_or_else(|| "continuous".to_string());
    let variables = manifest.variables.unwrap_or_default();

    Some(LoadedMod {
        id,
        name,
        author,
        version,
        description,
        meter_style,
        variables,
        custom_css,
        background_data,
        icons,
        folder_path: dir.to_string_lossy().into_owned(),
    })
}

pub fn scan_catalog(app: &AppHandle) -> Result<ModsCatalog, String> {
    let (primary, all_dirs) = candidate_mods_dirs(app);
    let mut by_id: HashMap<String, LoadedMod> = HashMap::new();

    for dir in all_dirs.iter().rev() {
        if !dir.is_dir() {
            continue;
        }
        if let Ok(entries) = fs::read_dir(dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if let Some(loaded) = load_single_mod(&p) {
                    by_id.insert(loaded.id.clone(), loaded);
                }
            }
        }
    }

    let mut mods: Vec<LoadedMod> = by_id.into_values().collect();
    mods.sort_by(|a, b| {
        (a.id != "studio-carbon")
            .cmp(&(b.id != "studio-carbon"))
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });

    Ok(ModsCatalog {
        primary_dir: primary.to_string_lossy().into_owned(),
        mods,
    })
}

pub fn import_mod(app: &AppHandle, source: &str) -> Result<LoadedMod, String> {
    let trimmed = source.trim().trim_matches('"');
    if trimmed.is_empty() {
        return Err("Enter a mod folder name inside custommodifs or a folder path.".into());
    }

    let (primary, all_dirs) = candidate_mods_dirs(app);

    if !trimmed.contains('\\') && !trimmed.contains('/') && !trimmed.contains(':') {
        let clean_id = sanitize_mod_id(trimmed);
        for base in &all_dirs {
            let candidate = base.join(&clean_id);
            if let Some(loaded) = load_single_mod(&candidate) {
                return Ok(loaded);
            }
            let exact = base.join(trimmed);
            if let Some(loaded) = load_single_mod(&exact) {
                return Ok(loaded);
            }
        }
        return Err(format!(
            "Folder '{}' was not found inside {}",
            trimmed,
            primary.display()
        ));
    }

    let src_path = PathBuf::from(trimmed);
    if !src_path.is_dir() {
        return Err(format!("Directory does not exist: {}", src_path.display()));
    }
    let raw_name = src_path
        .file_name()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_else(|| "imported-mod".to_string());
    let mod_id = sanitize_mod_id(&raw_name);
    if mod_id.is_empty() {
        return Err("Invalid mod folder name.".into());
    }

    let dest = primary.join(&mod_id);
    if src_path != dest {
        copy_dir_overwrite(&src_path, &dest)?;
    }

    load_single_mod(&dest)
        .ok_or_else(|| "Folder copied, but it contains no mod.json, theme.css, or icons/.".into())
}

pub fn save_new_mod(
    app: &AppHandle,
    folder_name: &str,
    display_name: &str,
    meter_style: &str,
    variables: HashMap<String, String>,
) -> Result<LoadedMod, String> {
    let (primary, _) = candidate_mods_dirs(app);
    let mod_id = sanitize_mod_id(if folder_name.trim().is_empty() {
        display_name
    } else {
        folder_name
    });
    if mod_id.is_empty() {
        return Err("Enter a valid folder name (letters, numbers, hyphens).".into());
    }

    let mod_dir = primary.join(&mod_id);
    let icons_dir = mod_dir.join("icons");
    fs::create_dir_all(&icons_dir).map_err(|e| e.to_string())?;

    let manifest = ModManifest {
        name: Some(if display_name.trim().is_empty() {
            mod_id.clone()
        } else {
            display_name.trim().to_string()
        }),
        author: Some("User".to_string()),
        version: Some("1.0.0".to_string()),
        description: Some("Saved from OpenMix Mod Studio".to_string()),
        meter_style: Some(meter_style.to_string()),
        background: None,
        variables: Some(variables),
    };

    let json = serde_json::to_string_pretty(&manifest).map_err(|e| e.to_string())?;
    fs::write(mod_dir.join("mod.json"), json).map_err(|e| e.to_string())?;

    let css_file = mod_dir.join("theme.css");
    if !css_file.exists() {
        let starter_css = "/* Optional custom CSS rules for this mod.\n   Drop custom SVG or PNG icons into ./icons/ (see ../README.md). */\n";
        let _ = fs::write(&css_file, starter_css);
    }

    load_single_mod(&mod_dir).ok_or_else(|| "Failed to load newly created mod.".into())
}

pub fn open_primary_mods_dir(app: &AppHandle) -> Result<String, String> {
    let (primary, _) = candidate_mods_dirs(app);
    let _ = fs::create_dir_all(&primary);
    #[cfg(windows)]
    {
        std::process::Command::new("explorer.exe")
            .arg(&primary)
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    Ok(primary.to_string_lossy().into_owned())
}
'@

# 8. src-tauri/src/lib.rs (Taskbar-persistent close behavior + Managed TrayIcon)
Write-Utf8File "src-tauri/src/lib.rs" @'
mod audio;
mod mods;

use std::collections::HashMap;
use std::sync::atomic::{AtomicU8, Ordering};
use tauri::{
    menu::{Menu, MenuItem, PredefinedMenuItem},
    tray::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Manager, WindowEvent,
};
use tauri_plugin_autostart::ManagerExt as AutostartExt;
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};

// 0 = Minimize to Taskbar (Default: keeps OpenMix visible in Windows Taskbar)
// 1 = Hide to System Tray only
// 2 = Exit application
static CLOSE_MODE: AtomicU8 = AtomicU8::new(0);

struct ManagedTray(#[allow(dead_code)] TrayIcon);

fn restore_main_window(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.set_skip_taskbar(false);
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}

fn perform_close_behavior(app: &AppHandle) {
    match CLOSE_MODE.load(Ordering::Relaxed) {
        0 => {
            if let Some(window) = app.get_webview_window("main") {
                let _ = window.set_skip_taskbar(false);
                let _ = window.show();
                let _ = window.minimize();
            }
        }
        1 => {
            if let Some(window) = app.get_webview_window("main") {
                let _ = window.hide();
            }
        }
        _ => {
            app.exit(0);
        }
    }
}

fn toggle_main_window(app: &AppHandle) {
    let Some(window) = app.get_webview_window("main") else {
        return;
    };
    let visible = window.is_visible().unwrap_or(false);
    let minimized = window.is_minimized().unwrap_or(false);
    let focused = window.is_focused().unwrap_or(false);

    if !visible || minimized || !focused {
        restore_main_window(app);
    } else if CLOSE_MODE.load(Ordering::Relaxed) == 1 {
        let _ = window.hide();
    } else {
        let _ = window.set_skip_taskbar(false);
        let _ = window.minimize();
    }
}

#[tauri::command]
async fn get_mixer_state(include_inactive: bool) -> Result<audio::MixerState, String> {
    audio::get_state(include_inactive)
}

#[tauri::command]
async fn get_audio_meters() -> Result<audio::MeterSnapshot, String> {
    audio::get_meters()
}

#[tauri::command]
async fn set_master_audio(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
    audio::set_master(volume, muted)
}

#[tauri::command]
async fn set_mic_audio(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
    audio::set_mic(volume, muted)
}

#[tauri::command]
async fn set_app_audio(
    key: String,
    pids: Vec<u32>,
    volume: Option<f32>,
    muted: Option<bool>,
) -> Result<(), String> {
    audio::set_app(&key, &pids, volume, muted)
}

#[tauri::command]
async fn set_default_audio_device(device_id: String) -> Result<(), String> {
    audio::set_default_device(&device_id)
}

#[tauri::command]
fn set_window_preferences(
    app: AppHandle,
    always_on_top: bool,
    close_mode: String,
) -> Result<(), String> {
    let code = match close_mode.as_str() {
        "tray" => 1,
        "quit" => 2,
        _ => 0,
    };
    CLOSE_MODE.store(code, Ordering::Relaxed);

    if let Some(window) = app.get_webview_window("main") {
        let _ = window.set_always_on_top(always_on_top);
        if code == 0 {
            let _ = window.set_skip_taskbar(false);
        }
    }
    Ok(())
}

#[tauri::command]
fn window_minimize(app: AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.set_skip_taskbar(false);
        let _ = window.minimize();
    }
}

#[tauri::command]
fn window_close_action(app: AppHandle) {
    perform_close_behavior(&app);
}

#[tauri::command]
fn get_autostart_enabled(app: AppHandle) -> Result<bool, String> {
    app.autolaunch().is_enabled().map_err(|e| e.to_string())
}

#[tauri::command]
fn set_autostart_enabled(app: AppHandle, enabled: bool) -> Result<bool, String> {
    let manager = app.autolaunch();
    if enabled {
        manager.enable().map_err(|e| e.to_string())?;
    } else {
        let _ = manager.disable();
    }
    manager.is_enabled().map_err(|e| e.to_string())
}

#[tauri::command]
fn set_global_hotkey(app: AppHandle, shortcut: String) -> Result<String, String> {
    let gs = app.global_shortcut();
    let _ = gs.unregister_all();
    let clean = shortcut.trim();
    if clean.is_empty() || clean.eq_ignore_ascii_case("none") {
        return Ok("Disabled".into());
    }
    gs.register(clean).map_err(|e| e.to_string())?;
    Ok(clean.to_string())
}

#[tauri::command]
fn open_github_repo() -> Result<(), String> {
    #[cfg(windows)]
    {
        std::process::Command::new("explorer.exe")
            .arg("https://github.com/liljohnnydev/openmix")
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[tauri::command]
fn get_mods_catalog(app: AppHandle) -> Result<mods::ModsCatalog, String> {
    mods::scan_catalog(&app)
}

#[tauri::command]
fn import_mod_folder(app: AppHandle, source: String) -> Result<mods::LoadedMod, String> {
    mods::import_mod(&app, &source)
}

#[tauri::command]
fn save_custom_mod(
    app: AppHandle,
    folder_name: String,
    display_name: String,
    meter_style: String,
    variables: HashMap<String, String>,
) -> Result<mods::LoadedMod, String> {
    mods::save_new_mod(&app, &folder_name, &display_name, &meter_style, variables)
}

#[tauri::command]
fn open_mods_folder(app: AppHandle) -> Result<String, String> {
    mods::open_primary_mods_dir(&app)
}

#[tauri::command]
fn quit_application(app: AppHandle) {
    app.exit(0);
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_positioner::init())
        .plugin(tauri_plugin_autostart::init(
            tauri_plugin_autostart::MacosLauncher::LaunchAgent,
            Some(vec!["--minimized"]),
        ))
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_handler(|app, _shortcut, event| {
                    if event.state == ShortcutState::Pressed {
                        toggle_main_window(app);
                    }
                })
                .build(),
        )
        .setup(|app| {
            #[cfg(desktop)]
            let _ = app
                .handle()
                .plugin(tauri_plugin_updater::Builder::new().build());

            let _ = app.global_shortcut().register("Alt+Shift+M");
            let _ = mods::candidate_mods_dirs(app.handle());

            let show_item =
                MenuItem::with_id(app, "show", "Open OpenMix", true, None::<&str>)?;
            let sep1 = PredefinedMenuItem::separator(app)?;
            let mute_master =
                MenuItem::with_id(app, "mute_master", "Toggle Master Mute", true, None::<&str>)?;
            let mute_mic =
                MenuItem::with_id(app, "mute_mic", "Toggle Microphone Mute", true, None::<&str>)?;
            let sep2 = PredefinedMenuItem::separator(app)?;
            let quit_item =
                MenuItem::with_id(app, "quit", "Quit OpenMix", true, None::<&str>)?;

            let tray_menu = Menu::with_items(
                app,
                &[
                    &show_item,
                    &sep1,
                    &mute_master,
                    &mute_mic,
                    &sep2,
                    &quit_item,
                ],
            )?;

            let mut tray_builder = TrayIconBuilder::with_id("openmix_tray")
                .tooltip("OpenMix 1.0.2")
                .menu(&tray_menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "show" => restore_main_window(app),
                    "mute_master" => {
                        if let Ok(st) = audio::get_state(false) {
                            let _ = audio::set_master(None, Some(!st.master_muted));
                            let _ = app.emit("external-audio-updated", ());
                        }
                    }
                    "mute_mic" => {
                        if let Ok(st) = audio::get_state(false) {
                            let _ = audio::set_mic(None, Some(!st.mic_muted));
                            let _ = app.emit("external-audio-updated", ());
                        }
                    }
                    "quit" => app.exit(0),
                    _ => {}
                })
                .on_tray_icon_event(|tray, event| {
                    tauri_plugin_positioner::on_tray_event(tray.app_handle(), &event);
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = event
                    {
                        toggle_main_window(tray.app_handle());
                    }
                });

            if let Some(icon) = app.default_window_icon().cloned() {
                tray_builder = tray_builder.icon(icon);
            }

            let tray = tray_builder.build(app)?;
            app.manage(ManagedTray(tray));

            if let Some(w) = app.get_webview_window("main") {
                let _ = w.set_skip_taskbar(false);
                if std::env::args().any(|a| a == "--minimized") {
                    let _ = w.minimize();
                }
            }

            Ok(())
        })
        .on_window_event(|window, event| {
            if let WindowEvent::CloseRequested { api, .. } = event {
                let mode = CLOSE_MODE.load(Ordering::Relaxed);
                if mode == 0 {
                    api.prevent_close();
                    let _ = window.set_skip_taskbar(false);
                    let _ = window.minimize();
                } else if mode == 1 {
                    api.prevent_close();
                    let _ = window.hide();
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_mixer_state,
            get_audio_meters,
            set_master_audio,
            set_mic_audio,
            set_app_audio,
            set_default_audio_device,
            set_window_preferences,
            window_minimize,
            window_close_action,
            get_autostart_enabled,
            set_autostart_enabled,
            set_global_hotkey,
            open_github_repo,
            get_mods_catalog,
            import_mod_folder,
            save_custom_mod,
            open_mods_folder,
            quit_application
        ])
        .run(tauri::generate_context!())
        .expect("error while running OpenMix");
}
'@

# 9. Generate custommodifs/README.md + 4 built-in custom mod packs with custom icons
Write-Utf8File "custommodifs/README.md" @'
# OpenMix custommodifs Modding Manual

OpenMix loads visual mods, custom SVG/PNG button icons, panel textures, and CSS stylesheets directly from subfolders inside `custommodifs/`.

Each subfolder inside `custommodifs/` represents one self-contained mod pack.

---

## 1. Directory Layout

    custommodifs/
      README.md
      my-custom-mod/
        mod.json          # Palette variables, geometry tokens, and metadata
        theme.css         # Optional raw CSS rules applied on top of OpenMix
        background.png    # Optional background (.svg, .png, .jpg, .webp, .gif)
        icons/            # Optional custom button and category icons (.svg or .png)
          speaker.svg
          speaker-muted.svg
          mic.svg
          mic-muted.svg
          pin.svg
          mods.svg
          settings.svg
          refresh.svg
          github.svg
          folder.svg
          minimize.svg
          close.svg
          app-default.svg
          app-browser.svg
          app-music.svg
          app-comms.svg
          app-game.svg
          app-system.svg

---

## 2. How to Install or Import a Mod

1. Open OpenMix and click the **Mods** icon in the top titlebar.
2. Click **Folder** to launch `custommodifs/` in Windows Explorer, drop your mod folder (for example `my-custom-mod`) inside `custommodifs/`, and click **Rescan**.
3. Alternatively, paste any external folder path (for example `C:\Users\You\Desktop\my-custom-mod`) or folder name into the **Import Mod Folder** box inside the Mods drawer and click **Import**. OpenMix copies external folders into `custommodifs/` and activates them immediately.

---

## 3. mod.json Reference

Create `mod.json` inside your mod folder:

    {
      "name": "My Studio Mod",
      "author": "YourName",
      "version": "1.0.0",
      "description": "Custom dark console with custom icons and fader geometry.",
      "meter_style": "segmented",
      "background": "background.svg",
      "variables": {
        "bg": "#0e1013",
        "surface": "#15191f",
        "surface_alt": "#1c2129",
        "border": "#272e38",
        "text": "#eef1f5",
        "muted": "#828c99",
        "accent": "#38c172",
        "danger": "#e05252",
        "meter_low": "#38c172",
        "meter_high": "#e05252",
        "radius": "6px",
        "card_opacity": "0.94",
        "fader_height": "6px",
        "cap_width": "10px",
        "cap_height": "18px"
      }
    }

### Supported meter_style Values
- `"continuous"` - Smooth analog-style peak bar inside every fader track.
- `"segmented"` - 20-cell precision studio LED bar inside every fader track.
- `"line"` - Razor-thin bottom peak underline.

---

## 4. Custom Button & Channel Icons (icons/ Folder)

Place `.svg` or `.png` files inside `custommodifs/<your-mod>/icons/` using any of the slot names below. You only need to include the specific icons you want to replace; omitted icons automatically fall back to OpenMix's built-in geometric vector icons.

### Guidelines for .svg Icons
- Use `viewBox="0 0 16 16"` (or `0 0 24 24`).
- Use `stroke="currentColor"` or `fill="currentColor"` so your icon automatically adapts to hover highlights, active pin states, and red muted states.
- Do not embed `<script>` tags inside SVGs.

### Complete Icon Slot Table

| Filename (`icons/<slot>.svg` or `.png`) | UI Element Replaced |
| :--- | :--- |
| `speaker` | Unmuted audio toggle button (Master & App rows) |
| `speaker-muted` | Muted audio toggle button (Master & App rows) |
| `mic` | Active microphone toggle button |
| `mic-muted` | Muted microphone toggle button |
| `pin` | Titlebar Always-on-Top pin button |
| `mods` | Titlebar Mods Studio button |
| `settings` | Titlebar Preferences button |
| `github` | Titlebar GitHub Repository button |
| `minimize` | Titlebar Minimize button |
| `close` | Titlebar Close button |
| `refresh` | Rescan WASAPI audio sessions button |
| `folder` | Open `custommodifs` directory button |
| `app-default` | Generic desktop application channel icon |
| `app-browser` | Web browser channel icon (Chrome, Edge, Firefox, etc.) |
| `app-music` | Music & media player icon (Spotify, VLC, Apple Music, DAWs) |
| `app-comms` | Voice chat & stream icon (Discord, Teams, Zoom, OBS) |
| `app-game` | Game & launcher icon (Steam, CS2, VALORANT, Minecraft) |
| `app-system` | Windows System Sounds channel icon |

---

## 5. Advanced theme.css Selectors

If you add a `theme.css` file to your mod folder, OpenMix injects it dynamically when the mod is active. Useful selectors:

- `.app-frame` - Root application chassis
- `.titlebar` - Draggable top header bar
- `.panel` - Hardware routing, Master/Mic, and Application channel cards
- `.om-fader` / `.om-fader-rail` / `.om-fader-fill` / `.om-fader-cap` - Custom vector fader parts
- `.om-fader-meter` - Real-time 30 FPS WASAPI peak bar
- `.mute-btn` / `.mute-btn.is-muted` - Channel mute buttons
- `.om-dropdown-trigger` / `.om-dropdown-menu` - Custom audio device selector menus
'@

# Mod 1: studio-carbon
Write-Utf8File "custommodifs/studio-carbon/mod.json" @'
{
  "name": "Studio Carbon",
  "author": "OpenMix",
  "version": "1.0.2",
  "description": "Precision matte carbon mixer with crisp hairline borders and emerald signal meters.",
  "meter_style": "continuous",
  "variables": {
    "bg": "#0e1013",
    "surface": "#15181d",
    "surface_alt": "#1b2027",
    "border": "#262c35",
    "text": "#eceff4",
    "muted": "#7f8896",
    "accent": "#38c172",
    "danger": "#e05252",
    "meter_low": "#38c172",
    "meter_high": "#e05252",
    "radius": "6px",
    "card_opacity": "0.96",
    "fader_height": "6px",
    "cap_width": "10px",
    "cap_height": "18px"
  }
}
'@

# Mod 2: amber-rack
Write-Utf8File "custommodifs/amber-rack/mod.json" @'
{
  "name": "Amber Rack 19",
  "author": "OpenMix",
  "version": "1.0.2",
  "description": "Warm analog broadcast console with 20-segment phosphor meters and custom squared hardware icons.",
  "meter_style": "segmented",
  "background": "background.svg",
  "variables": {
    "bg": "#12100d",
    "surface": "#1b1713",
    "surface_alt": "#241f19",
    "border": "#362e24",
    "text": "#f3ede2",
    "muted": "#9c8f7d",
    "accent": "#e59a2e",
    "danger": "#d94e45",
    "meter_low": "#e59a2e",
    "meter_high": "#ff5733",
    "radius": "3px",
    "card_opacity": "0.93",
    "fader_height": "8px",
    "cap_width": "12px",
    "cap_height": "20px"
  }
}
'@

Write-Utf8File "custommodifs/amber-rack/background.svg" @'
<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32">
  <rect width="32" height="32" fill="#12100d"/>
  <path d="M0 16h32M16 0v32" stroke="#221c15" stroke-width="0.75"/>
  <circle cx="16" cy="16" r="1" fill="#2c241b"/>
</svg>
'@

Write-Utf8File "custommodifs/amber-rack/theme.css" @'
.om-fader-cap {
  background: linear-gradient(180deg, #f3ede2 0%, #bfb39f 100%);
  border: 1px solid #12100d;
}
'@

Write-Utf8File "custommodifs/amber-rack/icons/speaker.svg" @'
<svg viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="2" y="5.5" width="3" height="5" stroke="currentColor" stroke-width="1.4"/>
  <path d="M5 5.5L9 2.5V13.5L5 10.5V5.5Z" stroke="currentColor" stroke-width="1.4"/>
  <path d="M11.5 5V11M13.8 3.5V12.5" stroke="currentColor" stroke-width="1.4"/>
</svg>
'@

Write-Utf8File "custommodifs/amber-rack/icons/speaker-muted.svg" @'
<svg viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="2" y="5.5" width="3" height="5" stroke="currentColor" stroke-width="1.4"/>
  <path d="M5 5.5L9 2.5V13.5L5 10.5V5.5Z" stroke="currentColor" stroke-width="1.4"/>
  <path d="M11 6L14.5 10M14.5 6L11 10" stroke="currentColor" stroke-width="1.5"/>
</svg>
'@

Write-Utf8File "custommodifs/amber-rack/icons/mods.svg" @'
<svg viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="2" y="2" width="5" height="5" stroke="currentColor" stroke-width="1.4"/>
  <rect x="9" y="2" width="5" height="5" stroke="currentColor" stroke-width="1.4"/>
  <rect x="2" y="9" width="5" height="5" stroke="currentColor" stroke-width="1.4"/>
  <rect x="9" y="9" width="5" height="5" fill="currentColor"/>
</svg>
'@

# Mod 3: arctic-slate
Write-Utf8File "custommodifs/arctic-slate/mod.json" @'
{
  "name": "Arctic Slate",
  "author": "OpenMix",
  "version": "1.0.2",
  "description": "Cool slate engineering surface with ice-blue signal meters and crisp thin faders.",
  "meter_style": "line",
  "variables": {
    "bg": "#0b1016",
    "surface": "#111822",
    "surface_alt": "#17212e",
    "border": "#233042",
    "text": "#e7eff8",
    "muted": "#7a8da3",
    "accent": "#38bdf8",
    "danger": "#f43f5e",
    "meter_low": "#38bdf8",
    "meter_high": "#f43f5e",
    "radius": "7px",
    "card_opacity": "0.95",
    "fader_height": "5px",
    "cap_width": "9px",
    "cap_height": "17px"
  }
}
'@

# Mod 4: mono-terminal
Write-Utf8File "custommodifs/mono-terminal/mod.json" @'
{
  "name": "Mono Technical",
  "author": "OpenMix",
  "version": "1.0.2",
  "description": "Pure high-contrast monochrome hardware specification with sharp 2px corners.",
  "meter_style": "segmented",
  "variables": {
    "bg": "#090909",
    "surface": "#111111",
    "surface_alt": "#191919",
    "border": "#2d2d2d",
    "text": "#fafafa",
    "muted": "#888888",
    "accent": "#ffffff",
    "danger": "#ff4444",
    "meter_low": "#d4d4d4",
    "meter_high": "#ffffff",
    "radius": "2px",
    "card_opacity": "1",
    "fader_height": "6px",
    "cap_width": "8px",
    "cap_height": "18px"
  }
}
'@

Write-Utf8File "custommodifs/mono-terminal/icons/pin.svg" @'
<svg viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="4.5" y="2.5" width="7" height="6" stroke="currentColor" stroke-width="1.4"/>
  <path d="M8 8.5V14M3 8.5H13" stroke="currentColor" stroke-width="1.4"/>
</svg>
'@

# 10. Clean, Zero-Emoji, Industrial HTML Shell (index.html)
Write-Utf8File "index.html" @'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>OpenMix</title>
    <link rel="stylesheet" href="/src/styles.css" />
  </head>
  <body data-meter="continuous">
    <div id="app-frame" class="app-frame">
      <div id="bg-layer" class="bg-layer"></div>

      <header class="titlebar" data-tauri-drag-region>
        <div class="brand" data-tauri-drag-region>
          <div class="brand-mark" aria-hidden="true">
            <span id="orb-b1"></span>
            <span id="orb-b2"></span>
            <span id="orb-b3"></span>
          </div>
          <span class="brand-title" data-tauri-drag-region>OpenMix</span>
          <span class="brand-ver">1.0.2</span>
        </div>

        <div class="titlebar-tools">
          <button id="btn-pin" class="tool-btn" title="Always on Top" data-icon-slot="pin"></button>
          <button id="btn-mods" class="tool-btn" title="Mods and Customizations (custommodifs)" data-icon-slot="mods"></button>
          <button id="btn-settings" class="tool-btn" title="Preferences" data-icon-slot="settings"></button>
          <button id="btn-github" class="tool-btn" title="GitHub Repository" data-icon-slot="github"></button>
          <span class="titlebar-sep"></span>
          <button id="btn-min" class="tool-btn" title="Minimize to Taskbar" data-icon-slot="minimize"></button>
          <button id="btn-close" class="tool-btn tool-close" title="Close" data-icon-slot="close"></button>
        </div>
      </header>

      <div id="update-strip" class="update-strip hidden">
        <span id="update-msg">Update available</span>
        <button id="btn-install-update" class="action-btn">Install</button>
      </div>

      <main class="mixer-body">
        <section class="panel routing-panel">
          <div class="routing-grid">
            <div class="route-cell">
              <span class="field-label">OUTPUT</span>
              <div id="dd-output"></div>
            </div>
            <div class="route-cell">
              <span class="field-label">INPUT</span>
              <div id="dd-input"></div>
            </div>
          </div>
        </section>

        <section class="panel master-panel">
          <div id="master-row" class="channel-row">
            <div class="channel-meta">
              <div class="channel-name-group">
                <span class="channel-title">Master Output</span>
                <span id="master-sub" class="channel-sub">Default Output</span>
              </div>
              <span id="master-val" class="mono-val">100%</span>
            </div>
            <div class="channel-controls">
              <button id="master-mute" class="mute-btn" title="Toggle Master Mute"></button>
              <div id="master-fader-mount" class="fader-mount"></div>
            </div>
          </div>

          <div class="row-divider"></div>

          <div id="mic-row" class="channel-row">
            <div class="channel-meta">
              <div class="channel-name-group">
                <span class="channel-title">Microphone</span>
                <span id="mic-sub" class="channel-sub">Default Input</span>
              </div>
              <span id="mic-val" class="mono-val">100%</span>
            </div>
            <div class="channel-controls">
              <button id="mic-mute" class="mute-btn" title="Toggle Microphone Mute"></button>
              <div id="mic-fader-mount" class="fader-mount"></div>
            </div>
          </div>
        </section>

        <div class="apps-toolbar">
          <div class="apps-heading">
            <span class="section-tag">APPLICATIONS</span>
            <span id="apps-count" class="count-tag">0</span>
          </div>
          <div class="apps-actions">
            <input id="search-input" class="search-field" type="text" placeholder="Filter..." spellcheck="false" />
            <div id="seg-session-filter"></div>
            <button id="btn-refresh" class="tool-btn small-tool" title="Rescan Audio Sessions" data-icon-slot="refresh"></button>
          </div>
        </div>

        <section id="apps-container" class="apps-container"></section>
      </main>

      <aside id="drawer-mods" class="drawer hidden">
        <div class="drawer-head">
          <div>
            <div class="drawer-title">Mods &amp; Customizations</div>
            <div id="mods-dir-label" class="drawer-sub">custommodifs/</div>
          </div>
          <div class="drawer-head-btns">
            <button id="btn-open-mods-dir" class="ghost-btn" title="Open custommodifs in Explorer">
              <span data-icon-slot="folder"></span>
              <span>Folder</span>
            </button>
            <button id="btn-rescan-mods" class="ghost-btn">Rescan</button>
            <button class="tool-btn" data-close-drawer="drawer-mods" data-icon-slot="close"></button>
          </div>
        </div>

        <div class="drawer-content">
          <div class="block-label">INSTALLED MOD PACKS (custommodifs)</div>
          <div id="mods-list" class="mods-list"></div>

          <div class="block-label">IMPORT MOD FOLDER</div>
          <div class="inline-form">
            <input id="inp-import-mod" class="text-field" type="text" placeholder="Mod folder name or full path..." spellcheck="false" />
            <button id="btn-import-mod" class="action-btn">Import</button>
          </div>
          <div id="mod-import-status" class="status-note hidden"></div>

          <div class="block-label">LIVE TUNING &amp; CUSTOM PICKERS</div>
          <div class="tuner-card">
            <div class="tuner-row">
              <span class="tuner-label">Accent Color</span>
              <div id="custom-color-mount"></div>
            </div>

            <div class="tuner-row">
              <span class="tuner-label">Meter Mode</span>
              <div id="seg-meter-style"></div>
            </div>

            <div class="tuner-row">
              <div class="tuner-split">
                <span class="tuner-label">Surface Opacity</span>
                <span id="val-opacity" class="mono-val">96%</span>
              </div>
              <div id="scrub-opacity"></div>
            </div>

            <div class="tuner-row">
              <div class="tuner-split">
                <span class="tuner-label">Corner Radius</span>
                <span id="val-radius" class="mono-val">6px</span>
              </div>
              <div id="scrub-radius"></div>
            </div>

            <div class="save-mod-bar">
              <input id="inp-save-mod-name" class="text-field" type="text" placeholder="Save tweaks as new mod folder..." spellcheck="false" />
              <button id="btn-save-mod" class="ghost-btn">Save Mod</button>
            </div>
          </div>
        </div>
      </aside>

      <aside id="drawer-settings" class="drawer hidden">
        <div class="drawer-head">
          <div>
            <div class="drawer-title">Preferences</div>
            <div class="drawer-sub">Taskbar lifecycle, startup, and global shortcut</div>
          </div>
          <button class="tool-btn" data-close-drawer="drawer-settings" data-icon-slot="close"></button>
        </div>

        <div class="drawer-content">
          <div class="pref-card">
            <div class="pref-block">
              <div class="pref-title">Close Button Behavior</div>
              <div class="pref-desc">Keep in Taskbar minimizes OpenMix so it always remains accessible on your Windows Taskbar.</div>
              <div id="seg-close-mode" class="mt-8"></div>
            </div>

            <div class="row-divider"></div>

            <div class="pref-line">
              <div>
                <div class="pref-title">Launch at Windows Startup</div>
                <div class="pref-desc">Starts OpenMix minimized in your taskbar on login</div>
              </div>
              <div id="tog-autostart"></div>
            </div>

            <div class="row-divider"></div>

            <div class="pref-line">
              <div>
                <div class="pref-title">Always on Top</div>
                <div class="pref-desc">Keep mixer floating above other desktop windows</div>
              </div>
              <div id="tog-pin"></div>
            </div>

            <div class="row-divider"></div>

            <div class="pref-block">
              <div class="pref-split">
                <div>
                  <div class="pref-title">Global Toggle Shortcut</div>
                  <div class="pref-desc">Click recorder to bind a new key combination</div>
                </div>
                <button id="btn-record-hotkey" class="hotkey-btn">Alt+Shift+M</button>
              </div>
            </div>
          </div>

          <div class="pref-footer">
            <button id="btn-quit" class="danger-btn">Quit OpenMix Completely</button>
          </div>
        </div>
      </aside>
    </div>

    <style id="custom-mod-css"></style>
    <script type="module" src="/src/main.js"></script>
  </body>
</html>
'@

# 11. Precision Hardware Stylesheet (src/styles.css)
Write-Utf8File "src/styles.css" @'
:root {
  --bg: #0e1013;
  --surface: #15181d;
  --surface-alt: #1b2027;
  --border: #262c35;
  --text: #eceff4;
  --muted: #7f8896;
  --accent: #38c172;
  --danger: #e05252;
  --meter-low: #38c172;
  --meter-high: #e05252;
  --radius: 6px;
  --card-opacity: 0.96;
  --fader-height: 6px;
  --cap-width: 10px;
  --cap-height: 18px;
  --font-sans: "Inter", "Segoe UI Variable Text", "Segoe UI", system-ui, sans-serif;
  --font-mono: "JetBrains Mono", "Cascadia Mono", "Consolas", monospace;
}

* {
  box-sizing: border-box;
  margin: 0;
  padding: 0;
  user-select: none;
}

html,
body {
  width: 100%;
  height: 100%;
  overflow: hidden;
  background: var(--bg);
  color: var(--text);
  font-family: var(--font-sans);
  font-size: 12.5px;
  -webkit-font-smoothing: antialiased;
}

.hidden {
  display: none !important;
}

.app-frame {
  position: relative;
  width: 100vw;
  height: 100vh;
  display: flex;
  flex-direction: column;
  background: var(--bg);
  border: 1px solid var(--border);
  overflow: hidden;
}

.bg-layer {
  position: absolute;
  inset: 0;
  background-size: cover;
  background-position: center;
  opacity: 0.35;
  pointer-events: none;
  z-index: 0;
}

.titlebar {
  position: relative;
  z-index: 5;
  height: 38px;
  padding: 0 10px 0 12px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  background: var(--surface);
  border-bottom: 1px solid var(--border);
  flex-shrink: 0;
}

.brand {
  display: flex;
  align-items: center;
  gap: 8px;
}

.brand-mark {
  width: 18px;
  height: 18px;
  display: inline-flex;
  align-items: flex-end;
  justify-content: center;
  gap: 2px;
  padding: 3px;
  border: 1px solid var(--border);
  background: var(--surface-alt);
  border-radius: 3px;
}

.brand-mark span {
  width: 2.5px;
  height: 45%;
  background: var(--accent);
  transition: height 0.06s linear;
}
.brand-mark span:nth-child(2) {
  height: 90%;
}
.brand-mark span:nth-child(3) {
  height: 65%;
}

.brand-title {
  font-weight: 600;
  font-size: 12.5px;
  letter-spacing: 0.01em;
}

.brand-ver {
  font-family: var(--font-mono);
  font-size: 10px;
  color: var(--muted);
  padding: 1px 5px;
  border: 1px solid var(--border);
  border-radius: 3px;
  background: var(--bg);
}

.titlebar-tools {
  display: flex;
  align-items: center;
  gap: 3px;
}

.titlebar-sep {
  width: 1px;
  height: 14px;
  background: var(--border);
  margin: 0 4px;
}

.tool-btn {
  width: 26px;
  height: 26px;
  border-radius: var(--radius);
  border: 1px solid transparent;
  background: transparent;
  color: var(--muted);
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  transition: color 0.12s ease, background 0.12s ease, border-color 0.12s ease;
}

.tool-btn svg,
.mute-btn svg,
.ghost-btn svg,
.app-cat-icon svg {
  width: 14px;
  height: 14px;
  display: block;
}

.mod-icon-img {
  width: 14px;
  height: 14px;
  object-fit: contain;
  display: block;
}

.tool-btn:hover {
  color: var(--text);
  background: var(--surface-alt);
  border-color: var(--border);
}

.tool-btn.is-active {
  color: var(--accent);
  border-color: var(--accent);
  background: color-mix(in srgb, var(--accent) 12%, transparent);
}

.tool-close:hover {
  color: #ffffff;
  background: var(--danger);
  border-color: var(--danger);
}

.update-strip {
  position: relative;
  z-index: 4;
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 6px 12px;
  background: var(--surface-alt);
  border-bottom: 1px solid var(--accent);
  font-size: 11.5px;
}

.mixer-body {
  position: relative;
  z-index: 1;
  flex: 1;
  overflow-y: auto;
  padding: 10px;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

::-webkit-scrollbar {
  width: 5px;
}
::-webkit-scrollbar-track {
  background: transparent;
}
::-webkit-scrollbar-thumb {
  background: var(--border);
  border-radius: 3px;
}

.panel {
  background: color-mix(in srgb, var(--surface) calc(var(--card-opacity) * 100%), transparent);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 9px 11px;
}

.routing-grid {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 8px;
}

.route-cell {
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.field-label,
.section-tag,
.block-label {
  font-family: var(--font-mono);
  font-size: 10px;
  font-weight: 600;
  letter-spacing: 0.06em;
  color: var(--muted);
}

.om-dropdown {
  position: relative;
  width: 100%;
}

.om-dropdown-trigger {
  width: 100%;
  height: 28px;
  padding: 0 8px;
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  color: var(--text);
  font-size: 11.5px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 6px;
  cursor: pointer;
}

.om-dropdown-trigger:hover,
.om-dropdown.is-open .om-dropdown-trigger {
  border-color: var(--accent);
}

.om-dropdown-label {
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.om-dropdown-chev {
  color: var(--muted);
  flex-shrink: 0;
  display: inline-flex;
}
.om-dropdown-chev svg {
  width: 12px;
  height: 12px;
}

.om-dropdown-menu {
  position: absolute;
  top: calc(100% + 4px);
  left: 0;
  right: 0;
  max-height: 190px;
  overflow-y: auto;
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  box-shadow: 0 10px 26px rgba(0, 0, 0, 0.55);
  z-index: 40;
  padding: 3px;
}

.om-dropdown-item {
  width: 100%;
  padding: 6px 7px;
  border: none;
  background: transparent;
  color: var(--text);
  font-size: 11.5px;
  text-align: left;
  border-radius: calc(var(--radius) - 2px);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 6px;
  cursor: pointer;
}

.om-dropdown-item span {
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.om-dropdown-item:hover {
  background: var(--surface-alt);
}

.om-dropdown-item.is-selected {
  color: var(--accent);
  background: color-mix(in srgb, var(--accent) 11%, transparent);
}

.row-divider {
  height: 1px;
  background: var(--border);
  margin: 8px 0;
}

.channel-row {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.channel-meta {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.channel-name-group {
  display: flex;
  align-items: center;
  gap: 7px;
  min-width: 0;
}

.app-cat-icon {
  width: 22px;
  height: 22px;
  border-radius: calc(var(--radius) - 1px);
  background: var(--surface-alt);
  border: 1px solid var(--border);
  color: var(--muted);
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.channel-titles {
  min-width: 0;
  display: flex;
  align-items: baseline;
  gap: 6px;
}

.channel-title {
  font-weight: 600;
  font-size: 12.5px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.channel-sub {
  font-size: 11px;
  color: var(--muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  max-width: 165px;
}

.mono-val {
  font-family: var(--font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 11.5px;
  color: var(--text);
  flex-shrink: 0;
}

.channel-controls {
  display: flex;
  align-items: center;
  gap: 8px;
}

.mute-btn {
  width: 28px;
  height: 24px;
  border-radius: var(--radius);
  border: 1px solid var(--border);
  background: var(--bg);
  color: var(--text);
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  flex-shrink: 0;
  transition: all 0.12s ease;
}

.mute-btn:hover {
  border-color: var(--muted);
  background: var(--surface-alt);
}

.mute-btn.is-muted {
  color: var(--danger);
  border-color: var(--danger);
  background: color-mix(in srgb, var(--danger) 15%, transparent);
}

.fader-mount {
  flex: 1;
  min-width: 0;
}

.om-fader {
  position: relative;
  width: 100%;
  height: 24px;
  display: flex;
  align-items: center;
  cursor: ew-resize;
  outline: none;
  touch-action: none;
}

.om-fader-rail {
  position: relative;
  width: 100%;
  height: var(--fader-height);
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: 3px;
  overflow: hidden;
}

.om-fader-fill {
  position: absolute;
  inset: 0 auto 0 0;
  width: 0%;
  background: color-mix(in srgb, var(--accent) 32%, transparent);
  border-right: 1px solid var(--accent);
}

.om-fader-meter {
  position: absolute;
  inset: 0 auto 0 0;
  width: 0%;
  background: linear-gradient(90deg, var(--meter-low) 0%, var(--meter-low) 75%, var(--meter-high) 100%);
  opacity: 0.85;
  transition: width 0.04s linear;
}

body[data-meter="segmented"] .om-fader-meter {
  -webkit-mask-image: repeating-linear-gradient(
    90deg,
    #000 0px,
    #000 5px,
    transparent 5px,
    transparent 7px
  );
  mask-image: repeating-linear-gradient(
    90deg,
    #000 0px,
    #000 5px,
    transparent 5px,
    transparent 7px
  );
}

body[data-meter="line"] .om-fader-meter {
  top: auto;
  height: 2px;
  opacity: 1;
}

.om-fader-peak {
  position: absolute;
  top: 0;
  bottom: 0;
  width: 1.5px;
  left: 0%;
  background: var(--text);
  opacity: 0;
}

.om-fader-cap {
  position: absolute;
  top: 50%;
  width: var(--cap-width);
  height: var(--cap-height);
  transform: translate(-50%, -50%);
  background: var(--text);
  border: 1px solid var(--bg);
  border-radius: 2px;
  box-shadow: 0 1px 4px rgba(0, 0, 0, 0.6);
  pointer-events: none;
  transition: background 0.1s ease;
}

.om-fader:hover .om-fader-cap,
.om-fader.is-dragging .om-fader-cap {
  background: var(--accent);
}

.apps-toolbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 2px 2px 0;
}

.apps-heading {
  display: flex;
  align-items: center;
  gap: 6px;
}

.count-tag {
  font-family: var(--font-mono);
  font-size: 10px;
  color: var(--muted);
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: 3px;
  padding: 0 5px;
}

.apps-actions {
  display: flex;
  align-items: center;
  gap: 5px;
}

.search-field,
.text-field {
  height: 24px;
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  color: var(--text);
  padding: 0 8px;
  font-size: 11.5px;
  outline: none;
  user-select: text;
}
.search-field {
  width: 105px;
}
.text-field {
  flex: 1;
  height: 28px;
}
.search-field:focus,
.text-field:focus {
  border-color: var(--accent);
}

.small-tool {
  width: 24px;
  height: 24px;
  border: 1px solid var(--border);
  background: var(--surface);
}

.apps-container {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.app-strip.is-idle {
  opacity: 0.6;
}

.empty-box {
  padding: 24px 12px;
  text-align: center;
  color: var(--muted);
  font-size: 12px;
  border: 1px dashed var(--border);
  border-radius: var(--radius);
}

.om-segmented {
  display: inline-flex;
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 2px;
  gap: 2px;
}

.om-seg-btn {
  border: none;
  background: transparent;
  color: var(--muted);
  font-size: 11px;
  font-weight: 500;
  padding: 3px 8px;
  border-radius: calc(var(--radius) - 2px);
  cursor: pointer;
}

.om-seg-btn:hover {
  color: var(--text);
}

.om-seg-btn.is-active {
  background: var(--surface-alt);
  color: var(--text);
  box-shadow: inset 0 0 0 1px var(--border);
}

.om-toggle {
  width: 36px;
  height: 20px;
  border-radius: 999px;
  background: var(--bg);
  border: 1px solid var(--border);
  position: relative;
  cursor: pointer;
  flex-shrink: 0;
  transition: background 0.14s ease, border-color 0.14s ease;
}

.om-toggle-knob {
  position: absolute;
  top: 2px;
  left: 2px;
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: var(--muted);
  transition: transform 0.14s ease, background 0.14s ease;
}

.om-toggle.is-on {
  border-color: var(--accent);
  background: color-mix(in srgb, var(--accent) 22%, var(--bg));
}

.om-toggle.is-on .om-toggle-knob {
  transform: translateX(16px);
  background: var(--accent);
}

.drawer {
  position: absolute;
  inset: 38px 0 0 0;
  z-index: 25;
  background: var(--bg);
  display: flex;
  flex-direction: column;
}

.drawer-head {
  padding: 10px 12px;
  background: var(--surface);
  border-bottom: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.drawer-head-btns {
  display: flex;
  align-items: center;
  gap: 5px;
}

.drawer-title {
  font-weight: 600;
  font-size: 13px;
}

.drawer-sub {
  font-size: 11px;
  color: var(--muted);
  font-family: var(--font-mono);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  max-width: 215px;
}

.drawer-content {
  flex: 1;
  overflow-y: auto;
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.mods-list {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.mod-item {
  padding: 9px 10px;
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  cursor: pointer;
}

.mod-item:hover {
  border-color: var(--muted);
}

.mod-item.is-selected {
  border-color: var(--accent);
  background: color-mix(in srgb, var(--accent) 8%, var(--surface));
}

.mod-item-title {
  font-weight: 600;
  font-size: 12.5px;
  display: flex;
  align-items: center;
  gap: 6px;
}

.mod-id-tag {
  font-family: var(--font-mono);
  font-size: 10px;
  color: var(--muted);
  padding: 1px 5px;
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: 3px;
}

.mod-item-desc {
  font-size: 11px;
  color: var(--muted);
  margin-top: 2px;
}

.mod-swatches {
  display: flex;
  gap: 3px;
  flex-shrink: 0;
}

.mod-dot {
  width: 12px;
  height: 12px;
  border-radius: 2px;
  border: 1px solid rgba(255, 255, 255, 0.2);
}

.inline-form,
.save-mod-bar {
  display: flex;
  gap: 6px;
}

.status-note {
  font-size: 11px;
  padding: 6px 8px;
  border-radius: var(--radius);
  background: var(--surface);
  border: 1px solid var(--border);
  color: var(--text);
}

.tuner-card,
.pref-card {
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 11px;
  display: flex;
  flex-direction: column;
  gap: 11px;
}

.tuner-row {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.tuner-split,
.pref-split,
.pref-line {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
}

.tuner-label,
.pref-title {
  font-weight: 600;
  font-size: 12px;
}

.pref-desc {
  font-size: 11px;
  color: var(--muted);
  margin-top: 2px;
}

.mt-8 {
  margin-top: 8px;
}

.om-color-studio {
  display: flex;
  flex-direction: column;
  gap: 7px;
}

.om-sv-pad {
  position: relative;
  width: 100%;
  height: 86px;
  border-radius: var(--radius);
  border: 1px solid var(--border);
  cursor: crosshair;
  overflow: hidden;
  touch-action: none;
}

.om-sv-white {
  position: absolute;
  inset: 0;
  background: linear-gradient(90deg, #ffffff 0%, rgba(255, 255, 255, 0) 100%);
}

.om-sv-black {
  position: absolute;
  inset: 0;
  background: linear-gradient(0deg, #000000 0%, rgba(0, 0, 0, 0) 100%);
}

.om-sv-cursor {
  position: absolute;
  width: 10px;
  height: 10px;
  border: 2px solid #ffffff;
  border-radius: 50%;
  box-shadow: 0 0 0 1px #000000;
  transform: translate(-50%, -50%);
  pointer-events: none;
}

.om-hue-bar {
  position: relative;
  width: 100%;
  height: 12px;
  border-radius: 3px;
  border: 1px solid var(--border);
  background: linear-gradient(
    90deg,
    #ff0000 0%,
    #ffff00 17%,
    #00ff00 33%,
    #00ffff 50%,
    #0000ff 67%,
    #ff00ff 83%,
    #ff0000 100%
  );
  cursor: ew-resize;
  touch-action: none;
}

.om-hue-thumb {
  position: absolute;
  top: -2px;
  bottom: -2px;
  width: 6px;
  transform: translateX(-50%);
  background: #ffffff;
  border: 1px solid #000000;
  border-radius: 2px;
  pointer-events: none;
}

.om-color-bar {
  display: flex;
  align-items: center;
  gap: 6px;
}

.om-color-preview {
  width: 26px;
  height: 26px;
  border-radius: var(--radius);
  border: 1px solid var(--border);
  flex-shrink: 0;
}

.om-hex-input {
  width: 86px;
  height: 26px;
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  color: var(--text);
  font-family: var(--font-mono);
  font-size: 11.5px;
  padding: 0 7px;
  outline: none;
  user-select: text;
}

.om-preset-chips {
  display: flex;
  gap: 4px;
  flex: 1;
  justify-content: flex-end;
}

.om-chip {
  width: 18px;
  height: 18px;
  border-radius: 3px;
  border: 1px solid rgba(255, 255, 255, 0.2);
  cursor: pointer;
}

.action-btn,
.ghost-btn,
.hotkey-btn,
.danger-btn {
  height: 28px;
  padding: 0 11px;
  border-radius: var(--radius);
  font-size: 11.5px;
  font-weight: 600;
  cursor: pointer;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 5px;
}

.action-btn {
  background: var(--accent);
  color: #080a0c;
  border: 1px solid var(--accent);
}

.ghost-btn,
.hotkey-btn {
  background: var(--bg);
  color: var(--text);
  border: 1px solid var(--border);
}
.ghost-btn:hover,
.hotkey-btn:hover {
  border-color: var(--accent);
}

.hotkey-btn {
  font-family: var(--font-mono);
  min-width: 118px;
}
.hotkey-btn.is-recording {
  border-color: var(--accent);
  color: var(--accent);
}

.pref-footer {
  margin-top: auto;
}

.danger-btn {
  width: 100%;
  background: color-mix(in srgb, var(--danger) 14%, var(--surface));
  border: 1px solid var(--danger);
  color: var(--danger);
}
.danger-btn:hover {
  background: var(--danger);
  color: #ffffff;
}
'@

# 12. Custom-Engineered Frontend Logic & Custom Widget Toolkit (src/main.js)
Write-Utf8File "src/main.js" @'
import { invoke } from "@tauri-apps/api/core";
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
  closeMode: "taskbar",
  pinned: false,
  showInactive: false,
  hotkey: "Alt+Shift+M",
  activeModId: "studio-carbon",
});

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
const rpcQueue = new Map();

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
  root.setAttribute("role", "slider");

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

  root.addEventListener("dblclick", () => {
    paint(100);
    onChange(100);
  });

  root.addEventListener(
    "wheel",
    (e) => {
      e.preventDefault();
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

  function closeIfOutside(target) {
    if (isOpen && (!target || !wrap.contains(target))) {
      isOpen = false;
      wrap.classList.remove("is-open");
      menu.classList.add("hidden");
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
    if (isOpen) renderMenu();
  });

  mountEl.innerHTML = "";
  mountEl.appendChild(wrap);

  return {
    setItems(nextItems) {
      const def = nextItems.find((d) => d.is_default) || nextItems[0];
      items = nextItems;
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
  if (rpcQueue.has(slot)) {
    rpcQueue.get(slot).payload = payload;
    return;
  }
  const item = { payload };
  rpcQueue.set(slot, item);
  requestAnimationFrame(async () => {
    const latest = item.payload;
    rpcQueue.delete(slot);
    try {
      await invoke(command, latest);
    } catch (err) {
      console.error(command, err);
    }
  });
}

const outputDropdown = createCustomDropdown(document.getElementById("dd-output"), {
  onSelect: async (deviceId) => {
    await invoke("set_default_audio_device", { deviceId });
    refreshMixer();
  },
});

const inputDropdown = createCustomDropdown(document.getElementById("dd-input"), {
  onSelect: async (deviceId) => {
    await invoke("set_default_audio_device", { deviceId });
    refreshMixer();
  },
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
  await invoke("set_master_audio", { volume: null, muted: masterMuted });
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
  await invoke("set_mic_audio", { volume: null, muted: micMuted });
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
    await invoke("set_app_audio", {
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
  try {
    const state = await invoke("get_mixer_state", {
      includeInactive: prefs.showInactive,
    });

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
      if (!emptyEl) {
        const box = document.createElement("div");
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
      }
    }
  } catch (err) {
    console.error("Audio state error:", err);
  }
}

async function tickMeters() {
  if (document.hidden) return;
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
  } catch {}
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
    { label: "Keep in Taskbar", value: "taskbar" },
    { label: "Tray Only", value: "tray" },
    { label: "Exit App", value: "quit" },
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
    } catch {}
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
    prefs.hotkey = "None";
    savePrefs();
    await invoke("set_global_hotkey", { shortcut: "None" });
    hotkeyBtn.textContent = "Disabled";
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
  } catch {
    hotkeyBtn.textContent = "Key In Use";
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

listen("external-audio-updated", () => refreshMixer());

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
      await update.downloadAndInstall();
      await relaunch();
    });
  } catch {}
}

refreshAllStaticIcons();
syncWindowPreferences();
if (prefs.hotkey && prefs.hotkey !== "Alt+Shift+M") {
  invoke("set_global_hotkey", { shortcut: prefs.hotkey }).catch(() => {});
}
reloadModsCatalog();
refreshMixer();
setInterval(refreshMixer, 1800);
setInterval(tickMeters, 33);
checkAppUpdate();
'@

# 13. Zero-Emoji Minimal Landing Page (website/index.html)
Write-Utf8File "website/index.html" @'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>OpenMix - Per-App Audio Mixer for Windows</title>
    <style>
      :root {
        --bg: #0c0e11;
        --surface: #14171c;
        --border: #252b34;
        --text: #eceff4;
        --muted: #808997;
        --accent: #38c172;
      }
      * { box-sizing: border-box; margin: 0; padding: 0; }
      body {
        min-height: 100vh;
        display: flex;
        align-items: center;
        justify-content: center;
        background: var(--bg);
        color: var(--text);
        font-family: "Inter", "Segoe UI", system-ui, sans-serif;
        padding: 20px;
      }
      .card {
        width: 100%;
        max-width: 400px;
        background: var(--surface);
        border: 1px solid var(--border);
        border-radius: 8px;
        padding: 28px 24px;
      }
      .top {
        display: flex;
        align-items: center;
        justify-content: space-between;
        margin-bottom: 14px;
      }
      .brand {
        display: flex;
        align-items: center;
        gap: 10px;
      }
      .mark {
        width: 26px;
        height: 26px;
        border: 1px solid var(--border);
        border-radius: 4px;
        display: inline-flex;
        align-items: flex-end;
        justify-content: center;
        gap: 2.5px;
        padding: 5px;
        background: var(--bg);
      }
      .mark span { width: 3px; background: var(--accent); }
      .mark span:nth-child(1) { height: 50%; }
      .mark span:nth-child(2) { height: 100%; }
      .mark span:nth-child(3) { height: 70%; }
      h1 { font-size: 19px; font-weight: 600; letter-spacing: -0.01em; }
      .ver {
        font-family: "Cascadia Mono", Consolas, monospace;
        font-size: 11px;
        color: var(--accent);
        border: 1px solid var(--border);
        background: var(--bg);
        padding: 2px 7px;
        border-radius: 4px;
      }
      p {
        font-size: 13.5px;
        line-height: 1.55;
        color: var(--muted);
        margin-bottom: 20px;
      }
      .btns { display: flex; flex-direction: column; gap: 8px; }
      a.btn {
        height: 38px;
        border-radius: 6px;
        text-decoration: none;
        font-size: 13px;
        font-weight: 600;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: 8px;
        transition: filter 0.12s ease, border-color 0.12s ease;
      }
      a.btn svg { width: 15px; height: 15px; }
      .btn-primary {
        background: var(--accent);
        color: #080a0c;
      }
      .btn-primary:hover { filter: brightness(1.07); }
      .btn-secondary {
        background: var(--bg);
        color: var(--text);
        border: 1px solid var(--border);
      }
      .btn-secondary:hover { border-color: var(--muted); }
      .spec {
        margin-top: 18px;
        padding-top: 14px;
        border-top: 1px solid var(--border);
        display: flex;
        justify-content: space-between;
        font-family: "Cascadia Mono", Consolas, monospace;
        font-size: 11px;
        color: var(--muted);
      }
    </style>
  </head>
  <body>
    <main class="card">
      <div class="top">
        <div class="brand">
          <div class="mark" aria-hidden="true"><span></span><span></span><span></span></div>
          <h1>OpenMix</h1>
        </div>
        <span id="ver-tag" class="ver">v1.0.2</span>
      </div>

      <p>Native per-application volume mixer, audio endpoint switcher, and moddable desktop utility for Windows 10 and 11.</p>

      <div class="btns">
        <a id="dl-btn" class="btn btn-primary" href="https://github.com/liljohnnydev/openmix/releases/latest">
          <svg viewBox="0 0 16 16" fill="none"><path d="M8 2.5V10.5M8 10.5L4.8 7.3M8 10.5L11.2 7.3M3 13H13" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></svg>
          <span>Download Installer (x64)</span>
        </a>
        <a class="btn btn-secondary" href="https://github.com/liljohnnydev/openmix" target="_blank" rel="noopener noreferrer">
          <span>GitHub Repository</span>
        </a>
      </div>

      <div class="spec">
        <span>Windows 10 / 11</span>
        <span>Rust + WASAPI</span>
        <span>MIT License</span>
      </div>
    </main>

    <script>
      fetch("https://api.github.com/repos/liljohnnydev/openmix/releases/latest")
        .then((r) => (r.ok ? r.json() : null))
        .then((rel) => {
          if (!rel) return;
          if (rel.tag_name) document.getElementById("ver-tag").textContent = rel.tag_name;
          const exe = (rel.assets || []).find((a) => a.name.endsWith("-setup.exe") || a.name.endsWith(".msi"));
          if (exe && exe.browser_download_url) {
            document.getElementById("dl-btn").href = exe.browser_download_url;
          }
        })
        .catch(() => {});
    </script>
  </body>
</html>
'@

# 14. Clean Zero-Emoji README.md
Write-Utf8File "README.md" @'
# OpenMix

Native, open-source per-application audio mixer and endpoint router for Windows 10 and Windows 11, built with **Rust**, **Tauri v2**, and **Windows Core Audio (WASAPI)**.

- **Download Latest Release:** [github.com/liljohnnydev/openmix/releases/latest](https://github.com/liljohnnydev/openmix/releases/latest)
- **Website:** [liljohnnydev.github.io/openmix](https://liljohnnydev.github.io/openmix)

## Highlights

- **Per-App WASAPI Mixing & 30 FPS Peak Meters:** Grouped multi-process sessions, scroll-wheel +/-2% stepping, middle-click mute, and double-click 100% reset.
- **Instant Endpoint Routing:** Switch Windows default Output and Input audio hardware from custom in-app menus.
- **Persistent Taskbar & System Tray Integration:** Stays accessible directly in the Windows Taskbar when closed (configurable to Taskbar, Tray Only, or Exit).
- **custommodifs Modding Engine:** Drop mod folders into `custommodifs/` to customize palettes, `theme.css`, backgrounds, and custom `.svg` / `.png` button icons. Full modding guide in [`custommodifs/README.md`](custommodifs/README.md).

## License

MIT
'@

# 15. Split Two-Job GitHub Actions Release + Pages Workflow (.github/workflows/release.yml)
Write-Utf8File ".github/workflows/release.yml" @'
name: Build Release & Deploy Website

on:
  push:
    branches:
      - main
    tags:
      - "v*"
  workflow_dispatch:

permissions:
  contents: write
  pages: write
  id-token: write

concurrency:
  group: "openmix-ci-${{ github.ref }}"
  cancel-in-progress: false

jobs:
  release:
    if: startsWith(github.ref, 'refs/tags/v')
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: 20
          cache: npm

      - name: Install Rust Stable
        uses: dtolnay/rust-toolchain@stable

      - name: Rust Cache
        uses: swatinem/rust-cache@v2
        with:
          workspaces: "./src-tauri -> target"

      - name: Install Frontend Dependencies
        run: npm ci

      - name: Build and Publish Windows Installers
        uses: tauri-apps/tauri-action@v0
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
        with:
          tagName: v__VERSION__
          releaseName: "OpenMix v__VERSION__"
          releaseBody: "Install OpenMix v__VERSION__ using OpenMix___VERSION___x64-setup.exe or OpenMix___VERSION___x64_en-US.msi. SHA-256 checksums are attached in SHA256SUMS.txt."
          releaseDraft: false
          prerelease: false

      - name: Attach SHA256SUMS.txt for Binary Verification
        shell: pwsh
        env:
          GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}
        run: |
          $ver = (Get-Content src-tauri/tauri.conf.json | ConvertFrom-Json).version
          $files = Get-ChildItem -Path src-tauri/target/release/bundle -Recurse -Include *.exe, *.msi
          $lines = foreach ($f in $files) {
            $h = (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower()
            "$h  $($f.Name)"
          }
          $lines | Set-Content -Path SHA256SUMS.txt -Encoding UTF8
          gh release upload "v$ver" SHA256SUMS.txt --clobber

  build-pages:
    needs: [release]
    if: always() && (github.ref == 'refs/heads/main' || needs.release.result == 'success')
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Sync Optional Updater Manifest
        env:
          GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}
        run: |
          VERSION=$(jq -r '.version' src-tauri/tauri.conf.json)
          gh release download "v${VERSION}" --pattern "latest.json" --dir website --clobber 2>/dev/null || true

      - name: Configure Pages
        uses: actions/configure-pages@v5

      - name: Upload Pages Artifact
        uses: actions/upload-pages-artifact@v3
        with:
          path: ./website

  deploy-pages:
    needs: [build-pages]
    runs-on: ubuntu-latest
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    steps:
      - name: Deploy to GitHub Pages
        id: deployment
        uses: actions/deploy-pages@v4
'@

# 16. Verify Frontend & Rust Compilation Before Committing
Write-Host ""
Write-Host "  [VERIFY 1/2] Building Vite frontend bundle..." -ForegroundColor Cyan
npm run build
if ($LASTEXITCODE -ne 0) { throw "Vite frontend build failed." }

Write-Host "  [VERIFY 2/2] Checking Rust/Tauri crate compilation..." -ForegroundColor Cyan
cargo check --manifest-path src-tauri/Cargo.toml
if ($LASTEXITCODE -ne 0) { throw "Rust cargo check failed." }

# 17. Stage, Commit with Detailed Changelog Description, Tag v1.0.2, and Push
Write-Host ""
Write-Host "  [GIT] Staging all v1.0.2 changes..." -ForegroundColor Cyan
git add -A

$commitMsg = @'
Release OpenMix v1.0.2: Custom hardware UI, taskbar persistence, custommodifs engine, and AV mitigations

1. Redesigned Zero-Emoji Hardware UI & Custom Control Toolkit
- Replaced generic emojis, mascots, and native browser inputs (<select>, <input type="range">, <input type="color">, <input type="checkbox">) with custom-engineered vector components in src/main.js and src/styles.css.
- Implemented pointer-captured custom vector faders with integrated 30 FPS WASAPI peak meters, peak-hold markers, scroll-wheel +/-2% stepping, double-click 100% reset, and middle-click mute.
- Built custom anchored dark dropdown selectors for Output and Input endpoints, a 2D HSV saturation/brightness color pad + 360-degree hue rail + HEX studio, custom numeric scrubbers, mechanical switches, and an interactive global shortcut key recorder.

2. Fixed Persistent Windows Taskbar & System Tray Lifecycle
- Set skipTaskbar: false in tauri.conf.json and changed default Close behavior to minimize cleanly to the Windows Taskbar instead of calling ShowWindow(SW_HIDE), ensuring OpenMix stays visible and clickable in the taskbar when closed or started with --minimized.
- Stored the TrayIcon instance inside Tauri managed application state (ManagedTray) so the notification-area handle is never dropped after setup(), and added configurable Close behavior (Keep in Taskbar / Tray Only / Exit App).

3. Added custommodifs Folder Modding Engine & Built-in Packs
- Added src-tauri/src/mods.rs and bundled custommodifs/ directly into the application directory via bundle.resources.
- Supports per-folder mod packs containing mod.json tokens, theme.css overrides, custom background assets (encoded safely via Base64 data URIs), and per-button/per-category custom .svg or .png icons inside custommodifs/<mod>/icons/.
- Added in-app folder importer (by mod folder name or external disk path), live mod saver, Explorer launcher, four built-in mods (studio-carbon, amber-rack, arctic-slate, mono-terminal), and a complete modding tutorial in custommodifs/README.md.

4. Reduced Antivirus Heuristic False Positives
- Replaced stripped/size-packed Cargo release flags (strip = true, opt-level = "s", lto = true, panic = "abort") with a standard unstripped MSVC release profile (opt-level = 2, strip = false, lto = false) so PE section entropy and unwind metadata match normal desktop binaries.
- Removed all std::mem::transmute raw pointer arithmetic in src-tauri/src/audio.rs in favor of a strongly typed #[repr(C)] IPolicyConfigVtbl struct with Windows 10/11 and Vista IID fallback.
- Added complete Windows PE bundle metadata (publisher, copyright, category, short/long descriptions), protected .key files in .gitignore, and added automated SHA256SUMS.txt release attachment.

5. Fixed GitHub Pages Artifact Deployment Race
- Split GitHub Pages publishing in .github/workflows/release.yml into separate build-pages and deploy-pages jobs so github-pages artifact indexing completes before actions/deploy-pages@v4 executes.
'@

$commitFile = Join-Path $env:TEMP "openmix_commit_102.txt"
[System.IO.File]::WriteAllText($commitFile, $commitMsg, (New-Object System.Text.UTF8Encoding($false)))

git diff --cached --quiet
if ($LASTEXITCODE -ne 0) {
    git commit -F $commitFile
} else {
    Write-Host "  [GIT] Working tree already matches commit; skipping duplicate commit." -ForegroundColor Yellow
}
Remove-Item $commitFile -Force -ErrorAction SilentlyContinue

Write-Host "  [GIT] Pushing main branch..." -ForegroundColor Cyan
git push origin main

Write-Host "  [GIT] Tagging and pushing v1.0.2..." -ForegroundColor Cyan
git tag -fa v1.0.2 -m "OpenMix v1.0.2 - Custom Hardware UI, Taskbar Persistence, custommodifs Modding Engine & AV Mitigations"
git push origin v1.0.2 --force

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host "  OpenMix v1.0.2 verified, committed, and pushed!" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green