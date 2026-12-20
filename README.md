# OpenMix

A small volume mixer for Windows 10 and 11. Adjust individual apps, mute your microphone, and switch your default sound devices from one window.

[Download OpenMix](https://github.com/liljohnnydev/openmix/releases/latest) · [Website](https://liljohnnydev.github.io/openmix) · [Report a problem](https://github.com/liljohnnydev/openmix/issues)

## Install

Download the Windows x64 installer from the latest release and run it. OpenMix uses Microsoft Edge WebView2; the installer can install the runtime if it is missing.

The changes described below are on `main`. An older release installer may behave differently until a new release is published.

## Everyday use

OpenMix adds a real icon to the Windows notification area, beside the clock. Click it to show or hide the mixer. Right-click it for output mute, microphone mute, and Quit.

On the first launch of this version, OpenMix enables **Launch at Windows Startup**. At the next sign-in it starts in the tray without opening the mixer. You can turn this off in Preferences or Windows Startup Apps. Closing the mixer hides it to the tray by default; **Quit OpenMix** stops it completely.

If the icon is hidden, open the tray overflow and drag OpenMix beside the clock, or enable it in Windows taskbar settings. OpenMix does not embed volume sliders into the Windows taskbar. The tray icon opens the mixer window.

## Controls

| Control | What it does |
| --- | --- |
| Output / Input | Change the Windows default playback or recording device |
| Output volume | Adjust or mute the selected default output |
| Microphone | Adjust or mute the default recording device |
| App sliders | Change volume for apps using the default output |
| Active / All | Show playing sessions, or include idle sessions |
| Find an app | Filter by app or process name |
| Alt+Shift+M | Show or hide OpenMix; change this in Preferences |

Drag a slider, scroll over it for 2% steps, or use the arrow keys for 1% steps (Shift for 5%). Middle-click toggles mute. Double-click sets volume to 100%.

Apps with several audio sessions are grouped into one row. Device switching changes the Windows defaults for media, system sounds, and communications. Apps that select a specific device themselves may need their own output setting changed or playback restarted. OpenMix does not assign a different output device to each app.

## Appearance

Open **Appearance** to choose a theme or change the accent color, meters, opacity, and corner radius. Save a theme to keep your changes together.

Themes live in `custommodifs`. Use **Folder** in the Appearance panel to find the writable folder on your installation. See the [theme guide](custommodifs/README.md) for the folder structure and supported options. Import themes only from sources you trust; they can supply CSS and images.

## Troubleshooting

- **An app is missing:** start playback, select All, and press Refresh. Only sessions on the default output are listed.
- **A device is missing:** check that it is enabled in Windows sound settings. Reconnect it and refresh OpenMix.
- **A control fails:** OpenMix shows a message above the mixer. Check the device connection and retry.
- **The shortcut is unavailable:** another app may be using it. Choose a different combination; the previous shortcut stays registered if replacement fails.
- **OpenMix keeps running after closing:** that is the default tray behavior. Use Quit, or change the close behavior in Preferences.

When reporting a problem, include your Windows version, OpenMix version, audio device, and the steps that reproduce it.

## Build from source

Build on Windows with Node.js 22 or later, Rust's stable MSVC toolchain, Visual Studio Build Tools with **Desktop development with C++**, the Windows SDK, and WebView2 installed.

```powershell
git clone https://github.com/liljohnnydev/openmix.git
cd openmix
npm ci
npm run tauri dev
```

Create an installer:

```powershell
npm run tauri build
```

Installers are written under `src-tauri/target/release/bundle/`. `npm run dev` alone serves the interface in a browser; Windows audio controls require the Tauri app.

Run the checks:

```powershell
npm test
npm run build
cargo check --manifest-path src-tauri/Cargo.toml --locked
cargo test --manifest-path src-tauri/Cargo.toml --locked
```

The interface uses plain JavaScript and CSS. The Rust backend uses Windows Core Audio (WASAPI). Source for the mixer is in `src/` and `src-tauri/src/`; the download page is in `website/`.

## License

MIT. See [LICENSE](LICENSE).
