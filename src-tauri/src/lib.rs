mod audio;

use std::sync::atomic::{AtomicBool, Ordering};
use tauri::{
    menu::{Menu, MenuItem, PredefinedMenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, LogicalSize, Manager, Size, WindowEvent,
};
use tauri_plugin_autostart::ManagerExt as AutostartExt;
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};
use tauri_plugin_positioner::{Position, WindowExt};

static IS_FLYOUT_MODE: AtomicBool = AtomicBool::new(true);
static AUTO_HIDE_ON_BLUR: AtomicBool = AtomicBool::new(false);
static HIDE_TO_TRAY_ON_CLOSE: AtomicBool = AtomicBool::new(true);
static HAS_TRAY_RECT: AtomicBool = AtomicBool::new(false);

fn position_and_show(app: &AppHandle, force_mode: Option<&str>) {
    let Some(window) = app.get_webview_window("main") else {
        return;
    };

    if let Some(mode) = force_mode {
        let flyout = mode == "flyout";
        IS_FLYOUT_MODE.store(flyout, Ordering::Relaxed);
        let _ = app.emit("shell-mode-changed", mode);
    }

    if IS_FLYOUT_MODE.load(Ordering::Relaxed) {
        let _ = window.set_size(Size::Logical(LogicalSize {
            width: 410.0,
            height: 640.0,
        }));
        if HAS_TRAY_RECT.load(Ordering::Relaxed) {
            let _ = window.move_window(Position::TrayCenter);
        } else {
            let _ = window.move_window(Position::BottomRight);
        }
    } else {
        let _ = window.set_size(Size::Logical(LogicalSize {
            width: 960.0,
            height: 680.0,
        }));
        let _ = window.center();
    }

    let _ = window.show();
    let _ = window.unminimize();
    let _ = window.set_focus();
}

fn toggle_window(app: &AppHandle) {
    let Some(window) = app.get_webview_window("main") else {
        return;
    };
    let visible = window.is_visible().unwrap_or(false);
    let focused = window.is_focused().unwrap_or(false);

    if visible && focused {
        let _ = window.hide();
    } else {
        position_and_show(app, None);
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
fn set_shell_preferences(
    app: AppHandle,
    mode: String,
    always_on_top: bool,
    auto_hide_flyout: bool,
    hide_on_close: bool,
) -> Result<(), String> {
    let is_flyout = mode == "flyout";
    let mode_changed = IS_FLYOUT_MODE.swap(is_flyout, Ordering::Relaxed) != is_flyout;
    AUTO_HIDE_ON_BLUR.store(auto_hide_flyout && !always_on_top, Ordering::Relaxed);
    HIDE_TO_TRAY_ON_CLOSE.store(hide_on_close, Ordering::Relaxed);

    if let Some(window) = app.get_webview_window("main") {
        let _ = window.set_always_on_top(always_on_top);
        if mode_changed {
            if is_flyout {
                let _ = window.set_size(Size::Logical(LogicalSize {
                    width: 410.0,
                    height: 640.0,
                }));
                if HAS_TRAY_RECT.load(Ordering::Relaxed) {
                    let _ = window.move_window(Position::TrayCenter);
                } else {
                    let _ = window.move_window(Position::BottomRight);
                }
            } else {
                let _ = window.set_size(Size::Logical(LogicalSize {
                    width: 960.0,
                    height: 680.0,
                }));
                let _ = window.center();
            }
        }
    }
    Ok(())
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
    let trimmed = shortcut.trim();
    if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("none") {
        return Ok("Disabled".into());
    }
    gs.register(trimmed).map_err(|e| e.to_string())?;
    Ok(trimmed.to_string())
}

#[tauri::command]
fn hide_window_to_tray(app: AppHandle) {
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.hide();
    }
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
                        toggle_window(app);
                    }
                })
                .build(),
        )
        .setup(|app| {
            #[cfg(desktop)]
            if let Ok(updater) = tauri_plugin_updater::Builder::new().build() {
                let _ = app.handle().plugin(updater);
            }

            let _ = app.global_shortcut().register("Alt+Shift+M");

            // Build Windows 11 System Tray Menu & Icon
            let open_flyout =
                MenuItem::with_id(app, "flyout", "Open Tray Flyout", true, None::<&str>)?;
            let open_studio =
                MenuItem::with_id(app, "studio", "Open Main Studio Deck", true, None::<&str>)?;
            let sep1 = PredefinedMenuItem::separator(app)?;
            let toggle_master =
                MenuItem::with_id(app, "mute_master", "Toggle Master Mute", true, None::<&str>)?;
            let toggle_mic =
                MenuItem::with_id(app, "mute_mic", "Toggle Microphone Mute", true, None::<&str>)?;
            let sep2 = PredefinedMenuItem::separator(app)?;
            let quit = MenuItem::with_id(app, "quit", "Quit OpenMix", true, None::<&str>)?;

            let tray_menu = Menu::with_items(
                app,
                &[
                    &open_flyout,
                    &open_studio,
                    &sep1,
                    &toggle_master,
                    &toggle_mic,
                    &sep2,
                    &quit,
                ],
            )?;

            let mut tray_builder = TrayIconBuilder::with_id("openmix_tray")
                .tooltip("OpenMix v1.0 — Audio Mixer & Router")
                .menu(&tray_menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "flyout" => position_and_show(app, Some("flyout")),
                    "studio" => position_and_show(app, Some("studio")),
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
                        HAS_TRAY_RECT.store(true, Ordering::Relaxed);
                        toggle_window(tray.app_handle());
                    }
                });

            if let Some(icon) = app.default_window_icon().cloned() {
                tray_builder = tray_builder.icon(icon);
            }
            let _tray = tray_builder.build(app)?;

            let minimized_arg = std::env::args().any(|a| a == "--minimized");
            if minimized_arg {
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.hide();
                }
            }

            Ok(())
        })
        .on_window_event(|window, event| match event {
            WindowEvent::CloseRequested { api, .. } => {
                if HIDE_TO_TRAY_ON_CLOSE.load(Ordering::Relaxed) {
                    api.prevent_close();
                    let _ = window.hide();
                }
            }
            WindowEvent::Focused(false) => {
                if IS_FLYOUT_MODE.load(Ordering::Relaxed)
                    && AUTO_HIDE_ON_BLUR.load(Ordering::Relaxed)
                {
                    let _ = window.hide();
                }
            }
            _ => {}
        })
        .invoke_handler(tauri::generate_handler![
            get_mixer_state,
            get_audio_meters,
            set_master_audio,
            set_mic_audio,
            set_app_audio,
            set_default_audio_device,
            set_shell_preferences,
            get_autostart_enabled,
            set_autostart_enabled,
            set_global_hotkey,
            hide_window_to_tray,
            quit_application
        ])
        .run(tauri::generate_context!())
        .expect("error while running OpenMix");
}