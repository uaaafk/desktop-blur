#![cfg_attr(not(test), windows_subsystem = "windows")]
use std::os::windows::process::CommandExt;
use std::path::Path;
mod blur;
use std::{
    env,
    ffi::{c_void, OsString},
    fs, io,
    os::windows::ffi::OsStringExt,
    path::PathBuf,
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant, SystemTime},
};

#[link(name = "user32")]
extern "system" {
    fn SystemParametersInfoW(action: u32, param: u32, data: *mut c_void, flags: u32) -> i32;
    fn GetSystemMetrics(index: i32) -> i32;
}
#[link(name = "kernel32")]
extern "system" {
    fn GetTickCount() -> u32;
    fn GetUserDefaultUILanguage() -> u16;
    fn SetConsoleCtrlHandler(cb: extern "system" fn(u32) -> i32, add: i32) -> i32;
}
fn language_for_windows(lang_id: u16) -> &'static str {
    const PRIMARY_LANGUAGE_MASK: u16 = 0x03ff;
    const LANG_RUSSIAN: u16 = 0x19;
    if lang_id & PRIMARY_LANGUAGE_MASK == LANG_RUSSIAN {
        "ru"
    } else {
        "en"
    }
}

fn ui_language() -> &'static str {
    static LANGUAGE: std::sync::OnceLock<&'static str> = std::sync::OnceLock::new();
    LANGUAGE.get_or_init(|| language_for_windows(unsafe { GetUserDefaultUILanguage() }))
}

fn tr<'a>(russian: &'a str, english: &'a str) -> &'a str {
    if ui_language() == "ru" {
        russian
    } else {
        english
    }
}

static STOP: AtomicBool = AtomicBool::new(false);
extern "system" fn interrupt(event: u32) -> i32 {
    if event <= 1 {
        STOP.store(true, Ordering::SeqCst);
        1
    } else {
        0
    }
}
fn wallpaper() -> io::Result<PathBuf> {
    let mut buf = vec![0u16; 32768];
    if unsafe { SystemParametersInfoW(115, buf.len() as u32, buf.as_mut_ptr().cast(), 0) } == 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(OsString::from_wide(&buf[..buf.iter().position(|&x| x == 0).unwrap_or(buf.len())]).into())
}
#[repr(C)]
struct Input {
    size: u32,
    tick: u32,
}
#[link(name = "user32")]
extern "system" {
    fn GetLastInputInfo(input: *mut Input) -> i32;
}

fn apply_wall(path: &std::path::Path) -> io::Result<()> {
    use std::os::windows::ffi::OsStrExt;
    let mut name: Vec<u16> = path.as_os_str().encode_wide().chain(Some(0)).collect();
    if unsafe { SystemParametersInfoW(20, 0, name.as_mut_ptr().cast(), 2) } == 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

fn compatibility(
    original: &std::path::Path,
    blurred: &std::path::Path,
    dir: &std::path::Path,
    seconds: u32,
) -> Result<(), Box<dyn std::error::Error>> {
    const STEPS: usize = 12;
    println!("Preparing compatibility animation...");
    let status = Command::new("powershell.exe")
        .creation_flags(0x08000000)
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-Command",
            include_str!("frames.ps1"),
        ])
        .env("BLUR_INPUT", original)
        .env("BLUR_OUTPUT", blurred)
        .env("BLUR_DIR", dir)
        .env("BLUR_STEPS", STEPS.to_string())
        .status()?;
    if !status.success() {
        return Err(tr(
            "Не удалось подготовить кадры анимации.",
            "Could not prepare the animation frames.",
        )
        .into());
    }
    let mut frames = vec![original.to_owned()];
    frames.extend((1..STEPS).map(|i| dir.join(format!("{i}.jpg"))));
    frames.push(blurred.to_owned());
    let mut frame = 0;
    println!("READY | compatibility animation | Ctrl+C to exit");
    let result = (|| -> io::Result<()> {
        while !STOP.load(Ordering::SeqCst) {
            let mut input = Input { size: 8, tick: 0 };
            if unsafe { GetLastInputInfo(&mut input) } == 0 {
                return Err(io::Error::last_os_error());
            }
            let idle = unsafe { GetTickCount() }.wrapping_sub(input.tick) >= seconds * 1000;
            let target = if idle { 0 } else { STEPS };
            if frame != target {
                frame = if frame < target { frame + 1 } else { frame - 1 };
                apply_wall(&frames[frame])?;
            }
            thread::sleep(Duration::from_millis(65));
        }
        Ok(())
    })();
    apply_wall(original)?;
    Ok(result?)
}

