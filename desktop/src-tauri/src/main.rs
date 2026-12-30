#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod dialogs;
mod downloads;
#[cfg(feature = "drive")]
mod drive;
mod profiles;

use dialogs::{ask_where_to_save, show_message};
use profiles::{
    evaluate_navigation, is_bundled_ui_url, may_open_in_browser, plan_switch, random_hex,
    write_owner_only, NavigationDecision, ProfileStore, RemoteProfileRecord, ServerMode,
    ServerProfile, SwitchPlan,
};
use rfd::MessageLevel;
use serde::Serialize;
use std::fs::{self, File, OpenOptions, TryLockError};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream, ToSocketAddrs};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tauri::menu::{Menu, MenuBuilder, MenuItemBuilder, SubmenuBuilder};
use tauri::{AppHandle, Manager, RunEvent, State, WebviewWindowBuilder};
use url::Url;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

const MENU_SWITCH_SERVER: &str = "switch_server";
const MENU_RELOAD_VIEW: &str = "reload_view";
const MENU_SHOW_DATA_FOLDER: &str = "show_data_folder";
const MENU_BACKUP_NOW: &str = "backup_now";
const LOCAL_START_TIMEOUT: Duration = Duration::from_secs(60);

// Exit statuses of lib/rapport/leftover_server.rb, which decides whether this
// app may use the Local Workspace and says why not.
const WORKSPACE_HELD: i32 = 75;
const WORKSPACE_IN_USE: i32 = 76;
const WORKSPACE_UNSURE: i32 = 77;
// The same sentence as Rapport::ServerLock::IN_USE.
const WORKSPACE_IN_USE_MESSAGE: &str = "Rapport is already open with this workspace. Use that window, or quit it and then try again here.";
// scripts/desktop-version.sh reads this from the finished program without running it.
const BUILT_FROM: &str = concat!("Rapport ", env!("CARGO_PKG_VERSION"), " (commit ", env!("RAPPORT_COMMIT"), ")");
const NO_TIME_ZONES: &str = "Rapport needs this computer's list of time zones, which is missing. Install the package tzdata, then press Retry.";

struct RuntimeState {
    store: ProfileStore,
    child: Option<LocalProcess>,
    /// Held while this copy of the app uses the Local Workspace.
    workspace_lock: Option<File>,
    /// Port of the bundled local server this app started, once it is listening.
    local_port: Option<u16>,
    /// The origin the webview last reached successfully.
    active_origin: Option<String>,
    /// Bumped on every switch; background work from an older switch gives up.
    generation: u64,
    status_message: String,
    last_error: Option<String>,
    bundled_ui_base: String,
}

#[derive(Clone)]
struct AppState {
    runtime: Arc<Mutex<RuntimeState>>,
    config_path: PathBuf,
    app_data_dir: PathBuf,
}

#[derive(Debug, Clone, Serialize)]
struct DesktopStateSnapshot {
    profiles: Vec<ServerProfile>,
    /// Saved servers whose address is no longer accepted.
    rejected_profiles: Vec<RemoteProfileRecord>,
    /// The person has still to choose a server: show the list, open nothing.
    choice_pending: bool,
    active_profile_id: String,
    active_profile: ServerProfile,
    active_origin: Option<String>,
    local_running: bool,
    status_message: String,
    last_error: Option<String>,
}

impl AppState {
    // A failed disk write must leave the current profile and navigation policy intact.
    fn edit_store<T>(
        &self,
        edit: impl FnOnce(&mut ProfileStore) -> Result<T, String>,
    ) -> Result<T, String> {
        let mut rt = self.runtime.lock().expect("runtime mutex poisoned");
        rt.store.change_and_save(&self.config_path, edit)
    }

    fn snapshot(&self) -> DesktopStateSnapshot {
        let rt = self.runtime.lock().expect("runtime mutex poisoned");
        let active_profile = rt.store.active_profile();
        DesktopStateSnapshot {
            profiles: rt.store.all_profiles(),
            rejected_profiles: rt.store.rejected_profiles.clone(),
            choice_pending: rt.store.choice_pending,
            active_profile_id: active_profile.id.clone(),
            active_profile,
            active_origin: rt.active_origin.clone(),
            local_running: rt.local_port.is_some(),
            status_message: rt.status_message.clone(),
            last_error: rt.last_error.clone(),
        }
    }

    fn bundled_ui_url(&self, query: Option<&str>) -> Url {
        let base = self
            .runtime
            .lock()
            .map(|rt| rt.bundled_ui_base.clone())
            .unwrap_or_else(|_| default_bundled_ui_base().to_string());
        let trimmed = base.trim_end_matches('/');
        let full = match query {
            Some(q) if !q.is_empty() => format!("{trimmed}/index.html?{q}"),
            _ => format!("{trimmed}/index.html"),
        };
        Url::parse(&full).expect("valid bundled UI URL")
    }
}

fn default_bundled_ui_base() -> &'static str {
    if cfg!(target_os = "windows") {
        "http://tauri.localhost"
    } else {
        "tauri://localhost"
    }
}

// ---------------------------------------------------------------------------
// Local Rapport server (bundled portable Ruby + Rails)
// ---------------------------------------------------------------------------

