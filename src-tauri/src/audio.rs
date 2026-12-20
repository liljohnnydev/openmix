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
    use windows::core::{IUnknown, Interface, GUID, HRESULT, PCWSTR, PWSTR};
    use windows::Win32::Devices::FunctionDiscovery::PKEY_Device_FriendlyName;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::Media::Audio::Endpoints::{IAudioEndpointVolume, IAudioMeterInformation};
    use windows::Win32::Media::Audio::{
        eCapture, eCommunications, eConsole, eMultimedia, eRender, AudioSessionStateActive,
        AudioSessionStateExpired, EDataFlow, ERole, IAudioSessionControl2, IAudioSessionManager2,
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

    const CLSID_MMDEVICE_ENUMERATOR: GUID = GUID::from_u128(0xbcde0395_e52f_467c_8e3d_c4579291692e);
    const CLSID_POLICY_CONFIG_CLIENT: GUID =
        GUID::from_u128(0x870af99c_171d_4f9e_af0d_e63df40c2bc9);
    const IID_IPOLICY_CONFIG_WIN10: GUID = GUID::from_u128(0xf8679f50_850a_41cf_9c72_430f290290c8);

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
        CoCreateInstance(&CLSID_MMDEVICE_ENUMERATOR, None, CLSCTX_ALL).map_err(|e| e.to_string())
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

            let out_dev = get_default_endpoint(&enum_ref, eRender).ok();
            let (master_volume, master_muted, master_peak) = out_dev
                .as_ref()
                .map(|device| read_endpoint_triplet(device))
                .unwrap_or((0.0, false, 0.0));

            let (mic_available, mic_volume, mic_muted, mic_peak) =
                match get_default_endpoint(&enum_ref, eCapture) {
                    Ok(mic) => {
                        let (v, m, p) = read_endpoint_triplet(&mic);
                        (true, v, m, p)
                    }
                    Err(_) => (false, 1.0, false, 0.0),
                };

            let Some(out_dev) = out_dev else {
                return Ok(MixerState {
                    master_volume,
                    master_muted,
                    master_peak,
                    mic_available,
                    mic_volume,
                    mic_muted,
                    mic_peak,
                    output_devices,
                    input_devices,
                    apps: Vec::new(),
                });
            };
            let manager: IAudioSessionManager2 = out_dev
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let enumerator = manager.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = enumerator.GetCount().map_err(|e| e.to_string())?;

            let mut map: HashMap<String, AudioApp> = HashMap::new();

            for i in 0..count {
                let Ok(ctrl) = enumerator.GetSession(i) else {
                    continue;
                };
                let Ok(state) = ctrl.GetState() else { continue };
                if state == AudioSessionStateExpired {
                    continue;
                }
                let is_active = state == AudioSessionStateActive;
                if !include_inactive && !is_active {
                    continue;
                }

                let Ok(ctrl2) = ctrl.cast::<IAudioSessionControl2>() else {
                    continue;
                };
                let Ok(svol) = ctrl.cast::<ISimpleAudioVolume>() else {
                    continue;
                };

                let pid = ctrl2.GetProcessId().unwrap_or(0);
                let volume = svol.GetMasterVolume().unwrap_or(1.0);
                let muted = svol.GetMute().map(|b| b.as_bool()).unwrap_or(false);
                let peak = ctrl
                    .cast::<IAudioMeterInformation>()
                    .and_then(|m| m.GetPeakValue())
                    .unwrap_or(0.0);

                let hint = ctrl
                    .GetDisplayName()
                    .map(|p| take_pwstr(p))
                    .unwrap_or_default();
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
                            let Ok(ctrl) = sessions.GetSession(i) else {
                                continue;
                            };
                            if ctrl.GetState().ok() == Some(AudioSessionStateExpired) {
                                continue;
                            }
                            let Ok(ctrl2) = ctrl.cast::<IAudioSessionControl2>() else {
                                continue;
                            };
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
        let ep: IAudioEndpointVolume = dev.Activate(CLSCTX_ALL, None).map_err(|e| e.to_string())?;
        if let Some(v) = volume {
            ep.SetMasterVolumeLevelScalar(v.clamp(0.0, 1.0), std::ptr::null())
                .map_err(|e| e.to_string())?;
        }
        if let Some(m) = muted {
            ep.SetMute(m, std::ptr::null()).map_err(|e| e.to_string())?;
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
            let mgr: IAudioSessionManager2 =
                dev.Activate(CLSCTX_ALL, None).map_err(|e| e.to_string())?;
            let sessions = mgr.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = sessions.GetCount().map_err(|e| e.to_string())?;

            for i in 0..count {
                let Ok(ctrl) = sessions.GetSession(i) else {
                    continue;
                };
                let Ok(ctrl2) = ctrl.cast::<IAudioSessionControl2>() else {
                    continue;
                };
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
                            svol.SetMasterVolume(v.clamp(0.0, 1.0), std::ptr::null())
                                .map_err(|e| e.to_string())?;
                        }
                        if let Some(m) = muted {
                            svol.SetMute(m, std::ptr::null())
                                .map_err(|e| e.to_string())?;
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
            let unk: IUnknown = CoCreateInstance(&CLSID_POLICY_CONFIG_CLIENT, None, CLSCTX_ALL)
                .map_err(|e| e.to_string())?;

            let unk_raw = unk.as_raw();
            let unk_obj = unk_raw as *mut IPolicyConfigComObject;
            let qi = (*(*unk_obj).vtbl).query_interface;

            let mut policy_ptr: *mut c_void = std::ptr::null_mut();
            let hr = qi(unk_raw, &IID_IPOLICY_CONFIG_WIN10, &mut policy_ptr);
            if hr.is_err() || policy_ptr.is_null() {
                return Err(format!("Audio policy interface unavailable: {hr:?}"));
            }

            let policy_obj = policy_ptr as *mut IPolicyConfigComObject;
            let set_endpoint = (*(*policy_obj).vtbl).set_default_endpoint;
            let release = (*(*policy_obj).vtbl).release;

            let wide_id: Vec<u16> = device_id.encode_utf16().chain(std::iter::once(0)).collect();
            let pcw = PCWSTR(wide_id.as_ptr());

            let r1 = set_endpoint(policy_ptr, pcw, eConsole);
            let r2 = set_endpoint(policy_ptr, pcw, eMultimedia);
            let r3 = set_endpoint(policy_ptr, pcw, eCommunications);

            release(policy_ptr);
            r1.ok().and(r2.ok()).and(r3.ok()).map_err(|e| e.to_string())
        }
    }
}

#[cfg(windows)]
pub use win_audio::{get_meters, get_state, set_app, set_default_device, set_master, set_mic};

#[cfg(all(test, windows))]
mod tests {
    use super::*;

    // Reads only: never changes the user's audio settings.
    #[test]
    #[ignore = "requires a Windows audio service; run with --ignored on a desktop"]
    fn reads_windows_audio_without_changing_it() {
        let state = get_state(true).expect("enumerate Windows audio");
        assert!((0.0..=1.0).contains(&state.master_volume));
        assert!((0.0..=1.0).contains(&state.mic_volume));
        let mut keys = std::collections::HashSet::new();
        for app in state.apps {
            assert!(keys.insert(app.key));
            assert!(app.session_count > 0);
            assert!((0.0..=1.0).contains(&app.volume));
        }
        let meters = get_meters().expect("read Windows audio meters");
        assert!((0.0..=1.0).contains(&meters.master_peak));
        assert!((0.0..=1.0).contains(&meters.mic_peak));
    }
}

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
