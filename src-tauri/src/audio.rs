use serde::Serialize;
use std::collections::HashMap;

#[derive(Serialize, Clone)]
pub struct AudioDevice {
    pub id: String,
    pub name: String,
    pub is_default: bool,
    pub kind: String, // "output" | "input"
}

#[derive(Serialize, Clone)]
pub struct AudioApp {
    pub key: String,
    pub pids: Vec<u32>,
    pub primary_pid: u32,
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
    use windows::core::{Interface, GUID, HRESULT, IUnknown, PWSTR};
    use windows::Win32::Devices::FunctionDiscovery::PKEY_Device_FriendlyName;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::Media::Audio::Endpoints::{
        IAudioEndpointVolume, IAudioMeterInformation,
    };
    use windows::Win32::Media::Audio::{
        eCapture, eCommunications, eConsole, eMultimedia, eRender, AudioSessionStateActive,
        AudioSessionStateExpired, EDataFlow, IAudioSessionControl2, IAudioSessionManager2,
        IMMDevice, IMMDeviceEnumerator, ISimpleAudioVolume, DEVICE_STATE_ACTIVE,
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
    const IID_IPOLICY_CONFIG: GUID =
        GUID::from_u128(0xf8679f50_850a_41cf_9c72_430f290290c8);

    struct ComGuard(bool);

    impl ComGuard {
        unsafe fn init() -> Self {
            let hr = CoInitializeEx(None, COINIT_MULTITHREADED);
            Self(hr.is_ok())
        }
    }

    impl Drop for ComGuard {
        fn drop(&mut self) {
            if self.0 {
                unsafe { CoUninitialize() };
            }
        }
    }

    unsafe fn pwstr_to_string_and_free(p: PWSTR) -> String {
        if p.0.is_null() {
            return String::new();
        }
        let mut len = 0usize;
        while *p.0.add(len) != 0 {
            len += 1;
        }
        let slice = std::slice::from_raw_parts(p.0, len);
        let text = String::from_utf16_lossy(slice);
        CoTaskMemFree(Some(p.0 as *const c_void));
        text
    }

    unsafe fn enumerator() -> Result<IMMDeviceEnumerator, String> {
        CoCreateInstance(&CLSID_MMDEVICE_ENUMERATOR, None, CLSCTX_ALL)
            .map_err(|e| e.to_string())
    }

    unsafe fn default_device(
        enum_ref: &IMMDeviceEnumerator,
        flow: EDataFlow,
    ) -> Result<IMMDevice, String> {
        enum_ref
            .GetDefaultAudioEndpoint(flow, eMultimedia)
            .or_else(|_| enum_ref.GetDefaultAudioEndpoint(flow, eConsole))
            .map_err(|e| e.to_string())
    }

    unsafe fn device_id_string(device: &IMMDevice) -> String {
        device
            .GetId()
            .map(|p| pwstr_to_string_and_free(p))
            .unwrap_or_default()
    }

    unsafe fn device_friendly_name(device: &IMMDevice) -> String {
        if let Ok(store) = device.OpenPropertyStore(STGM_READ) {
            let store: IPropertyStore = store;
            if let Ok(prop) = store.GetValue(&PKEY_Device_FriendlyName) {
                if let Ok(pw) = PropVariantToStringAlloc(&prop) {
                    let s = pwstr_to_string_and_free(pw);
                    if !s.trim().is_empty() {
                        return s;
                    }
                }
            }
        }
        "Audio Device".to_string()
    }

    unsafe fn list_devices(
        enum_ref: &IMMDeviceEnumerator,
        flow: EDataFlow,
        kind_label: &str,
    ) -> Vec<AudioDevice> {
        let default_id = default_device(enum_ref, flow)
            .map(|d| device_id_string(&d))
            .unwrap_or_default();

        let mut out = Vec::new();
        let Ok(collection) = enum_ref.EnumAudioEndpoints(flow, DEVICE_STATE_ACTIVE) else {
            return out;
        };
        let count = collection.GetCount().unwrap_or(0);
        for i in 0..count {
            let Ok(dev) = collection.Item(i) else { continue };
            let id = device_id_string(&dev);
            if id.is_empty() {
                continue;
            }
            let name = device_friendly_name(&dev);
            out.push(AudioDevice {
                is_default: id == default_id,
                id,
                name,
                kind: kind_label.to_string(),
            });
        }
        out
    }

    fn prettify_app_metadata(stem: &str, display_hint: &str) -> (String, String) {
        let lower = stem.to_lowercase();
        let (known_name, category) = match lower.as_str() {
            "system_sounds" => ("System Sounds", "system"),
            "chrome" => ("Google Chrome", "browser"),
            "msedge" | "msedgewebview2" => ("Microsoft Edge", "browser"),
            "firefox" => ("Mozilla Firefox", "browser"),
            "brave" => ("Brave Browser", "browser"),
            "opera" => ("Opera", "browser"),
            "vivaldi" => ("Vivaldi", "browser"),
            "zen" => ("Zen Browser", "browser"),
            "spotify" => ("Spotify", "music"),
            "itunes" | "applemusic" => ("Apple Music", "music"),
            "tidal" => ("TIDAL", "music"),
            "foobar2000" => ("foobar2000", "music"),
            "vlc" => ("VLC Media Player", "music"),
            "mpv" => ("mpv Player", "music"),
            "audacity" => ("Audacity", "music"),
            "fl64" | "fl" => ("FL Studio", "music"),
            "ableton live" => ("Ableton Live", "music"),
            "discord" => ("Discord", "comms"),
            "teams" | "ms-teams" => ("Microsoft Teams", "comms"),
            "slack" => ("Slack", "comms"),
            "zoom" => ("Zoom", "comms"),
            "telegram" => ("Telegram", "comms"),
            "whatsapp" => ("WhatsApp", "comms"),
            "obs64" | "obs" => ("OBS Studio", "comms"),
            "steam" | "steamwebhelper" => ("Steam", "game"),
            "epicgameslauncher" => ("Epic Games", "game"),
            "cs2" => ("Counter-Strike 2", "game"),
            "valorant" | "valorant-win64-shipping" => ("VALORANT", "game"),
            "javaw" | "minecraft" => ("Minecraft", "game"),
            "robloxplayerbeta" => ("Roblox", "game"),
            "code" => ("VS Code", "app"),
            "explorer" => ("Windows Explorer", "system"),
            _ => ("", "app"),
        };

        if !known_name.is_empty() {
            return (known_name.to_string(), category.to_string());
        }

        let trimmed_hint = display_hint.trim();
        if !trimmed_hint.is_empty() && !trimmed_hint.starts_with('@') {
            return (trimmed_hint.to_string(), category.to_string());
        }

        let mut chars = stem.chars();
        let titled = match chars.next() {
            Some(first) => first.to_uppercase().collect::<String>() + chars.as_str(),
            None => "Application".to_string(),
        };
        (titled, category.to_string())
    }

    unsafe fn process_identity_from_pid(pid: u32) -> (String, String) {
        if pid == 0 {
            return ("system_sounds".to_string(), "System Sounds".to_string());
        }
        let Ok(handle) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
            return (format!("pid_{pid}"), format!("App ({pid})"));
        };

        let mut buf = [0u16; 512];
        let mut len = buf.len() as u32;
        let ok = QueryFullProcessImageNameW(
            handle,
            PROCESS_NAME_WIN32,
            PWSTR(buf.as_mut_ptr()),
            &mut len,
        );
        let _ = CloseHandle(handle);

        if ok.is_ok() && len > 0 {
            let full_path = String::from_utf16_lossy(&buf[..len as usize]);
            let path = Path::new(&full_path);
            let stem = path
                .file_stem()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_else(|| format!("App_{pid}"));
            let file_name = path
                .file_name()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_else(|| format!("{stem}.exe"));

            // Merge steamwebhelper into steam so users see a single clean Steam fader
            let key = match stem.to_lowercase().as_str() {
                "steamwebhelper" => "steam".to_string(),
                other => other.to_string(),
            };
            return (key, file_name);
        }

        (format!("pid_{pid}"), format!("App ({pid})"))
    }

