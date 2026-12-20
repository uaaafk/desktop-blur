# Desktop Blur

[Читать по-русски](#русский)

Desktop Blur is a portable Windows app that blurs your wallpaper while you work. When all windows are minimized or closed and the desktop has been idle for the selected time, the wallpaper becomes sharp and the desktop icons, taskbar, and pointer fade away. They return when you resume activity.

## Demo / Демонстрация

https://github.com/user-attachments/assets/892786a6-f30e-4ea6-8a13-33c64621da22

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

## Русский

**Desktop Blur** - портативное приложение для Windows, которое размывает обои во время работы. Когда все окна свёрнуты или закрыты и истекает заданное время бездействия, обои становятся чёткими, а значки рабочего стола, панель задач и курсор плавно исчезают. При возобновлении работы они возвращаются.

### Запуск

1. Скачай **Desktop Blur.exe** из раздела [Релизы](https://github.com/uaaafk/desktop-blur/releases).
2. Запусти EXE. Нажми левой кнопкой мыши на значок Desktop Blur в трее, чтобы открыть настройки.
3. Настрой интенсивность размытия и время бездействия. Анимация в настройках показывает эффект на твоих обоях. Чтобы выйти, нажми правой кнопкой мыши на значок в трее и выбери **«Закрыть»**.

Портативная сборка предназначена для 64-битных Windows 10 и 11 и поддерживает один активный монитор. Приложение использует русский язык, если интерфейс Windows на русском. Для остальных языков Windows используется английский. Windows может показать предупреждение при запуске неподписанного EXE.

### Сборка из исходников

Понадобятся Rust с инструментами `x86_64-pc-windows-msvc`, Visual Studio C++ Build Tools и Windows SDK. Открой PowerShell в папке репозитория и выполни команды.

```powershell
cargo test --locked --features portable
.\build-portable.ps1
```

Скрипт сборки выведет путь к готовому EXE.
