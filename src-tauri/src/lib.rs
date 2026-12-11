mod audio;

#[tauri::command]
fn get_mixer_state() -> Result<audio::MixerState, String> {
    audio::get_state()
}

#[tauri::command]
fn set_master_audio(volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
    audio::set_master(volume, muted)
}

#[tauri::command]
fn set_app_audio(pid: u32, volume: Option<f32>, muted: Option<bool>) -> Result<(), String> {
    audio::set_app(pid, volume, muted)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_process::init())
        .setup(|app| {
            #[cfg(desktop)]
            app.handle()
                .plugin(tauri_plugin_updater::Builder::new().build())?;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_mixer_state,
            set_master_audio,
            set_app_audio
        ])
        .run(tauri::generate_context!())
        .expect("error while running OpenMix");
}