    unsafe fn read_endpoint_status(device: &IMMDevice) -> (f32, bool, f32) {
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
            let _com = ComGuard::init();
            let enum_ref = enumerator()?;

            let output_devices = list_devices(&enum_ref, eRender, "output");
            let input_devices = list_devices(&enum_ref, eCapture, "input");

            let out_dev = default_device(&enum_ref, eRender)?;
            let (master_volume, master_muted, master_peak) = read_endpoint_status(&out_dev);

            let (mic_available, mic_volume, mic_muted, mic_peak) =
                match default_device(&enum_ref, eCapture) {
                    Ok(mic_dev) => {
                        let (v, m, p) = read_endpoint_status(&mic_dev);
                        (true, v, m, p)
                    }
                    Err(_) => (false, 1.0, false, 0.0),
                };

            let manager: IAudioSessionManager2 = out_dev
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let session_enum = manager.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = session_enum.GetCount().map_err(|e| e.to_string())?;

            let mut groups: HashMap<String, AudioApp> = HashMap::new();

            for i in 0..count {
                let Ok(control) = session_enum.GetSession(i) else { continue };
                let state = match control.GetState() {
                    Ok(s) => s,
                    Err(_) => continue,
                };
                if state == AudioSessionStateExpired {
                    continue;
                }
                let is_active = state == AudioSessionStateActive;
                if !include_inactive && !is_active {
                    continue;
                }

                let Ok(control2) = control.cast::<IAudioSessionControl2>() else { continue };
                let Ok(simple_vol) = control.cast::<ISimpleAudioVolume>() else { continue };

                let pid = control2.GetProcessId().unwrap_or(0);
                let volume = simple_vol.GetMasterVolume().unwrap_or(1.0);
                let muted = simple_vol.GetMute().map(|b| b.as_bool()).unwrap_or(false);
                let peak = control
                    .cast::<IAudioMeterInformation>()
                    .and_then(|m| m.GetPeakValue())
                    .unwrap_or(0.0);

                let display_hint = control
                    .GetDisplayName()
                    .map(|p| pwstr_to_string_and_free(p))
                    .unwrap_or_default();

                let (key, exe_name) = process_identity_from_pid(pid);
                let stem = Path::new(&exe_name)
                    .file_stem()
                    .map(|s| s.to_string_lossy().into_owned())
                    .unwrap_or_else(|| key.clone());
                let (friendly_name, category) = prettify_app_metadata(&stem, &display_hint);

                if let Some(existing) = groups.get_mut(&key) {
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
                    groups.insert(
                        key.clone(),
                        AudioApp {
                            key,
                            pids: vec![pid],
                            primary_pid: pid,
                            name: friendly_name,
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

            let mut apps: Vec<AudioApp> = groups.into_values().collect();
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
            let _com = ComGuard::init();
            let enum_ref = enumerator()?;

            let mut master_peak = 0.0f32;
            let mut app_peaks: HashMap<String, f32> = HashMap::new();

            if let Ok(out_dev) = default_device(&enum_ref, eRender) {
                if let Ok(meter) = out_dev.Activate::<IAudioMeterInformation>(CLSCTX_ALL, None) {
                    master_peak = meter.GetPeakValue().unwrap_or(0.0);
                }
                if let Ok(manager) = out_dev.Activate::<IAudioSessionManager2>(CLSCTX_ALL, None) {
                    if let Ok(session_enum) = manager.GetSessionEnumerator() {
                        let count = session_enum.GetCount().unwrap_or(0);
                        for i in 0..count {
                            let Ok(control) = session_enum.GetSession(i) else { continue };
                            if control.GetState().ok() == Some(AudioSessionStateExpired) {
                                continue;
                            }
                            let Ok(control2) = control.cast::<IAudioSessionControl2>() else {
                                continue;
                            };
                            let pid = control2.GetProcessId().unwrap_or(0);
                            let peak = control
                                .cast::<IAudioMeterInformation>()
                                .and_then(|m| m.GetPeakValue())
                                .unwrap_or(0.0);
                            if peak > 0.0005 {
                                let (key, _) = process_identity_from_pid(pid);
                                let entry = app_peaks.entry(key).or_insert(0.0);
                                if peak > *entry {
                                    *entry = peak;
                                }
                            }
                        }
                    }
                }
            }

            let mic_peak = default_device(&enum_ref, eCapture)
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

    unsafe fn set_endpoint_audio(
        flow: EDataFlow,
        volume: Option<f32>,
        muted: Option<bool>,
    ) -> Result<(), String> {
        let _com = ComGuard::init();
        let enum_ref = enumerator()?;
        let device = default_device(&enum_ref, flow)?;
        let endpoint: IAudioEndpointVolume = device
            .Activate(CLSCTX_ALL, None)
            .map_err(|e| e.to_string())?;
        if let Some(v) = volume {
            endpoint
                .SetMasterVolumeLevelScalar(v.clamp(0.0, 1.0), std::ptr::null())
                .map_err(|e| e.to_string())?;
        }
        if let Some(m) = muted {
            endpoint
                .SetMute(m, std::ptr::null())
                .map_err(|e| e.to_string())?;
        }
        Ok(())
    }

    pub fn set_master(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
        unsafe { set_endpoint_audio(eRender, volume, muted) }
    }

    pub fn set_mic(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
        unsafe { set_endpoint_audio(eCapture, volume, muted) }
    }

    pub fn set_app(
        target_key: &str,
        target_pids: &[u32],
        volume: Option<f32>,
        muted: Option<bool>,
    ) -> Result<(), String> {
        unsafe {
            let _com = ComGuard::init();
            let enum_ref = enumerator()?;
            let device = default_device(&enum_ref, eRender)?;
            let manager: IAudioSessionManager2 = device
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let session_enum = manager.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = session_enum.GetCount().map_err(|e| e.to_string())?;

            for i in 0..count {
                let Ok(control) = session_enum.GetSession(i) else { continue };
                let Ok(control2) = control.cast::<IAudioSessionControl2>() else { continue };
                let pid = control2.GetProcessId().unwrap_or(u32::MAX);
                if pid == u32::MAX {
                    continue;
                }

                let matches = target_pids.contains(&pid) || {
                    let (key, _) = process_identity_from_pid(pid);
                    !target_key.is_empty() && key == target_key
                };

                if matches {
                    if let Ok(simple_vol) = control.cast::<ISimpleAudioVolume>() {
                        if let Some(v) = volume {
                            let _ = simple_vol.SetMasterVolume(v.clamp(0.0, 1.0), std::ptr::null());
                        }
                        if let Some(m) = muted {
                            let _ = simple_vol.SetMute(m, std::ptr::null());
                        }
                    }
                }
            }
            Ok(())
        }
    }

    pub fn set_default_device(device_id: &str) -> Result<(), String> {
        unsafe {
            let _com = ComGuard::init();
            let unk: IUnknown =
                CoCreateInstance(&CLSID_POLICY_CONFIG_CLIENT, None, CLSCTX_ALL)
                    .map_err(|e| e.to_string())?;

            type QueryInterfaceFn =
                unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> HRESULT;
            type ReleaseFn = unsafe extern "system" fn(*mut c_void) -> u32;
            type SetDefaultEndpointFn =
                unsafe extern "system" fn(*mut c_void, *const u16, i32) -> HRESULT;

            let unk_raw = unk.as_raw();
            let unk_vtbl = *(unk_raw as *const *const usize);
            let qi: QueryInterfaceFn = std::mem::transmute(*unk_vtbl.add(0));

            let mut policy_ptr: *mut c_void = std::ptr::null_mut();
            let hr = qi(unk_raw, &IID_IPOLICY_CONFIG, &mut policy_ptr);
            if hr.is_err() || policy_ptr.is_null() {
                return Err(format!("IPolicyConfig QueryInterface failed: {hr:?}"));
            }

            let policy_vtbl = *(policy_ptr as *const *const usize);
            let set_default: SetDefaultEndpointFn = std::mem::transmute(*policy_vtbl.add(13));
            let release: ReleaseFn = std::mem::transmute(*policy_vtbl.add(2));

            let wide_id: Vec<u16> = device_id.encode_utf16().chain(std::iter::once(0)).collect();
            let res = set_default(policy_ptr, wide_id.as_ptr(), eConsole.0);
            let _ = set_default(policy_ptr, wide_id.as_ptr(), eMultimedia.0);
            let _ = set_default(policy_ptr, wide_id.as_ptr(), eCommunications.0);

            release(policy_ptr);
            res.ok().map_err(|e| e.to_string())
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