fn pick_free_port() -> Result<u16, String> {
    let listener = TcpListener::bind("127.0.0.1:0").map_err(|e| format!("bind failed: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| format!("local_addr failed: {e}"))?
        .port();
    Ok(port)
}

fn load_or_create_secret(app_data_dir: &Path) -> Result<String, String> {
    let secret_path = app_data_dir.join("secret_key_base");
    if let Ok(existing) = fs::read_to_string(&secret_path) {
        let trimmed = existing.trim();
        if trimmed.len() >= 64 {
            return Ok(trimmed.to_string());
        }
    }
    let hex = random_hex::<64>();
    let tmp_path = app_data_dir.join(format!("secret_key_base.{}.tmp", random_hex::<6>()));
    write_owner_only(
        &tmp_path,
        &secret_path,
        &hex,
        "secret_key_base",
        "secret_key_base",
    )?;
    Ok(hex)
}

fn resolve_ruby_and_app(resource_dir: &Path) -> Result<(PathBuf, PathBuf), String> {
    let base = resource_dir.join("resources");
    let ruby_bin = if cfg!(target_os = "windows") {
        base.join("ruby").join("bin").join("ruby.exe")
    } else {
        base.join("ruby").join("bin").join("ruby")
    };
    let app_dir = base.join("app");

    if !ruby_bin.exists() {
        return Err(format!(
            "Bundled Ruby runtime not found at {}",
            ruby_bin.display()
        ));
    }
    if !app_dir.join("bin").join("rails").exists() {
        return Err(format!(
            "Bundled Rapport app not found at {}",
            app_dir.display()
        ));
    }
    Ok((ruby_bin, app_dir))
}

fn configure_rails_cmd(
    cmd: &mut Command,
    ruby_bin: &Path,
    app_dir: &Path,
    data_dir: &Path,
    tmp_dir: &Path,
    secret_key_base: &str,
    port: u16,
) {
    let ruby_bin_dir = ruby_bin.parent().unwrap_or_else(|| Path::new(""));
    let existing_path = std::env::var_os("PATH").unwrap_or_default();
    let mut path_entries = vec![ruby_bin_dir.to_path_buf()];
    path_entries.extend(std::env::split_paths(&existing_path));
    if let Ok(joined) = std::env::join_paths(path_entries) {
        cmd.env("PATH", joined);
    }

    let bootsnap_dir = tmp_dir.join("bootsnap");
    let _ = fs::create_dir_all(&bootsnap_dir);

    cmd.current_dir(app_dir)
        .env("RAILS_ENV", "production")
        .env("RACK_ENV", "production")
        .env("RAPPORT_DATA", data_dir)
        .env("SECRET_KEY_BASE", secret_key_base)
        .env("RAPPORT_ASSUME_SSL", "false")
        .env("RAPPORT_HOSTS", "127.0.0.1,localhost")
        .env("RAILS_SERVE_STATIC_FILES", "true")
        .env("RAILS_LOG_TO_STDOUT", "true")
        .env("PORT", port.to_string())
        .env("BUNDLE_GEMFILE", app_dir.join("Gemfile"))
        .env("BUNDLE_PATH", app_dir.join("vendor").join("bundle"))
        .env("BUNDLE_DEPLOYMENT", "true")
        .env("BUNDLE_WITHOUT", "development:test")
        .env("TMPDIR", tmp_dir)
        .env("TEMP", tmp_dir)
        .env("TMP", tmp_dir)
        .env("BOOTSNAP_CACHE_DIR", bootsnap_dir)
        .env("PIDFILE", tmp_dir.join("server.pid"))
        .env_remove("GEM_HOME")
        .env_remove("GEM_PATH")
        .env_remove("RUBYOPT");

    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);
}

/// Builds the Puma command for the Local Workspace, with Solid Queue running
/// inside Puma so webhook deliveries, Link deliveries, and daily events run.
fn build_puma_command(
    ruby_bin: &Path,
    app_dir: &Path,
    data_dir: &Path,
    tmp_dir: &Path,
    secret_key_base: &str,
    port: u16,
) -> Command {
    let mut cmd = Command::new(ruby_bin);
    // Invoke Puma directly instead of `bin/rails server` so
    // Rails::Server#create_tmp_directories never attempts to mkdir
    // inside the read-only .app bundle (Errno::EROFS on macOS).
    cmd.arg("-rbundler/setup")
        .arg("-e")
        .arg("load Gem.bin_path('puma', 'puma')")
        .arg("--")
        .arg("-C")
        .arg("config/puma.rb")
        .arg("-b")
        .arg(format!("tcp://127.0.0.1:{port}"))
        .arg("-e")
        .arg("production")
        .arg("--pidfile")
        .arg(tmp_dir.join("server.pid"));
    configure_rails_cmd(
        &mut cmd,
        ruby_bin,
        app_dir,
        data_dir,
        tmp_dir,
        secret_key_base,
        port,
    );
    // The server stops itself when this pipe closes, so it never outlives the
    // app (lib/puma/plugin/stop_with_app.rb).
    cmd.env("SOLID_QUEUE_IN_PUMA", "1")
        .env("RAPPORT_STOP_WITH_APP", "1")
        .stdin(Stdio::piped());
    cmd
}

/// Builds the check that no earlier server still uses the Local Workspace.
fn build_leftover_check_command(ruby_bin: &Path, app_dir: &Path, data_dir: &Path) -> Command {
    let mut cmd = Command::new(ruby_bin);
    cmd.arg("lib/rapport/leftover_server.rb")
        .current_dir(app_dir)
        .env("RAPPORT_DATA", data_dir)
        .env_remove("GEM_HOME")
        .env_remove("GEM_PATH")
        .env_remove("RUBYOPT")
        // Its output would have the command lines of other programs.
        .env_remove("RAPPORT_CHECK_FULL")
        .stderr(Stdio::piped());

    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);
    cmd
}

/// Builds the `bin/rapport backup` command against the Local Workspace's data
/// folder. Safe while the local server is running (uses SQLite `VACUUM INTO`).
fn build_backup_command(
    ruby_bin: &Path,
    app_dir: &Path,
    data_dir: &Path,
    tmp_dir: &Path,
    secret_key_base: &str,
    dest_path: &Path,
) -> Command {
    let mut cmd = Command::new(ruby_bin);
    cmd.arg("bin/rapport")
        .arg("backup")
        .arg(dest_path)
        .arg("--force");
    configure_rails_cmd(
        &mut cmd,
        ruby_bin,
        app_dir,
        data_dir,
        tmp_dir,
        secret_key_base,
        0,
    );
    cmd.env("RAPPORT_LOCAL", "1");
    cmd
}

fn default_backup_filename() -> String {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    format!("rapport-backup-{secs}.tar.gz")
}

fn build_open_folder_command(path: &Path) -> Command {
    #[cfg(target_os = "macos")]
    {
        let mut cmd = Command::new("open");
        cmd.arg(path);
        cmd
    }
    #[cfg(target_os = "linux")]
    {
        let mut cmd = Command::new("xdg-open");
        cmd.arg(path);
        cmd
    }
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new("explorer");
        cmd.arg(path).creation_flags(CREATE_NO_WINDOW);
        cmd
    }
}

fn open_folder(path: &Path) {
    let _ = fs::create_dir_all(path);
    let _ = build_open_folder_command(path).spawn();
}

/// The save panel's heading, and what is added to the message at the end, so
/// nobody takes a backup of the Local Workspace for one of their server.
fn backup_words(open: &ServerProfile) -> (String, String) {
    let heading = "Back up Local Workspace";
    match open.mode {
        ServerMode::Local => (heading.into(), String::new()),
        ServerMode::Remote => (
            format!("{heading} (not the server “{}”)", open.name),
            format!("\n\nThis backup does not include the server “{}”.", open.name),
        ),
    }
}

