# Desktop Blur

Desktop Blur is a portable Windows app that blurs your wallpaper while you work. When all windows are minimized or closed and the desktop has been idle for the selected time, the wallpaper becomes sharp and the desktop icons, taskbar, and pointer fade away. They return when you resume activity.

## Run

1. Download **Desktop Blur.exe** from [Releases](https://github.com/uaaafk/desktop-blur/releases).
2. Run the EXE. Left-click its icon in the system tray to open Settings.
3. Adjust blur strength and idle time. The animation in Settings demonstrates the effect with your wallpaper. To exit, right-click the tray icon and choose **Close**.

The portable build targets 64-bit Windows 10 and 11 and currently supports one active monitor. The interface uses Russian when the Windows display language is Russian and English otherwise. The system may display a warning for an unsigned executable.

## Build from source

Use Rust with the `x86_64-pc-windows-msvc` toolchain, Visual Studio C++ Build Tools, and the Windows SDK. Open PowerShell in the repository:

```powershell
cargo test --locked --features portable
.\build-portable.ps1
```

The build script prints the path to the generated EXE.
