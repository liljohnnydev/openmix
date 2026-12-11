use serde::Serialize;

#[derive(Serialize, Clone)]
pub struct AudioApp {
    pub pid: u32,
    pub name: String,
    pub volume: f32, // 0.0 to 1.0
    pub muted: bool,
}

#[derive(Serialize)]
pub struct MixerState {
    pub master_volume: f32,
    pub master_muted: bool,
    pub apps: Vec<AudioApp>,
}

#[cfg(windows)]
mod win_audio {
    use super::{AudioApp, MixerState};
    use std::collections::HashMap;
    use std::path::Path;
    use windows::core::{Interface, GUID, PWSTR};
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::Media::Audio::Endpoints::IAudioEndpointVolume;
    use windows::Win32::Media::Audio::{
        eMultimedia, eRender, AudioSessionStateExpired, IAudioSessionControl2,
        IAudioSessionManager2, IMMDevice, IMMDeviceEnumerator, ISimpleAudioVolume,
    };
    use windows::Win32::System::Com::{CoCreateInstance, CoInitializeEx, CLSCTX_ALL, COINIT_MULTITHREADED};
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };

    const CLSID_MMDEVICE_ENUMERATOR: GUID =
        GUID::from_u128(0xbcde0395_e52f_467c_8e3d_c4579291692e);

    unsafe fn default_output_device() -> Result<IMMDevice, String> {
        let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
        let enumerator: IMMDeviceEnumerator =
            CoCreateInstance(&CLSID_MMDEVICE_ENUMERATOR, None, CLSCTX_ALL)
                .map_err(|e| e.to_string())?;
        enumerator
            .GetDefaultAudioEndpoint(eRender, eMultimedia)
            .map_err(|e| e.to_string())
    }

    unsafe fn process_name_from_pid(pid: u32) -> String {
        if pid == 0 {
            return "System Sounds".to_string();
        }
        let Ok(handle) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
            return format!("App ({pid})");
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
            if let Some(stem) = Path::new(&full_path).file_stem() {
                return stem.to_string_lossy().into_owned();
            }
        }
        format!("App ({pid})")
    }

    pub fn get_state() -> Result<MixerState, String> {
        unsafe {
            let device = default_output_device()?;

            let endpoint: IAudioEndpointVolume = device
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let master_volume = endpoint
                .GetMasterVolumeLevelScalar()
                .map_err(|e| e.to_string())?;
            let master_muted = endpoint
                .GetMute()
                .map_err(|e| e.to_string())?
                .as_bool();

            let manager: IAudioSessionManager2 = device
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let session_enum = manager.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = session_enum.GetCount().map_err(|e| e.to_string())?;

            let mut map: HashMap<u32, AudioApp> = HashMap::new();

            for i in 0..count {
                let Ok(control) = session_enum.GetSession(i) else { continue };
                if let Ok(state) = control.GetState() {
                    if state == AudioSessionStateExpired {
                        continue;
                    }
                }
                let Ok(control2) = control.cast::<IAudioSessionControl2>() else { continue };
                let Ok(simple_vol) = control.cast::<ISimpleAudioVolume>() else { continue };

                let pid = control2.GetProcessId().unwrap_or(0);
                if map.contains_key(&pid) {
                    continue;
                }

                let volume = simple_vol.GetMasterVolume().unwrap_or(1.0);
                let muted = simple_vol.GetMute().map(|b| b.as_bool()).unwrap_or(false);
                let name = process_name_from_pid(pid);

                map.insert(
                    pid,
                    AudioApp {
                        pid,
                        name,
                        volume,
                        muted,
                    },
                );
            }

            let mut apps: Vec<AudioApp> = map.into_values().collect();
            apps.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));

            Ok(MixerState {
                master_volume,
                master_muted,
                apps,
            })
        }
    }

    pub fn set_master(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
        unsafe {
            let device = default_output_device()?;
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
    }

    pub fn set_app(target_pid: u32, volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
        unsafe {
            let device = default_output_device()?;
            let manager: IAudioSessionManager2 = device
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let session_enum = manager.GetSessionEnumerator().map_err(|e| e.to_string())?;
            let count = session_enum.GetCount().map_err(|e| e.to_string())?;

            for i in 0..count {
                let Ok(control) = session_enum.GetSession(i) else { continue };
                let Ok(control2) = control.cast::<IAudioSessionControl2>() else { continue };
                if control2.GetProcessId().unwrap_or(u32::MAX) == target_pid {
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
}

#[cfg(windows)]
pub use win_audio::{get_state, set_app, set_master};

#[cfg(not(windows))]
pub fn get_state() -> Result<MixerState, String> {
    Err("OpenMix WASAPI backend requires Windows.".into())
}
#[cfg(not(windows))]
pub fn set_master(_volume: Option<f32>, _muted: Option<bool>) -> Result<(), String> {
    Ok(())
}
#[cfg(not(windows))]
pub fn set_app(_pid: u32, _volume: Option<f32>, _muted: Option<bool>) -> Result<(), String> {
    Ok(())
}
