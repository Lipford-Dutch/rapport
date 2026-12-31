//! How the desktop app prepares, starts and stops the Rapport it bundles: a
//! Ruby of its own and the Rails app.

use goc_desktop::{
    create_private_dir, random_hex, write_private, Launch, LocalServer, Preparation, Resources,
    StartContext, StopMethod,
};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Duration;

const RUBY: &str = if cfg!(windows) {
    "resources/ruby/bin/ruby.exe"
} else {
    "resources/ruby/bin/ruby"
};
/// The data folder as Rapport knows it, in the app's own.
pub const DATA: &str = "data";
const SECRET: &str = "secret_key_base";

const NO_TIME_ZONES: &str = "Rapport needs this computer's list of time zones, which is missing. Install the package tzdata, then press Retry.";

/// Whether one of these folders has the time zones, with the two lists that
/// Ruby's tzinfo needs beside them.
fn has_time_zones(folders: &[PathBuf]) -> bool {
    folders.iter().any(|folder| {
        folder.join("iso3166.tab").is_file()
            && ["zone1970.tab", "zone.tab"]
                .iter()
                .any(|list| folder.join(list).is_file())
    })
}

pub struct Rapport;

impl LocalServer for Rapport {
    /// Checks that no other server uses the workspace, then makes the database,
    /// or brings one from an older version up to date.
    fn prepare(&self, ctx: &StartContext) -> Result<Option<Preparation>, String> {
        let folders = [
            "/usr/share/zoneinfo",
            "/usr/share/lib/zoneinfo",
            "/etc/zoneinfo",
        ]
        .map(PathBuf::from);
        if cfg!(target_os = "linux") && !has_time_zones(&folders) {
            return Err(NO_TIME_ZONES.into());
        }
        let mut command = Rails::of(ctx.resources, ctx.data_dir)?.command(ctx.port);
        command.arg("bin/desktop-prepare");
        let timeout = Duration::from_secs(10 * 60);
        Ok(Some(Preparation::new(command, timeout)))
    }

    fn launch(&self, ctx: &StartContext) -> Result<Launch, String> {
        let rails = Rails::of(ctx.resources, ctx.data_dir)?;
        Ok(Launch::new(rails.puma(ctx.port), "/"))
    }

    fn health_path(&self) -> &str {
        "/up"
    }

    /// Puma finishes its requests and hands back unfinished jobs. The input
    /// closes too when the app crashes or is force quit, so the server never
    /// outlives it (lib/puma/plugin/stop_with_app.rb).
    fn stop_method(&self) -> StopMethod {
        // Idle took 0.2–1.1 s and a busy job 5–6 s. Closing during startup
        // took 10.3–14.3 s on Linux, 10.1–12.2 on Mac and 2.4–6.2 on Windows.
        StopMethod::CloseInput(Duration::from_secs(10))
    }
}

/// Where the bundled app and its data are, and its secret.
pub struct Rails {
    ruby: PathBuf,
    app: PathBuf,
    data: PathBuf,
    tmp: PathBuf,
    secret: String,
}

impl Rails {
    pub fn of(resources: &Resources, data_dir: &Path) -> Result<Self, String> {
        let rails = Self {
            ruby: resources.file(RUBY)?,
            app: resources.dir.join("resources").join("app"),
            data: data_dir.join(DATA),
            tmp: data_dir.join("tmp"),
            secret: secret(&data_dir.join(SECRET))?,
        };
        for dir in [&rails.data, &rails.tmp, &rails.bootsnap()] {
            create_private_dir(dir)
                .map_err(|e| format!("Could not prepare the folder {}: {e}", dir.display()))?;
        }
        Ok(rails)
    }

    fn bootsnap(&self) -> PathBuf {
        self.tmp.join("bootsnap")
    }

    /// The bundled Ruby in the app's folder, with the settings every Rapport
    /// command needs. Nothing may be written in that folder: it is inside the
    /// installed app, and on a Mac that would break its signature.
    fn command(&self, port: u16) -> Command {
        let mut command = Command::new(&self.ruby);
        // Ruby's own folder first: its libraries are there on Windows.
        let path = std::env::var_os("PATH").unwrap_or_default();
        let bin = self.ruby.parent().map(Path::to_path_buf);
        if let Ok(path) = std::env::join_paths(bin.into_iter().chain(std::env::split_paths(&path)))
        {
            command.env("PATH", path);
        }
        command
            .current_dir(&self.app)
            .env("RAILS_ENV", "production")
            .env("RACK_ENV", "production")
            .env("RAPPORT_DATA", &self.data)
            .env("SECRET_KEY_BASE", &self.secret)
            .env("RAPPORT_ASSUME_SSL", "false")
            .env("RAPPORT_HOSTS", "127.0.0.1,localhost")
            .env("RAILS_SERVE_STATIC_FILES", "true")
            .env("RAILS_LOG_TO_STDOUT", "true")
            .env("PORT", port.to_string())
            .env("BUNDLE_GEMFILE", self.app.join("Gemfile"))
            .env("BUNDLE_PATH", self.app.join("vendor").join("bundle"))
            .env("BUNDLE_DEPLOYMENT", "true")
            .env("BUNDLE_WITHOUT", "development:test")
            .env("TMPDIR", &self.tmp)
            .env("TEMP", &self.tmp)
            .env("TMP", &self.tmp)
            .env("BOOTSNAP_CACHE_DIR", self.bootsnap())
            .env("PIDFILE", self.tmp.join("server.pid"))
            // Only for building the assets.
            .env_remove("SECRET_KEY_BASE_DUMMY")
            .env_remove("RAPPORT_CHECK_FULL")
            .env_remove("GEM_HOME")
            .env_remove("GEM_PATH")
            .env_remove("RUBYOPT");
        command
    }

