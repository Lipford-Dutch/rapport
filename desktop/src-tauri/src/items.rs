//! Rapport's own items in the Workspace menu. Both are about the local
//! workspace, whichever server the window shows.

use crate::dialogs::{ask_where_to_save, show_message};
use crate::local_server::{Rails, DATA};
use goc_desktop::{create_private_dir, Action, Desktop, MenuItem};
use rfd::MessageLevel;
use std::fs;
use std::path::Path;
use std::process::Command;
use std::thread;
use std::time::{SystemTime, UNIX_EPOCH};

pub fn menu() -> Vec<MenuItem> {
    vec![
        MenuItem::new(
            "data-folder",
            "Show data folder",
            Action::Run(Box::new(show_data_folder)),
        ),
        MenuItem::new("backup", "Back up now…", Action::Run(Box::new(back_up))),
    ]
}

fn show_data_folder(desktop: &Desktop) {
    let folder = desktop.data_dir().join(DATA);
    let _ = create_private_dir(&folder);
    let opener = if cfg!(target_os = "macos") {
        "open"
    } else if cfg!(windows) {
        "explorer"
    } else {
        "xdg-open"
    };
    // Some file managers go on running until they are closed, and the item has to
    // work again before that.
    if let Ok(mut child) = Command::new(opener).arg(folder).spawn() {
        thread::spawn(move || child.wait());
    }
}

fn backup_words(server: Option<&str>) -> (String, String) {
    let heading = "Back up Local Workspace";
    match server {
        None => (heading.into(), String::new()),
        Some(name) => (
            format!("{heading} (not the server “{name}”)"),
            format!("\n\nThis backup does not include the server “{name}”."),
        ),
    }
}

/// Whether anything was ever kept in the Local Workspace's data folder. A
/// folder that cannot be read counts, so the backup itself says what is wrong.
fn local_workspace_exists(data_dir: &Path) -> bool {
    match fs::read_dir(data_dir) {
        // Finder leaves a .DS_Store in a folder it has shown.
        Ok(mut files) => files
            .any(|file| file.map_or(true, |f| !f.file_name().to_string_lossy().starts_with('.'))),
        Err(err) => err.kind() != std::io::ErrorKind::NotFound,
    }
}

fn nothing_to_back_up(server: Option<&str>) -> String {
    let nothing =
        "There is no Local Workspace on this computer yet, so there is nothing to back up.";
    match server {
        None => nothing.into(),
        Some(name) => format!("{nothing} This does not back up the server “{name}”."),
    }
}

/// Asks where to save the backup, makes it, and says how that went.
fn back_up(desktop: &Desktop) {
    let filter = ("Backup archive", ["tar.gz", "gz"].as_slice());
    let server = desktop.active_remote_name();
    if !local_workspace_exists(&desktop.data_dir().join(DATA)) {
        show_message(
            desktop.app(),
            MessageLevel::Info,
            "Nothing to back up",
            &nothing_to_back_up(server.as_deref()),
        );
        return;
    }
    let (title, left_out) = backup_words(server.as_deref());
    let Some(to) = ask_where_to_save(desktop.app(), &title, &file_name(), filter) else {
        return;
    };
    let (level, title, text) = match save(desktop, &to) {
        Ok(()) => (
            MessageLevel::Info,
            "Backup complete",
            format!(
                "Your Local Workspace was saved to {}{left_out}",
                to.display()
            ),
        ),
        Err(why) => (
            MessageLevel::Error,
            "Backup failed",
            format!("Your Local Workspace was not backed up: {why}"),
        ),
    };
    show_message(desktop.app(), level, title, &text);
}

fn file_name() -> String {
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    format!(
        "rapport-backup-{}.tar.gz",
        now.unwrap_or_default().as_secs()
    )
}

fn save(desktop: &Desktop, to: &Path) -> Result<(), String> {
    let mut command = Rails::of(desktop.resources()?, desktop.data_dir())?.backup(to);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        command.creation_flags(CREATE_NO_WINDOW);
    }
    let out = command
        .output()
        .map_err(|e| format!("Failed launching backup command: {e}"))?;
    if out.status.success() {
        return Ok(());
    }
    let said = [&out.stderr, &out.stdout].map(|b| String::from_utf8_lossy(b).trim().to_string());
    let why = said.into_iter().find(|text| !text.is_empty());
    Err(why.unwrap_or_else(|| out.status.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn without_a_local_workspace_there_is_nothing_to_back_up() {
        let nothing =
            "There is no Local Workspace on this computer yet, so there is nothing to back up.";
        assert_eq!(nothing_to_back_up(None), nothing);
        assert_eq!(
            nothing_to_back_up(Some("Shop")),
            format!("{nothing} This does not back up the server “Shop”.")
        );

        let dir = std::env::temp_dir().join(format!("rapport-data-{}", goc_desktop::random_hex(6)));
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
        let local = backup_words(None);
        assert_eq!(local, ("Back up Local Workspace".into(), String::new()));

        let (heading, left_out) = backup_words(Some("Shop"));
        assert_eq!(heading, "Back up Local Workspace (not the server “Shop”)");
        assert_eq!(
            left_out,
            "\n\nThis backup does not include the server “Shop”."
        );
    }
}