/// Whether anything was ever kept in the Local Workspace's data folder. A
/// folder that cannot be read counts, so the backup itself says what is wrong.
fn local_workspace_exists(data_dir: &Path) -> bool {
    match fs::read_dir(data_dir) {
        // Finder leaves a .DS_Store in a folder it has shown.
        Ok(mut files) => files.any(|file| {
            file.map_or(true, |f| !f.file_name().to_string_lossy().starts_with('.'))
        }),
        Err(err) => err.kind() != std::io::ErrorKind::NotFound,
    }
}

fn nothing_to_back_up(open: &ServerProfile) -> String {
    let nothing = "There is no Local Workspace on this computer yet, so there is nothing to back up.";
    match open.mode {
        ServerMode::Local => nothing.into(),
        ServerMode::Remote => format!("{nothing} This does not back up the server “{}”.", open.name),
    }
}

fn run_local_backup(handle: AppHandle, state: AppState) {
    let open = state.snapshot().active_profile;
    if !local_workspace_exists(&state.app_data_dir.join("data")) {
        show_message(&handle, MessageLevel::Info, "Nothing to back up", &nothing_to_back_up(&open));
        return;
    }
    let (heading, left_out) = backup_words(&open);
    thread::spawn(move || {
        let Some(dest_path) = ask_where_to_save(
            &handle,
            &heading,
            &default_backup_filename(),
            ("Backup archive", &["tar.gz", "gz"]),
        ) else {
            return;
        };

        let result = (|| -> Result<(), String> {
            let resource_dir = handle.path().resource_dir().map_err(|e| e.to_string())?;
            let (ruby_bin, app_dir) = resolve_ruby_and_app(&resource_dir)?;
            let data_dir = state.app_data_dir.join("data");
            let tmp_dir = state.app_data_dir.join("tmp");
            fs::create_dir_all(&data_dir).map_err(|e| format!("Could not prepare data folder: {e}"))?;
            fs::create_dir_all(&tmp_dir).map_err(|e| format!("Could not prepare temp folder: {e}"))?;
            let secret = load_or_create_secret(&state.app_data_dir)?;

            let output = build_backup_command(
                &ruby_bin,
                &app_dir,
                &data_dir,
                &tmp_dir,
                &secret,
                &dest_path,
            )
            .output()
            .map_err(|e| format!("Failed launching backup command: {e}"))?;

            if output.status.success() {
                Ok(())
            } else {
                let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
                let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
                let detail = if !stderr.is_empty() {
                    stderr
                } else if !stdout.is_empty() {
                    stdout
                } else {
                    format!("exit status {}", output.status)
                };
                Err(detail)
            }
        })();

        match result {
            Ok(()) => show_message(
                &handle,
                MessageLevel::Info,
                "Backup complete",
                &format!("Your Local Workspace was saved to {}{left_out}", dest_path.display()),
            ),
            Err(err) => show_message(
                &handle,
                MessageLevel::Error,
                "Backup failed",
                &format!("Your Local Workspace was not backed up: {err}"),
            ),
        }
    });
}

fn check_health(port: u16) -> bool {
    let addr = format!("127.0.0.1:{port}");
    let Ok(mut stream) =
        TcpStream::connect_timeout(&addr.parse().unwrap(), Duration::from_millis(250))
    else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(500)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(500)));
    let req = format!("GET /up HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n");
    if stream.write_all(req.as_bytes()).is_err() {
        return false;
    }
    let mut buf = [0u8; 128];
    if let Ok(n) = stream.read(&mut buf) {
        let head = String::from_utf8_lossy(&buf[..n]);
        return head.starts_with("HTTP/1.1 200") || head.starts_with("HTTP/1.0 200");
    }
    false
}

struct LocalProcess {
    child: Child,
    control: Option<PumaControl>,
}

// Windows has no SIGTERM. Let Puma stop its queue threads and release any
// unfinished claims before the desktop app exits or switches servers.
struct PumaControl {
    port: u16,
    token: String,
}

impl PumaControl {
    fn configure(cmd: &mut Command, server_port: u16) -> Result<Self, String> {
        let mut port = pick_free_port()?;
        while port == server_port {
            port = pick_free_port()?;
        }
        let token = random_hex::<24>();
        cmd.arg("--control-url")
            .arg(format!("tcp://127.0.0.1:{port}"))
            .arg("--control-token")
            .arg(&token);
        Ok(Self { port, token })
    }

    fn request_stop(&self) -> std::io::Result<()> {
        let addr = ([127, 0, 0, 1], self.port).into();
        let timeout = Duration::from_millis(500);
        let mut stream = TcpStream::connect_timeout(&addr, timeout)?;
        stream.set_write_timeout(Some(timeout))?;
        write!(
            stream,
            "GET /stop?token={} HTTP/1.1\r\nHost: 127.0.0.1:{}\r\nConnection: close\r\n\r\n",
            self.token, self.port
        )
    }
}