#[link(name = "Magnification")]
extern "system" {
    fn MagInitialize() -> i32;
    fn MagShowSystemCursor(show: i32) -> i32;
    fn MagUninitialize() -> i32;
}
fn run() -> Result<(), Box<dyn std::error::Error>> {
    println!("Desktop Blur | Starting...");
    let seconds = env::args()
        .nth(1)
        .unwrap_or_else(|| "60".into())
        .parse::<u32>()
        .ok()
        .filter(|seconds| (1..=86400).contains(seconds))
        .ok_or_else(|| {
            tr(
                "Время бездействия должно быть целым числом от 1 до 86 400 секунд.",
                "Idle time must be a whole number from 1 to 86,400 seconds.",
            )
        })?;
    if unsafe { GetSystemMetrics(80) } != 1 {
        return Err(tr(
            "Desktop Blur поддерживает один активный монитор.",
            "Desktop Blur supports one active monitor.",
        )
        .into());
    }
    run_renderer(WallpaperSource::read()?, seconds)
}

#[derive(PartialEq, Eq)]
struct WallpaperSource {
    path: PathBuf,
    modified: Option<SystemTime>,
    size: u64,
}

impl WallpaperSource {
    fn read() -> io::Result<Self> {
        let cache = env::var_os("APPDATA")
            .filter(|directory| !directory.is_empty())
            .map(|directory| {
                PathBuf::from(directory).join(r"Microsoft\Windows\Themes\TranscodedWallpaper")
            });
        Self::read_with_cache(wallpaper(), cache)
    }

    fn read_with_cache(original: io::Result<PathBuf>, cache: Option<PathBuf>) -> io::Result<Self> {
        let original_error = match original.and_then(Self::open) {
            Ok(source) => return Ok(source),
            Err(error) => error,
        };

        let cache_error = match cache.map(Self::open) {
            Some(Ok(source)) => return Ok(source),
            Some(Err(error)) => error.to_string(),
            None => tr(
                "не определена папка AppData",
                "the AppData folder could not be found",
            )
            .to_owned(),
        };
        Err(io::Error::new(
            original_error.kind(),
            if ui_language() == "ru" {
                format!("Не удалось открыть обои из настроек Windows ({original_error}) и их системную копию ({cache_error}). Выбери изображение в параметрах фона Windows.")
            } else {
                format!("Could not open the Windows wallpaper ({original_error}) or its cached copy ({cache_error}). Choose an image in Windows background settings.")
            },
        ))
    }

