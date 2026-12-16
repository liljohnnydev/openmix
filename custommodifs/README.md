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