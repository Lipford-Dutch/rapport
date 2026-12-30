//! The system's own message boxes and save panel, drawn by `rfd`.
//!
//! Not `tauri-plugin-dialog`, which draws the same ones: it also puts a script
//! into every page, server pages included, that replaces `window.alert` and
//! `window.confirm` with calls a server page may not make. Its `confirm` then
//! returned at once, so work that should have waited for an answer went on.

use rfd::{AsyncFileDialog, AsyncMessageDialog, MessageLevel};
use std::path::PathBuf;
use std::sync::mpsc;
use std::thread;
use tauri::{async_runtime, AppHandle, Manager};

/// Shows a message on the app's window and returns at once.
pub fn show_message(app: &AppHandle, level: MessageLevel, title: &str, message: &str) {
    let mut dialog = AsyncMessageDialog::new()
        .set_title(title)
        .set_description(message)
        .set_level(level);
    if let Some(window) = app.get_webview_window("main") {
        dialog = dialog.set_parent(&window);
    }
    // The system wants the box made on the main thread; the wait is elsewhere.
    let _ = app.run_on_main_thread(move || {
        let answer = dialog.show();
        thread::spawn(move || async_runtime::block_on(answer));
    });
}

/// Asks where to save a file and waits for the answer. Never call this on the
/// main thread: it draws the panel, so the app would stop answering.
pub fn ask_where_to_save(
    app: &AppHandle,
    title: &str,
    file_name: &str,
    filter: (&str, &[&str]),
) -> Option<PathBuf> {
    let dialog = AsyncFileDialog::new()
        .set_title(title)
        .set_file_name(file_name)
        .add_filter(filter.0, filter.1);
    let (answer, answered) = mpsc::channel();
    app.run_on_main_thread(move || {
        let chosen = dialog.save_file();
        thread::spawn(move || answer.send(async_runtime::block_on(chosen)));
    })
    .ok()?;
    answered.recv().ok()?.map(|file| file.path().to_path_buf())
}