impl LocalProcess {
    fn stop(mut self) {
        if let Some(control) = self.control {
            if matches!(self.child.try_wait(), Ok(Some(_))) {
                return;
            }
            if control.request_stop().is_ok() {
                let deadline = Instant::now() + Duration::from_secs(10);
                while Instant::now() < deadline {
                    match self.child.try_wait() {
                        Ok(Some(_)) => return,
                        Ok(None) => thread::sleep(Duration::from_millis(50)),
                        Err(_) => break,
                    }
                }
            }
        }
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

// ---------------------------------------------------------------------------
// Remote servers
// ---------------------------------------------------------------------------

/// Checks that a remote origin answers before the webview goes there, so an
/// unreachable server shows Rapport's recovery screen instead of a blank
/// browser error page.
fn probe_remote_origin(origin: &str) -> Result<(), String> {
    let parsed = Url::parse(origin).map_err(|e| format!("The server URL is not valid: {e}."))?;
    let host = parsed
        .host_str()
        .ok_or_else(|| "The server URL has no hostname.".to_string())?;
    let port = parsed
        .port_or_known_default()
        .ok_or_else(|| "The server URL has no port.".to_string())?;

    // url keeps IPv6 hosts bracketed; the resolver wants them bare.
    let lookup_host = host.trim_start_matches('[').trim_end_matches(']');
    let addrs: Vec<_> = (lookup_host, port)
        .to_socket_addrs()
        .map_err(|e| format!("Could not look up {host}: {e}."))?
        .collect();
    if addrs.is_empty() {
        return Err(format!("No network address was found for {host}."));
    }

    let mut last_err = None;
    let mut connected = None;
    for addr in addrs {
        match TcpStream::connect_timeout(&addr, Duration::from_secs(5)) {
            Ok(stream) => {
                connected = Some(stream);
                break;
            }
            Err(e) => last_err = Some(e),
        }
    }

    let Some(mut stream) = connected else {
        let detail = last_err
            .map(|e| e.to_string())
            .unwrap_or_else(|| "connection failed".to_string());
        return Err(format!("Could not reach {origin} ({detail})."));
    };

    // Plain http (localhost, private LAN, or Tailscale): confirm an HTTP server
    // answers. For https the TLS handshake happens in the webview; a TCP
    // connect is enough to tell "offline" from "online".
    if parsed.scheme() == "http" {
        let _ = stream.set_read_timeout(Some(Duration::from_secs(3)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(3)));
        let host_header = match parsed.port() {
            Some(p) => format!("{host}:{p}"),
            None => host.to_string(),
        };
        let req = format!("GET /up HTTP/1.1\r\nHost: {host_header}\r\nConnection: close\r\n\r\n");
        if let Err(e) = stream.write_all(req.as_bytes()) {
            return Err(format!(
                "Connected to {origin}, but the request failed: {e}."
            ));
        }
        let mut buf = [0u8; 64];
        match stream.read(&mut buf) {
            Ok(n) if n > 0 => {
                if !String::from_utf8_lossy(&buf[..n]).starts_with("HTTP/") {
                    return Err(format!("{origin} did not answer as a web server."));
                }
            }
            Ok(_) => return Err(format!("{origin} closed the connection without answering.")),
            Err(e) => return Err(format!("{origin} did not answer in time: {e}.")),
        }
    }

    Ok(())
}

fn open_external_url(url: &Url) {
    if !may_open_in_browser(url) {
        return;
    }

    // The URL is one argument to the opener, never part of a shell string.
    #[cfg(target_os = "macos")]
    {
        let _ = Command::new("open").arg(url.as_str()).spawn();
    }
    #[cfg(target_os = "linux")]
    {
        let _ = Command::new("xdg-open").arg(url.as_str()).spawn();
    }
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new("rundll32");
        cmd.args(["url.dll,FileProtocolHandler", url.as_str()])
            .creation_flags(CREATE_NO_WINDOW);
        let _ = cmd.spawn();
    }
}

// ---------------------------------------------------------------------------
// Webview helpers
// ---------------------------------------------------------------------------

fn js_string(s: &str) -> String {
    serde_json::to_string(s).unwrap_or_else(|_| "\"\"".to_string())
}

fn update_window_title(handle: &AppHandle, profile: &ServerProfile) {
    if let Some(win) = handle.get_webview_window("main") {
        let title = match profile.mode {
            ServerMode::Local => "Rapport".to_string(),
            ServerMode::Remote => format!("Rapport — {}", profile.name),
        };
        let _ = win.set_title(&title);
    }
}

fn navigate_webview(handle: &AppHandle, url: &Url) {
    if let Some(win) = handle.get_webview_window("main") {
        let _ = win.navigate(url.clone());
    }
}

/// Status and errors are drawn by the bundled UI. If the webview is showing a
/// server page, go back to the bundled UI; on load it reads the state and
/// shows the latest status or error itself.
fn show_in_bundled_ui(handle: &AppHandle, state: &AppState, js: &str) {
    let Some(win) = handle.get_webview_window("main") else {
        return;
    };
    let on_bundled_ui = win.url().map(|u| is_bundled_ui_url(&u)).unwrap_or(false);
    if on_bundled_ui {
        let _ = win.eval(js);
    } else {
        let _ = win.navigate(state.bundled_ui_url(None));
    }
}

fn push_status(handle: &AppHandle, state: &AppState, generation: u64, message: &str) {
    let app = handle.clone();
    let st = state.clone();
    let msg = message.to_string();
    let _ = handle.run_on_main_thread(move || {
        let mut rt = st.runtime.lock().expect("runtime mutex poisoned");
        if rt.generation != generation {
            return;
        }
        rt.status_message = msg.clone();
        drop(rt);
        show_in_bundled_ui(
            &app,
            &st,
            &format!("window.__setStatus?.({})", js_string(&msg)),
        );
    });
}

impl RuntimeState {
    // A switch can interrupt either db:prepare or Puma startup.
    fn cancel_pending(&mut self) {
        self.generation = self.generation.wrapping_add(1);
        if self.local_port.is_none() {
            self.stop_local();
        }
    }