    fn open(path: PathBuf) -> io::Result<Self> {
        let file = fs::File::open(&path)?;
        let metadata = file.metadata()?;
        if !metadata.is_file() || metadata.len() == 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                tr(
                    "файл обоев пуст или недоступен",
                    "the wallpaper file is empty or inaccessible",
                ),
            ));
        }
        Ok(Self {
            path,
            modified: metadata.modified().ok(),
            size: metadata.len(),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn uses_russian_only_for_russian_windows() {
        assert_eq!(language_for_windows(0x0419), "ru");
        for id in [0x0409, 0x0407, 0x0422, 0x043f, 0x0411, 0x1400] {
            assert_eq!(language_for_windows(id), "en");
        }
    }

    #[test]
    fn reads_windows_wallpaper_cache_when_original_is_missing() -> io::Result<()> {
        let dir = env::temp_dir().join(format!("desktop-blur-test-{}", std::process::id()));
        fs::create_dir(&dir)?;
        struct TestDirectory(PathBuf);
        impl Drop for TestDirectory {
            fn drop(&mut self) {
                let _ = fs::remove_dir_all(&self.0);
            }
        }
        let directory = TestDirectory(dir);
        let original = directory.0.join("original.jpg");
        let cache = directory.0.join("TranscodedWallpaper");
        let resolve =
            || WallpaperSource::read_with_cache(Ok(original.clone()), Some(cache.clone()));

        assert!(resolve().is_err());
        fs::write(&cache, [])?;
        assert!(resolve().is_err());

        fs::write(&cache, b"first cache contents")?;
        let first = resolve()?;
        assert_eq!(first.path, cache);
        fs::write(
            &cache,
            b"second cache contents after changing the wallpaper",
        )?;
        assert!(resolve()? != first);
        assert_eq!(
            WallpaperSource::read_with_cache(
                Err(io::Error::from_raw_os_error(3)),
                Some(cache.clone()),
            )?
            .path,
            cache,
        );

        fs::write(&original, b"original contents")?;
        assert_eq!(resolve()?.path, original);
        fs::remove_file(&original)?;
        assert_eq!(resolve()?.path, cache);
        Ok(())
    }
}

fn prepare_wallpaper(
    original: &Path,
    directory: &Path,
    percent: u8,
) -> Result<(), Box<dyn std::error::Error>> {
    let blurred = directory.join("blurred.bmp");
    let error_path = directory.join("prepare-error.txt");
    let status = Command::new("powershell.exe")
        .creation_flags(0x08000000)
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-Command",
            include_str!("prepare.ps1"),
        ])
        .env("BLUR_INPUT", original)
        .env("BLUR_OUTPUT", &blurred)
        .env("BLUR_SMALL", directory.join("small.bmp"))
        .env("BLUR_PREPARE_ERROR", &error_path)
        .env("BLUR_LANGUAGE", ui_language())
        .status()
        .map_err(|error| {
            format!(
                "{} {error}",
                tr(
                    "Не удалось запустить PowerShell для подготовки обоев.",
                    "Could not start PowerShell to prepare the wallpaper."
                )
            )
        })?;
    if !status.success() {
        let reason = take_error_detail(&error_path);
        return Err(format!(
            "{} ({status}).{reason}",
            tr(
                "Не удалось подготовить изображение обоев",
                "Could not prepare the wallpaper image"
            )
        )
        .into());
    }
    fs::copy(&blurred, directory.join("clean.bmp"))?;
    blur::apply(&blurred, percent)?;
    Ok(())
}

fn take_error_detail(path: &Path) -> String {
    let detail = fs::read_to_string(path).unwrap_or_default();
    let _ = fs::remove_file(path);
    let detail = detail.trim();
    if detail.is_empty() {
        String::new()
    } else {
        format!("\n\n{detail}")
    }
}

