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

const B64_TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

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
        if entry.file_type().map_err(|e| e.to_string())?.is_symlink() {
            return Err("Theme folders cannot contain symbolic links.".into());
        }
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

    if let Ok(entries) = fs::read_dir(&primary) {
        for entry in entries.flatten() {
            if let Some(loaded) = load_single_mod(&entry.path()) {
                by_id.insert(loaded.id.clone(), loaded);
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
    let source = fs::canonicalize(&src_path).map_err(|e| e.to_string())?;
    let destination = fs::canonicalize(&dest).unwrap_or_else(|_| primary.join(&mod_id));
    if source != destination {
        if destination.starts_with(&source) || source.starts_with(&destination) {
            return Err("Choose a theme folder outside the destination folder.".into());
        }
        copy_dir_overwrite(&source, &dest)?;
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
