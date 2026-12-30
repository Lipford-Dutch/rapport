//! Saves what the webview downloads to the person's Downloads folder.
//!
//! The webview asks where to save on the thread that also draws the window, so
//! nothing here may wait for the person: a save dialog opened there never
//! appears, and the whole app stops answering.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Mutex;
use tauri::webview::DownloadEvent;
use tauri::{AppHandle, Manager};
use tauri_plugin_dialog::{DialogExt, MessageDialogKind};
use url::Url;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

/// Downloads under way: the address, and the path chosen for the file. macOS
/// does not say where a finished download went.
#[derive(Default)]
pub struct Downloads(Mutex<Vec<(Url, PathBuf)>>);

impl Downloads {
    pub fn handle(&self, app: &AppHandle, event: DownloadEvent<'_>) -> bool {
        match event {
            DownloadEvent::Requested { url, destination } => {
                let name = suggested_download_name(destination);
                let folder = downloads_folder(
                    app.path().download_dir().ok(),
                    app.path().home_dir().ok(),
                );
                match self.start(url, folder, &name) {
                    Ok(path) => {
                        *destination = path;
                        true
                    }
                    Err(_) => {
                        show_failure(app, &name);
                        false
                    }
                }
            }
            DownloadEvent::Finished { url, path, success } => {
                let saved = self.finish(&url).or(path);
                match saved {
                    Some(path) if success => {
                        let _ = build_show_file_command(&path).spawn();
                    }
                    Some(path) => show_failure(app, &suggested_download_name(&path)),
                    None if !success => show_failure(app, "The file"),
                    None => {}
                }
                true
            }
            _ => true,
        }
    }

    fn start(&self, url: Url, folder: Option<PathBuf>, name: &str) -> Result<PathBuf, String> {
        let folder = folder.ok_or("no home folder")?;
        fs::create_dir_all(&folder).map_err(|e| format!("{}: {e}", folder.display()))?;
        let mut pending = self.0.lock().expect("downloads mutex poisoned");
        // A download that has only started may not have created its file yet.
        let path = free_path(&folder, name, |path| {
            path.symlink_metadata().is_ok() || pending.iter().any(|(_, taken)| taken == path)
        });
        pending.push((url, path.clone()));
        Ok(path)
    }

    fn finish(&self, url: &Url) -> Option<PathBuf> {
        let mut pending = self.0.lock().expect("downloads mutex poisoned");
        let index = pending.iter().position(|(started, _)| started == url)?;
        Some(pending.remove(index).1)
    }
}

/// A Linux desktop without the XDG user folders reports no Downloads folder.
fn downloads_folder(reported: Option<PathBuf>, home: Option<PathBuf>) -> Option<PathBuf> {
    reported.or_else(|| home.map(|home| home.join("Downloads")))
}