fn run_renderer(
    mut source: WallpaperSource,
    seconds: u32,
) -> Result<(), Box<dyn std::error::Error>> {
    struct Cache(PathBuf);
    impl Drop for Cache {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }
    let dir = env::temp_dir().join(format!("desktop-blur-{}-{}", std::process::id(), unsafe {
        GetTickCount()
    }));
    fs::create_dir(&dir)?;
    let cache = Cache(dir);
    let blurred = cache.0.join("blurred.bmp");
    let clean = cache.0.join("clean.bmp");
    let percent = blur_percent()?;
    report(&format!("Preparing wallpaper: {}", source.path.display()));
    prepare_wallpaper(&source.path, &cache.0, percent)?;
    let renderer = cache.0.join("desktop.ps1");
    fs::write(&renderer, include_str!("desktop.ps1"))?;
    fs::write(cache.0.join("settings.xaml"), include_str!("settings.xaml"))?;
    fs::write(
        cache.0.join("desktop-blur.ico"),
        include_bytes!("../assets/icons/desktop-blur.ico"),
    )?;
    fs::write(
        cache.0.join("tray-on.ico"),
        include_bytes!("../assets/icons/tray-on.ico"),
    )?;
    fs::write(
        cache.0.join("tray-off.ico"),
        include_bytes!("../assets/icons/tray-off.ico"),
    )?;
    let stop = cache.0.join("stop");
    let update = cache.0.join("wallpaper-ready");
    let renderer_error = cache.0.join("renderer-error.txt");
    if env::args().any(|s| s == "--compat") && unsafe { SetConsoleCtrlHandler(interrupt, 1) } == 0 {
        return Err(io::Error::last_os_error().into());
    }
    println!("Desktop Blur | idle delay: {seconds}s | Ctrl+C to exit");
    if env::args().any(|s| s == "--compat") {
        return compatibility(&source.path, &blurred, &cache.0, seconds);
    }
    report(&format!(
        "Starting Explorer renderer, idle delay {seconds}s"
    ));
    let mut child = Command::new("powershell.exe")
        .creation_flags(0x08000000)
        .args([
            "-STA",
            "-NoProfile",
            "-NonInteractive",
            "-Command",
            "$ErrorActionPreference='Stop'; try { & ([ScriptBlock]::Create([IO.File]::ReadAllText($env:BLUR_RENDERER))) } catch { try { [IO.File]::WriteAllText($env:BLUR_RENDERER_ERROR,$_.Exception.Message) } catch {}; exit 1 }",
        ])
        .env("BLUR_RENDERER", renderer)
        .env("BLUR_RENDERER_ERROR", &renderer_error)
        .env("BLUR_VERSION", env!("CARGO_PKG_VERSION"))
        .env("BLUR_LANGUAGE", ui_language())
        .env("BLUR_EXE", env::current_exe()?)
        .env("BLUR_CLEAN", &clean)
        .env("BLUR_SMALL", cache.0.join("small.bmp"))
        .env("BLUR_PERCENT", percent.to_string())
        .env("BLUR_CONFIG", project_dir()?.join("blur-intensity.txt"))
        .env("BLUR_PORTABLE", if cfg!(feature = "portable") { "1" } else { "0" })
        .env("BLUR_INPUT", &source.path)
        .env("BLUR_OUTPUT", &blurred)
        .env("BLUR_DELAY", seconds.to_string())
        .env("BLUR_STOP", &stop)
        .env("BLUR_UPDATE", &update)
        .spawn()
        .map_err(|error| format!("{} {error}", tr("Не удалось запустить PowerShell для отрисовки рабочего стола.", "Could not start PowerShell to render the desktop.")))?;
    let mut next_check = Instant::now() + Duration::from_secs(1);
    let mut generation = 0;
    let mut failed_wallpaper = None;
    let mut error_dialog = None;
    loop {
        if let Some(status) = child.try_wait()? {
            // Recover even if the renderer was terminated before its finally block.
            if cache.0.join("cursor-hidden").exists() {
                unsafe {
                    if MagInitialize() != 0 {
                        MagShowSystemCursor(1);
                        MagUninitialize();
                    }
                }
            }
            if status.success() || STOP.load(Ordering::SeqCst) {
                break;
            }
            let reason = take_error_detail(&renderer_error);
            return Err(format!(
                "{} ({status}).{reason}",
                tr("Ошибка отрисовки рабочего стола", "Desktop rendering error")
            )
            .into());
        }
        if STOP.load(Ordering::SeqCst) && !stop.exists() {
            fs::write(&stop, b"stop")?;
        }
        if !update.exists() && Instant::now() >= next_check {
            next_check = Instant::now() + Duration::from_secs(1);
            if let Ok(observed) = WallpaperSource::read() {
                if observed != source {
                    let slot = cache.0.join(format!("wallpaper-{generation}"));
                    match (|| -> Result<(), Box<dyn std::error::Error>> {
                        fs::create_dir_all(&slot)?;
                        let percent = blur_percent()?;
                        prepare_wallpaper(&observed.path, &slot, percent)?;
                        let staged = cache.0.join("wallpaper-staged");
                        fs::write(&staged, format!("{generation} {percent}"))?;
                        fs::rename(staged, &update)?;
                        Ok(())
                    })() {
                        Ok(()) => {
                            report(&format!("Wallpaper updated: {}", observed.path.display()));
                            failed_wallpaper = None;
                            source = observed;
                            generation = 1 - generation;
                        }
                        Err(error) => {
                            report(&format!("Could not refresh wallpaper: {error}"));
                            if cfg!(feature = "portable")
                                && failed_wallpaper.as_ref() != Some(&observed)
                                && error_dialog
                                    .as_ref()
                                    .is_none_or(thread::JoinHandle::is_finished)
                            {
                                let message = format!(
                                    "{}\n\n{error}",
                                    tr(
                                        "Не удалось обновить обои.",
                                        "Could not refresh the wallpaper."
                                    )
                                );
                                error_dialog = Some(thread::spawn(move || alert(&message)));
                                failed_wallpaper = Some(observed);
                            }
                        }
                    }
                }
            }
        }
        thread::sleep(Duration::from_millis(30));
    }
    Ok(())
}
fn report(message: &str) {
    use std::io::Write;
    eprintln!("{message}");
    if let Some(path) = env::var_os("BLUR_LOG") {
        if let Ok(mut file) = fs::OpenOptions::new().create(true).append(true).open(path) {
            let _ = writeln!(
                file,
                "[{:?}] rust pid={} {message}",
                std::time::SystemTime::now(),
                std::process::id()
            );
        }
    }
}

