# OpenMix

Native, open-source per-application audio mixer and endpoint router for Windows 10 and Windows 11, built with **Rust**, **Tauri v2**, and **Windows Core Audio (WASAPI)**.

- **Download Latest Release:** [github.com/liljohnnydev/openmix/releases/latest](https://github.com/liljohnnydev/openmix/releases/latest)
- **Website:** [liljohnnydev.github.io/openmix](https://liljohnnydev.github.io/openmix)

## Highlights

- **Per-App WASAPI Mixing & 30 FPS Peak Meters:** Grouped multi-process sessions, scroll-wheel +/-2% stepping, middle-click mute, and double-click 100% reset.
- **Instant Endpoint Routing:** Switch Windows default Output and Input audio hardware from custom in-app menus.
- **Persistent Taskbar & System Tray Integration:** Stays accessible directly in the Windows Taskbar when closed (configurable to Taskbar, Tray Only, or Exit).
- **custommodifs Modding Engine:** Drop mod folders into `custommodifs/` to customize palettes, `theme.css`, backgrounds, and custom `.svg` / `.png` button icons. Full modding guide in [`custommodifs/README.md`](custommodifs/README.md).

## License

MIT