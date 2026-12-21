# OpenMix

OpenMix is a small audio mixer for Windows 10 and 11. It puts app volumes, the default speakers and microphone, and quick mute controls in one window.

[Download the installer](https://github.com/liljohnnydev/openmix/releases/latest) · [Website](https://liljohnnydev.github.io/openmix/) · [Report an issue](https://github.com/liljohnnydev/openmix/issues)

## Install and use

Download the Windows x64 setup file from the latest release and run it. The installer uses Microsoft Edge WebView2 and can install the runtime if it is missing.

OpenMix adds an icon to the Windows notification area beside the clock. Click the icon to show or hide the mixer. Right-click it to mute output or microphone, or to quit. Closing the window keeps the app in the tray.

On first launch, OpenMix enables **Launch at Windows Startup**. At the next sign-in it starts in the tray without opening the window. Change this in **Settings** or in Windows Startup Apps. Windows may put the icon in the tray overflow; you can move it beside the clock in taskbar settings.

## Controls

| Control | Action |
| --- | --- |
| Output device / Input device | Change the Windows default playback or recording device |
| Output volume / Microphone | Adjust or mute the default device |
| Apps | Adjust or mute apps using the default output |
| Active / All | Show playing sessions or include idle sessions |
| Search | Find an app or process name |
| Alt+Shift+M | Show or hide the mixer; change the shortcut in Settings |

Sliders support dragging, mouse wheel steps, and arrow keys. Shift plus an arrow key moves 5%. Double-click sets 100%; middle-click mutes.

Apps with several audio sessions appear in one row. Device switching changes the Windows defaults for media, system sounds, and communications. Apps that choose a device internally may need playback restarted or their own setting changed.

## Troubleshooting

- **An app is missing:** Start playback, choose **All**, and press Refresh. OpenMix lists sessions on the default output.
- **A device is missing:** Check that it is enabled in Windows sound settings, then reconnect it and refresh.
- **A control fails:** Read the message above the mixer, check the device connection, and try again.
- **The tray icon is hidden:** Check the notification area overflow and Windows taskbar settings.

When reporting a problem, include your Windows version, OpenMix version, audio device, and steps to reproduce it.

## Build from source

Build on Windows with Node.js 22 or later, the stable Rust MSVC toolchain, Visual Studio Build Tools with **Desktop development with C++**, the Windows SDK, and WebView2.

```powershell
git clone https://github.com/liljohnnydev/openmix.git
cd openmix
npm ci
npm run tauri dev
```

Create the Windows installers with `npm run tauri build`. They appear under `src-tauri/target/release/bundle/`.

Run the checks:

```powershell
npm test
npm run build
cargo test --manifest-path src-tauri/Cargo.toml --locked
```

The interface uses plain JavaScript and CSS. The Windows audio backend uses WASAPI. `npm run dev` serves only the interface in a browser; audio controls require the Tauri app.

## License

MIT. See [LICENSE](LICENSE).