fn project_dir() -> io::Result<PathBuf> {
    let exe = env::current_exe()?;
    let bin = exe.parent().unwrap();
    let project = bin
        .ancestors()
        .find(|p| p.file_name() == Some(std::ffi::OsStr::new("target")))
        .and_then(|p| p.parent())
        .unwrap_or(bin);
    Ok(project.to_owned())
}

#[cfg(feature = "portable")]
#[link(name = "advapi32")]
extern "system" {
    fn RegGetValueW(
        key: isize,
        subkey: *const u16,
        value: *const u16,
        flags: u32,
        kind: *mut u32,
        data: *mut c_void,
        size: *mut u32,
    ) -> i32;
}

#[cfg(feature = "portable")]
fn portable_blur_percent() -> io::Result<Option<u8>> {
    const CURRENT_USER: isize = 0x8000_0001u32 as i32 as isize;
    const REG_DWORD_ONLY: u32 = 0x10;
    let wide = |text: &str| text.encode_utf16().chain(Some(0)).collect::<Vec<_>>();
    let subkey = wide(r"Software\Desktop Blur");
    let value = wide("BlurIntensity");
    let mut percent = 0u32;
    let mut size = std::mem::size_of::<u32>() as u32;
    let status = unsafe {
        RegGetValueW(
            CURRENT_USER,
            subkey.as_ptr(),
            value.as_ptr(),
            REG_DWORD_ONLY,
            std::ptr::null_mut(),
            (&mut percent as *mut u32).cast(),
            &mut size,
        )
    };
    match status {
        0 => Ok(u8::try_from(percent).ok().filter(|n| (1..=100).contains(n))),
        2 | 3 => Ok(None),
        code => Err(io::Error::from_raw_os_error(code)),
    }
}