    /// Puma itself, not `bin/rails server`, which makes folders in the app's.
    /// Background jobs run in it.
    fn puma(&self, port: u16) -> Command {
        let mut command = self.command(port);
        command
            .args(["-rbundler/setup", "-e", "load Gem.bin_path('puma', 'puma')"])
            .args(["--", "-C", "config/puma.rb", "-e", "production", "-b"])
            .arg(format!("tcp://127.0.0.1:{port}"))
            .arg("--pidfile")
            .arg(self.tmp.join("server.pid"))
            .env("SOLID_QUEUE_IN_PUMA", "1")
            .env("RAPPORT_STOP_WITH_APP", "1");
        command
    }

    /// Safe while the server runs: the database is copied by SQLite itself.
    pub fn backup(&self, to: &Path) -> Command {
        let mut command = self.command(0);
        command
            .args(["bin/rapport", "backup"])
            .arg(to)
            .arg("--force")
            .env("RAPPORT_LOCAL", "1");
        command
    }
}

/// The key that keeps people signed in. An installed copy has one already; a
/// new one is made only when there is none that can be used.
fn secret(path: &Path) -> Result<String, String> {
    if let Ok(saved) = fs::read_to_string(path) {
        let saved = saved.trim();
        if saved.len() >= 64 {
            return Ok(saved.into());
        }
    }
    let new = random_hex(64);
    write_private(path, new.as_bytes()).map_err(|e| format!("Could not save {SECRET}: {e}"))?;
    Ok(new)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::OsStr;

    #[test]
    fn missing_time_zones_are_noticed() {
        let dir = std::env::temp_dir().join(format!("rapport-zones-{}", random_hex(8)));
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

    fn rails() -> Rails {
        Rails {
            ruby: "/opt/ruby/bin/ruby".into(),
            app: "/opt/app".into(),
            data: "/tmp/rapport/data".into(),
            tmp: "/tmp/rapport/tmp".into(),
            secret: "a secret".into(),
        }
    }

    fn env<'a>(command: &'a Command, name: &str) -> Option<&'a OsStr> {
        command.get_envs().find(|(k, _)| *k == name)?.1
    }

    #[test]
    fn the_server_runs_background_jobs_on_the_app_s_own_data() {
        let command = rails().puma(4567);
        assert_eq!(env(&command, "SOLID_QUEUE_IN_PUMA"), Some("1".as_ref()));
        assert_eq!(
            env(&command, "RAPPORT_DATA"),
            Some("/tmp/rapport/data".as_ref())
        );
        assert_eq!(env(&command, "SECRET_KEY_BASE"), Some("a secret".as_ref()));
        assert!(command.get_args().any(|a| a == "tcp://127.0.0.1:4567"));
    }

    #[test]
    fn build_and_test_settings_are_not_passed_on() {
        let command = rails().command(1);
        let removed = |name: &str| command.get_envs().any(|(k, v)| k == name && v.is_none());
        assert!(removed("SECRET_KEY_BASE_DUMMY"));
        assert!(removed("RAPPORT_CHECK_FULL"));
    }

    #[test]
    fn a_backup_is_of_the_app_s_own_data_and_runs_no_background_jobs() {
        let command = rails().backup(Path::new("/tmp/out.tar.gz"));
        let args: Vec<_> = command.get_args().collect();
        assert_eq!(
            args,
            ["bin/rapport", "backup", "/tmp/out.tar.gz", "--force"]
        );
        assert_eq!(env(&command, "SOLID_QUEUE_IN_PUMA"), None);
        assert_eq!(env(&command, "RAPPORT_LOCAL"), Some("1".as_ref()));
        assert_eq!(
            env(&command, "RAPPORT_DATA"),
            Some("/tmp/rapport/data".as_ref())
        );
    }

    /// config/puma.rb looks at it: the server ends with the app, is the only one
    /// on this data, and writes nothing in the app.
    #[test]
    fn the_server_is_told_to_end_with_the_app() {
        let rails = rails();
        assert_eq!(
            env(&rails.puma(1), "RAPPORT_STOP_WITH_APP"),
            Some("1".as_ref())
        );
        assert!(matches!(Rapport.stop_method(), StopMethod::CloseInput(_)));
        // It has no server to end.
        assert_eq!(
            env(&rails.backup(Path::new("b")), "RAPPORT_STOP_WITH_APP"),
            None
        );
    }

    #[test]
    fn an_installed_copy_keeps_its_secret() {
        let dir = std::env::temp_dir().join(format!("rapport-desktop-{}", random_hex(8)));
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join(SECRET);

        let made = secret(&path).unwrap();
        assert_eq!(made.len(), 128);
        assert_eq!(secret(&path).unwrap(), made);

        fs::write(&path, format!("{}\n", "b".repeat(64))).unwrap();
        assert_eq!(secret(&path).unwrap(), "b".repeat(64));

        fs::write(&path, "too short").unwrap();
        assert_ne!(secret(&path).unwrap(), "too short");
        fs::remove_dir_all(&dir).unwrap();
    }
}