fn suggested_download_name(destination: &Path) -> String {
    destination
        .file_name()
        .and_then(|n| n.to_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("download")
        .to_string()
}

/// `name` in `folder`, or `name (1)`, `name (2)` and so on, so that a download
/// never replaces a file.
fn free_path(folder: &Path, name: &str, taken: impl Fn(&Path) -> bool) -> PathBuf {
    let first = folder.join(name);
    if !taken(&first) {
        return first;
    }
    let part = |part: Option<&std::ffi::OsStr>| part.and_then(|p| p.to_str()).map(str::to_string);
    let stem = part(first.file_stem()).unwrap_or_default();
    let extension = part(first.extension()).map_or(String::new(), |ext| format!(".{ext}"));
    (1u64..)
        .map(|number| folder.join(format!("{stem} ({number}){extension}")))
        .find(|path| !taken(path))
        .expect("a free number")
}

/// Opens the folder with the file selected where the system can do that.
fn build_show_file_command(path: &Path) -> Command {
    #[cfg(target_os = "macos")]
    {
        let mut cmd = Command::new("open");
        cmd.arg("-R").arg(path);
        cmd
    }
    #[cfg(target_os = "linux")]
    {
        crate::build_open_folder_command(path.parent().unwrap_or(path))
    }
    #[cfg(target_os = "windows")]
    {
        // Explorer reads its own command line: only the path may be quoted.
        let mut cmd = Command::new("explorer");
        cmd.raw_arg(format!("/select,\"{}\"", path.display()));
        cmd
    }
}

/// A long name keeps its start and its ending, so the sentence stays readable.
fn short_name(name: &str) -> String {
    let letters: Vec<char> = name.chars().collect();
    if letters.len() <= 50 {
        return name.to_string();
    }
    let start: String = letters[..30].iter().collect();
    let end: String = letters[letters.len() - 19..].iter().collect();
    format!("{start}…{end}")
}

fn failure_message(name: &str) -> String {
    let name = short_name(name);
    let access = if cfg!(target_os = "macos") {
        "Check that Rapport may use that folder (System Settings > Privacy & Security > Files and Folders)"
    } else {
        "Check that Rapport may write to that folder"
    };
    format!("{name} could not be saved to your Downloads folder. {access} and that the disk has room, then try again.")
}

fn show_failure(app: &AppHandle, name: &str) {
    let mut dialog = app
        .dialog()
        .message(failure_message(name))
        .title("Download failed")
        .kind(MessageDialogKind::Error);
    if let Some(window) = app.get_webview_window("main") {
        dialog = dialog.parent(&window);
    }
    // Not `blocking_show`: this is the thread that draws the window.
    dialog.show(|_| {});
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "rapport-downloads-{name}-{}",
            crate::profiles::random_hex::<6>()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn url(path: &str) -> Url {
        Url::parse(&format!("http://127.0.0.1:4567/{path}")).unwrap()
    }

    #[test]
    fn a_download_never_replaces_a_file_or_another_download() {
        let dir = scratch("names");
        let folder = Some(dir.clone());
        fs::write(dir.join("contacts.csv"), "mine").unwrap();
        let downloads = Downloads::default();
        let start = |name: &str| {
            let path = downloads.start(url("export"), folder.clone(), name).unwrap();
            path.file_name().unwrap().to_str().unwrap().to_string()
        };
        assert_eq!(start("contacts.csv"), "contacts (1).csv");
        // The first download has not written its file yet.
        assert_eq!(start("contacts.csv"), "contacts (2).csv");
        assert_eq!(start("quote v1.2.pdf"), "quote v1.2.pdf");
        assert_eq!(start("quote v1.2.pdf"), "quote v1.2 (1).pdf");
        assert_eq!(start("notes"), "notes");
        assert_eq!(start("notes"), "notes (1)");
        assert_eq!(fs::read_to_string(dir.join("contacts.csv")).unwrap(), "mine");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_missing_downloads_folder_is_created_in_the_home_folder() {
        let home = scratch("home");
        let folder = downloads_folder(None, Some(home.clone()));
        let path = Downloads::default().start(url("a"), folder, "a.csv").unwrap();
        assert_eq!(path, home.join("Downloads").join("a.csv"));
        assert!(home.join("Downloads").is_dir());
        assert_eq!(
            downloads_folder(Some("/elsewhere".into()), Some(home.clone())),
            Some("/elsewhere".into())
        );
        fs::remove_dir_all(home).unwrap();
    }

    #[test]
    fn a_folder_that_cannot_be_used_is_an_error() {
        let dir = scratch("blocked");
        let file = dir.join("Downloads");
        fs::write(&file, "a file, not a folder").unwrap();
        let downloads = Downloads::default();
        assert!(downloads.start(url("a"), Some(file), "a.csv").is_err());
        assert!(downloads.start(url("a"), None, "a.csv").is_err());
        assert!(downloads.finish(&url("a")).is_none());
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_finished_download_is_matched_to_the_path_it_was_given() {
        let dir = scratch("finish");
        let downloads = Downloads::default();
        let start = |at: &str, name: &str| downloads.start(url(at), Some(dir.clone()), name).unwrap();
        let (first, second) = (start("one", "same.csv"), start("two", "same.csv"));
        assert_eq!(downloads.finish(&url("two")), Some(second));
        assert_eq!(downloads.finish(&url("one")), Some(first));
        assert_eq!(downloads.finish(&url("one")), None);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_long_name_is_shortened_in_the_middle_of_the_message() {
        assert!(failure_message("contacts.csv").starts_with("contacts.csv could not be saved"));
        let shown = short_name(&format!("{}é-2026-12-30.csv", "a".repeat(200)));
        assert_eq!(shown.chars().count(), 50);
        assert!(shown.starts_with("aaaa") && shown.contains('…') && shown.ends_with("é-2026-12-30.csv"));
        assert_eq!(short_name(&"b".repeat(50)), "b".repeat(50));
    }

    #[test]
    fn show_file_command_targets_the_platform_file_manager() {
        let cmd = build_show_file_command(Path::new("/tmp/a folder/contacts.csv"));
        let args: Vec<_> = cmd.get_args().map(|a| a.to_string_lossy().into_owned()).collect();
        if cfg!(target_os = "macos") {
            assert_eq!(cmd.get_program(), "open");
            assert_eq!(args, ["-R", "/tmp/a folder/contacts.csv"]);
        } else if cfg!(target_os = "windows") {
            assert_eq!(cmd.get_program(), "explorer");
            assert_eq!(args, ["/select,\"/tmp/a folder/contacts.csv\""]);
        } else {
            assert_eq!(cmd.get_program(), "xdg-open");
            assert_eq!(args, ["/tmp/a folder"]);
        }
    }

    #[test]
    fn suggested_download_name_extracts_filename_or_falls_back() {
        assert_eq!(
            suggested_download_name(Path::new("/tmp/downloads/contacts-2026.csv")),
            "contacts-2026.csv"
        );
        assert_eq!(suggested_download_name(Path::new("/")), "download");
        assert_eq!(suggested_download_name(Path::new("")), "download");
    }
}