fn blur_percent() -> io::Result<u8> {
    #[cfg(feature = "portable")]
    if let Some(percent) = portable_blur_percent()? {
        return Ok(percent);
    }
    let path = project_dir()?.join("blur-intensity.txt");
    let value = match fs::read_to_string(&path) {
        Ok(value) => value,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(25),
        Err(e) => return Err(e),
    };
    value
        .trim_start_matches(char::from_u32(0xfeff).unwrap())
        .trim()
        .parse::<u8>()
        .ok()
        .filter(|n| (1..=100).contains(n))
        .ok_or_else(|| {
            io::Error::new(
                io::ErrorKind::InvalidData,
                format!(
                    "{}\n{}",
                    tr(
                        "Укажи целое число от 1 до 100 в файле настроек.",
                        "Enter a whole number from 1 to 100 in the settings file."
                    ),
                    path.display()
                ),
            )
        })
}
fn setup_log() -> io::Result<PathBuf> {
    let dir = project_dir()?.join("logs");
    fs::create_dir_all(&dir)?;
    let stamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let path = dir.join(format!("desktop-blur-{stamp}-{}.log", std::process::id()));
    fs::File::create(&path)?;
    env::set_var("BLUR_LOG", &path);
    Ok(path)
}
#[link(name = "kernel32")]
extern "system" {
    fn CreateMutexW(attr: *mut c_void, owner: i32, name: *const u16) -> isize;
    fn GetLastError() -> u32;
}
#[link(name = "user32")]
extern "system" {
    fn MessageBoxW(h: isize, message: *const u16, caption: *const u16, flags: u32) -> i32;
}
fn alert(message: &str) {
    let title: Vec<_> = "Desktop Blur".encode_utf16().chain(Some(0)).collect();
    let text: Vec<_> = message.encode_utf16().chain(Some(0)).collect();
    unsafe {
        MessageBoxW(0, text.as_ptr(), title.as_ptr(), 0x40);
    }
}
fn preview_worker() -> io::Result<()> {
    use std::io::{Read, Write};
    let read_source = |name| fs::read(env::var_os(name).ok_or(io::ErrorKind::NotFound)?);
    let small = read_source("BLUR_SMALL")?;
    let full = read_source("BLUR_CLEAN")?;
    let mut input = io::stdin().lock();
    let mut output = io::stdout().lock();
    let mut cmd = [0u8];
    let mut image = Vec::new();
    while input.read(&mut cmd)? != 0 {
        let n = cmd[0];
        if !(1..=200).contains(&n) {
            return Err(io::ErrorKind::InvalidData.into());
        }
        image.clear();
        image.extend_from_slice(if n > 100 { &full } else { &small });
        blur::filter(&mut image, (n - 1) % 100 + 1)?;
        output.write_all(&(image.len() as u32).to_le_bytes())?;
        output.write_all(&image)?;
        output.flush()?;
    }
    Ok(())
}
fn main() {
    if env::args().nth(1).as_deref() == Some("--preview-worker") {
        if preview_worker().is_err() {
            std::process::exit(1);
        }
        return;
    }
    let mutex_name: Vec<_> = r"Local\DesktopBlurTray"
        .encode_utf16()
        .chain(Some(0))
        .collect();
    let handle = unsafe { CreateMutexW(std::ptr::null_mut(), 0, mutex_name.as_ptr()) };
    if handle == 0 {
        alert(tr(
            "Не удалось запустить Desktop Blur.",
            "Could not start Desktop Blur.",
        ));
        return;
    }
    if unsafe { GetLastError() } == 183 {
        alert(tr(
            "Desktop Blur уже запущен. Управление доступно в трее.",
            "Desktop Blur is already running. Use its icon in the system tray.",
        ));
        return;
    }
    if cfg!(feature = "portable") {
        env::remove_var("BLUR_LOG");
    } else {
        match setup_log() {
            Ok(path) => report(&format!("Log: {}", path.display())),
            Err(e) => eprintln!("Cannot create log: {e}"),
        }
    }
    if let Err(e) = run() {
        report(&format!("ERROR: {e}"));
        if cfg!(feature = "portable") {
            alert(&format!(
                "{}\n\n{e}",
                tr("Ошибка Desktop Blur.", "Desktop Blur error.")
            ));
        }
        std::process::exit(1);
    }
}
