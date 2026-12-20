mod audio;
mod mods;

use std::collections::HashMap;
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::Mutex;
use tauri::{
    menu::{Menu, MenuItem, PredefinedMenuItem},
    tray::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Manager, WindowEvent,
};
use tauri_plugin_autostart::ManagerExt as AutostartExt;
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};

// 0 = Minimize to Taskbar
// 1 = Hide to System Tray (default)
// 2 = Exit application
static CLOSE_MODE: AtomicU8 = AtomicU8::new(1);

struct CurrentShortcut(Mutex<String>);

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
        manager.disable().map_err(|e| e.to_string())?;
    }
    manager.is_enabled().map_err(|e| e.to_string())
}

#[tauri::command]
fn set_global_hotkey(app: AppHandle, shortcut: String) -> Result<String, String> {
    let gs = app.global_shortcut();
    let state = app.state::<CurrentShortcut>();
    let mut current = state.0.lock().map_err(|e| e.to_string())?;
    let clean = shortcut.trim();
    if clean == current.as_str() {
        return Ok(clean.to_string());
    }
    if clean.is_empty() || clean.eq_ignore_ascii_case("none") {
        gs.unregister_all().map_err(|e| e.to_string())?;
        current.clear();
        return Ok("Disabled".into());
    }
    gs.register(clean).map_err(|e| e.to_string())?;
    if !current.is_empty() {
        if let Err(error) = gs.unregister(current.as_str()) {
            let _ = gs.unregister(clean);
            return Err(error.to_string());
        }
    }
    *current = clean.to_string();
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
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            restore_main_window(app);
        }))
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_positioner::init())
        .plugin(tauri_plugin_autostart::init(
            tauri_plugin_autostart::MacosLauncher::LaunchAgent,
            Some(vec!["--background"]),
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

            let initial_shortcut = if app.global_shortcut().register("Alt+Shift+M").is_ok() {
                "Alt+Shift+M"
            } else {
                ""
            };
            app.manage(CurrentShortcut(Mutex::new(initial_shortcut.into())));
            // Enable startup once; later launches respect the user's Windows setting.
            if let Ok(config_dir) = app.path().app_config_dir() {
                let marker = config_dir.join("startup-initialized");
                if !marker.exists() && app.autolaunch().enable().is_ok() {
                    let _ = std::fs::create_dir_all(&config_dir);
                    let _ = std::fs::write(marker, b"1");
                }
            }
            let _ = mods::candidate_mods_dirs(app.handle());

            let show_item = MenuItem::with_id(app, "show", "Open OpenMix", true, None::<&str>)?;
            let sep1 = PredefinedMenuItem::separator(app)?;
            let mute_master =
                MenuItem::with_id(app, "mute_master", "Toggle Master Mute", true, None::<&str>)?;
            let mute_mic = MenuItem::with_id(
                app,
                "mute_mic",
                "Toggle Microphone Mute",
                true,
                None::<&str>,
            )?;
            let sep2 = PredefinedMenuItem::separator(app)?;
            let quit_item = MenuItem::with_id(app, "quit", "Quit OpenMix", true, None::<&str>)?;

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
                .tooltip("OpenMix 1.1.0")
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
                if !std::env::args().any(|a| a == "--background" || a == "--minimized") {
                    let _ = w.show();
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