    fn stop_local(&mut self) {
        self.local_port = None;
        if let Some(child) = self.child.take() {
            child.stop();
        }
        // Not only closed: a program being started at this moment has a copy.
        if let Some(lock) = self.workspace_lock.take() {
            let _ = lock.unlock();
        }
    }
}

/// Lets one copy of the app at a time use the Local Workspace. The system
/// releases the lock when the app ends, however it ends.
fn lock_workspace(app_data_dir: &Path) -> Result<File, String> {
    let path = app_data_dir.join("local-workspace.lock");
    let failed = |e| format!("Could not lock {}: {e}", path.display());
    // Windows locks only a file opened for reading or writing, not for append.
    let file = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(&path)
        .map_err(failed)?;
    match file.try_lock() {
        Ok(()) => Ok(file),
        Err(TryLockError::WouldBlock) => Err(WORKSPACE_IN_USE_MESSAGE.into()),
        Err(TryLockError::Error(e)) => Err(failed(e)),
    }
}

fn activate_profile(handle: AppHandle, state: AppState, target: ServerProfile) {
    update_window_title(&handle, &target);
    let (generation, local_port, initial_status) = {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        rt.cancel_pending();
        let local_port = rt.local_port;
        rt.active_origin = None;
        if target.mode == ServerMode::Remote {
            rt.stop_local();
        }
        rt.last_error = None;
        let status = match &target.url {
            Some(origin) => format!("Connecting to {origin}…"),
            None => "Starting Local Workspace…".into(),
        };
        rt.status_message = status.clone();
        (rt.generation, local_port, status)
    };
    show_in_bundled_ui(
        &handle,
        &state,
        &format!("window.__setStatus?.({})", js_string(&initial_status)),
    );
    thread::spawn(move || {
        // The navigation guard needs the runtime lock even while /up is slow.
        let healthy = target.mode == ServerMode::Local && local_port.is_some_and(check_health);
        let result = plan_switch(local_port, &target, healthy).and_then(|plan| match plan {
            SwitchPlan::ReuseLocal { port, origin } => Ok((Some(port), origin)),
            SwitchPlan::StartLocal => start_local(&handle, &state, generation)
                .map(|port| (Some(port), format!("http://127.0.0.1:{port}"))),
            SwitchPlan::ConnectRemote { origin } => {
                probe_remote_origin(&origin)?;
                Ok((None, origin))
            }
        });

        // Serialize completion with native menu events and the switcher commands.
        let app = handle.clone();
        let _ = handle.run_on_main_thread(move || {
            let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
            if rt.generation != generation {
                return;
            }
            match result {
                Ok((port, origin)) => {
                    rt.local_port = port;
                    rt.active_origin = Some(origin.clone());
                    rt.status_message = format!("Connected to {}.", target.name);
                    drop(rt);
                    navigate_webview(&app, &Url::parse(&origin).expect("validated origin"));
                }
                Err(message) => {
                    rt.stop_local();
                    rt.last_error = Some(message.clone());
                    drop(rt);
                    show_in_bundled_ui(
                        &app,
                        &state,
                        &format!("window.__showError?.({})", js_string(&message)),
                    );
                }
            }
        });
    });
}

/// Whether one of these folders has the time zones, with the two lists that
/// Ruby's tzinfo needs beside them.
fn has_time_zones(folders: &[PathBuf]) -> bool {
    folders.iter().any(|folder| {
        folder.join("iso3166.tab").is_file()
            && ["zone1970.tab", "zone.tab"].iter().any(|list| folder.join(list).is_file())
    })
}

fn start_local(handle: &AppHandle, state: &AppState, generation: u64) -> Result<u16, String> {
    let app_data_dir = &state.app_data_dir;
    let resource_dir = handle.path().resource_dir().map_err(|e| e.to_string())?;
    let data_dir = app_data_dir.join("data");
    let tmp_dir = app_data_dir.join("tmp");
    let log_dir = app_data_dir.join("logs");
    for dir in [&data_dir, &tmp_dir, &log_dir] {
        fs::create_dir_all(dir)
            .map_err(|e| format!("Could not prepare {}: {e}", dir.display()))?;
    }
    let log_path = log_dir.join("desktop.log");
    if let Ok(mut log) = OpenOptions::new().create(true).append(true).open(&log_path) {
        let _ = writeln!(log, "{BUILT_FROM}");
    }
    let port = pick_free_port()?;
    let (ruby_bin, app_dir) = resolve_ruby_and_app(&resource_dir)?;
    let current = || {
        let rt = state.runtime.lock().expect("runtime mutex poisoned");
        if rt.generation != generation {
            return Err("Startup cancelled".to_string());
        }
        Ok(rt)
    };
    let secret = {
        let mut rt = current()?;
        rt.stop_local();
        rt.workspace_lock = Some(lock_workspace(app_data_dir)?);
        load_or_create_secret(app_data_dir)?
    };
    let logged = |mut cmd: Command| {
        if let Ok(f) = OpenOptions::new().create(true).append(true).open(&log_path) {
            if let Ok(f2) = f.try_clone() {
                cmd.stdout(Stdio::from(f)).stderr(Stdio::from(f2));
            }
        }
        cmd
    };
    let spawn_configured = |mut cmd: Command, control| -> Result<(), String> {
        // Publish the handle before a switch can advance the generation.
        let mut rt = current()?;
        let child = cmd.spawn().map_err(|e| format!("Failed launching Ruby: {e}"))?;
        rt.child = Some(LocalProcess { child, control });
        Ok(())
    };
    let poll = || {
        current()?
            .child
            .as_mut()
            .ok_or("Missing Ruby process")?
            .child
            .try_wait()
            .map_err(|e| e.to_string())
    };
    let run = |cmd: Command| -> Result<ExitStatus, String> {
        spawn_configured(cmd, None)?;
        loop {
            if let Some(status) = poll()? {
                return Ok(status);
            }
            thread::sleep(Duration::from_millis(100));
        }
    };

    // Before the database is touched: a server may still be using it.
    let status = run(build_leftover_check_command(&ruby_bin, &app_dir, &data_dir))?;
    if !status.success() {
        let mut said = String::new();
        if let Some(mut errors) = current()?.child.as_mut().and_then(|c| c.child.stderr.take()) {
            let _ = errors.read_to_string(&mut said);
        }
        return Err(match status.code() {
            Some(WORKSPACE_HELD | WORKSPACE_IN_USE | WORKSPACE_UNSURE) => said.trim().to_string(),
            _ => format!("Could not check whether this workspace is in use ({status}). Press Retry. {}", said.trim()),
        });
    }

    // Windows builds bring their own, and macOS always has them. An AppImage
    // cannot ask for the package as the .deb does.
    let folders = ["/usr/share/zoneinfo", "/usr/share/lib/zoneinfo", "/etc/zoneinfo"].map(PathBuf::from);
    if cfg!(target_os = "linux") && !has_time_zones(&folders) {
        return Err(NO_TIME_ZONES.into());
    }

    push_status(handle, state, generation, "Preparing local SQLite database…");
    let mut prep = Command::new(&ruby_bin);
    prep.args(["bin/rails", "db:prepare"]);
    configure_rails_cmd(
        &mut prep, &ruby_bin, &app_dir, &data_dir, &tmp_dir, &secret, port,
    );
    let status = run(logged(prep))?;
    if !status.success() {
        return Err(format!(
            "Database setup failed ({status}). See {}",
            log_path.display()
        ));
    }

    push_status(handle, state, generation, "Starting Rapport server…");
    let mut srv = build_puma_command(&ruby_bin, &app_dir, &data_dir, &tmp_dir, &secret, port);
    let control = if cfg!(windows) {
        Some(PumaControl::configure(&mut srv, port)?)
    } else {
        None
    };
    spawn_configured(logged(srv), control)?;
    let deadline = Instant::now() + LOCAL_START_TIMEOUT;
    while Instant::now() < deadline {
        if let Some(status) = poll()? {
            if status.code() == Some(WORKSPACE_IN_USE) {
                return Err(WORKSPACE_IN_USE_MESSAGE.into());
            }
            return Err(format!(
                "Rapport stopped during startup ({status}). See {}",
                log_path.display()
            ));
        }
        if check_health(port) {
            return Ok(port);
        }
        thread::sleep(Duration::from_millis(250));
    }
    Err(format!(
        "Timed out waiting for Rapport on port {port}. See {}",
        log_path.display()
    ))
}

fn build_menu(handle: &AppHandle) -> tauri::Result<Menu<tauri::Wry>> {
    let switch_item = MenuItemBuilder::with_id(MENU_SWITCH_SERVER, "Switch Server / Workspace…")
        .accelerator("CmdOrCtrl+Shift+S")
        .build(handle)?;
    let reload_item = MenuItemBuilder::with_id(MENU_RELOAD_VIEW, "Reload")
        .accelerator("CmdOrCtrl+R")
        .build(handle)?;
    let show_data_item =
        MenuItemBuilder::with_id(MENU_SHOW_DATA_FOLDER, "Show data folder").build(handle)?;
    let backup_item = MenuItemBuilder::with_id(MENU_BACKUP_NOW, "Back up now…").build(handle)?;

    let edit_menu = SubmenuBuilder::new(handle, "Edit")
        .undo()
        .redo()
        .separator()
        .cut()
        .copy()
        .paste()
        .select_all()
        .build()?;

    #[cfg(target_os = "macos")]
    {
        // "Version 0.5.4 (commit 1a2b3c4)"
        let commit = env!("RAPPORT_COMMIT");
        let about = tauri::menu::AboutMetadata {
            short_version: Some(env!("CARGO_PKG_VERSION").into()),
            version: Some(format!("commit {}", &commit[..commit.len().min(7)])),
            ..Default::default()
        };
        let app_menu = SubmenuBuilder::new(handle, "Rapport")
            .about(Some(about))
            .separator()
            .services()
            .separator()
            .hide()
            .hide_others()
            .show_all()
            .separator()
            .quit()
            .build()?;

        let workspace_menu = SubmenuBuilder::new(handle, "Workspace")
            .item(&switch_item)
            .item(&reload_item)
            .separator()
            .item(&show_data_item)
            .item(&backup_item)
            .separator()
            .close_window()
            .build()?;

        let window_menu = SubmenuBuilder::new(handle, "Window")
            .minimize()
            .maximize()
            .build()?;

        MenuBuilder::new(handle)
            .item(&app_menu)
            .item(&workspace_menu)
            .item(&edit_menu)
            .item(&window_menu)
            .build()
    }

    #[cfg(not(target_os = "macos"))]
    {
        let workspace_menu = SubmenuBuilder::new(handle, "Workspace")
            .item(&switch_item)
            .item(&reload_item)
            .separator()
            .item(&show_data_item)
            .item(&backup_item)
            .separator()
            .item(&tauri::menu::PredefinedMenuItem::quit(handle, None)?)
            .build()?;

        MenuBuilder::new(handle)
            .item(&workspace_menu)
            .item(&edit_menu)
            .build()
    }
}

// ---------------------------------------------------------------------------
// Commands for the bundled UI (capabilities/default.json grants them to local
// assets only; remote pages never get IPC)
// ---------------------------------------------------------------------------

#[tauri::command]
fn open_switcher(state: State<'_, AppState>) -> DesktopStateSnapshot {
    state
        .runtime
        .lock()
        .expect("runtime mutex poisoned")
        .cancel_pending();
    state.snapshot()
}

#[tauri::command]
fn get_desktop_state(state: State<'_, AppState>) -> DesktopStateSnapshot {
    state.snapshot()
}

#[tauri::command]
fn connect_profile(
    handle: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<DesktopStateSnapshot, String> {
    let target = state.edit_store(|store| store.select_profile(&id))?;
    activate_profile(handle, state.inner().clone(), target);
    Ok(state.snapshot())
}

#[tauri::command]
fn retry_active(handle: AppHandle, state: State<'_, AppState>) -> DesktopStateSnapshot {
    let target = {
        let rt = state.runtime.lock().expect("runtime mutex poisoned");
        rt.store.startup_profile()
    };
    if let Some(target) = target {
        activate_profile(handle, state.inner().clone(), target);
    }
    state.snapshot()
}

#[tauri::command]
fn add_remote_profile(
    state: State<'_, AppState>,
    name: String,
    url: String,
) -> Result<DesktopStateSnapshot, String> {
    state.edit_store(|store| store.add_remote(&name, &url))?;
    Ok(state.snapshot())
}

#[tauri::command]
fn update_remote_profile(
    state: State<'_, AppState>,
    id: String,
    name: String,
    url: String,
) -> Result<DesktopStateSnapshot, String> {
    let updated = state.edit_store(|store| store.update_remote(&id, &name, &url))?;
    {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        if rt.store.active_profile_id == updated.id {
            // The old origin is no longer trusted; connecting again probes the new one.
            rt.cancel_pending();
            rt.active_origin = None;
        }
    }
    Ok(state.snapshot())
}

#[tauri::command]
fn remove_remote_profile(
    handle: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<DesktopStateSnapshot, String> {
    let was_active = state.edit_store(|store| store.remove_remote(&id))?;
    let fallback_profile = {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        if was_active {
            rt.cancel_pending();
            rt.active_origin = None;
        }
        rt.store.active_profile()
    };
    if was_active {
        update_window_title(&handle, &fallback_profile);
    }
    Ok(state.snapshot())
}

fn main() {
    let app = tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            open_switcher,
            get_desktop_state,
            connect_profile,
            retry_active,
            add_remote_profile,
            update_remote_profile,
            remove_remote_profile,
        ])
        .setup(move |app| {
            let handle = app.handle().clone();

            let app_data_dir = handle.path().app_data_dir()?;
            let app_config_dir = handle.path().app_config_dir()?;
            fs::create_dir_all(&app_config_dir)?;

            let config_path = app_config_dir.join("server-profiles.json");
            let store = ProfileStore::load(&config_path);
            let startup_profile = store.startup_profile();

            let runtime = Arc::new(Mutex::new(RuntimeState {
                store,
                local_port: None,
                child: None,
                workspace_lock: None,
                active_origin: None,
                generation: 0,
                status_message: "Starting Rapport…".to_string(),
                last_error: None,
                bundled_ui_base: default_bundled_ui_base().to_string(),
            }));

            let state = AppState {
                runtime: Arc::clone(&runtime),
                config_path,
                app_data_dir,
            };

            app.manage(state.clone());
            app.set_menu(build_menu(&handle)?)?;

            // The window is created here, not from tauri.conf.json
            // ("create": false), so the navigation guard is in place before
            // the first page loads.
            let win_cfg = app
                .config()
                .app
                .windows
                .iter()
                .find(|w| w.label == "main")
                .cloned()
                .ok_or("missing main window configuration")?;

            let runtime_for_nav = Arc::clone(&runtime);
            let window = WebviewWindowBuilder::from_config(&handle, &win_cfg)?
                .on_new_window(|url, _| {
                    open_external_url(&url);
                    tauri::webview::NewWindowResponse::Deny
                })
                .on_navigation(move |url| {
                    let allowed = runtime_for_nav
                        .lock()
                        .ok()
                        .and_then(|rt| rt.active_origin.clone());
                    match evaluate_navigation(url, allowed.as_deref()) {
                        NavigationDecision::AllowInWebview => true,
                        NavigationDecision::OpenExternal => {
                            open_external_url(url);
                            false
                        }
                        NavigationDecision::Block => false,
                    }
                })
                .on_download({
                    let downloads = downloads::Downloads::default();
                    move |webview, event| downloads.handle(webview.app_handle(), event)
                })
                .build()?;

            // Record the bundled UI origin Tauri uses on this platform.
            if let Ok(initial_url) = window.url() {
                if is_bundled_ui_url(&initial_url) {
                    if let Some(host) = initial_url.host_str() {
                        let scheme = initial_url.scheme();
                        let base = match initial_url.port() {
                            Some(p) => format!("{scheme}://{host}:{p}"),
                            None => format!("{scheme}://{host}"),
                        };
                        if let Ok(mut rt) = runtime.lock() {
                            rt.bundled_ui_base = base;
                        }
                    }
                }
            }

            let state_for_menu = state.clone();
            app.on_menu_event(move |app_handle, event| match event.id().as_ref() {
                MENU_SWITCH_SERVER => {
                    state_for_menu
                        .runtime
                        .lock()
                        .expect("runtime mutex poisoned")
                        .cancel_pending();
                    let switcher_url = state_for_menu.bundled_ui_url(Some("view=switcher"));
                    navigate_webview(app_handle, &switcher_url);
                }
                MENU_RELOAD_VIEW => {
                    if let Some(win) = app_handle.get_webview_window("main") {
                        let _ = win.eval("window.location.reload();");
                    }
                }
                MENU_SHOW_DATA_FOLDER => {
                    open_folder(&state_for_menu.app_data_dir.join("data"));
                }
                MENU_BACKUP_NOW => {
                    run_local_backup(app_handle.clone(), state_for_menu.clone());
                }
                _ => {}
            });

            #[cfg(feature = "drive")]
            drive::start(handle.clone());

            // With the server in use refused, the person chooses what to open.
            if let Some(profile) = startup_profile {
                activate_profile(handle, state, profile);
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building Rapport desktop application");

    app.run(move |app_handle, event| {
        if let RunEvent::Exit = event {
            let state = app_handle.state::<AppState>();
            let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
            rt.cancel_pending();
            rt.stop_local();
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;
    use std::ffi::OsString;

    fn env_map(cmd: &Command) -> HashMap<OsString, Option<OsString>> {
        cmd.get_envs()
            .map(|(k, v)| (k.to_os_string(), v.map(|val| val.to_os_string())))
            .collect()
    }

    #[test]
    fn the_leftover_check_never_shows_command_lines() {
        let cmd = build_leftover_check_command(Path::new("ruby"), Path::new("app"), Path::new("data"));
        assert_eq!(env_map(&cmd).get(&OsString::from("RAPPORT_CHECK_FULL")), Some(&None));
    }

    #[test]
    fn puma_control_stops_only_the_local_server_with_its_own_token() {
        let mut cmd = Command::new("ruby");
        let control = PumaControl::configure(&mut cmd, 4567).unwrap();
        let args: Vec<_> = cmd.get_args().map(|a| a.to_str().unwrap()).collect();
        assert_ne!(control.port, 4567);
        assert_eq!(args[0], "--control-url");
        assert_eq!(args[1], format!("tcp://127.0.0.1:{}", control.port));
        assert_eq!(args[2], "--control-token");
        assert_eq!(args[3], control.token);
        assert_eq!(control.token.len(), 48);

        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let control = PumaControl {
            port: listener.local_addr().unwrap().port(),
            ..control
        };
        control.request_stop().unwrap();
        let (mut socket, _) = listener.accept().unwrap();
        let mut request = String::new();
        socket.read_to_string(&mut request).unwrap();
        assert!(request.starts_with(&format!("GET /stop?token={} HTTP/1.1\r\n", control.token)));
    }

    #[test]
    fn puma_command_enables_solid_queue_in_puma() {
        let cmd = build_puma_command(
            Path::new("/opt/ruby/bin/ruby"),
            Path::new("/opt/app"),
            Path::new("/tmp/rapport-data"),
            Path::new("/tmp/rapport-tmp"),
            "test-secret-key-base",
            4567,
        );
        let envs = env_map(&cmd);
        assert_eq!(
            envs.get(&OsString::from("SOLID_QUEUE_IN_PUMA"))
                .and_then(|v| v.as_deref()),
            Some(std::ffi::OsStr::new("1"))
        );
        assert_eq!(
            envs.get(&OsString::from("RAILS_ENV"))
                .and_then(|v| v.as_deref()),
            Some(std::ffi::OsStr::new("production"))
        );
        assert_eq!(
            envs.get(&OsString::from("RAPPORT_DATA"))
                .and_then(|v| v.as_deref()),
            Some(std::ffi::OsStr::new("/tmp/rapport-data"))
        );
        assert_eq!(
            envs.get(&OsString::from("PORT")).and_then(|v| v.as_deref()),
            Some(std::ffi::OsStr::new("4567"))
        );
        let args: Vec<_> = cmd.get_args().map(|a| a.to_string_lossy().into_owned()).collect();
        assert!(args.iter().any(|a| a == "tcp://127.0.0.1:4567"));
        assert!(args.iter().any(|a| a == "config/puma.rb"));
        assert!(envs.contains_key(&OsString::from("RAPPORT_STOP_WITH_APP")));
    }

    #[test]
    fn missing_time_zones_are_noticed() {
        let dir = std::env::temp_dir().join(format!("rapport-zones-{}", rand::random::<u64>()));
        let folders = [dir.join("none"), dir.clone()];
        fs::create_dir_all(&dir).unwrap();
        assert!(!has_time_zones(&folders));
        fs::write(dir.join("zone.tab"), "").unwrap();
        assert!(!has_time_zones(&folders));
        fs::write(dir.join("iso3166.tab"), "").unwrap();
        assert!(has_time_zones(&folders));
        fs::remove_dir_all(&dir).unwrap();
        assert!(NO_TIME_ZONES.contains("tzdata"));
    }

    #[test]
    fn one_copy_of_the_app_uses_the_local_workspace() {
        let dir = std::env::temp_dir().join(format!("rapport-lock-{}", random_hex::<6>()));
        fs::create_dir_all(&dir).unwrap();
        let first = lock_workspace(&dir).unwrap();
        assert_eq!(lock_workspace(&dir).unwrap_err(), WORKSPACE_IN_USE_MESSAGE);
        first.unlock().unwrap();
        // Released, not only closed: a program another test starts has a copy.
        lock_workspace(&dir).unwrap().unlock().unwrap();
        // Two copies opened at the same moment.
        for _ in 0..200 {
            let start = Arc::new(std::sync::Barrier::new(2));
            let copies = [(); 2].map(|()| {
                let (dir, start) = (dir.clone(), Arc::clone(&start));
                thread::spawn(move || {
                    start.wait();
                    lock_workspace(&dir)
                })
            });
            // Both results are kept until the count, so neither lock is released.
            let results = copies.map(|copy| copy.join().unwrap());
            assert_eq!(results.iter().filter(|lock| lock.is_ok()).count(), 1);
            results.into_iter().flatten().for_each(|lock| lock.unlock().unwrap());
        }
        fs::remove_dir_all(dir).unwrap();
    }

    fn shop() -> ServerProfile {
        ServerProfile {
            id: "shop".into(),
            name: "Shop".into(),
            mode: ServerMode::Remote,
            url: Some("https://crm.example.test".into()),
        }
    }

    #[test]
    fn without_a_local_workspace_there_is_nothing_to_back_up() {
        let nothing = "There is no Local Workspace on this computer yet, so there is nothing to back up.";
        assert_eq!(nothing_to_back_up(&ServerProfile::local()), nothing);
        assert_eq!(
            nothing_to_back_up(&shop()),
            format!("{nothing} This does not back up the server “Shop”.")
        );

        let dir = std::env::temp_dir().join(format!("rapport-data-{}", random_hex::<6>()));
        assert!(!local_workspace_exists(&dir));
        fs::create_dir_all(&dir).unwrap();
        assert!(!local_workspace_exists(&dir));
        fs::write(dir.join(".DS_Store"), "").unwrap();
        assert!(!local_workspace_exists(&dir));
        // A folder that lost its database is a fault, and the backup says so.
        fs::write(dir.join("production_queue.sqlite3"), "").unwrap();
        assert!(local_workspace_exists(&dir));
        fs::remove_dir_all(&dir).unwrap();
        fs::write(&dir, "").unwrap(); // a file where the folder should be
        assert!(local_workspace_exists(&dir));
        fs::remove_file(dir).unwrap();
    }

    #[test]
    fn a_backup_says_which_workspace_it_saves() {
        let local = backup_words(&ServerProfile::local());
        assert_eq!(local, ("Back up Local Workspace".into(), String::new()));

        let (heading, left_out) = backup_words(&shop());
        assert_eq!(heading, "Back up Local Workspace (not the server “Shop”)");
        assert_eq!(left_out, "\n\nThis backup does not include the server “Shop”.");
    }

    #[test]
    fn backup_command_runs_rapport_backup_without_solid_queue() {
        let cmd = build_backup_command(
            Path::new("/opt/ruby/bin/ruby"),
            Path::new("/opt/app"),
            Path::new("/tmp/rapport-data"),
            Path::new("/tmp/rapport-tmp"),
            "test-secret-key-base",
            Path::new("/tmp/out.tar.gz"),
        );
        let args: Vec<_> = cmd.get_args().map(|a| a.to_string_lossy().into_owned()).collect();
        assert_eq!(args, vec!["bin/rapport", "backup", "/tmp/out.tar.gz", "--force"]);
        let envs = env_map(&cmd);
        assert!(!envs.contains_key(&OsString::from("SOLID_QUEUE_IN_PUMA")));
        assert_eq!(
            envs.get(&OsString::from("RAPPORT_LOCAL"))
                .and_then(|v| v.as_deref()),
            Some(std::ffi::OsStr::new("1"))
        );
        assert_eq!(
            envs.get(&OsString::from("RAPPORT_DATA"))
                .and_then(|v| v.as_deref()),
            Some(std::ffi::OsStr::new("/tmp/rapport-data"))
        );
    }

    #[test]
    fn open_folder_command_targets_platform_opener() {
        let target = Path::new("/tmp/rapport-data");
        let cmd = build_open_folder_command(target);
        let expected_prog = if cfg!(target_os = "macos") {
            "open"
        } else if cfg!(target_os = "windows") {
            "explorer"
        } else {
            "xdg-open"
        };
        assert_eq!(cmd.get_program(), expected_prog);
        let args: Vec<_> = cmd.get_args().collect();
        assert_eq!(args, vec![target.as_os_str()]);
    }

    #[cfg(unix)]
    #[test]
    fn cancelling_startup_reaps_child_but_keeps_a_ready_server() {
        let mut rt = RuntimeState {
            store: ProfileStore::default(),
            child: Some(LocalProcess {
                child: Command::new("sleep").arg("60").spawn().unwrap(),
                control: None,
            }),
            workspace_lock: None,
            local_port: Some(12345),
            active_origin: None,
            generation: 0,
            status_message: String::new(),
            last_error: None,
            bundled_ui_base: default_bundled_ui_base().into(),
        };
        rt.cancel_pending();
        assert!(rt.child.is_some());
        rt.local_port = None;
        rt.cancel_pending();
        assert!(rt.child.is_none());
        assert_eq!(rt.generation, 2);
    }

    #[test]
    fn probe_remote_origin_detects_reachable_and_unreachable_http_servers() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut req = [0u8; 256];
                let _ = stream.read(&mut req);
                let _ = stream.write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
            }
        });

        assert!(probe_remote_origin(&format!("http://127.0.0.1:{port}")).is_ok());
        let _ = server.join();

        let closed_port = pick_free_port().unwrap();
        assert!(probe_remote_origin(&format!("http://127.0.0.1:{closed_port}")).is_err());
    }

    #[test]
    fn probe_rejects_a_non_http_answer() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut req = [0u8; 256];
                let _ = stream.read(&mut req);
                let _ = stream.write_all(b"SSH-2.0-OpenSSH\r\n");
            }
        });
        assert!(probe_remote_origin(&format!("http://127.0.0.1:{port}")).is_err());
        let _ = server.join();
    }

    #[test]
    fn local_health_check_accepts_only_ok() {
        for (reply, expected) in [
            (&b"HTTP/1.1 200 OK\r\n\r\n"[..], true),
            (&b"HTTP/1.1 302 Found\r\n\r\n"[..], false),
            (&b"HTTP/1.1 503 Service Unavailable\r\n\r\n"[..], false),
        ] {
            let listener = TcpListener::bind("127.0.0.1:0").unwrap();
            let port = listener.local_addr().unwrap().port();
            let body = reply.to_vec();
            let server = thread::spawn(move || {
                if let Ok((mut stream, _)) = listener.accept() {
                    let mut req = [0u8; 256];
                    let _ = stream.read(&mut req);
                    let _ = stream.write_all(&body);
                }
            });
            assert_eq!(check_health(port), expected);
            let _ = server.join();
        }
        assert!(!check_health(pick_free_port().unwrap()));
    }
}
