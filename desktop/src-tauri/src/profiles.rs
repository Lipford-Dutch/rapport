use rand::RngCore;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Write;
use std::path::Path;
use url::Url;

pub const LOCAL_PROFILE_ID: &str = "local";
pub const LOCAL_PROFILE_NAME: &str = "Local Workspace";
const STORE_VERSION: u32 = 1;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ServerMode {
    Local,
    Remote,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ServerProfile {
    pub id: String,
    pub name: String,
    pub mode: ServerMode,
    pub url: Option<String>,
}

impl ServerProfile {
    pub fn local() -> Self {
        Self {
            id: LOCAL_PROFILE_ID.to_string(),
            name: LOCAL_PROFILE_NAME.to_string(),
            mode: ServerMode::Local,
            url: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RemoteProfileRecord {
    pub id: String,
    pub name: String,
    pub url: String,
}

impl From<&RemoteProfileRecord> for ServerProfile {
    fn from(rec: &RemoteProfileRecord) -> Self {
        Self {
            id: rec.id.clone(),
            name: rec.name.clone(),
            mode: ServerMode::Remote,
            url: Some(rec.url.clone()),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProfileStore {
    #[serde(default = "default_version")]
    pub version: u32,
    #[serde(default = "default_active_profile_id")]
    pub active_profile_id: String,
    #[serde(default)]
    pub remote_profiles: Vec<RemoteProfileRecord>,
}

fn default_version() -> u32 {
    STORE_VERSION
}

fn default_active_profile_id() -> String {
    LOCAL_PROFILE_ID.to_string()
}

impl Default for ProfileStore {
    fn default() -> Self {
        Self {
            version: STORE_VERSION,
            active_profile_id: LOCAL_PROFILE_ID.to_string(),
            remote_profiles: Vec::new(),
        }
    }
}

/// Extracts the host portion from an authority string (`host[:port]` or `[ipv6][:port]`).
fn authority_host(authority: &str) -> &str {
    if authority.starts_with('[') {
        if let Some(end) = authority.find(']') {
            return &authority[..=end];
        }
    }
    authority.split(':').next().unwrap_or_default()
}

/// Returns true when plain `http://` is permitted for `host`:
/// localhost, loopback (`127.0.0.0/8`, `[::1]`), private LAN ranges
/// (RFC 1918 `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, RFC 4193 `fc00::/7`),
/// and Tailscale (`100.64.0.0/10`, `*.ts.net`).
pub fn is_plain_http_allowed_host(host: &str) -> bool {
    let lower = host.to_ascii_lowercase();
    if lower == "localhost" {
        return true;
    }
    if let Some(prefix) = lower.strip_suffix(".ts.net") {
        if !prefix.is_empty() && !prefix.starts_with('.') && !prefix.ends_with('.') {
            return true;
        }
    }
    if let Ok(ip) = lower.parse::<std::net::Ipv4Addr>() {
        let octets = ip.octets();
        let is_tailscale_cgnat = octets[0] == 100 && (octets[1] & 0b1100_0000) == 64;
        return ip.is_loopback() || ip.is_private() || is_tailscale_cgnat;
    }
    if let Some(inner) = lower.strip_prefix('[').and_then(|s| s.strip_suffix(']')) {
        if let Ok(ip) = inner.parse::<std::net::Ipv6Addr>() {
            let is_ula = (ip.segments()[0] & 0xfe00) == 0xfc00;
            return ip.is_loopback() || is_ula;
        }
    }
    false
}

/// Validates and normalizes a remote Rapport server origin.
///
/// Rules:
/// - Must be an `https://` origin, OR `http://` for localhost, private LAN
///   ranges, or Tailscale (`100.64.0.0/10`, `*.ts.net`).
/// - Origin-only: no credentials (`user:pass@`), no non-root path, no query, no fragment.
/// - Normalized to canonical `scheme://host[:port]` without a trailing slash.
pub fn validate_and_normalize_origin(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Enter a server URL (for example, https://rapport.example.org).".to_string());
    }

    // Check the spelling before URL parsing folds away dot segments, treats
    // backslashes as separators, or expands numeric IPv4 aliases.
    let (_, authority) = trimmed
        .split_once("://")
        .ok_or("Enter a full server origin.")?;
    let authority = authority.strip_suffix('/').unwrap_or(authority);
    if authority.is_empty()
        || authority.contains(['/', '\\', '@'])
        || trimmed.contains(char::is_control)
    {
        return Err("Enter only the server origin, without credentials or a path.".into());
    }

    let parsed = Url::parse(trimmed).map_err(|_| {
        "Enter a valid URL starting with https:// (for example, https://rapport.example.org)."
            .to_string()
    })?;

    let scheme = parsed.scheme();
    if scheme != "https" && scheme != "http" {
        return Err(
            "Only https:// URLs (or http:// for localhost, private LAN, or Tailscale addresses) are allowed."
                .to_string(),
        );
    }

    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err(
            "Do not include a username or password in the server URL. Sign in on the server's login page instead."
                .to_string(),
        );
    }

    let host = parsed
        .host_str()
        .ok_or_else(|| "Server URL must include a hostname.".to_string())?;

    if host == "tauri.localhost" {
        return Err("This hostname is reserved for the desktop app.".into());
    }

    if scheme == "http" {
        let raw_host = authority_host(authority);
        if !is_plain_http_allowed_host(raw_host) || !is_plain_http_allowed_host(host) {
            return Err(
                "Public servers must use https:// (http:// is only allowed for localhost, private LAN ranges, or Tailscale)."
                    .to_string(),
            );
        }
    }

    if parsed.path() != "" && parsed.path() != "/" {
        return Err(
            "Enter the server origin only, without a path (for example, https://rapport.example.org)."
                .to_string(),
        );
    }

    if parsed.query().is_some() {
        return Err("Server URL must not include a query string.".to_string());
    }

    if parsed.fragment().is_some() {
        return Err("Server URL must not include a URL fragment (#...).".to_string());
    }

    // url::Url normalizes scheme and ASCII host to lowercase and omits default ports via port().
    let canonical = match parsed.port() {
        Some(port) => format!("{scheme}://{host}:{port}"),
        None => format!("{scheme}://{host}"),
    };

    Ok(canonical)
}

/// Extracts the canonical `scheme://host[:port]` origin from an http(s) URL.
pub fn canonical_http_origin(url: &Url) -> Option<String> {
    let scheme = url.scheme();
    if scheme != "http" && scheme != "https" {
        return None;
    }
    if !url.username().is_empty() || url.password().is_some() {
        return None;
    }
    let host = url.host_str()?;
    Some(match url.port() {
        Some(port) => format!("{scheme}://{host}:{port}"),
        None => format!("{scheme}://{host}"),
    })
}

/// Returns true if `url` is the app's own page, at the address Tauri serves it
/// on this system.
pub fn is_bundled_ui_url(url: &Url) -> bool {
    is_launcher_on(cfg!(windows), url)
}

/// Whether `url` is where Tauri serves the launcher on Windows, or on every
/// other system. That address never has a port or credentials.
fn is_launcher_on(windows: bool, url: &Url) -> bool {
    let launcher = if windows {
        ("http", "tauri.localhost")
    } else {
        ("tauri", "localhost")
    };
    (url.scheme(), url.host_str().unwrap_or_default()) == launcher
        && url.port().is_none()
        && url.username().is_empty()
        && url.password().is_none()
}

/// Whether `url` has the host name Tauri keeps for the launcher, on any system.
fn is_reserved_host(url: &Url) -> bool {
    url.host_str()
        .is_some_and(|host| host.trim_end_matches('.') == "tauri.localhost")
}

/// Whether `url` may open in the system browser: `http` or `https`, without a
/// user name or password, and not on the launcher's host name.
pub fn may_open_in_browser(url: &Url) -> bool {
    canonical_http_origin(url).is_some() && !is_reserved_host(url)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NavigationDecision {
    AllowInWebview,
    OpenExternal,
    Block,
}

/// Decides whether the main webview may navigate to `target`.
///
/// - The launcher's address on this system is always allowed so the launcher/switcher works.
///   Any other address on its host name is blocked.
/// - `http`/`https` URLs without embedded credentials matching `allowed_app_origin`
///   stay inside the webview.
/// - Other `http`/`https` URLs without embedded credentials open in the system browser.
/// - All other schemes (`javascript:`, `file:`, `data:`, `ftp:`, etc.) or URLs with
///   embedded credentials are blocked.
pub fn evaluate_navigation(target: &Url, allowed_app_origin: Option<&str>) -> NavigationDecision {
    if is_bundled_ui_url(target) {
        return NavigationDecision::AllowInWebview;
    }
    if is_reserved_host(target) {
        return NavigationDecision::Block;
    }

    let Some(target_origin) = canonical_http_origin(target) else {
        return NavigationDecision::Block;
    };

    if let Some(allowed) = allowed_app_origin {
        if target_origin == allowed {
            return NavigationDecision::AllowInWebview;
        }
    }

    NavigationDecision::OpenExternal
}

/// `N` random bytes as lowercase hex.
pub fn random_hex<const N: usize>() -> String {
    let mut bytes = [0u8; N];
    rand::thread_rng().fill_bytes(&mut bytes);
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Writes `contents` to a new owner-only file at `tmp_path`, then renames it
/// over `path`. `new_file` and `what` name the file in error messages.
pub fn write_owner_only(
    tmp_path: &Path,
    path: &Path,
    contents: &str,
    new_file: &str,
    what: &str,
) -> Result<(), String> {
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = options
        .open(tmp_path)
        .map_err(|e| format!("failed creating {new_file}: {e}"))?;
    file.write_all(contents.as_bytes())
        .map_err(|e| format!("failed writing {what}: {e}"))?;
    drop(file);
    fs::rename(tmp_path, path).map_err(|e| format!("failed saving {what}: {e}"))
}

fn generate_profile_id() -> String {
    format!("remote-{}", random_hex::<8>())
}

fn normalize_profile_name(raw_name: &str, canonical_origin: &str) -> String {
    let trimmed = raw_name.trim();
    if !trimmed.is_empty() {
        return trimmed.to_string();
    }
    Url::parse(canonical_origin)
        .ok()
        .and_then(|u| {
            u.host_str().map(|host| match u.port() {
                Some(port) => format!("{host}:{port}"),
                None => host.to_string(),
            })
        })
        .unwrap_or_else(|| canonical_origin.to_string())
}

impl ProfileStore {
    pub fn load(path: &Path) -> Self {
        let Ok(raw) = fs::read_to_string(path) else {
            return Self::default();
        };
        let Ok(mut store) = serde_json::from_str::<Self>(&raw) else {
            return Self::default();
        };

        // Sanitize loaded remote profiles: drop invalid URLs or reserved/empty IDs.
        let mut seen_ids = std::collections::HashSet::new();
        let mut seen_urls = std::collections::HashSet::new();
        let mut valid_remotes = Vec::new();

        for rec in store.remote_profiles.drain(..) {
            let id = rec.id.trim().to_string();
            if id.is_empty() || id == LOCAL_PROFILE_ID || !seen_ids.insert(id.clone()) {
                continue;
            }
            let Ok(canonical_url) = validate_and_normalize_origin(&rec.url) else {
                continue;
            };
            if !seen_urls.insert(canonical_url.clone()) {
                continue;
            }
            let name = normalize_profile_name(&rec.name, &canonical_url);
            valid_remotes.push(RemoteProfileRecord {
                id,
                name,
                url: canonical_url,
            });
        }
        store.remote_profiles = valid_remotes;
        store.version = STORE_VERSION;

        // Guarantee active_profile_id refers to an existing profile, else fall back to Local.
        if store.active_profile_id != LOCAL_PROFILE_ID
            && !store
                .remote_profiles
                .iter()
                .any(|p| p.id == store.active_profile_id)
        {
            store.active_profile_id = LOCAL_PROFILE_ID.to_string();
        }

        store
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("failed creating config directory: {e}"))?;
        }
        let json = serde_json::to_string_pretty(self)
            .map_err(|e| format!("failed serializing server profiles: {e}"))?;
        let tmp_path = path.with_extension(generate_profile_id());
        write_owner_only(
            &tmp_path,
            path,
            &json,
            "server profiles file",
            "server profiles",
        )
    }

    pub fn all_profiles(&self) -> Vec<ServerProfile> {
        let mut list = Vec::with_capacity(1 + self.remote_profiles.len());
        list.push(ServerProfile::local());
        list.extend(self.remote_profiles.iter().map(ServerProfile::from));
        list
    }

    pub fn find_profile(&self, id: &str) -> Option<ServerProfile> {
        if id == LOCAL_PROFILE_ID {
            return Some(ServerProfile::local());
        }
        self.remote_profiles
            .iter()
            .find(|p| p.id == id)
            .map(ServerProfile::from)
    }

    pub fn active_profile(&self) -> ServerProfile {
        self.find_profile(&self.active_profile_id)
            .unwrap_or_else(ServerProfile::local)
    }

    pub fn select_profile(&mut self, id: &str) -> Result<ServerProfile, String> {
        let profile = self
            .find_profile(id)
            .ok_or_else(|| format!("Server profile '{id}' was not found."))?;
        self.active_profile_id = profile.id.clone();
        Ok(profile)
    }

    pub fn add_remote(&mut self, name: &str, raw_url: &str) -> Result<ServerProfile, String> {
        let canonical_url = validate_and_normalize_origin(raw_url)?;
        if self.remote_profiles.iter().any(|p| p.url == canonical_url) {
            return Err(format!("A profile for {canonical_url} already exists."));
        }
        let clean_name = normalize_profile_name(name, &canonical_url);
        let rec = RemoteProfileRecord {
            id: generate_profile_id(),
            name: clean_name,
            url: canonical_url,
        };
        let profile = ServerProfile::from(&rec);
        self.remote_profiles.push(rec);
        Ok(profile)
    }

    pub fn update_remote(
        &mut self,
        id: &str,
        name: &str,
        raw_url: &str,
    ) -> Result<ServerProfile, String> {
        if id == LOCAL_PROFILE_ID {
            return Err("The built-in local workspace cannot be edited.".to_string());
        }
        let canonical_url = validate_and_normalize_origin(raw_url)?;
        if self
            .remote_profiles
            .iter()
            .any(|p| p.id != id && p.url == canonical_url)
        {
            return Err(format!("Another profile already uses {canonical_url}."));
        }
        let rec = self
            .remote_profiles
            .iter_mut()
            .find(|p| p.id == id)
            .ok_or_else(|| format!("Server profile '{id}' was not found."))?;
        rec.name = normalize_profile_name(name, &canonical_url);
        rec.url = canonical_url;
        Ok(ServerProfile::from(&*rec))
    }

    /// Removes a remote profile. Returns `Ok(true)` if the removed profile was active
    /// (in which case `active_profile_id` falls back to `local`).
    pub fn remove_remote(&mut self, id: &str) -> Result<bool, String> {
        if id == LOCAL_PROFILE_ID {
            return Err("The built-in local workspace cannot be removed.".to_string());
        }
        let before = self.remote_profiles.len();
        self.remote_profiles.retain(|p| p.id != id);
        if self.remote_profiles.len() == before {
            return Err(format!("Server profile '{id}' was not found."));
        }
        let was_active = self.active_profile_id == id;
        if was_active {
            self.active_profile_id = LOCAL_PROFILE_ID.to_string();
        }
        Ok(was_active)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SwitchPlan {
    /// Reuse the already-running local Rapport server on `port`.
    ReuseLocal { port: u16, origin: String },
    /// Start the bundled local Rapport server on loopback.
    StartLocal,
    /// Connect to the remote origin.
    ConnectRemote { origin: String },
}

/// Computes the lifecycle transition for activating `target`.
pub fn plan_switch(
    local_port: Option<u16>,
    target: &ServerProfile,
    local_is_healthy: bool,
) -> Result<SwitchPlan, String> {
    match target.mode {
        ServerMode::Local => {
            if let Some(port) = local_port {
                if local_is_healthy {
                    return Ok(SwitchPlan::ReuseLocal {
                        port,
                        origin: format!("http://127.0.0.1:{port}"),
                    });
                }
            }
            Ok(SwitchPlan::StartLocal)
        }
        ServerMode::Remote => {
            let raw = target
                .url
                .as_deref()
                .ok_or_else(|| "Remote profile is missing a server URL.".to_string())?;
            let origin = validate_and_normalize_origin(raw)?;
            Ok(SwitchPlan::ConnectRemote { origin })
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;

    fn temp_config_path(label: &str) -> std::path::PathBuf {
        let suffix = random_hex::<6>();
        env::temp_dir()
            .join(format!("rapport-desktop-test-{label}-{suffix}"))
            .join("server-profiles.json")
    }

    #[test]
    fn default_store_selects_local_workspace() {
        let path = temp_config_path("missing");
        let store = ProfileStore::load(&path);
        assert_eq!(store.active_profile_id, LOCAL_PROFILE_ID);
        let active = store.active_profile();
        assert_eq!(active.id, LOCAL_PROFILE_ID);
        assert_eq!(active.name, LOCAL_PROFILE_NAME);
        assert_eq!(active.mode, ServerMode::Local);
        assert_eq!(active.url, None);
        assert_eq!(store.all_profiles().len(), 1);
    }

    #[test]
    fn validates_and_normalizes_origins() {
        assert_eq!(
            validate_and_normalize_origin("https://rapport.example.org").unwrap(),
            "https://rapport.example.org"
        );
        assert_eq!(
            validate_and_normalize_origin("  HTTPS://Rapport.Example.ORG/  ").unwrap(),
            "https://rapport.example.org"
        );
        assert_eq!(
            validate_and_normalize_origin("https://rapport.example.org:443/").unwrap(),
            "https://rapport.example.org"
        );
        assert_eq!(
            validate_and_normalize_origin("https://rapport.example.org:8443/").unwrap(),
            "https://rapport.example.org:8443"
        );
        assert_eq!(
            validate_and_normalize_origin("http://localhost:3000/").unwrap(),
            "http://localhost:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://127.0.0.1:3000").unwrap(),
            "http://127.0.0.1:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://localhost:80").unwrap(),
            "http://localhost"
        );
        assert_eq!(
            validate_and_normalize_origin("http://[::1]:3000/").unwrap(),
            "http://[::1]:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://10.0.0.5:3000").unwrap(),
            "http://10.0.0.5:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://172.16.0.10:3000").unwrap(),
            "http://172.16.0.10:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://172.31.255.1").unwrap(),
            "http://172.31.255.1"
        );
        assert_eq!(
            validate_and_normalize_origin("http://192.168.1.50:3000").unwrap(),
            "http://192.168.1.50:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://100.64.0.1:3000").unwrap(),
            "http://100.64.0.1:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://100.127.255.254:3000").unwrap(),
            "http://100.127.255.254:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://crm.tail1234.ts.net:3000/").unwrap(),
            "http://crm.tail1234.ts.net:3000"
        );
        assert_eq!(
            validate_and_normalize_origin("http://[fd7a:115c:a1e0::1]:3000").unwrap(),
            "http://[fd7a:115c:a1e0::1]:3000"
        );
    }

    #[test]
    fn rejects_invalid_or_unsafe_urls() {
        let bad = [
            "",
            "   ",
            "rapport.example.org",
            "http://rapport.example.org",
            "http://8.8.8.8:3000",
            "http://172.15.255.254:3000",
            "http://172.32.0.1:3000",
            "http://100.63.255.255:3000",
            "http://100.128.0.1:3000",
            "http://169.254.169.254",
            "http://ts.net",
            "http://.ts.net",
            "http://evil-ts.net",
            "javascript:alert(1)",
            "file:///etc/passwd",
            "data:text/html,<script>alert(1)</script>",
            "ftp://rapport.example.org",
            "tauri://localhost",
            "https://user:pass@rapport.example.org",
            "https://user@rapport.example.org",
            "https://rapport.example.org/deals",
            "https://rapport.example.org/contacts/1",
            "https://rapport.example.org/?next=/deals",
            "https://rapport.example.org/#section",
            "http://localhost:3000/deals",
            "http://127.0.0.1:3000?a=1",
        ];
        for input in bad {
            assert!(
                validate_and_normalize_origin(input).is_err(),
                "expected '{input}' to be rejected"
            );
        }
    }

    #[test]
    fn persistence_round_trip_and_crud() {
        let path = temp_config_path("crud");
        let mut store = ProfileStore::default();

        let added = store
            .add_remote("Team CRM", "https://rapport.example.org/")
            .unwrap();
        assert_eq!(added.name, "Team CRM");
        assert_eq!(added.url.as_deref(), Some("https://rapport.example.org"));
        assert_eq!(added.mode, ServerMode::Remote);

        // Duplicate origin is rejected.
        assert!(store
            .add_remote("Duplicate", "https://RAPPORT.EXAMPLE.ORG")
            .is_err());

        // Blank name falls back to hostname.
        let dev = store.add_remote("   ", "http://localhost:3000").unwrap();
        assert_eq!(dev.name, "localhost:3000");

        // Select remote profile and save.
        store.select_profile(&added.id).unwrap();
        store.save(&path).unwrap();

        // Reload from disk.
        let mut reloaded = ProfileStore::load(&path);
        assert_eq!(reloaded.active_profile_id, added.id);
        assert_eq!(reloaded.all_profiles().len(), 3);
        assert_eq!(
            reloaded.active_profile().url.as_deref(),
            Some("https://rapport.example.org")
        );

        // Edit remote profile.
        let updated = reloaded
            .update_remote(
                &added.id,
                "Team CRM (prod)",
                "https://rapport.example.org:8443",
            )
            .unwrap();
        assert_eq!(updated.name, "Team CRM (prod)");
        assert_eq!(
            updated.url.as_deref(),
            Some("https://rapport.example.org:8443")
        );

        // Built-in local profile cannot be edited or removed.
        assert!(reloaded
            .update_remote(LOCAL_PROFILE_ID, "Renamed", "https://example.com")
            .is_err());
        assert!(reloaded.remove_remote(LOCAL_PROFILE_ID).is_err());

        // Removing the active remote profile falls back to Local Workspace.
        let was_active = reloaded.remove_remote(&added.id).unwrap();
        assert!(was_active);
        assert_eq!(reloaded.active_profile_id, LOCAL_PROFILE_ID);
        assert_eq!(reloaded.active_profile().mode, ServerMode::Local);

        // Cleanup temp dir.
        if let Some(parent) = path.parent() {
            let _ = fs::remove_dir_all(parent);
        }
    }

    #[test]
    fn corrupt_or_invalid_persisted_file_falls_back_safely() {
        let path = temp_config_path("corrupt");
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, "{ not valid json").unwrap();
        let store = ProfileStore::load(&path);
        assert_eq!(store.active_profile_id, LOCAL_PROFILE_ID);
        assert!(store.remote_profiles.is_empty());

        // Valid JSON with an unsafe URL and dangling active_profile_id.
        fs::write(
            &path,
            r#"{
                "version": 1,
                "active_profile_id": "remote-bad",
                "remote_profiles": [
                    {"id": "remote-bad", "name": "Bad", "url": "javascript:alert(1)"},
                    {"id": "remote-good", "name": "Good", "url": "https://rapport.example.org/"}
                ]
            }"#,
        )
        .unwrap();
        let sanitized = ProfileStore::load(&path);
        assert_eq!(sanitized.active_profile_id, LOCAL_PROFILE_ID);
        assert_eq!(sanitized.remote_profiles.len(), 1);
        assert_eq!(
            sanitized.remote_profiles[0].url,
            "https://rapport.example.org"
        );

        if let Some(parent) = path.parent() {
            let _ = fs::remove_dir_all(parent);
        }
    }

    /// The app's own page, as Tauri serves it on this system.
    const LAUNCHER_PAGE: &str = if cfg!(windows) {
        "http://tauri.localhost/index.html?view=switcher"
    } else {
        "tauri://localhost/index.html?view=switcher"
    };

    #[test]
    fn the_launcher_has_one_address_on_each_system() {
        for (input, on_windows, elsewhere) in [
            ("tauri://localhost/index.html", false, true),
            ("http://tauri.localhost/index.html", true, false),
            ("https://tauri.localhost/index.html", false, false),
            ("http://tauri.localhost:8080/index.html", false, false),
            ("https://tauri.localhost:8443/", false, false),
            ("http://tauri.localhost./", false, false),
            ("http://user@tauri.localhost/", false, false),
            ("http://user:pw@tauri.localhost/", false, false),
            ("tauri://localhost:1/", false, false),
            ("tauri://user@localhost/", false, false),
            ("tauri://tauri.localhost/", false, false),
            ("http://localhost/", false, false),
        ] {
            let url = Url::parse(input).unwrap();
            assert_eq!(is_launcher_on(true, &url), on_windows, "{input}");
            assert_eq!(is_launcher_on(false, &url), elsewhere, "{input}");
        }
        assert!(is_bundled_ui_url(&Url::parse(LAUNCHER_PAGE).unwrap()));
    }

    #[test]
    fn any_other_address_like_the_launchers_opens_nowhere() {
        let other_system = if cfg!(windows) {
            "tauri://localhost/x"
        } else {
            "http://tauri.localhost/x"
        };
        for input in [
            other_system,
            "https://tauri.localhost/x",
            "http://tauri.localhost:8080/",
            "https://TAURI.localhost./",
        ] {
            let url = Url::parse(input).unwrap();
            let own_origin = canonical_http_origin(&url);
            for active in [None, Some("https://app.example.org"), own_origin.as_deref()] {
                assert_eq!(
                    evaluate_navigation(&url, active),
                    NavigationDecision::Block,
                    "{input}"
                );
            }
            assert!(!may_open_in_browser(&url), "{input}");
        }
        for (input, opens) in [
            ("https://example.org/a?b=1", true),
            ("http://127.0.0.1:4000/", true),
            ("https://user@example.org/", false),
            ("mailto:sam@example.org", false),
            ("file:///etc/passwd", false),
        ] {
            let url = Url::parse(input).unwrap();
            assert_eq!(may_open_in_browser(&url), opens, "{input}");
        }
    }

    #[test]
    fn navigation_policy_enforces_active_origin_and_opens_external() {
        let allowed = Some("https://rapport.example.org");

        assert_eq!(
            evaluate_navigation(&Url::parse(LAUNCHER_PAGE).unwrap(), allowed),
            NavigationDecision::AllowInWebview
        );
        assert_eq!(
            evaluate_navigation(
                &Url::parse("https://rapport.example.org/deals/42").unwrap(),
                allowed
            ),
            NavigationDecision::AllowInWebview
        );
        assert_eq!(
            evaluate_navigation(
                &Url::parse("https://github.com/Lipford-Dutch/rapport").unwrap(),
                allowed
            ),
            NavigationDecision::OpenExternal
        );
        assert_eq!(
            evaluate_navigation(
                &Url::parse("http://rapport.example.org/").unwrap(),
                allowed
            ),
            NavigationDecision::OpenExternal
        );
        assert_eq!(
            evaluate_navigation(&Url::parse("javascript:alert(1)").unwrap(), allowed),
            NavigationDecision::Block
        );
        assert_eq!(
            evaluate_navigation(&Url::parse("file:///etc/passwd").unwrap(), allowed),
            NavigationDecision::Block
        );
        assert_eq!(
            evaluate_navigation(
                &Url::parse("https://user:pass@rapport.example.org/").unwrap(),
                allowed
            ),
            NavigationDecision::Block
        );
    }

    #[test]
    fn switch_plan_transitions() {
        let local = ServerProfile::local();
        let remote = ServerProfile {
            id: "remote-1".to_string(),
            name: "Team CRM".to_string(),
            mode: ServerMode::Remote,
            url: Some("https://rapport.example.org".to_string()),
        };

        // Initial launch to local: starts local server.
        let empty: Option<u16> = None;
        assert_eq!(
            plan_switch(empty, &local, false).unwrap(),
            SwitchPlan::StartLocal
        );

        // Local running -> Remote: connects to remote.
        let running_local = Some(41234);
        assert_eq!(
            plan_switch(running_local, &remote, true).unwrap(),
            SwitchPlan::ConnectRemote {
                origin: "https://rapport.example.org".to_string(),
            }
        );

        // Local running -> Local healthy: reuses existing local server.
        assert_eq!(
            plan_switch(running_local, &local, true).unwrap(),
            SwitchPlan::ReuseLocal {
                port: 41234,
                origin: "http://127.0.0.1:41234".to_string(),
            }
        );

        // Remote -> Local: starts local server.
        let on_remote = None;
        assert_eq!(
            plan_switch(on_remote, &local, false).unwrap(),
            SwitchPlan::StartLocal
        );
    }

    #[cfg(unix)]
    #[test]
    fn saved_profile_file_is_owner_only() {
        use std::os::unix::fs::PermissionsExt;
        let path = temp_config_path("perms");
        let mut store = ProfileStore::default();
        store
            .add_remote("Team CRM", "https://rapport.example.org")
            .unwrap();
        store.save(&path).unwrap();
        let mode = fs::metadata(&path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600);
        if let Some(parent) = path.parent() {
            let _ = fs::remove_dir_all(parent);
        }
    }

    #[test]
    fn navigation_without_active_origin_keeps_only_bundled_ui() {
        assert_eq!(
            evaluate_navigation(&Url::parse(LAUNCHER_PAGE).unwrap(), None),
            NavigationDecision::AllowInWebview
        );
        assert_eq!(
            evaluate_navigation(&Url::parse("http://127.0.0.1:3000/").unwrap(), None),
            NavigationDecision::OpenExternal
        );
        assert_eq!(
            evaluate_navigation(&Url::parse("data:text/html,hi").unwrap(), None),
            NavigationDecision::Block
        );
        assert_eq!(
            evaluate_navigation(&Url::parse("ftp://rapport.example.org/").unwrap(), None),
            NavigationDecision::Block
        );
        // A different port on the same host is a different origin.
        assert_eq!(
            evaluate_navigation(
                &Url::parse("http://127.0.0.1:3001/").unwrap(),
                Some("http://127.0.0.1:3000")
            ),
            NavigationDecision::OpenExternal
        );
        // The bundled UI host is only trusted on its own scheme/host pair.
        assert_eq!(
            evaluate_navigation(&Url::parse("https://localhost/").unwrap(), None),
            NavigationDecision::OpenExternal
        );
    }

    #[test]
    fn switch_plan_remote_to_remote_and_errors() {
        let other = ServerProfile {
            id: "remote-2".to_string(),
            name: "Other".to_string(),
            mode: ServerMode::Remote,
            url: Some("https://team.example.net:8443/".to_string()),
        };
        let on_remote = None;
        assert_eq!(
            plan_switch(on_remote, &other, false).unwrap(),
            SwitchPlan::ConnectRemote {
                origin: "https://team.example.net:8443".to_string(),
            }
        );

        // Local port recorded but unhealthy: start a fresh local server.
        let stale_local = Some(41234);
        assert_eq!(
            plan_switch(stale_local, &ServerProfile::local(), false).unwrap(),
            SwitchPlan::StartLocal
        );

        let missing_url = ServerProfile {
            url: None,
            ..other.clone()
        };
        assert!(plan_switch(on_remote, &missing_url, false).is_err());

        let unsafe_url = ServerProfile {
            url: Some("javascript:alert(1)".to_string()),
            ..other
        };
        assert!(plan_switch(on_remote, &unsafe_url, false).is_err());
    }

    #[test]
    fn rejects_disguised_paths_and_reserved_origins() {
        for input in [
            "https://example.org/a/..",
            "https://example.org/%2e",
            "https://@example.org",
            "https://tauri.localhost",
            "http://127.1",
            "http://2130706433",
        ] {
            assert!(validate_and_normalize_origin(input).is_err(), "{input}");
        }
        for input in [
            "tauri://user@localhost",
            "https://user@tauri.localhost",
            "tauri://localhost:123",
            "about:blank",
        ] {
            assert_eq!(
                evaluate_navigation(&Url::parse(input).unwrap(), None),
                NavigationDecision::Block
            );
        }
    }
}
